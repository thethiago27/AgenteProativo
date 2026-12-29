import Aplicacao
import Dominio
import Foundation

/// `conhecimento/hipoteses.json`, que só você lê e grava de uma vez.
public struct HipotesesEmArquivo: ArquivoDeHipoteses {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Hipoteses {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Hipoteses() }
        return try JSONDecoder().decode(Hipoteses.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ hipoteses: Hipoteses) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(hipoteses), em: arquivo)
    }
}
