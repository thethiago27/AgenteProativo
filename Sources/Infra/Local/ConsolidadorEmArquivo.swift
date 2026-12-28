import Aplicacao
import Foundation

/// `conhecimento/consolidador.json`, com as Marcas de cada conversa e a data da última Revisão do SOUL.md. 0600.
public struct ConsolidadorEmArquivo: ArquivoDoConsolidador {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> EstadoDoConsolidador {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return EstadoDoConsolidador() }
        return try JSONDecoder().decode(EstadoDoConsolidador.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ estado: EstadoDoConsolidador) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(estado), em: arquivo)
    }
}
