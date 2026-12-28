import Aplicacao
import Dominio
import Foundation

/// `conhecimento/diario.json`, que só você lê e grava de uma vez.
public struct DiarioEmArquivo: ArquivoDoDiario {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Episodios {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Episodios() }
        return try JSONDecoder().decode(Episodios.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ episodios: Episodios) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(episodios), em: arquivo)
    }
}
