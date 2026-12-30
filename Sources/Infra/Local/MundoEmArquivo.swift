import Aplicacao
import Dominio
import Foundation

/// `conhecimento/mundo.json`, que só você lê e grava de uma vez. Estragado, ele lança: o `Zelador` não grava por cima.
public struct MundoEmArquivo: ArquivoDoMundo {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Mundo {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Mundo() }
        return try JSONDecoder().decode(Mundo.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ mundo: Mundo) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(mundo), em: arquivo)
    }
}
