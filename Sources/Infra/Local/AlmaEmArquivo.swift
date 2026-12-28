import Aplicacao
import Dominio
import Foundation

/// `SOUL.md` na pasta do conhecimento, com a personalidade do assistente. Só você lê (0600).
public struct AlmaEmArquivo: ArquivoDeDocumento {
    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public var arquivo: URL { pasta.appendingPathComponent("SOUL.md") }
    public var caminho: URL? { arquivo }

    public func carregar() throws -> DocumentoMarkdown {
        if FileManager.default.fileExists(atPath: arquivo.path) {
            return DocumentoMarkdown(try String(contentsOf: arquivo, encoding: .utf8))
        }
        let documento = DocumentoMarkdown(ModeloInicial.alma)
        try salvar(documento)
        return documento
    }

    public func salvar(_ documento: DocumentoMarkdown) throws {
        try ArquivoSoSeu.gravar(Data(documento.texto.utf8), em: arquivo)
    }

    public func salvar(_ documento: DocumentoMarkdown, seAindaFor esperado: String) throws {
        if FileManager.default.fileExists(atPath: arquivo.path) {
            let atual = try String(contentsOf: arquivo, encoding: .utf8)
            guard atual == esperado else { throw ConflitoDeArquivo() }
        }
        try salvar(documento)
    }
}
