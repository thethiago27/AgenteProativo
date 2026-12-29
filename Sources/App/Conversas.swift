#if os(macOS)
import Aplicacao
import Dominio
import Foundation
import Observation

/// Liga o chat à janela. Quem decide o que pode é o `Atendente`.
@MainActor @Observable
final class Conversas {
    private(set) var retrato = Atendente.Retrato()
    /// Nulo é uma conversa que ainda não começou.
    var escolhida: Chat.ID? {
        didSet {
            noFeed = false
            if escolhida != oldValue { aoEscolher?(escolhida) }
        }
    }
    /// O Feed está na tela, no lugar da conversa. Ela continua escolhida, e escolher qualquer uma sai do Feed.
    private(set) var noFeed = false
    /// Cada mudança pede o cursor no campo de mensagem.
    private(set) var pedidosDeCampo = 0
    var rascunho = ""
    var aoEscolher: ((Chat.ID?) -> Void)?
    var aoEnviar: ((Chat.ID) -> Void)?

    private var atendente: Atendente?
    private var espelho: Task<Void, Never>?
    private var resposta: Task<Void, Never>?
    private var descanso: Task<Void, Never>?
    private var janelaAberta = false

    /// Parado por este tempo, o processo do Claude é solto. A mensagem seguinte abre outro.
    private static let ocioso = Duration.seconds(600)

    /// Falso enquanto o app não está configurado.
    var pronto: Bool { atendente != nil }
    var chat: Chat? { escolhida.flatMap { id in retrato.chats.first { $0.id == id } } }
    var respondendo: Bool { retrato.respondendo != nil }
    /// A resposta é da conversa que está na tela?
    var respondendoAqui: Bool { respondendo && retrato.respondendo == escolhida }
    var podeEnviar: Bool { pronto && !respondendo && rascunho.contains { !$0.isWhitespace } }

    func ligar(_ atendente: Atendente) {
        self.atendente = atendente
        espelho = Task { for await novo in atendente.mudancas { retrato = novo } }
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
        let (texto, id) = (rascunho, escolhida ?? UUID())
        rascunho = ""
        escolhida = id
        // Antes do primeiro retrato, para um segundo Enter não mandar de novo.
        retrato.respondendo = id
        descanso?.cancel()
        aoEnviar?(id)
        resposta = Task {
            await atendente.enviar(texto, em: id)
            soltarDepois()
        }
    }

    func parar() { resposta?.cancel() }

    /// O "Abrir" de uma notificação. Um endereço que não é do Feed nem de conversa não muda nada.
    func abrir(_ url: URL) {
        if LinkDoApp.feed(em: url) { abrirFeed() } else if let id = LinkDoApp.conversa(em: url) { escolhida = id }
    }

    func abrirFeed() { noFeed = true }

    /// Mostra a conversa com o campo pronto para escrever.
    func continuar(_ id: Chat.ID) {
        escolhida = id
        pedidosDeCampo += 1
    }

    func apagar(_ id: Chat.ID) {
        if escolhida == id {
            // Apagar pela barra lateral não tira a pessoa do Feed.
            let estavaNoFeed = noFeed
            escolhida = nil
            noFeed = estavaNoFeed
        }
        Task { await atendente?.apagar(id) }
    }

    func confirmar(_ proposta: Proposta, titulo: String, instrucoes: String) {
        guard let id = escolhida else { return }
        Task { await atendente?.confirmar(proposta.id, em: id, titulo: titulo, instrucoes: instrucoes) }
    }

    func descartar(_ proposta: Proposta) {
        guard let id = escolhida else { return }
        Task { await atendente?.descartar(proposta.id, em: id) }
    }

    func desfazer(_ anotacao: Perfil.Anotacao) {
        guard let id = escolhida else { return }
        Task { await atendente?.desfazer(anotacao.id, em: id) }
    }

    func confirmar(_ cartao: CartaoDeRotina) {
        guard let id = escolhida else { return }
        Task { await atendente?.confirmarRotina(cartao.id, em: id) }
    }

    func descartar(_ cartao: CartaoDeRotina) {
        guard let id = escolhida else { return }
        Task { await atendente?.descartarRotina(cartao.id, em: id) }
    }

    func desfazer(_ cartao: CartaoDeRotina) {
        guard let id = escolhida else { return }
        Task { await atendente?.desfazerRotina(cartao.id, em: id) }
    }

    func desfazer(_ mudanca: MudancaNaPendencia) {
        guard let id = escolhida else { return }
        Task { await atendente?.desfazerPendencia(mudanca.id, em: id) }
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
