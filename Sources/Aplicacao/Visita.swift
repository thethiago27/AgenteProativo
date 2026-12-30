import Dominio
import Foundation

/// As ferramentas da sessão em que o Assistente visita o Espaço sozinho.
///
/// Só há o Mundo e a memória de trabalho: nem internet, nem e-mail, nem agenda, nem Terminal. Tudo acontece numa cópia. O Mundo de
/// verdade só muda no fim, de uma vez.
actor Visita: FerramentasDoChat {
    static let maximoDeCriacoes = 3
    static let maximoDeMudancas = 5
    static let maximoDeRetiradas = 2
    /// O diário da pessoa fica de fora até na parte de trabalho.
    static let tiposDaMemoria = TipoDeTrecho.deTrabalho.subtracting([.episodio])

    /// O que ela deixou.
    struct Colheita: Sendable {
        var obras: [ObraNoMundo]
        /// Vazio quando ela não chegou a se despedir.
        var relato: String
        /// Por que a sessão não terminou bem. As obras aceitas antes valem assim mesmo.
        var falha: (any Error)?
    }

    nonisolated let capacidades: Set<CapacidadeDoChat> = [.espaco, .visita]
    private let consultas: Consultas
    private let sinais: [String: SinalDaCasa]
    private let agora: @Sendable () -> Date
    private let anotador: (any Anotador)?
    private var mundo: Mundo
    private var obras: [ObraNoMundo] = []
    private var relato = ""
    private var fechada = false

    init(
        _ mundo: Mundo, sinais: [String: SinalDaCasa] = [:], consultas: Consultas, agora: @escaping @Sendable () -> Date = { .now },
        anotador: (any Anotador)? = nil
    ) {
        self.mundo = mundo
        self.sinais = sinais
        self.consultas = consultas
        self.agora = agora
        self.anotador = anotador
    }

    /// Uma ferramenta atrasada não muda mais nada.
    func fechar() -> Colheita {
        fechada = true
        return Colheita(obras: obras, relato: relato)
    }

    private func conferir() throws {
        if fechada { throw CancellationError() }
    }

    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
        try conferir()
        let achados = try await consultas.memoria(pergunta, projeto: projeto, limite: limite, tipos: Self.tiposDaMemoria)
        try conferir()
        return achados.isEmpty ? Consultas.nadaNaMemoria : Consultas.apresentar(achados, aPartirDe: 1)
    }

    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { throw FerramentaIndisponivel() }

    func verAgente() async throws -> String { throw FerramentaIndisponivel() }

    func usarEspaco(_ pedido: PedidoNoEspaco) async throws -> String {
        try conferir()
        if case .terminar(let texto) = pedido {
            let limpo = Mundo.limpar(texto)
            guard !limpo.isEmpty else { throw RecusaNoMundo.vazio("o relato") }
            guard limpo.count <= Mundo.maximoDoRelato else { throw RecusaNoMundo.longo("o relato", Mundo.maximoDoRelato) }
            relato = limpo
            return "Guardado. Pode terminar."
        }
        guard let obra = try pedido.obra(em: mundo) else { return pedido.retrato(de: mundo, sinais: sinais) }
        let (feitas, maximo, nome) = switch obra {
        case .criar: (quantas { if case .criar = $0 { true } else { false } }, Self.maximoDeCriacoes, "criações novas")
        case .mudar, .ambiente:
            (quantas { switch $0 { case .mudar, .ambiente: true; default: false } }, Self.maximoDeMudancas, "mudanças")
        case .tirar: (quantas { if case .tirar = $0 { true } else { false } }, Self.maximoDeRetiradas, "retiradas")
        }
        guard feitas < maximo else { throw Atendente.Recusa("Você já fez as \(maximo) \(nome) desta visita. Fica para a próxima.") }
        do {
            let feita = try mundo.fazer(obra, agora: agora())
            obras.append(obra)
            anotador?.anotar(.acao, "Espaço: \(obra.resumo)", campos: ["obra": obra.resumo], rastro: ContextoDaTrilha.atual(ou: .espaco))
            return obra.resposta(feita)
        } catch {
            anotador?.anotar(.acao, "Espaço: obra recusada", campos: ["obra": obra.resumo, "motivo": "\(error)"], rastro: ContextoDaTrilha.atual(ou: .espaco))
            throw error
        }
    }

    private func quantas(_ filtro: (ObraNoMundo) -> Bool) -> Int { obras.count(where: filtro) }
}
