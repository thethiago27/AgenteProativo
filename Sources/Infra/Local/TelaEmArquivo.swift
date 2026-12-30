import Aplicacao
import Dominio
import Foundation

/// `conhecimento/tela.json`, que só você lê e grava de uma vez. Estragado, ele lança: o `Observador` não grava por cima.
public struct TelaEmArquivo: ArquivoDaTela {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> DiarioDaTela {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return DiarioDaTela() }
        return try JSONDecoder().decode(DiarioDaTela.self, from: Data(contentsOf: arquivo))
    }

    /// Compacto: ele grava a cada poucos minutos.
    public func salvar(_ diario: DiarioDaTela) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(diario), em: arquivo)
    }
}
