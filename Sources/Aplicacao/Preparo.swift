import Dominio
import Foundation

/// O que uma sessão que roda sozinha tem para te contar.
public struct Aviso: Hashable, Sendable {
    public static let maximoDoTitulo = 120
    public static let maximoDaMensagem = 4_000

    public let titulo: String
    public let mensagem: String
    /// As que a mensagem cita.
    public var fontes: [Fonte]
    /// O que a sessão leu marca a conversa em que o aviso aparece.
    public var leuPessoal: Bool
    public var leuSuspeito: Bool
    /// As rotinas que ela sugeriu. Nenhuma existe até você confirmar no cartão.
    public var rotinas: [CartaoDeRotina] = []
    /// Tema do aviso, usado pelas Preferencias.
    public var assunto: Assunto?

    public init(
        titulo: String, mensagem: String, fontes: [Fonte] = [],
        leuPessoal: Bool = false, leuSuspeito: Bool = false, assunto: Assunto? = nil
    ) {
        self.titulo = titulo
        self.mensagem = mensagem
        self.fontes = fontes
        self.leuPessoal = leuPessoal
        self.leuSuspeito = leuSuspeito
        self.assunto = assunto
    }

    /// O que fica guardado, para não repetir. Os números das fontes mudam de uma vez para outra.
    var resumo: String { titulo + "\n" + Citacoes.tirar(de: mensagem) }

    /// Diz a mesma coisa que `outro`, sem contar maiúsculas, espaços nem pontuação?
    func repete(_ outro: String) -> Bool { Self.letras(resumo) == Self.letras(outro) }

    func temOTitulo(_ outro: String) -> Bool { Self.letras(titulo) == Self.letras(outro) }

    private static func letras(_ texto: String) -> String { texto.lowercased().filter { $0.isLetter || $0.isNumber } }
}

/// Como terminou uma sessão que roda sozinha.
public enum Desfecho: Hashable, Sendable {
    case aviso(Aviso)
    case nada(motivo: String)
}

/// A cota da pesquisa acabou no meio. Sem ela, "nada novo" pode não ser verdade. O Claude já foi usado, então a execução conta.
public struct PesquisaSemCota: Error, Hashable {
    public let ate: Date?
}

/// As ferramentas de uma sessão que roda sozinha: ela olha, pesquisa e termina com um aviso ou com nada.
///
/// Nada aqui muda algo no Mac, cria tarefa ou pergunta a você. As travas são as mesmas da conversa, e o que lá viraria uma
/// pergunta aqui é não.
actor Preparo: FerramentasDoChat {
    struct Ajustes: Sendable {
        var titulo: String
        /// O que você escreveu. É tudo o que o revisor sabe do que você quer.
        var intencao: [String]
        /// Os avisos que você já recebeu. Um igual não sai.
        var jaAvisados: [String] = []
        /// Os títulos a que você respondeu "Agora não". Outro com o mesmo título não sai.
        var dispensados: [String] = []
        /// Não há próxima vez para ficar quieto agora.
        var temQueAvisar = false
        /// Qual Momento está rodando. `.livre` para rotinas e Chamada livre.
        var momento: Momento = .livre
        /// Assunto fixo do Momento. Nulo na Chamada livre (quem escolhe é o Claude, com fallback `.outro`).
        var assuntoFixo: Assunto?
        /// Assuntos silenciados pelas Preferencias (bloqueia `avisar` na Chamada livre).
        var silenciados: Set<Assunto> = []
        /// O próprio pedido pode citar um e-mail ou uma Pendência Pessoal.
        var leuPessoal = false
        var vestigios = Vestigios()
        /// O que já vai no pedido e ele pode citar, numerado a partir de 1.
        var trechos: [Achado] = []
        /// Confere uma rotina que ele sugeriu, sem criar. Sem isto, ele não sugere.
        var montar: (@Sendable (PedidoDeRotina, _ leuPessoal: Bool) async throws -> Rotina)?
        /// Leitura somente-leitura do Livro de pendências (`ver_pendencias`). `mudar_pendencia` nunca entra no Preparo.
        var lerPendencias: (@Sendable () async throws -> Pendencias)?
        /// Padrões detectados na Revisão da semana para justificar cartões de rotina sugeridos (Req 22.1).
        var padroes: [Padrao] = []
        /// As Ferramentas de investigação. Sem isto, elas ficam de fora. Anotar hipótese e simular nunca entram aqui.
        var investigar: (@Sendable (PedidoDeInvestigacao, AlcanceDaInvestigacao) async throws -> ResultadoDaInvestigacao)?
        var agora: @Sendable () -> Date = { .now }
        var fuso: @Sendable () -> TimeZone = { .autoupdatingCurrent }
    }

    static let maximoDeSugestoes = 2

    nonisolated let capacidades: Set<CapacidadeDoChat>
    private let ajustes: Ajustes
    private let consultas: Consultas
    private let navegador: Navegador?
    private let porteiro: Porteiro
    private let pasta: URL
    /// Numera as fontes e lembra o que foi lido, como numa conversa. Nunca vai ao disco.
    private var chat: Chat
    private var fontes: [Int: Fonte] = [:]
    private var vestigios: Vestigios
    private var desfecho: Desfecho?
    private var sugestoes: [CartaoDeRotina] = []
    private var semCota: PesquisaSemCota?
    private var fechado = false

    init(_ ajustes: Ajustes, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, pasta: URL) {
        self.ajustes = ajustes
        self.consultas = consultas
        self.navegador = navegador
        self.porteiro = porteiro
        self.pasta = pasta
        capacidades = Set(
            [.pessoal, .agente, .avisos]
                + (navegador.map { $0.pesquisa ? [.paginas, .pesquisa] : [.paginas] } ?? [])
                + (ajustes.montar == nil ? [] : [.rotinas])
                + (ajustes.lerPendencias == nil ? [] : [.pendencias])
                + (ajustes.investigar == nil ? [] : [.investigar])
        )
        vestigios = ajustes.vestigios
        chat = Chat(criado: .now)
        if ajustes.leuPessoal { chat.marcarPessoal() }
        for fonte in chat.numerar(ajustes.trechos) { fontes[fonte.numero] = fonte }
    }

    /// Uma ferramenta atrasada não muda mais nada. Um aviso pronto vale mesmo que uma busca tenha falhado.
    func fechar() async throws -> Desfecho? {
        fechado = true
        await navegador?.esquecer(chat.id)
        if case .aviso(var aviso) = desfecho {
            aviso.leuPessoal = chat.leuPessoal
            aviso.leuSuspeito = chat.leuSuspeito == true
            aviso.rotinas = sugestoes
            return .aviso(aviso)
        }
        if let semCota { throw semCota }
        return desfecho
    }

    private func conferir() throws {
        if fechado { throw CancellationError() }
    }

    // MARK: Consultar

    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
        try entregar(try await consultas.memoria(pergunta, projeto: projeto, limite: limite), senao: Consultas.nadaNaMemoria)
    }

    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String {
        let achados = try await consultas.pessoal(pergunta, periodo: periodo, limite: limite)
        if !achados.isEmpty { chat.marcarPessoal() }
        for achado in achados {
            vestigios.guardar(achado.trecho.titulo)
            vestigios.guardar(achado.trecho.texto)
        }
        return try entregar(achados, senao: Consultas.nadaPessoal)
    }

    private func entregar(_ achados: [Achado], senao: String) throws -> String {
        try conferir()
        guard !achados.isEmpty else { return senao }
        let novas = chat.numerar(achados)
        for fonte in novas { fontes[fonte.numero] = fonte }
        return Consultas.apresentar(achados, aPartirDe: novas[0].numero)
    }

    func verAgente() async throws -> String { await consultas.agente() }

    func verPendencias(pessoais: Bool) async throws -> String {
        guard let lerPendencias = ajustes.lerPendencias else { throw FerramentaIndisponivel() }
        try conferir()
        let colecao = try await lerPendencias()
        try conferir()
        let agora = ajustes.agora()
        let fuso = ajustes.fuso()
        let lista = colecao.itens.filter { $0.situacao == .aberta && (!$0.pessoal || pessoais) }
        guard !lista.isEmpty else { return "Nenhuma pendência aberta." }
        if pessoais, lista.contains(where: \.pessoal) {
            chat.marcarPessoal()
            for item in lista where item.pessoal {
                vestigios.guardar(item.titulo)
                vestigios.guardar(item.detalhe)
            }
        }
        let linhas = lista.enumerated().map { indice, item in
            "[P\(indice + 1)] \(Materiais.apresentar(item, em: colecao, agora: agora, fuso: fuso))"
        }
        return linhas.joined(separator: "\n")
    }

    func investigar(_ pedido: PedidoDeInvestigacao) async throws -> String {
        guard let investigar = ajustes.investigar else { throw FerramentaIndisponivel() }
        try conferir()
        let alcance = AlcanceDaInvestigacao.daSessaoSozinha(pessoais: pedido.pessoais, comPendencias: ajustes.lerPendencias != nil)
        let resultado = try await investigar(pedido, alcance)
        try conferir()
        if resultado.temPessoal {
            chat.marcarPessoal()
            for texto in resultado.pessoais { vestigios.guardar(texto) }
        }
        let novas = chat.numerar(resultado.achados)
        for fonte in novas { fontes[fonte.numero] = fonte }
        return resultado.texto(aPartirDe: novas.first?.numero ?? 1)
    }

    // MARK: Na internet

    func pesquisar(_ consulta: String) async throws -> String {
        guard let navegador else { throw FerramentaIndisponivel() }
        try conferir()
        do {
            return try receber(try await navegador.pesquisar(consulta, em: chat.id))
        } catch let erro as ErroDoMotor {
            if case .limiteDoPlano(let ate) = erro { semCota = PesquisaSemCota(ate: ate) }
            throw erro
        }
    }

    func abrirPagina(_ texto: String) async throws -> String {
        guard let navegador else { throw FerramentaIndisponivel() }
        try conferir()
        return try receber(try await navegador.abrir(try EnderecoDaWeb(texto), em: chat.id, suas: ajustes.intencao) { [weak self] acao in
            await self?.autorizar(acao) ?? false
        })
    }

    private func receber(_ chegada: Navegador.Chegada) throws -> String {
        try conferir()
        if chegada.suspeita { chat.marcarSuspeito() }
        return chegada.texto
    }

    private func autorizar(_ acao: Acao) async -> Bool {
        let desconfianca = Porteiro.desconfianca(de: [acao], vestigios: vestigios)
        return await porteiro.autorizar(acao, pasta: pasta, contexto: Porteiro.Contexto(
            conversa: nil, titulo: ajustes.titulo, leuPessoal: chat.leuPessoal, desconfianca: desconfianca, intencao: ajustes.intencao
        ))
    }

    // MARK: Sugerir

    /// Nada é criado aqui: o cartão vai junto com o aviso, e só você confirma.
    func criarRotina(_ pedido: PedidoDeRotina) async throws -> String {
        guard let montar = ajustes.montar else { throw FerramentaIndisponivel() }
        try conferir()
        let rotina = try await montar(pedido, chat.leuPessoal)
        try conferir()
        // Contado depois de esperar: duas chamadas ao mesmo tempo passariam do máximo.
        guard sugestoes.count < Self.maximoDeSugestoes else {
            throw Atendente.Recusa("Você já sugeriu \(Self.maximoDeSugestoes) rotinas, que é o máximo de uma vez.")
        }
        let padraoCorrespondente = ajustes.padroes.first { DetectorDePadroes.parecido($0, com: rotina) }
        let justificativa = padraoCorrespondente.map { "Você pediu \($0.vezes) vezes em \($0.dias) dias." }
        let fonteDaSugestao = padraoCorrespondente != nil ? "suas conversas" : nil
        let deFora: Bool? = (chat.leuPessoal || chat.suspeito) ? true : nil
        sugestoes.append(CartaoDeRotina(
            rotina: rotina, motivo: "A ideia foi do assistente.", situacao: .aguardando,
            justificativa: justificativa, fonteDaSugestao: fonteDaSugestao,
            deConteudoDeFora: deFora, padraoChave: padraoCorrespondente?.chave
        ))
        return "Ainda não foi criada. O cartão vai junto com o aviso, e só a pessoa pode confirmar: termine com `avisar` e explique a ideia em uma frase."
    }

    // MARK: Terminar

    func avisar(_ titulo: String, _ mensagem: String) async throws -> String {
        try await avisar(titulo, mensagem, assunto: nil)
    }

    /// Só sai quando a sessão acaba, e o último vale.
    func avisar(_ titulo: String, _ mensagem: String, assunto: String?) async throws -> String {
        try conferir()
        let titulo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let mensagem = mensagem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty, titulo.count <= Aviso.maximoDoTitulo, !mensagem.isEmpty, mensagem.count <= Aviso.maximoDaMensagem else {
            throw Atendente.Recusa("Faltou o título, com até \(Aviso.maximoDoTitulo) letras, ou a mensagem, com até \(Aviso.maximoDaMensagem).")
        }
        let assuntoFinal = ajustes.assuntoFixo ?? Assunto.de(assunto)
        if ajustes.momento == .livre, ajustes.silenciados.contains(assuntoFinal) {
            desfecho = .nada(motivo: "O assunto \"\(assuntoFinal.titulo)\" está silenciado pelas suas reações recentes.")
            return "Esse assunto está silenciado pelas reações recentes da pessoa, então o aviso não vai sair. Pode terminar."
        }
        let aviso = Aviso(
            titulo: titulo, mensagem: mensagem, fontes: Citacoes.em(mensagem).sorted().compactMap { fontes[$0] }, assunto: assuntoFinal
        )
        // Repetido, ele não sai. Numa sessão que roda de novo, isso é o mesmo que não haver nada novo.
        if ajustes.jaAvisados.contains(where: aviso.repete) {
            desfecho = .nada(motivo: "O aviso seria igual a um anterior.")
            return "É igual a um aviso que a pessoa já recebeu, então não vai sair. Pode terminar."
        }
        if ajustes.dispensados.contains(where: aviso.temOTitulo) {
            desfecho = .nada(motivo: "Você já respondeu \"Agora não\" a essa sugestão.")
            return "A pessoa já respondeu \"Agora não\" a isso, então não vai sair. Pode terminar."
        }
        desfecho = .aviso(aviso)
        return "O aviso está pronto e sai quando você terminar. Chame de novo só para trocar o texto."
    }

    func nadaNovo(_ motivo: String) async throws -> String {
        try conferir()
        guard !ajustes.temQueAvisar else {
            if ajustes.momento != .livre {
                throw Atendente.Recusa("Este momento tem conteúdo para entregar. Use `avisar` para mandar o resumo.")
            }
            throw Atendente.Recusa("Esta rotina roda uma vez só. Use `avisar`, nem que seja para dizer que não achou nada.")
        }
        if case .aviso = desfecho { return "O aviso já está pronto e vai sair." }
        desfecho = .nada(motivo: String(motivo.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
        return "Certo: a pessoa não vai ser avisada. Pode terminar."
    }
}
