import Aplicacao
import Dominio
import Foundation

/// Grava as Exposições das Lições em `exposicoes.json` com permissão 0600 e renomeação atômica (Req 16.*).
public struct ExposicoesEmArquivo: ArquivoDeExposicoes {
    public let arquivo: URL

    public init(arquivo: URL) {
        self.arquivo = arquivo
    }

    public func carregar() throws -> [Exposicao] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([Exposicao].self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ exposicoes: [Exposicao]) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(exposicoes), em: arquivo)
    }
}
