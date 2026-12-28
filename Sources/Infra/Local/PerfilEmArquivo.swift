import Aplicacao
import Dominio
import Foundation

/// `perfil.json` na pasta do conhecimento, que as tarefas e o assistente não leem. Na primeira leitura, traz o `perfil.md`
/// que você aceitou com `memoria perfil aceitar`.
public struct PerfilEmArquivo: ArquivoDoPerfil {
    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public var arquivo: URL { pasta.appendingPathComponent("perfil.json") }
    /// O formato de antes, um Markdown só de trabalho.
    var antigo: URL { pasta.appendingPathComponent("perfil.md") }
    /// O antigo, depois de trazido. Se a importação errar algo, o original continua lá.
    var importado: URL { pasta.appendingPathComponent("perfil.importado.md") }
    var proposto: URL { pasta.appendingPathComponent("perfil.proposto.md") }

    public func carregar() throws -> Perfil {
        if FileManager.default.fileExists(atPath: arquivo.path) {
            return try JSONDecoder().decode(Perfil.self, from: Data(contentsOf: arquivo))
        }
        guard FileManager.default.fileExists(atPath: antigo.path) else { return Perfil() }
        let texto = try String(contentsOf: antigo, encoding: .utf8)
        let data = (try? FileManager.default.attributesOfItem(atPath: antigo.path)[.modificationDate]) as? Date ?? .now
        let perfil = Perfil(itens: Perfil.importar(texto, em: data))
        try salvar(perfil)
        try? FileManager.default.removeItem(at: importado)
        // Outra leitura ao mesmo tempo pode já ter levado o arquivo: o `perfil.json` está gravado, e isso basta.
        try? FileManager.default.moveItem(at: antigo, to: importado)
        return perfil
    }

    public func salvar(_ perfil: Perfil) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(perfil), em: arquivo)
    }

    public func apagar() throws {
        for arquivo in [arquivo, antigo, importado, proposto] where FileManager.default.fileExists(atPath: arquivo.path) {
            try FileManager.default.removeItem(at: arquivo)
        }
    }
}
