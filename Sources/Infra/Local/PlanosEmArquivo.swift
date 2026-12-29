import Aplicacao
import Dominio
import Foundation

/// Grava cada Plano em `planos/<id>.json` com permissão 0600 e renomeação atômica na pasta do App (Req 11.4, 19.9).
public struct PlanosEmArquivo: ArquivoDePlanos {
    public let pasta: URL

    public init(pasta: URL) {
        self.pasta = pasta
    }

    public func arquivo(de id: UUID) -> URL {
        pasta.appendingPathComponent("\(id.uuidString).json")
    }

    public func listar() throws -> [Plano] {
        guard FileManager.default.fileExists(atPath: pasta.path) else { return [] }
        let itens = try FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)
        var planos: [Plano] = []
        for url in itens where url.pathExtension == "json" && !url.lastPathComponent.hasPrefix(".") {
            guard let dados = try? Data(contentsOf: url),
                  let plano = try? JSONDecoder().decode(Plano.self, from: dados)
            else { continue }
            planos.append(plano)
        }
        return planos
    }

    public func carregar(_ id: UUID) throws -> Plano? {
        let destino = arquivo(de: id)
        guard FileManager.default.fileExists(atPath: destino.path) else { return nil }
        return try JSONDecoder().decode(Plano.self, from: Data(contentsOf: destino))
    }

    public func salvar(_ plano: Plano) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(plano), em: arquivo(de: plano.id))
    }

    public func apagar(_ id: UUID) throws {
        let destino = arquivo(de: id)
        guard FileManager.default.fileExists(atPath: destino.path) else { return }
        try FileManager.default.removeItem(at: destino)
    }
}
