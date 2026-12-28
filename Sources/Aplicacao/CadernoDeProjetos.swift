import Dominio
import Foundation

/// Onde cada Memória de projeto guarda o texto, a Procedência e o Histórico.
public protocol ArquivosDeProjetos: Sendable {
    /// Carrega do modelo inicial quando o arquivo ainda não existe.
    func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento
    func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas
    func historico(_ repositorio: Repositorio) -> any Historico
}

/// Lê e muda as Memórias de projeto (`conhecimento/projetos/<dono>/<repo>.md`), um pedido de cada vez.
public actor CadernoDeProjetos {
    public static let maximoDoArquivo = 20_000
    public static let maximoParaTarefa = 8_000
    public static let maximoDeProjetos = 50

    private let arquivos: any ArquivosDeProjetos
    private let listarConhecidos: @Sendable () async -> [Repositorio]
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone

    public nonisolated let mudancas: AsyncStream<Repositorio>
    private let avisar: AsyncStream<Repositorio>.Continuation

    public init(
        arquivos: any ArquivosDeProjetos,
        conhecidos: @escaping @Sendable () async -> [Repositorio],
        agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivos = arquivos
        self.listarConhecidos = conhecidos
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
    }

    private func editor(de repositorio: Repositorio) -> EditorDeDocumento {
        EditorDeDocumento(
            arquivo: arquivos.documento(repositorio),
            historico: arquivos.historico(repositorio),
            fichas: arquivos.fichas(repositorio),
            qual: .memoria,
            agora: agora,
            fuso: fuso
        )
    }

    public func conhecidos() async -> [Repositorio] {
        var vistos: Set<String> = []
        var lista: [Repositorio] = []
        for repo in await listarConhecidos() {
            let chave = repo.description.lowercased()
            guard vistos.insert(chave).inserted else { continue }
            lista.append(repo)
            if lista.count == Self.maximoDeProjetos { break }
        }
        return lista
    }

    public nonisolated func caminho(de repositorio: Repositorio) -> URL? {
        arquivos.documento(repositorio).caminho
    }

    /// Lê e reconcilia a Procedência. Quando o arquivo ainda não existe, nasce do modelo inicial.
    public func ler(_ repositorio: Repositorio) throws -> DocumentoMarkdown {
        try editor(de: repositorio).lerEReconciliar().documento
    }

    public func atual(_ repositorio: Repositorio) throws -> DocumentoMarkdown {
        try arquivos.documento(repositorio).carregar()
    }

    /// Limpo, até 8.000 caracteres, cortado em Tópicos inteiros. Nulo sem nenhum Tópico.
    public func texto(paraTarefa repositorio: Repositorio) -> String? {
        guard let documento = try? arquivos.documento(repositorio).carregar(), documento.temTopicos else { return nil }
        let cortado = documento.paraPrompt(maximo: Self.maximoParaTarefa, porTopico: true).texto
        return cortado.isEmpty ? nil : cortado
    }

    /// Descarta a lista inteira quando o resultado passaria de 20.000 caracteres.
    /// Recusa do autor `operacional` qualquer mudança fora das Seções operacionais.
    @discardableResult
    public func aplicar(
        _ mudancas: [MudancaComProcedencia], em repositorio: Repositorio, de quem: AutorDaMudanca,
        conversas: [UUID] = [], resumo: String? = nil
    ) throws -> ResultadoDaAplicacao {
        let permitidas: [MudancaComProcedencia]
        if quem == .operacional {
            permitidas = mudancas.filter { item in
                let secao: String = switch item.mudanca {
                case .acrescentar(let s, _), .trocar(let s, _, _), .apagar(let s, _): s
                }
                return ModeloInicial.ehSecaoOperacional(secao)
            }
        } else {
            permitidas = mudancas
        }
        guard !permitidas.isEmpty else { return ResultadoDaAplicacao(aplicadas: [], sugestoes: 0) }
        let (_, resultado) = try editor(de: repositorio).aplicar(
            permitidas, de: quem, conversas: conversas, resumo: resumo, limiteDeCaracteres: Self.maximoDoArquivo
        )
        if !resultado.aplicadas.isEmpty { avisar.yield(repositorio) }
        return resultado
    }

    @discardableResult
    public func salvarTexto(_ texto: String, em repositorio: Repositorio, seAindaFor esperado: String? = nil) throws -> DocumentoMarkdown {
        let documento = try editor(de: repositorio).salvarTexto(texto, seAindaFor: esperado, quem: .janela)
        avisar.yield(repositorio)
        return documento
    }

    // MARK: Histórico e Revisão

    public func registrosRecentes(de repositorio: Repositorio, limite: Int = 30) -> [RegistroDeMudanca] {
        editor(de: repositorio).registros(limite: limite)
    }

    public func versoesGuardadas(de repositorio: Repositorio) -> [VersaoGuardada] {
        editor(de: repositorio).versoes()
    }

    @discardableResult
    public func desfazer(registro: RegistroDeMudanca, em repositorio: Repositorio) throws -> DocumentoMarkdown.ResultadoDoDesfazer {
        let resultado = try editor(de: repositorio).desfazer(registro)
        if resultado.revertidos > 0 { avisar.yield(repositorio) }
        return resultado
    }

    public func procedencias(de repositorio: Repositorio) throws -> [FichaDeTopico] {
        try editor(de: repositorio).procedencias()
    }

    public func paraRevisar(de repositorio: Repositorio, hoje: Date) throws -> [ItemParaRevisar] {
        try editor(de: repositorio).paraRevisar(hoje: hoje)
    }

    public func confirmar(_ topico: ReferenciaDeTopico, em repositorio: Repositorio) throws {
        _ = try editor(de: repositorio).confirmar(topico)
    }

    public func corrigir(_ topico: ReferenciaDeTopico, para texto: String, em repositorio: Repositorio) throws {
        let (_, mudou) = try editor(de: repositorio).corrigir(topico, para: texto)
        if mudou { avisar.yield(repositorio) }
    }

    public func esquecer(_ topico: ReferenciaDeTopico, em repositorio: Repositorio) throws {
        let (_, mudou) = try editor(de: repositorio).esquecer(topico)
        if mudou { avisar.yield(repositorio) }
    }

    public func aceitar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico, de repositorio: Repositorio) throws {
        let (_, mudou) = try editor(de: repositorio).aceitar(sugestao, em: topico)
        if mudou { avisar.yield(repositorio) }
    }

    public func recusar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico, de repositorio: Repositorio) throws {
        _ = try editor(de: repositorio).recusar(sugestao, em: topico)
    }

    /// Sobe para alta a Confiança da Lição registrada por uma tarefa cujo PR foi aceito.
    @discardableResult
    public func subirConfianca(da tarefa: UUID, em repositorio: Repositorio) throws -> Bool {
        try editor(de: repositorio).subirConfianca(da: tarefa)
    }
}
