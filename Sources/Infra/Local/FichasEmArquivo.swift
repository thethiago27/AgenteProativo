import Aplicacao
import Dominio
import Foundation

/// `<documento>.procedencia.json`, com a Procedência de cada Tópico.
///
/// Um arquivo estragado é renomeado para `.estragado` e devolve `nil`, para o documento Markdown (a fonte de verdade)
/// migrar a Procedência de novo sem travar o app.
public struct FichasEmArquivo: ArquivoDeFichas {
    public let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public static func aoLado(de documento: URL) -> FichasEmArquivo {
        FichasEmArquivo(arquivo: documento.deletingPathExtension().appendingPathExtension("procedencia.json"))
    }

    public var estragado: URL { arquivo.appendingPathExtension("estragado") }

    public func carregar() throws -> Fichario? {
        let arquivos = FileManager.default
        guard arquivos.fileExists(atPath: arquivo.path) else { return nil }
        let dados = try Data(contentsOf: arquivo)
        do {
            return try JSONDecoder().decode(Fichario.self, from: dados)
        } catch {
            try? arquivos.removeItem(at: estragado)
            try? arquivos.moveItem(at: arquivo, to: estragado)
            return nil
        }
    }

    /// Um arquivo estragado fica onde está.
    public func carregarSemMexer() throws -> Fichario? {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return nil }
        return try? JSONDecoder().decode(Fichario.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ fichario: Fichario) throws {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        try ArquivoSoSeu.gravar(codificador.encode(fichario), em: arquivo)
    }
}
