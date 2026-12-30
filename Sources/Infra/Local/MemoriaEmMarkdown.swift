import Aplicacao
import Dominio
import Foundation

/// `MEMORIA.md` na pasta do conhecimento, que as tarefas e o assistente não leem.
///
/// Na primeira leitura, traz o `perfil.json` ou o `perfil.md` de versões anteriores (guardando os originais como
/// `*.importado.*`), ou nasce do `ModeloInicial.memoria`.
public struct MemoriaEmMarkdown: ArquivoDeDocumento {
    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public var arquivo: URL { pasta.appendingPathComponent("MEMORIA.md") }
    public var caminho: URL? { arquivo }

    /// Os formatos de antes, trazidos uma única vez.
    var legadoJSON: URL { pasta.appendingPathComponent("perfil.json") }
    var importadoJSON: URL { pasta.appendingPathComponent("perfil.importado.json") }
    var legadoMD: URL { pasta.appendingPathComponent("perfil.md") }
    var importadoMD: URL { pasta.appendingPathComponent("perfil.importado.md") }
    public var proposto: URL { pasta.appendingPathComponent("perfil.proposto.md") }

    public func carregar() throws -> DocumentoMarkdown {
        let arquivos = FileManager.default
        if arquivos.fileExists(atPath: arquivo.path) {
            return DocumentoMarkdown(try String(contentsOf: arquivo, encoding: .utf8))
        }
        if arquivos.fileExists(atPath: legadoJSON.path) {
            let perfil = try JSONDecoder().decode(Perfil.self, from: Data(contentsOf: legadoJSON))
            let documento = DocumentoMarkdown.de(perfil: perfil)
            try salvar(documento)
            try? arquivos.removeItem(at: importadoJSON)
            try? arquivos.moveItem(at: legadoJSON, to: importadoJSON)
            return documento
        }
        if arquivos.fileExists(atPath: legadoMD.path) {
            let texto = try String(contentsOf: legadoMD, encoding: .utf8)
            let documento = DocumentoMarkdown.de(perfilMarkdownAntigo: texto)
            try salvar(documento)
            try? arquivos.removeItem(at: importadoMD)
            try? arquivos.moveItem(at: legadoMD, to: importadoMD)
            return documento
        }
        let documento = DocumentoMarkdown(ModeloInicial.memoria)
        try salvar(documento)
        return documento
    }

    /// Sem o arquivo, o modelo inicial, só na memória: a importação dos formatos antigos é de quem grava.
    public func carregarSemCriar() throws -> DocumentoMarkdown {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return DocumentoMarkdown(ModeloInicial.memoria) }
        return DocumentoMarkdown(try String(contentsOf: arquivo, encoding: .utf8))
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
