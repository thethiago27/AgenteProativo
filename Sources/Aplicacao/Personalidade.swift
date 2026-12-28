import Dominio
import Foundation

/// O SOUL.md em uso no app: a personalidade do assistente. Irmã do `Caderno`, com as mesmas garantias.
public actor Personalidade {
    private let editor: EditorDeDocumento

    public nonisolated let mudancas: AsyncStream<DocumentoMarkdown>
    private let avisar: AsyncStream<DocumentoMarkdown>.Continuation

    public init(arquivo: any ArquivoDeDocumento, historico: (any Historico)? = nil, agora: @escaping @Sendable () -> Date = { .now }) {
        editor = EditorDeDocumento(arquivo: arquivo, historico: historico, qual: .alma, agora: agora)
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    public nonisolated var caminho: URL? { editor.arquivo.caminho }

    public var falhaNoHistorico: String? { editor.falhaNoHistorico }

    @discardableResult
    public func ler() throws -> DocumentoMarkdown {
        let documento = try editor.arquivo.carregar()
        avisar.yield(documento)
        return documento
    }

    public func atual() throws -> DocumentoMarkdown { try editor.arquivo.carregar() }

    /// O texto do arquivo, lido do disco agora. Nulo só quando não dá para ler: quem monta o prompt usa então o modelo inicial.
    public func texto() -> String? { (try? editor.arquivo.carregar())?.texto }

    @discardableResult
    public func salvarTexto(_ texto: String, seAindaFor esperado: String? = nil) throws -> DocumentoMarkdown {
        let documento = try editor.salvarTexto(texto, seAindaFor: esperado, quem: .janela)
        avisar.yield(documento)
        return documento
    }

    /// Aplica só as mudanças. Com `limiteDeCaracteres`, se o arquivo passasse dele a Revisão inteira é descartada.
    @discardableResult
    public func aplicar(
        _ mudancas: [DocumentoMarkdown.Mudanca], de quem: AutorDaMudanca, conversas: [UUID] = [], resumo: String? = nil,
        limiteDeCaracteres: Int? = nil
    ) throws -> [DocumentoMarkdown.ResultadoDaMudanca] {
        let (documento, resultados) = try editor.mudar(quem: quem, conversas: conversas, resumo: resumo, limiteDeCaracteres: limiteDeCaracteres) { documento in
            mudancas.compactMap { documento.aplicar($0) }
        }
        if !resultados.isEmpty { avisar.yield(documento) }
        return resultados
    }

    @discardableResult
    public func desfazer(registro: RegistroDeMudanca) throws -> DocumentoMarkdown.ResultadoDoDesfazer {
        let resultado = try editor.desfazer(registro)
        if resultado.revertidos > 0, let documento = try? editor.arquivo.carregar() { avisar.yield(documento) }
        return resultado
    }

    /// Guarda a versão de agora e grava a escolhida no lugar dela.
    public func voltarA(versao: VersaoGuardada) throws {
        let antes = try editor.arquivo.carregar()
        let novo = DocumentoMarkdown(versao.texto)
        guard novo != antes else { return }
        editor.guardarVersao(antes.texto)
        try editor.arquivo.salvar(novo)
        editor.registrar(
            antes: antes.texto, quem: .versao, conversas: [], resumo: "Voltou a uma versão anterior",
            resultados: EditorDeDocumento.diferenca(de: antes, para: novo), guardandoAVersao: false
        )
        avisar.yield(novo)
    }

    public func registrosRecentes(limite: Int = 30) -> [RegistroDeMudanca] { editor.registros(limite: limite) }

    public func versoesGuardadas() -> [VersaoGuardada] { editor.versoes() }
}
