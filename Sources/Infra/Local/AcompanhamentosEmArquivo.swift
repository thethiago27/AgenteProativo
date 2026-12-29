import Aplicacao
import Dominio
import Foundation

/// Grava o estado de cada Acompanhamento em `acompanhamentos/<id>.json` com permissão 0600 e renomeação atômica (Req 6.1, 11.4).
public struct AcompanhamentosEmArquivo: ArquivosDeAcompanhamento {
    public let pasta: URL

    public init(pasta: URL) {
        self.pasta = pasta
    }

    public func arquivo(de id: Rotina.ID) -> URL {
        pasta.appendingPathComponent("\(id.uuidString).json")
    }

    public func nomeDoArquivo(_ id: Rotina.ID) -> String {
        "\(id.uuidString).json"
    }

    public func ids() throws -> [Rotina.ID] {
        guard FileManager.default.fileExists(atPath: pasta.path) else { return [] }
        let itens = try FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)
        return itens.compactMap { url -> Rotina.ID? in
            guard url.pathExtension == "json", !url.lastPathComponent.hasPrefix(".") else { return nil }
            return UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        }
    }

    public func carregar(_ id: Rotina.ID) throws -> Acompanhamento? {
        let destino = arquivo(de: id)
        guard FileManager.default.fileExists(atPath: destino.path) else { return nil }
        return try JSONDecoder().decode(Acompanhamento.self, from: Data(contentsOf: destino))
    }

    public func salvar(_ acompanhamento: Acompanhamento, id: Rotina.ID) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(acompanhamento), em: arquivo(de: id))
    }

    public func apagar(_ id: Rotina.ID) throws {
        let destino = arquivo(de: id)
        guard FileManager.default.fileExists(atPath: destino.path) else { return }
        try FileManager.default.removeItem(at: destino)
    }
}

/// Registro global das execuções e reservas de IA nas últimas 24 horas em `consumo-24h.json` (0600, atômico — Req 9.11, 9.14).
public struct ConsumoGlobalEmArquivo: ArquivoDeConsumoGlobal {
    public let arquivo: URL

    public init(arquivo: URL) {
        self.arquivo = arquivo
    }

    public func carregar() throws -> ConsumoGlobal24h? {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return nil }
        return try JSONDecoder().decode(ConsumoGlobal24h.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ consumo: ConsumoGlobal24h) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(consumo), em: arquivo)
    }
}
