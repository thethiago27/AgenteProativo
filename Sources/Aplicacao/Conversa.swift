import Dominio

/// A busca do `memoria buscar`. No app, quem consulta a memória é o Claude.
public struct Conversa: Sendable {
    public enum Onde: Hashable, Sendable {
        case trabalho, pessoal

        var filtro: Filtro { self == .pessoal ? .pessoal : .nenhum }
        /// Uma semana de agenda tem de caber.
        var trechos: Int { self == .pessoal ? 8 : 6 }
    }

    private let buscador: any Buscador

    public init(buscador: any Buscador) { self.buscador = buscador }

    /// Acontece só no seu computador.
    public func procurar(_ pergunta: String, onde: Onde = .trabalho) async throws -> [Achado] {
        try await buscador.buscar(pergunta, filtro: onde.filtro, limite: onde.trechos)
    }
}
