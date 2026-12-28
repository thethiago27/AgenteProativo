import Aplicacao
import Dominio
import Foundation

/// Versões anteriores em `conhecimento/historico/<arquivo>/<timestamp>.md` (até 30 por arquivo) e registros em
/// `conhecimento/historico/<arquivo>.json`. Tudo com permissão 0600.
public struct HistoricoEmArquivo: Historico {
    public static let maximoDeVersoes = 30
    public static let maximoDeRegistros = 100

    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public func pastaDeVersoes(de arquivo: ArquivoHistorico) -> URL {
        pasta.appendingPathComponent(arquivo.rawValue)
    }

    public func arquivoDeRegistros(de arquivo: ArquivoHistorico) -> URL {
        pasta.appendingPathComponent("\(arquivo.rawValue).json")
    }

    public func guardarVersao(_ texto: String, de arquivo: ArquivoHistorico, quando: Date) throws {
        let diretorio = pastaDeVersoes(de: arquivo)
        try FileManager.default.createDirectory(at: diretorio, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let nome = "\(Self.carimbo(quando))-\(UUID().uuidString.prefix(8).lowercased()).md"
        try ArquivoSoSeu.gravar(Data(texto.utf8), em: diretorio.appendingPathComponent(nome))

        let arquivos = try FileManager.default.contentsOfDirectory(at: diretorio, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if arquivos.count > Self.maximoDeVersoes {
            for antigo in arquivos.prefix(arquivos.count - Self.maximoDeVersoes) {
                try? FileManager.default.removeItem(at: antigo)
            }
        }
    }

    public func versoes(de arquivo: ArquivoHistorico) throws -> [VersaoGuardada] {
        let diretorio = pastaDeVersoes(de: arquivo)
        guard FileManager.default.fileExists(atPath: diretorio.path) else { return [] }
        let arquivos = try FileManager.default.contentsOfDirectory(at: diretorio, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        return arquivos.compactMap { url in
            guard let texto = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let quando = Self.data(de: url.lastPathComponent)
                ?? ((try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
            return VersaoGuardada(id: url.lastPathComponent, quando: quando, texto: texto)
        }
    }

    public func apagarVersoes(de arquivo: ArquivoHistorico) throws {
        let arquivos = FileManager.default
        let diretorio = pastaDeVersoes(de: arquivo)
        if arquivos.fileExists(atPath: diretorio.path) {
            for item in try arquivos.contentsOfDirectory(at: diretorio, includingPropertiesForKeys: nil) where item.pathExtension == "md" {
                try arquivos.removeItem(at: item)
            }
        }
        let log = arquivoDeRegistros(de: arquivo)
        if arquivos.fileExists(atPath: log.path) { try arquivos.removeItem(at: log) }
    }

    public func registrar(_ registro: RegistroDeMudanca, em arquivo: ArquivoHistorico) throws {
        var todos = (try? carregarRegistros(de: arquivo)) ?? []
        todos.insert(registro, at: 0)
        if todos.count > Self.maximoDeRegistros { todos = Array(todos.prefix(Self.maximoDeRegistros)) }
        try gravarRegistros(todos, em: arquivo)
    }

    public func registros(de arquivo: ArquivoHistorico, limite: Int) throws -> [RegistroDeMudanca] {
        Array((try carregarRegistros(de: arquivo)).prefix(max(0, limite)))
    }

    public func marcarDesfeito(_ registro: RegistroDeMudanca.ID, em arquivo: ArquivoHistorico) throws {
        var todos = try carregarRegistros(de: arquivo)
        guard let posicao = todos.firstIndex(where: { $0.id == registro }) else { return }
        todos[posicao].desfeito = true
        try gravarRegistros(todos, em: arquivo)
    }

    // MARK: Apoio

    private func carregarRegistros(de arquivo: ArquivoHistorico) throws -> [RegistroDeMudanca] {
        let log = arquivoDeRegistros(de: arquivo)
        guard FileManager.default.fileExists(atPath: log.path) else { return [] }
        return try JSONDecoder().decode([RegistroDeMudanca].self, from: Data(contentsOf: log))
    }

    private func gravarRegistros(_ registros: [RegistroDeMudanca], em arquivo: ArquivoHistorico) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(registros), em: arquivoDeRegistros(de: arquivo))
    }

    private static func carimbo(_ data: Date) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = calendario.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: data)
        let ms = (c.nanosecond ?? 0) / 1_000_000
        return String(
            format: "%04d%02d%02d-%02d%02d%02d-%03d",
            c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0, ms
        )
    }

    private static func data(de nome: String) -> Date? {
        let partes = nome.split(separator: "-")
        guard partes.count >= 3, partes[0].count == 8, partes[1].count == 6, partes[2].count == 3,
              let ano = Int(partes[0].prefix(4)),
              let mes = Int(partes[0].dropFirst(4).prefix(2)),
              let dia = Int(partes[0].dropFirst(6).prefix(2)),
              let hora = Int(partes[1].prefix(2)),
              let minuto = Int(partes[1].dropFirst(2).prefix(2)),
              let segundo = Int(partes[1].dropFirst(4).prefix(2)),
              let ms = Int(partes[2])
        else { return nil }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendario.date(from: DateComponents(
            year: ano, month: mes, day: dia, hour: hora, minute: minuto, second: segundo, nanosecond: ms * 1_000_000
        ))
    }
}
