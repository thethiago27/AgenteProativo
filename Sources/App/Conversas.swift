#if os(macOS)
import Aplicacao
import Dominio
import Foundation
import Observation

/// Liga a Conversa central à janela. Quem decide o que pode é o `Atendente`.
@MainActor @Observable
final class Conversas {
    private(set) var retrato = Atendente.Retrato()
    /// Em qual Assunto a próxima mensagem vai entrar. Automático, a menos que a pessoa escolha Novo assunto ou Responder.
    var destino: Destino = .automatico
    /// A lista rola até esta mensagem e depois limpa.
    private(set) var ancora: Mensagem.ID?
    /// Quantas mensagens aparecem na Janela de mensagens.
    private(set) var mostrar = LinhaDoTempo.porVez
    /// Quanto tempo sem mensagens no Assunto atual faz a próxima mensagem começar um Assunto novo.
    var tempoParaNovoAssunto = AjustesDaConversa.padrao.tempoParaNovoAssunto
    /// Qual tela principal está aberta na janela (Feed, Espaço, Conversa central ou Quadro — Req 23.1).
    enum TelaPrincipal: Hashable { case feed, espaco, conversa, quadro }
    private(set) var tela: TelaPrincipal = .conversa
    var noFeed: Bool { tela == .feed }
    var noQuadro: Bool { tela == .quadro }
    /// Cada mudança pede o cursor no campo de mensagem.
    private(set) var pedidosDeCampo = 0
    var rascunho = ""
    /// Um Aviso do app desse Assunto foi visto na tela com a janela na frente.
    var aoVer: ((Chat.ID) -> Void)?
    var aoEnviar: ((Chat.ID) -> Void)?
    var aoApagar: ((Chat.ID) async -> Void)?
    /// Guardada até o conjunto de mensagens ou a janela mudar, sem recalcular a cada pedaço de texto de uma resposta.
    private(set) var linha = LinhaDoTempo()

    private let anotador: (any Anotador)?
    private var atendente: Atendente?

    init(anotador: (any Anotador)? = nil) {
        self.anotador = anotador
    }
    private var recebeuRetrato = false
    private var espelho: Task<Void, Never>?
    private var resposta: Task<Void, Never>?
    private var descanso: Task<Void, Never>?
    private var janelaAberta = false
    /// Endereço `agenteproativo://conversa/ID` que chegou antes do primeiro retrato.
    private var pendenteAbrir: Chat.ID?
    /// Assunto recém-criado que ainda não apareceu no retrato quando `responder` foi chamado.
    private var pendenteAncora: Chat.ID?
    /// Evita chamar `marcarVistos` duas vezes para a mesma mensagem antes do retrato voltar.
    private var marcandoVistos: Set<Mensagem.ID> = []
    private var chaveDaLinha: ChaveDaLinha?

    private struct ChaveDaLinha: Equatable {
        struct ChatChave: Equatable {
            let id: Chat.ID
            let criado: Date
            let mensagens: [MensagemChave]
        }

        struct MensagemChave: Equatable {
            let id: Mensagem.ID
            let quando: Date
        }

        let chats: [ChatChave]
        let mostrar: Int
    }

    /// Parado por este tempo, o processo do Claude é solto. A mensagem seguinte abre outro.
    private static let ocioso = Duration.seconds(600)

    /// Falso enquanto o app não está configurado.
    var pronto: Bool { atendente != nil }
    var respondendo: Bool { retrato.respondendo != nil }
    var podeEnviar: Bool { pronto && !respondendo && rascunho.contains { !$0.isWhitespace } }
    var temMensagens: Bool { retrato.chats.contains { !$0.mensagens.isEmpty } }
    var naoVistos: Int { Assuntos.naoVistos(retrato.chats) }

    /// O Assunto em que a próxima mensagem vai entrar, ou nulo se vai começar um Assunto novo.
    var assuntoDoDestino: Chat? { assuntoDoDestino(em: .now) }

    func assuntoDoDestino(em agora: Date) -> Chat? {
        guard let id = Assuntos.destino(destino, em: retrato.chats, agora: agora, tempoParaNovo: tempoParaNovoAssunto) else { return nil }
        return chat(id)
    }

    func chat(_ id: Chat.ID) -> Chat? { retrato.chats.first { $0.id == id } }

    func ligar(_ atendente: Atendente) {
        self.atendente = atendente
        recebeuRetrato = false
        espelho = Task { for await novo in atendente.mudancas { receber(novo) } }
        // O descanso que o `desligar` cancelou, e com ele a atualização da memória, volta a contar.
        if descanso != nil { soltarDepois() }
    }

    /// Para o `Painel` trocar o atendente por um com ajustes novos. O rascunho fica. Falso enquanto uma resposta está chegando.
    func desligar() async -> Bool {
        guard !respondendo else { return false }
        let antigo = atendente
        atendente = nil
        espelho?.cancel()
        descanso?.cancel()
        await descanso?.value
        await antigo?.aprendido()
        await antigo?.encerrar()
        return true
    }

    func enviar() {
        guard podeEnviar, let atendente else { return }
        let texto = rascunho
        let agora = Date()
        let destinoId = Assuntos.destino(destino, em: retrato.chats, agora: agora, tempoParaNovo: tempoParaNovoAssunto)
        let motivo = Assuntos.motivo(destino, em: retrato.chats, agora: agora, tempoParaNovo: tempoParaNovoAssunto)
        let id = destinoId ?? UUID()
        ContextoDaTrilha.$rastro.withValue(Rastro(origem: .conversa, conversa: id)) {
            anotador?.decidir(
                .assunto,
                "Assunto escolhido (\(motivo.rawValue))",
                resultado: destinoId == nil ? "novo" : "existente",
                motivo: motivo.rawValue,
                campos: ["assunto": id.uuidString]
            )
        }
        rascunho = ""
        tela = .conversa
        destino = .automatico
        // Antes do primeiro retrato, para um segundo Enter não mandar de novo.
        retrato.respondendo = id
        descanso?.cancel()
        aoEnviar?(id)
        resposta = Task {
            await atendente.enviar(texto, em: id)
            soltarDepois()
        }
    }

    func parar() {
        let id = retrato.respondendo
        resposta?.cancel()
        anotador?.anotar(
            .acao,
            "Pessoa interrompeu a resposta",
            campos: ["acao": "interromper"],
            rastro: Rastro(origem: .conversa, conversa: id)
        )
    }

    func novoAssunto() {
        tela = .conversa
        destino = .novo
        pedidosDeCampo += 1
    }

    /// Já com o começo da mensagem. O que a pessoa estava escrevendo fica como está.
    func novoAssunto(com comeco: String) {
        novoAssunto()
        if rascunho.isEmpty { rascunho = comeco }
    }

    func limparDestino() { destino = .automatico }

    /// Escolhe o Assunto como Destino, estende a janela até a primeira mensagem dele, marca a âncora e foca o campo.
    func responder(_ id: Chat.ID, rolar: Bool = true) {
        tela = .conversa
        destino = .assunto(id)
        if rolar {
            if let primeira = chat(id)?.primeira {
                pendenteAncora = nil
                ancorar(em: primeira.id)
            } else {
                pendenteAncora = id
            }
        }
        pedidosDeCampo += 1
    }

    func limparAncora() { ancora = nil }

    func mostrarAnteriores() {
        mostrar += LinhaDoTempo.porVez
        recalcularLinha()
    }

    /// Marca os Avisos do app visíveis como vistos e grava o Assunto.
    func viu(_ mensagens: Set<Mensagem.ID>, em id: Chat.ID) {
        guard let atendente, let chat = chat(id) else { return }
        let novas = Set(
            chat.mensagens
                .filter { mensagens.contains($0.id) && $0.naoVista == true && !marcandoVistos.contains($0.id) }
                .map(\.id)
        )
        guard !novas.isEmpty else { return }
        marcandoVistos.formUnion(novas)
        aoVer?(id)
        Task { await atendente.marcarVistos(novas, em: id) }
    }

    /// O "Abrir" de uma notificação. Um endereço que não é do Feed, do Espaço nem de conversa não muda nada.
    func abrir(_ url: URL) {
        if LinkDoApp.feed(em: url) {
            abrirFeed()
        } else if LinkDoApp.espaco(em: url) {
            abrirEspaco()
        } else if let id = LinkDoApp.conversa(em: url) {
            tela = .conversa
            if chat(id) != nil {
                responder(id)
            } else if atendente == nil || !recebeuRetrato {
                pendenteAbrir = id
            }
        }
    }

    func abrirFeed() { tela = .feed }

    func abrirEspaco() { tela = .espaco }

    func abrirConversa() { tela = .conversa }

    func abrirQuadro() { tela = .quadro }

    func apagar(_ id: Chat.ID) {
        if case .assunto(id) = destino { destino = .automatico }
        if pendenteAbrir == id { pendenteAbrir = nil }
        if pendenteAncora == id { pendenteAncora = nil }
        Task {
            await atendente?.apagar(id)
            await aoApagar?(id)
        }
    }

    func confirmar(_ proposta: Proposta, em id: Chat.ID, titulo: String, instrucoes: String) {
        Task { await atendente?.confirmar(proposta.id, em: id, titulo: titulo, instrucoes: instrucoes) }
    }

    func descartar(_ proposta: Proposta, em id: Chat.ID) {
        Task { await atendente?.descartar(proposta.id, em: id) }
    }

    func desfazer(_ anotacao: Perfil.Anotacao, em id: Chat.ID) {
        Task { await atendente?.desfazer(anotacao.id, em: id) }
    }

    func confirmar(_ cartao: CartaoDeRotina, em id: Chat.ID) {
        Task { await atendente?.confirmarRotina(cartao.id, em: id) }
    }

    func descartar(_ cartao: CartaoDeRotina, em id: Chat.ID) {
        Task { await atendente?.descartarRotina(cartao.id, em: id) }
    }

    func desfazer(_ cartao: CartaoDeRotina, em id: Chat.ID) {
        Task { await atendente?.desfazerRotina(cartao.id, em: id) }
    }

    func editarCartaoDeRotina(
        _ cartao: CartaoDeRotina, em id: Chat.ID,
        titulo: String, objetivo: String, cron: String, fim: Date?
    ) async -> String? {
        await atendente?.editarCartaoDeRotina(cartao.id, em: id, titulo: titulo, objetivo: objetivo, cron: cron, fim: fim)
    }

    func confirmarPlano(_ cartao: CartaoDePlano, em id: Chat.ID) {
        Task { await atendente?.confirmarPlano(cartao.id, em: id) }
    }

    func descartarPlano(_ cartao: CartaoDePlano, em id: Chat.ID) {
        Task { await atendente?.descartarPlano(cartao.id, em: id) }
    }

    func confirmarDelegacao(_ cartao: CartaoDeDelegacao, em id: Chat.ID) {
        Task { await atendente?.confirmarDelegacao(cartao.id, em: id) }
    }

    func descartarDelegacao(_ cartao: CartaoDeDelegacao, em id: Chat.ID) {
        Task { await atendente?.descartarDelegacao(cartao.id, em: id) }
    }

    func resolverDivergencia(_ afirmacaoId: UUID, escolha: String, naMensagem mensagemId: Mensagem.ID, em id: Chat.ID) {
        Task { await atendente?.resolverDivergencia(afirmacaoId, escolha: escolha, naMensagem: mensagemId, em: id) }
    }

    func desfazer(_ mudanca: MudancaNaPendencia, em id: Chat.ID) {
        Task { await atendente?.desfazerPendencia(mudanca.id, em: id) }
    }

    func desfazer(_ nota: NotaDeHipotese, em id: Chat.ID) {
        Task { await atendente?.desfazerHipotese(nota.id, em: id) }
    }

    func confirmar(_ cartao: CartaoDeHipotese, em id: Chat.ID) {
        Task { await atendente?.confirmarHipotese(cartao.id, em: id) }
    }

    func refutar(_ cartao: CartaoDeHipotese, em id: Chat.ID) {
        Task { await atendente?.refutarHipotese(cartao.id, em: id) }
    }

    func manterAberta(_ cartao: CartaoDeHipotese, em id: Chat.ID) {
        Task { await atendente?.manterHipoteseAberta(cartao.id, em: id) }
    }

    func janela(aberta: Bool) {
        janelaAberta = aberta
        // Uma resposta em andamento termina e fica guardada.
        if !aberta, !respondendo { soltarDepois() }
    }

    func encerrar() async {
        parar()
        await resposta?.value
        await atendente?.encerrar()
    }

    // MARK: Interno

    private func receber(_ novo: Atendente.Retrato) {
        retrato = novo
        recebeuRetrato = true
        let aindaNaoVistas = Set(novo.chats.flatMap(\.mensagens).filter { $0.naoVista == true }.map(\.id))
        marcandoVistos.formIntersection(aindaNaoVistas)
        recalcularLinha()

        if let pendente = pendenteAbrir {
            pendenteAbrir = nil
            if chat(pendente) != nil { responder(pendente) }
        }
        if let alvo = pendenteAncora, let primeira = chat(alvo)?.primeira {
            pendenteAncora = nil
            ancorar(em: primeira.id)
        }
    }

    private func ancorar(em mensagem: Mensagem.ID) {
        if let precisas = LinhaDoTempo.quantas(ate: mensagem, em: retrato.chats), precisas > mostrar {
            mostrar = precisas
            recalcularLinha()
        }
        ancora = mensagem
    }

    private func recalcularLinha() {
        let novaChave = ChaveDaLinha(
            chats: retrato.chats.map { chat in
                ChaveDaLinha.ChatChave(
                    id: chat.id, criado: chat.criado,
                    mensagens: chat.mensagens.map { ChaveDaLinha.MensagemChave(id: $0.id, quando: $0.quando) }
                )
            },
            mostrar: mostrar
        )
        guard novaChave != chaveDaLinha else { return }
        chaveDaLinha = novaChave
        linha = LinhaDoTempo.montar(retrato.chats, mostrar: mostrar, fuso: .autoupdatingCurrent)
    }

    private func soltarDepois() {
        descanso?.cancel()
        let espera = janelaAberta ? Self.ocioso : .zero
        descanso = Task {
            try? await Task.sleep(for: espera)
            if !Task.isCancelled { await atendente?.descansar() }
        }
    }
}
#endif
