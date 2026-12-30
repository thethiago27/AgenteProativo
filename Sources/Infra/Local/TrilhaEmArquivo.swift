import Aplicacao
import Dominio
import Foundation
import Synchronization
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct TrilhaEmArquivo: ArquivosDaTrilha, Sendable {
    private struct Chave: Hashable, Sendable {
        let dia: String
        let protocolo: Bool
    }

    private final class Descritores: Sendable {
        private let mapa = Mutex<[Chave: Int32]>([:])

        deinit {
            mapa.withLock { d in
                for fd in d.values where fd >= 0 { close(fd) }
                d.removeAll()
            }
        }

        func comDescritor<T>(_ chave: Chave, abrir: () throws -> Int32, operacao: (Int32) throws -> T) throws -> T {
            try mapa.withLock { d in
                var fd = d[chave]
                if let existente = fd {
                    var st = stat()
                    if fstat(existente, &st) != 0 || st.st_nlink == 0 {
                        close(existente)
                        d.removeValue(forKey: chave)
                        fd = nil
                    }
                }
                if fd == nil {
                    let novo = try abrir()
                    d[chave] = novo
                    fd = novo
                }
                do {
                    return try operacao(fd!)
                } catch {
                    if let atual = d.removeValue(forKey: chave) { close(atual) }
                    throw error
                }
            }
        }

        func fechar(_ chave: Chave) {
            mapa.withLock { d in
                if let fd = d.removeValue(forKey: chave) { close(fd) }
            }
        }
    }

    public let pasta: URL
    private let descritores = Descritores()

    public init(pasta: URL) {
        self.pasta = pasta
    }

    private func diretorio(protocolo: Bool) -> URL {
        protocolo ? pasta.appendingPathComponent("protocolo") : pasta
    }

    private func url(dia: String, protocolo: Bool) -> URL {
        diretorio(protocolo: protocolo).appendingPathComponent("\(dia).jsonl")
    }

    private func garantirPasta(_ dir: URL) throws {
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(dir.path, 0o700)
    }

    public func acrescentar(_ linha: Data, dia: String, protocolo: Bool) throws {
        let chave = Chave(dia: dia, protocolo: protocolo)
        let dir = diretorio(protocolo: protocolo)
        let destino = url(dia: dia, protocolo: protocolo)

        try descritores.comDescritor(chave, abrir: {
            try garantirPasta(pasta)
            if protocolo { try garantirPasta(dir) }
            let fd = open(destino.path, O_RDWR | O_CREAT | O_APPEND, 0o600)
            guard fd >= 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            _ = fchmod(fd, 0o600)
            var st = stat()
            if fstat(fd, &st) == 0, st.st_size > 0 {
                var ultimoByte: UInt8 = 0
                if pread(fd, &ultimoByte, 1, st.st_size - 1) == 1, ultimoByte != 0x0A {
                    var nl: UInt8 = 0x0A
                    _ = write(fd, &nl, 1)
                }
            }
            return fd
        }, operacao: { fd in
            try escreverTudo(linha, em: fd)
        })
    }

    public func arquivos() throws -> [ArquivoDaTrilha] {
        var resultado: [ArquivoDaTrilha] = []
        resultado.append(contentsOf: try listarEm(pasta, protocolo: false))
        resultado.append(contentsOf: try listarEm(diretorio(protocolo: true), protocolo: true))
        return resultado
    }

    public func linhas(dia: String, protocolo: Bool) throws -> [Data] {
        let destino = url(dia: dia, protocolo: protocolo)
        guard FileManager.default.fileExists(atPath: destino.path) else { return [] }
        let dados = try Data(contentsOf: destino)
        return Self.quebrarLinhas(dados)
    }

    @discardableResult
    public func reescrever(dia: String, protocolo: Bool, ficando: (Data) -> Bool) throws -> Int {
        let chave = Chave(dia: dia, protocolo: protocolo)
        descritores.fechar(chave)

        let destino = url(dia: dia, protocolo: protocolo)
        guard FileManager.default.fileExists(atPath: destino.path) else { return 0 }

        let originais = try linhas(dia: dia, protocolo: protocolo)
        var mantidas: [Data] = []
        mantidas.reserveCapacity(originais.count)
        var removidas = 0
        for linha in originais {
            if ficando(linha) {
                mantidas.append(linha)
            } else {
                removidas += 1
            }
        }
        guard removidas > 0 else { return 0 }

        var saida = Data()
        for linha in mantidas {
            saida.append(linha)
            if linha.last != 0x0A { saida.append(0x0A) }
        }
        try garantirPasta(pasta)
        if protocolo { try garantirPasta(diretorio(protocolo: true)) }
        try ArquivoSoSeu.gravar(saida, em: destino)
        return removidas
    }

    public func apagar(_ arquivos: [ArquivoDaTrilha]) throws {
        for arq in arquivos {
            descritores.fechar(Chave(dia: arq.dia, protocolo: arq.protocolo))
            let destino = url(dia: arq.dia, protocolo: arq.protocolo)
            if FileManager.default.fileExists(atPath: destino.path) {
                try FileManager.default.removeItem(at: destino)
            }
        }
    }

    private func listarEm(_ dir: URL, protocolo: Bool) throws -> [ArquivoDaTrilha] {
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        let itens = try FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        )
        var lista: [ArquivoDaTrilha] = []
        for item in itens {
            let nome = item.lastPathComponent
            guard nome.hasSuffix(".jsonl") else { continue }
            let dia = String(nome.dropLast(".jsonl".count))
            guard Self.ehDiaValido(dia) else { continue }
            let valores = try item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard valores.isRegularFile == true else { continue }
            lista.append(ArquivoDaTrilha(dia: dia, protocolo: protocolo, bytes: valores.fileSize ?? 0))
        }
        return lista
    }

    private func escreverTudo(_ dados: Data, em fd: Int32) throws {
        try dados.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var escrito = 0
            while escrito < buffer.count {
                let n = write(fd, base.advanced(by: escrito), buffer.count - escrito)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                escrito += n
            }
        }
    }

    static func ehDiaValido(_ texto: String) -> Bool {
        guard texto.count == 10 else { return false }
        let chars = Array(texto)
        return chars[4] == "-" && chars[7] == "-"
            && chars[0...3].allSatisfy(\.isNumber)
            && chars[5...6].allSatisfy(\.isNumber)
            && chars[8...9].allSatisfy(\.isNumber)
    }

    static func quebrarLinhas(_ dados: Data) -> [Data] {
        var resultado: [Data] = []
        var inicio = dados.startIndex
        while inicio < dados.endIndex {
            if let fim = dados[inicio...].firstIndex(of: 0x0A) {
                let linha = Data(dados[inicio...fim])
                if linha.count > 1 { resultado.append(linha) }
                inicio = dados.index(after: fim)
            } else {
                let resto = Data(dados[inicio..<dados.endIndex])
                if !resto.isEmpty { resultado.append(resto) }
                break
            }
        }
        return resultado
    }
}
