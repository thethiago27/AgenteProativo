import Aplicacao
import Dominio
import Foundation

/// `aprovacoes.json` na pasta do app. O assistente não lê nem grava aqui: `PastasProtegidas` e o sandbox garantem.
public struct AprovacoesEmArquivo: MemoriaDeAprovacoes {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> [Aprovacao] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([Aprovacao].self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ aprovacoes: [Aprovacao]) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(aprovacoes), em: arquivo)
    }
}
