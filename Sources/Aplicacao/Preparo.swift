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
    /// O que a sessão leu tranca a conversa em que o aviso aparece.
    public var leuPessoal: Bool
    public var leuSuspeito: Bool

    public init(titulo: String, mensagem: String, fontes: [Fonte] = [], leuPessoal: Bool = false, leuSuspeito: Bool = false) {
        self.titulo = titulo
        self.mensagem = mensagem
        self.fontes = fontes
        self.leuPessoal = leuPessoal
        self.leuSuspeito = leuSuspeito
    }

    /// O que a rotina guarda, para não repetir. Os números das fontes mudam de uma vez para outra.
    var resumo: String { titulo + "\n" + Citacoes.tirar(de: mensagem) }

    /// Diz a mesma coisa que `outro`, sem contar maiúsculas, espaços nem pontuação?
    func repete(_ outro: String) -> Bool {
        func letras(_ texto: String) -> String { texto.lowercased().filter { $0.isLetter || $0.isNumber } }
        return letras(resumo) == letras(outro)
    }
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
        var ultimoAviso: String?
        /// Não há próxima vez para ficar quieto agora.
        var temQueAvisar = false
        /// O próprio pedido pode citar um e-mail.
        var leuPessoal = false
        var vestigios = Vestigios()
    }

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
    private var semCota: PesquisaSemCota?
    private var fechado = false

    init(_ ajustes: Ajustes, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, pasta: URL) {
        self.ajustes = ajustes
        self.consultas = consultas
        self.navegador = navegador
        self.porteiro = porteiro
        self.pasta = pasta
        capacidades = Set([.avisos] + (navegador.map { $0.pesquisa ? [.paginas, .pesquisa] : [.paginas] } ?? []))
        vestigios = ajustes.vestigios
        chat = Chat(criado: .now)
        if ajustes.leuPessoal { chat.marcarPessoal() }
    }

    /// Uma ferramenta atrasada não muda mais nada. Um aviso pronto vale mesmo que uma busca tenha falhado.
    func fechar() async throws -> Desfecho? {
        fechado = true
        await navegador?.esquecer(chat.id)
        if case .aviso(var aviso) = desfecho {
            aviso.leuPessoal = chat.leuPessoal
            aviso.leuSuspeito = chat.leuSuspeito == true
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
        let desconfianca = Porteiro.desconfianca(de: [acao], vestigios: vestigios, leuSuspeito: chat.leuSuspeito == true)
        return await porteiro.autorizar(acao, pasta: pasta, contexto: Porteiro.Contexto(
            conversa: nil, titulo: ajustes.titulo, leuPessoal: chat.leuPessoal, desconfianca: desconfianca, intencao: ajustes.intencao
        ))
    }

    // MARK: Terminar

    /// Só sai quando a sessão acaba, e o último vale.
    func avisar(_ titulo: String, _ mensagem: String) async throws -> String {
        try conferir()
        let titulo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let mensagem = mensagem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty, titulo.count <= Aviso.maximoDoTitulo, !mensagem.isEmpty, mensagem.count <= Aviso.maximoDaMensagem else {
            throw Atendente.Recusa("Faltou o título, com até \(Aviso.maximoDoTitulo) letras, ou a mensagem, com até \(Aviso.maximoDaMensagem).")
        }
        let aviso = Aviso(titulo: titulo, mensagem: mensagem, fontes: Citacoes.em(mensagem).sorted().compactMap { fontes[$0] })
        if let ultimo = ajustes.ultimoAviso, aviso.repete(ultimo) {
            // Repetido, ele não sai. Numa rotina que roda de novo, isso é o mesmo que não haver nada novo.
            desfecho = .nada(motivo: "O aviso seria igual ao último.")
            return "É igual ao último aviso, que a pessoa já recebeu, então não vai sair. Pode terminar."
        }
        desfecho = .aviso(aviso)
        return "O aviso está pronto e sai quando você terminar. Chame de novo só para trocar o texto."
    }

    func nadaNovo(_ motivo: String) async throws -> String {
        try conferir()
        guard !ajustes.temQueAvisar else {
            throw Atendente.Recusa("Esta rotina roda uma vez só. Use `avisar`, nem que seja para dizer que não achou nada.")
        }
        if case .aviso = desfecho { return "O aviso já está pronto e vai sair." }
        desfecho = .nada(motivo: String(motivo.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
        return "Certo: a pessoa não vai ser avisada. Pode terminar."
    }
}
