#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import Infra
import Observation
import ServiceManagement
import TriagemApple

/// Liga o agente à interface e mantém o ciclo rodando. Vive enquanto o app estiver aberto.
@MainActor @Observable
final class Painel {
    private(set) var estado = Estado()
    private(set) var pedidos: [Pedido] = []
    private(set) var erro: String?
    private(set) var abreNoLogin = SMAppService.mainApp.status == .enabled

    private var agente: Agente?
    private var aprovacoes: FilaDeAprovacoes?
    private var motor: MotorACP?
    private var atividade: (any NSObjectProtocol)?
    private let avisos = Avisos()

    var icone: String {
        if !pedidos.isEmpty { return "hand.raised.fill" }
        if estado.pausa != nil || erro != nil { return "exclamationmark.triangle" }
        return estado.emAndamento == nil ? "circle.dotted" : "gearshape.2.fill"
    }

    init() {
        // Sem Dock, inclusive ao rodar pelo Xcode.
        NSApplication.shared.setActivationPolicy(.accessory)
        iniciar()
    }

    // MARK: Ações da interface

    func rodarAgora() { Task { await passar() } }
    func responder(_ pedido: Pedido, _ resposta: Resposta) { Task { await aprovacoes?.responder(pedido.id, resposta) } }
    func alternarPausa() {
        if estado.pausa == nil { tentar { try await $0.pausar() } } else { tentar { try await $0.retomar() } }
    }
    func desfazer(_ registro: Registro) { tentar { try await $0.desfazer(registro.id) } }

    func abrirNoLogin(_ ligar: Bool) {
        do {
            if ligar { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            erro = "Abrir no login: \(error.localizedDescription)"
        }
        abreNoLogin = SMAppService.mainApp.status == .enabled
    }

    func sair() {
        Task {
            await motor?.encerrar()
            NSApplication.shared.terminate(nil)
        }
    }

    // MARK: Ciclo

    private func iniciar() {
        do {
            let configuracao = try Configuracao.carregar()
            let motor = configuracao.motor
            let aprovacoes = FilaDeAprovacoes { pedidos in Task { @MainActor in self.receber(pedidos) } }
            let agente = try Agente(
                fonte: configuracao.fonte, triador: TriadorComReserva(modelo: TriadorApple()), motor: motor,
                oficina: configuracao.oficina, aprovador: aprovacoes, memoria: configuracao.memoria,
                limites: configuracao.limites,
                aoMudar: { estado in Task { @MainActor in self.receber(estado) } }
            )
            self.motor = motor
            self.aprovacoes = aprovacoes
            self.agente = agente
            // Sem isto o macOS adormece apps sem janela (App Nap). O Mac continua podendo dormir.
            atividade = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Agente em segundo plano")
            Task {
                estado = await agente.estado
                while !Task.isCancelled {
                    await passar()
                    try? await Task.sleep(for: .seconds(max(1, configuracao.intervaloEmMinutos) * 60))
                }
            }
        } catch {
            erro = "\(error)"
        }
    }

    private func passar() async {
        do {
            try await agente?.ciclo()
            erro = nil
        } catch {
            erro = "\(error)"
        }
    }

    private func tentar(_ operacao: @escaping @Sendable (Agente) async throws -> Void) {
        guard let agente else { return }
        Task {
            do { try await operacao(agente) } catch { erro = "\(error)" }
        }
    }

    private func receber(_ novo: Estado) {
        let conhecidos = Set(estado.historico.map(\.id))
        for registro in novo.historico where !conhecidos.contains(registro.id) { avisos.enviar(registro) }
        if let pausa = novo.pausa, pausa != estado.pausa { avisos.enviar(titulo: "Agente pausado", texto: pausa) }
        estado = novo
    }

    private func receber(_ novos: [Pedido]) {
        let conhecidos = Set(pedidos.map(\.id))
        for pedido in novos where !conhecidos.contains(pedido.id) { avisos.enviar(titulo: "Posso fazer isto?", texto: pedido.acao) }
        pedidos = novos
    }
}
#endif
