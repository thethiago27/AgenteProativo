import Aplicacao
import Dominio
import Foundation

/// `conhecimento/pendencias.json`, que só você lê e grava de uma vez.
public struct PendenciasEmArquivo: ArquivoDePendencias {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Pendencias {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Pendencias() }
        return try JSONDecoder().decode(Pendencias.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ pendencias: Pendencias) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(pendencias), em: arquivo)
    }
}
