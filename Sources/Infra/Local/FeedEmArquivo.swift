import Aplicacao
import Dominio
import Foundation

/// `conhecimento/feed.json`, que só você lê e grava de uma vez. Estragado, ele lança: o `Mural` não grava por cima.
public struct FeedEmArquivo: ArquivoDoFeed {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Feed {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Feed() }
        return try JSONDecoder().decode(Feed.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ feed: Feed) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(feed), em: arquivo)
    }
}
