import Aplicacao
import Dominio
import Foundation

/// Grava os Perfis de especialista em `especialistas.json` com permissão 0600 e renomeação atômica (Req 24.5).
public struct EspecialistasEmArquivo: ArquivoDeEspecialistas {
    public let arquivo: URL

    public init(arquivo: URL) {
        self.arquivo = arquivo
    }

    public func carregar() throws -> [PerfilDeEspecialista] {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        return try JSONDecoder().decode([PerfilDeEspecialista].self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ perfis: [PerfilDeEspecialista]) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(perfis), em: arquivo)
    }
}
