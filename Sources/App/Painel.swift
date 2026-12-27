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
    private(set) var conhecimento = "Memória: ainda não conferida"
    private(set) var abreNoLogin = SMAppService.mainApp.status == .enabled

    private var agente: Agente?
    private var aprovacoes: FilaDeAprovacoes?
    private var motor: MotorACP?
    /// Nulo enquanto a configuração não carrega: sem saber o que excluir, nada é indexado.
    private var pastasExcluidas: [String]?
    private var indexando = false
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

    func rodarAgora() {
        Task { await passar() }
        Task { await indexar() }
    }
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
            let intervalo = Duration.seconds(max(1, configuracao.intervaloEmMinutos) * 60)
            // Ciclo próprio: uma tarefa demorada não atrasa a memória, e pausar o agente não a para.
            pastasExcluidas = configuracao.conhecimento?.pastasExcluidas ?? []
            Task {
                while !Task.isCancelled {
                    await indexar()
                    try? await Task.sleep(for: intervalo)
                }
            }
            let motor = configuracao.motor
            let aprovacoes = FilaDeAprovacoes { pedidos in Task { @MainActor in self.receber(pedidos) } }
            let agente = try Agente(
                fonte: configuracao.fonte, triador: TriadorComReserva(modelo: TriadorApple()), motor: motor,
                oficina: configuracao.oficina, aprovador: aprovacoes, memoria: configuracao.memoria,
                limites: configuracao.limites,
                buscador: BuscaSobDemanda(pastasExcluidas: configuracao.conhecimento?.pastasExcluidas ?? []),
                perfil: { (try? String(contentsOf: ConhecimentoLocal.perfil, encoding: .utf8)).map(Perfil.paraOAgente) },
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
                    try? await Task.sleep(for: intervalo)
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

    private func indexar() async {
        guard !indexando, let excluidas = pastasExcluidas else { return }
        indexando = true
        defer { indexando = false }
        do {
            // Fora da thread da interface e com prioridade baixa: a primeira vez demora.
            let (balanco, total) = try await Task.detached(priority: .utility) {
                let local = try ConhecimentoLocal(pastasExcluidas: excluidas)
                let balanco = try await local.indexador.indexar { parcial in
                    Task { @MainActor in self.avancar(parcial) }
                }
                return (balanco, try await local.indice.total())
            }.value
            let hora = Date().formatted(date: .omitted, time: .shortened)
            let falhas = balanco.falhas.isEmpty ? "" : ", \(balanco.falhas.count) com falha"
            conhecimento = "Memória: \(total) trechos, conferida às \(hora)\(falhas)"
        } catch {
            conhecimento = "Memória: \(error)"
        }
    }

    private func avancar(_ balanco: Indexador.Balanco) {
        // Um aviso atrasado não pode cobrir o resultado final.
        if indexando { conhecimento = "Memória: indexando (\(balanco.atualizadas) arquivos)" }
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
        // Uma tarefa que acabou já entra na memória.
        if novo.historico.first?.id != estado.historico.first?.id { Task { await indexar() } }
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
