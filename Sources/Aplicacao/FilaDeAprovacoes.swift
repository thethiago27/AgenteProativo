import Dominio
import Foundation

/// Guarda pedidos até você responder ou o prazo acabar.
public actor FilaDeAprovacoes: Aprovador {
    private let prazo: Duration
    private let aoMudar: @Sendable ([Pedido]) -> Void
    private var abertos: [(pedido: Pedido, retorno: CheckedContinuation<Resposta, Never>)] = []

    public init(prazo: Duration = .seconds(300), aoMudar: @escaping @Sendable ([Pedido]) -> Void = { _ in }) {
        self.prazo = prazo
        self.aoMudar = aoMudar
    }

    public func pedir(_ pedido: Pedido) async -> Resposta {
        let tempo = pedido.prazo ?? prazo
        let relogio = Task { [tempo] in
            try await Task.sleep(for: tempo)
            self.responder(pedido.id, .semResposta)
        }
        defer { relogio.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { retorno in
                abertos.append((pedido, retorno))
                aoMudar(abertos.map(\.pedido))
                if Task.isCancelled { responder(pedido.id, .semResposta) }
            }
        } onCancel: {
            Task { await self.responder(pedido.id, .semResposta) }
        }
    }

    public func responder(_ id: Pedido.ID, _ resposta: Resposta) {
        guard let posicao = abertos.firstIndex(where: { $0.pedido.id == id }) else { return }
        let aberto = abertos.remove(at: posicao)
        aoMudar(abertos.map(\.pedido))
        aberto.retorno.resume(returning: resposta)
    }
}
