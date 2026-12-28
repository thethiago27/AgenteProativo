import Aplicacao
import Dominio
import Foundation

/// Um arquivo de Memória de projeto em `conhecimento/projetos/<dono>/<repo>.md`.
public struct ProjetoEmMarkdown: ArquivoDeDocumento {
    public let repositorio: Repositorio
    public let arquivo: URL

    public init(repositorio: Repositorio, arquivo: URL) {
        self.repositorio = repositorio
        self.arquivo = arquivo
    }

    public var caminho: URL? { arquivo }

    public func carregar() throws -> DocumentoMarkdown {
        if FileManager.default.fileExists(atPath: arquivo.path) {
            return DocumentoMarkdown(try String(contentsOf: arquivo, encoding: .utf8))
        }
        return DocumentoMarkdown(ModeloInicial.projeto(repositorio))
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

/// Liga cada Projeto conhecido aos seus arquivos de texto, Procedência e Histórico.
public struct ProjetosEmMarkdown: ArquivosDeProjetos {
    /// Pasta `conhecimento/projetos`.
    public let pasta: URL
    /// Pasta `conhecimento/historico`.
    public let historicoRaiz: URL

    public init(pasta: URL, historico: URL) {
        self.pasta = pasta
        historicoRaiz = historico
    }

    public func arquivo(de repositorio: Repositorio) -> URL {
        pasta.appendingPathComponent(CaminhoDoProjeto.relativo(repositorio))
    }

    public func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento {
        ProjetoEmMarkdown(repositorio: repositorio, arquivo: arquivo(de: repositorio))
    }

    public func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas {
        FichasEmArquivo.aoLado(de: arquivo(de: repositorio))
    }

    public func historico(_ repositorio: Repositorio) -> any Historico {
        HistoricoEmArquivo(
            pasta: historicoRaiz
                .appendingPathComponent("projetos")
                .appendingPathComponent(repositorio.dono.lowercased())
                .appendingPathComponent(repositorio.nome.lowercased())
        )
    }
}
