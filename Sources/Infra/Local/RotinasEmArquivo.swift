import Aplicacao
import Dominio
import Foundation

/// `rotinas.json` na pasta do app. O assistente não lê nem grava aqui: `PastasProtegidas` e o sandbox garantem.
public struct RotinasEmArquivo: ArquivoDeRotinas {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> [Rotina] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([Rotina].self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ rotinas: [Rotina]) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(rotinas), em: arquivo)
    }
}
