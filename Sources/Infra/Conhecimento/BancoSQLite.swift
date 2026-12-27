#if canImport(SQLite3)
import Foundation
import SQLite3

/// Camada fina sobre a API C do SQLite. Não é `Sendable`: quem a guarda é um actor.
final class BancoSQLite {
    enum Valor {
        case texto(String)
        case inteiro(Int64)
        case real(Double)
        case dados(Data)
    }

    struct Linha {
        fileprivate let comando: OpaquePointer

        func texto(_ coluna: Int32) -> String {
            guard let inicio = sqlite3_column_text(comando, coluna) else { return "" }
            return String(decoding: UnsafeBufferPointer(start: inicio, count: Int(sqlite3_column_bytes(comando, coluna))), as: UTF8.self)
        }

        func inteiro(_ coluna: Int32) -> Int64 { sqlite3_column_int64(comando, coluna) }
        func real(_ coluna: Int32) -> Double { sqlite3_column_double(comando, coluna) }

        func dados(_ coluna: Int32) -> Data {
            guard let inicio = sqlite3_column_blob(comando, coluna) else { return Data() }
            return Data(bytes: inicio, count: Int(sqlite3_column_bytes(comando, coluna)))
        }
    }

    struct Erro: Error, CustomStringConvertible {
        let codigo: Int32
        let mensagem: String
        var description: String { "SQLite falhou (\(codigo)): \(mensagem)" }
    }

    private static let copiar = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let conexao: OpaquePointer

    init(caminho: String) throws {
        var nova: OpaquePointer?
        let codigo = sqlite3_open_v2(caminho, &nova, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard codigo == SQLITE_OK, let nova else {
            sqlite3_close_v2(nova)
            throw Erro(codigo: codigo, mensagem: "não abriu \(caminho)")
        }
        conexao = nova
        // O app e o `memoria` usam o mesmo arquivo: quem chega depois espera, em vez de falhar.
        sqlite3_busy_timeout(conexao, 10_000)
    }

    deinit { sqlite3_close_v2(conexao) }

    /// Um ou mais comandos sem parâmetros.
    func executar(_ sql: String) throws {
        let codigo = sqlite3_exec(conexao, sql, nil, nil, nil)
        guard codigo == SQLITE_OK else { throw erro(codigo) }
    }

    @discardableResult
    func consultar<T>(_ sql: String, _ valores: [Valor] = [], _ ler: (Linha) -> T) throws -> [T] {
        var comando: OpaquePointer?
        let preparo = sqlite3_prepare_v2(conexao, sql, -1, &comando, nil)
        guard preparo == SQLITE_OK, let comando else { throw erro(preparo) }
        defer { sqlite3_finalize(comando) }

        for (posicao, valor) in valores.enumerated() {
            let indice = Int32(posicao + 1)
            let codigo = switch valor {
            case .texto(let texto): sqlite3_bind_text(comando, indice, texto, Int32(texto.utf8.count), Self.copiar)
            case .inteiro(let numero): sqlite3_bind_int64(comando, indice, numero)
            case .real(let numero): sqlite3_bind_double(comando, indice, numero)
            case .dados(let dados): dados.withUnsafeBytes { sqlite3_bind_blob(comando, indice, $0.baseAddress, Int32($0.count), Self.copiar) }
            }
            guard codigo == SQLITE_OK else { throw erro(codigo) }
        }

        var linhas: [T] = []
        while true {
            switch sqlite3_step(comando) {
            case SQLITE_ROW: linhas.append(ler(Linha(comando: comando)))
            case SQLITE_DONE: return linhas
            case let codigo: throw erro(codigo)
            }
        }
    }

    func gravar(_ sql: String, _ valores: [Valor] = []) throws {
        try consultar(sql, valores) { _ in }
    }

    func transacao(_ corpo: () throws -> Void) throws {
        try executar("BEGIN IMMEDIATE")
        do {
            try corpo()
            try executar("COMMIT")
        } catch {
            try? executar("ROLLBACK")
            throw error
        }
    }

    private func erro(_ codigo: Int32) -> Erro { Erro(codigo: codigo, mensagem: String(cString: sqlite3_errmsg(conexao))) }
}
#endif
