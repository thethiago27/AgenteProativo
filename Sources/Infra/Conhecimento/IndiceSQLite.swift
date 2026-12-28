#if canImport(SQLite3) && canImport(Accelerate)
import Accelerate
import Aplicacao
import CryptoKit
import Dominio
import Foundation

/// Trechos, índice de palavras (FTS5) e vetores num arquivo SQLite só seu.
///
/// Não é um cache descartável: as sessões que o Claude Code apaga continuam só aqui. A partir do
/// esquema 2, mudança de esquema tem de migrar os dados, nunca apagar.
public actor IndiceSQLite: Indice {
    private static let versaoDoEsquema: Int64 = 3

    struct EsquemaMaisNovo: Error, CustomStringConvertible {
        let description = "O índice foi gravado por uma versão mais nova do Agente Proativo. Atualize este programa."
    }

    /// Os vetores em memória, contíguos, para varrer com `vDSP`.
    private struct Matriz {
        let versaoDoArquivo: Int64
        var ids: [Int64] = []
        var tipos: [TipoDeTrecho] = []
        var escopos: [String] = []
        var datas: [Date] = []
        var modelos: [String] = []
        var valores: [Float] = []
        var dimensao = 0
    }

    private let banco: BancoSQLite
    private var matriz: Matriz?

    public init(arquivo: URL) throws {
        let pasta = arquivo.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pasta.path)
        let banco = try BancoSQLite(caminho: arquivo.path)
        // O SQLite cria o -wal e o -shm com a mesma permissão do arquivo principal.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: arquivo.path)
        try Self.configurar(banco)
        self.banco = banco
    }

    private static func configurar(_ banco: BancoSQLite) throws {
        // `secure_delete`: o que sai do índice é sobrescrito, não fica nas páginas livres.
        try banco.executar("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA secure_delete=ON;")
        try banco.transacao {
            let versao = try banco.consultar("PRAGMA user_version") { $0.inteiro(0) }.first
            guard versao != versaoDoEsquema else { return }
            // Um programa antigo não pode destruir o que um novo gravou.
            guard (versao ?? 0) < versaoDoEsquema else { throw EsquemaMaisNovo() }
            // O 3 tem as mesmas tabelas, com e-mail e agenda dentro. O número muda para que um programa
            // do esquema 2, que não conhece esses tipos e os mostraria como documentação, não abra o arquivo.
            if versao == 2 { return try banco.executar("PRAGMA user_version = \(versaoDoEsquema)") }
            // Até o esquema 1 só havia notas e regras, que se refazem dos arquivos.
            try banco.executar("""
                DROP TABLE IF EXISTS busca; DROP TABLE IF EXISTS trechos;
                DROP TABLE IF EXISTS origens; DROP TABLE IF EXISTS meta;
                CREATE TABLE origens (fonte TEXT NOT NULL, origem TEXT NOT NULL, assinatura TEXT NOT NULL, PRIMARY KEY (fonte, origem));
                CREATE TABLE trechos (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, fonte TEXT NOT NULL, origem TEXT NOT NULL, tipo TEXT NOT NULL,
                    escopo TEXT NOT NULL, titulo TEXT NOT NULL, texto TEXT NOT NULL, etiquetas TEXT NOT NULL,
                    data REAL NOT NULL, pasta TEXT NOT NULL, impressao TEXT NOT NULL, modelo TEXT NOT NULL, vetor BLOB NOT NULL
                );
                CREATE INDEX trechos_por_origem ON trechos (fonte, origem);
                CREATE INDEX trechos_por_impressao ON trechos (impressao);
                CREATE VIRTUAL TABLE busca USING fts5(
                    titulo, texto, etiquetas, content='trechos', content_rowid='id', tokenize='unicode61 remove_diacritics 2'
                );
                INSERT INTO busca (busca, rank) VALUES ('secure-delete', 1);
                CREATE TRIGGER trechos_entra AFTER INSERT ON trechos BEGIN
                    INSERT INTO busca (rowid, titulo, texto, etiquetas) VALUES (new.id, new.titulo, new.texto, new.etiquetas);
                END;
                CREATE TRIGGER trechos_sai AFTER DELETE ON trechos BEGIN
                    INSERT INTO busca (busca, rowid, titulo, texto, etiquetas)
                    VALUES ('delete', old.id, old.titulo, old.texto, old.etiquetas);
                END;
                PRAGMA user_version = \(versaoDoEsquema);
                """)
        }
    }

    // MARK: Gravação

    public func assinaturas(fonte: String) throws -> [String: String] {
        let pares = try banco.consultar("SELECT origem, assinatura FROM origens WHERE fonte = ?1", [.texto(fonte)]) {
            ($0.texto(0), $0.texto(1))
        }
        return Dictionary(pares, uniquingKeysWith: { $1 })
    }

    public func substituir(_ origem: Origem, fonte: String, modelo: String, por trechos: [TrechoCodificado]) throws {
        try banco.transacao {
            try banco.gravar("DELETE FROM trechos WHERE fonte = ?1 AND origem = ?2", [.texto(fonte), .texto(origem.id)])
            for item in trechos {
                let trecho = item.trecho
                try banco.gravar(
                    """
                    INSERT INTO trechos (fonte, origem, tipo, escopo, titulo, texto, etiquetas, data, pasta, impressao, modelo, vetor)
                    VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
                    """,
                    [
                        .texto(fonte), .texto(origem.id), .texto(trecho.tipo.rawValue), .texto(trecho.escopo),
                        .texto(trecho.titulo), .texto(trecho.texto), .texto(trecho.etiquetas.joined(separator: "\n")),
                        .real(trecho.data.timeIntervalSince1970), .texto(trecho.pasta ?? ""),
                        .texto(Self.impressao(trecho.paraCodificar)), .texto(modelo),
                        .dados(item.vetor.withUnsafeBytes { Data($0) }),
                    ]
                )
            }
            try banco.gravar(
                "INSERT OR REPLACE INTO origens VALUES (?1, ?2, ?3)", [.texto(fonte), .texto(origem.id), .texto(origem.assinatura)]
            )
        }
        matriz = nil
    }

    public func remover(origem: String, fonte: String) throws {
        try banco.transacao {
            try banco.gravar("DELETE FROM trechos WHERE fonte = ?1 AND origem = ?2", [.texto(fonte), .texto(origem)])
            try banco.gravar("DELETE FROM origens WHERE fonte = ?1 AND origem = ?2", [.texto(fonte), .texto(origem)])
        }
        matriz = nil
    }

    public func guardados(origem: String, fonte: String) throws -> [Trecho] {
        try banco.consultar(
            "SELECT \(Self.colunas) FROM trechos WHERE fonte = ?1 AND origem = ?2 ORDER BY id",
            [.texto(fonte), .texto(origem)], Self.trecho
        ).compactMap { $0 }
    }

    public func esquecer(pastas: [String]) throws {
        guard !pastas.isEmpty else { return }
        try banco.transacao {
            for pasta in pastas {
                // `substr` no lugar de `LIKE`: caminhos têm `_`, que no LIKE casa com qualquer letra.
                try banco.gravar(
                    "DELETE FROM trechos WHERE pasta = ?1 OR substr(pasta, 1, length(?1) + 1) = ?1 || '/'", [.texto(pasta)]
                )
            }
        }
        matriz = nil
    }

    public func esquecer(fonte: String) throws {
        try banco.transacao {
            try banco.gravar("DELETE FROM trechos WHERE fonte = ?1", [.texto(fonte)])
            try banco.gravar("DELETE FROM origens WHERE fonte = ?1", [.texto(fonte)])
        }
        matriz = nil
    }

    public func vetoresConhecidos(_ textos: [String], modelo: String) throws -> [String: [Float]] {
        var vetores: [String: [Float]] = [:]
        for texto in textos where vetores[texto] == nil {
            let achado = try banco.consultar(
                "SELECT vetor FROM trechos WHERE impressao = ?1 AND modelo = ?2 LIMIT 1",
                [.texto(Self.impressao(texto)), .texto(modelo)]
            ) { Self.numeros($0.dados(0)) }
            vetores[texto] = achado.first
        }
        return vetores
    }

    // MARK: Busca

    public func porSentido(_ vetor: [Float], modelo: String, filtro: Filtro, limite: Int) throws -> [Int64] {
        let matriz = try carregada()
        guard matriz.dimensao > 0, vetor.count == matriz.dimensao, limite > 0 else { return [] }
        var notas: [(id: Int64, nota: Float)] = []
        matriz.valores.withUnsafeBufferPointer { todos in
            vetor.withUnsafeBufferPointer { pergunta in
                for (linha, id) in matriz.ids.enumerated()
                where matriz.modelos[linha] == modelo
                    && filtro.aceita(tipo: matriz.tipos[linha], escopo: matriz.escopos[linha], data: matriz.datas[linha]) {
                    var nota: Float = 0
                    vDSP_dotpr(pergunta.baseAddress!, 1, todos.baseAddress! + linha * matriz.dimensao, 1, &nota, vDSP_Length(matriz.dimensao))
                    notas.append((id, nota))
                }
            }
        }
        notas.sort { ($0.nota, $1.id) > ($1.nota, $0.id) }
        return notas.prefix(limite).map(\.id)
    }

    public func porPalavras(_ termos: [String], filtro: Filtro, limite: Int) throws -> [Int64] {
        guard !termos.isEmpty, limite > 0 else { return [] }
        // Cada termo vai entre aspas para nada virar operador do FTS5. Prefixo só em palavra longa:
        // "ci"* casaria com "cidade".
        let consulta = termos.map { termo in
            "\"\(termo.replacingOccurrences(of: "\"", with: "\"\""))\"\(termo.count >= 4 ? "*" : "")"
        }.joined(separator: " OR ")

        var sql = "SELECT t.id FROM busca JOIN trechos t ON t.id = busca.rowid WHERE busca MATCH ?"
        var valores: [BancoSQLite.Valor] = [.texto(consulta)]
        func restringir(_ coluna: String, a opcoes: [String]) {
            sql += " AND t.\(coluna) IN (\(opcoes.map { _ in "?" }.joined(separator: ",")))"
            valores += opcoes.map(BancoSQLite.Valor.texto)
        }
        if let tipos = filtro.tipos { restringir("tipo", a: tipos.map(\.rawValue)) }
        if let escopos = filtro.escopos { restringir("escopo", a: Array(escopos)) }
        if let periodo = filtro.periodo {
            sql += " AND t.data >= ? AND t.data < ?"
            valores += [.real(periodo.start.timeIntervalSince1970), .real(periodo.end.timeIntervalSince1970)]
        }
        sql += " ORDER BY bm25(busca, 2.0, 1.0, 1.5), t.id LIMIT ?"
        valores.append(.inteiro(Int64(limite)))
        return try banco.consultar(sql, valores) { $0.inteiro(0) }
    }

    private static let colunas = "tipo, escopo, titulo, texto, etiquetas, data, origem, pasta"

    /// Nulo se o tipo é desconhecido: na dúvida, o trecho não aparece.
    private static func trecho(_ linha: BancoSQLite.Linha) -> Trecho? {
        guard let tipo = TipoDeTrecho(rawValue: linha.texto(0)) else { return nil }
        return Trecho(
            tipo: tipo, titulo: linha.texto(2), texto: linha.texto(3),
            escopo: linha.texto(1), etiquetas: linha.texto(4).split(separator: "\n").map(String.init),
            data: Date(timeIntervalSince1970: linha.real(5)), origem: linha.texto(6),
            pasta: linha.texto(7).isEmpty ? nil : linha.texto(7)
        )
    }

    public func trechos(_ ids: [Int64]) throws -> [Int64: Trecho] {
        var trechos: [Int64: Trecho] = [:]
        for id in ids {
            trechos[id] = try banco.consultar("SELECT \(Self.colunas) FROM trechos WHERE id = ?1", [.inteiro(id)], Self.trecho).first ?? nil
        }
        return trechos
    }

    private static func vagas(_ quantas: Int) -> String { Array(repeating: "?", count: quantas).joined(separator: ",") }

    public func noPeriodo(_ periodo: DateInterval, tipos: Set<TipoDeTrecho>, limite: Int) throws -> [Trecho] {
        guard !tipos.isEmpty, limite > 0 else { return [] }
        return try banco.consultar(
            "SELECT \(Self.colunas) FROM trechos WHERE data >= ? AND data < ? AND tipo IN (\(Self.vagas(tipos.count))) ORDER BY data, id LIMIT ?",
            [.real(periodo.start.timeIntervalSince1970), .real(periodo.end.timeIntervalSince1970)]
                + tipos.map { .texto($0.rawValue) } + [.inteiro(Int64(limite))],
            Self.trecho
        ).compactMap { $0 }
    }

    public func recentes(desde: Date, tipos: Set<TipoDeTrecho>, limite: Int) throws -> [Trecho] {
        guard !tipos.isEmpty, limite > 0 else { return [] }
        return try banco.consultar(
            // Na mesma data, o começo do documento vem antes.
            "SELECT \(Self.colunas) FROM trechos WHERE data >= ? AND tipo IN (\(Self.vagas(tipos.count))) ORDER BY data DESC, id LIMIT ?",
            [.real(desde.timeIntervalSince1970)] + tipos.map { .texto($0.rawValue) } + [.inteiro(Int64(limite))], Self.trecho
        ).compactMap { $0 }
    }

    public func maisNovos(fontes: [String], tipos: Set<TipoDeTrecho>) throws -> [Trecho] {
        guard !fontes.isEmpty, !tipos.isEmpty else { return [] }
        return try banco.consultar(
            "SELECT \(Self.colunas) FROM trechos WHERE fonte IN (\(Self.vagas(fontes.count))) AND tipo IN (\(Self.vagas(tipos.count))) ORDER BY data DESC, id",
            (fontes + tipos.map(\.rawValue)).map(BancoSQLite.Valor.texto), Self.trecho
        ).compactMap { $0 }
    }

    public func total() throws -> Int {
        Int(try banco.consultar("SELECT count(*) FROM trechos") { $0.inteiro(0) }.first ?? 0)
    }

    // MARK: Para a aba Memória

    /// Quantas coisas há de cada tipo.
    public func contagem() throws -> [TipoDeTrecho: Int] {
        // Um tipo que esta versão não conhece fica de fora.
        let pares = try banco.consultar("SELECT tipo, count(*) FROM (SELECT DISTINCT tipo, fonte, origem FROM trechos) GROUP BY tipo") {
            (TipoDeTrecho(rawValue: $0.texto(0)), Int($0.inteiro(1)))
        }
        return Dictionary(pares.compactMap { tipo, quantos in tipo.map { ($0, quantos) } }, uniquingKeysWith: +)
    }

    /// Do mais novo para o mais antigo. A agenda tem o futuro: começa em `hoje`, segue adiante e só então volta ao que passou.
    public func itens(_ tipo: TipoDeTrecho, limite: Int, hoje: Date) throws -> [ItemIndexado] {
        guard limite > 0 else { return [] }
        let ordem = tipo == .evento ? "quando < ?2, abs(quando - ?2)" : "quando DESC"
        // Com um `max` só, o SQLite tira as outras colunas da linha dele: o título é o do trecho mais novo.
        return try banco.consultar(
            """
            SELECT fonte, origem, titulo, escopo, max(data) AS quando FROM trechos WHERE tipo = ?1
            GROUP BY fonte, origem ORDER BY \(ordem), fonte, origem LIMIT ?3
            """,
            [.texto(tipo.rawValue), .real(hoje.timeIntervalSince1970), .inteiro(Int64(limite))]
        ) {
            ItemIndexado(
                fonte: $0.texto(0), origem: $0.texto(1), titulo: $0.texto(2), escopo: $0.texto(3),
                data: Date(timeIntervalSince1970: $0.real(4))
            )
        }
    }

    /// Recarrega quando este ou outro processo gravou.
    private func carregada() throws -> Matriz {
        // `data_version` só muda com gravação de outra conexão. As nossas zeram `matriz`.
        let versao = try banco.consultar("PRAGMA data_version") { $0.inteiro(0) }.first ?? 0
        if let matriz, matriz.versaoDoArquivo == versao { return matriz }
        var nova = Matriz(versaoDoArquivo: versao)
        try banco.consultar("SELECT id, tipo, escopo, vetor, modelo, data FROM trechos ORDER BY id") { linha in
            let vetor = Self.numeros(linha.dados(3))
            // Trecho sem vetor (indexado sem o modelo) só é achado por palavra.
            guard !vetor.isEmpty else { return }
            if nova.dimensao == 0 { nova.dimensao = vetor.count }
            guard vetor.count == nova.dimensao, let tipo = TipoDeTrecho(rawValue: linha.texto(1)) else { return }
            nova.ids.append(linha.inteiro(0))
            nova.tipos.append(tipo)
            nova.escopos.append(linha.texto(2))
            nova.modelos.append(linha.texto(4))
            nova.datas.append(Date(timeIntervalSince1970: linha.real(5)))
            nova.valores += vetor
        }
        matriz = nova
        return nova
    }

    private static func numeros(_ dados: Data) -> [Float] {
        dados.withUnsafeBytes { bytes in
            (0..<bytes.count / MemoryLayout<Float>.size).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
    }

    private static func impressao(_ texto: String) -> String {
        SHA256.hash(data: Data(texto.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
#endif
