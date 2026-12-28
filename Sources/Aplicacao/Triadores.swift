import Dominio

/// Regras fixas. Funciona sem modelo nenhum e serve de reserva para a triagem no aparelho.
public struct TriadorPorRegras: Triador {
    public init() {}

    public func triar(_ evento: Evento) async throws -> Triagem {
        switch evento.tipo {
        case .ciFalhou: Triagem(motivo: "CI quebrado.", decisao: .agir)
        case .dependenciaVulneravel: Triagem(motivo: "Vulnerabilidade com correção disponível.", decisao: .agir)
        case .pedido: Triagem(motivo: "Você pediu.", decisao: .agir)
        case .issue: Triagem(motivo: "Issue nova. Sem triagem por modelo, prefiro avisar.", decisao: .avisar)
        }
    }
}

/// Modelo só onde há o que interpretar. CI e dependência já têm resposta certa.
public struct TriadorComReserva: Triador {
    private let modelo: any Triador
    private let regras = TriadorPorRegras()

    public init(modelo: any Triador) { self.modelo = modelo }

    public func triar(_ evento: Evento) async throws -> Triagem {
        guard evento.tipo == .issue else { return try await regras.triar(evento) }
        do {
            return try await modelo.triar(evento)
        } catch {
            return try await regras.triar(evento)
        }
    }
}
