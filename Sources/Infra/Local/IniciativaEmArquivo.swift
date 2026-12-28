import Aplicacao
import Dominio
import Foundation

/// `iniciativa.json` na pasta do app. O assistente não lê nem grava aqui: `PastasProtegidas` e o sandbox garantem.
public struct IniciativaEmArquivo: ArquivoDaIniciativa {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> MemoriaDaIniciativa {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return MemoriaDaIniciativa() }
        return try JSONDecoder().decode(MemoriaDaIniciativa.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ memoria: MemoriaDaIniciativa) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(memoria), em: arquivo)
    }
}
