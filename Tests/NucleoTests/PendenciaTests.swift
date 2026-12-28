import Foundation
import Testing
@testable import Dominio

@Suite struct PendenciaTests {
    private static let agora = segundaAs13

    /// Task 2.3 — Property 2: ciclo de vida da Pendência (Req 1.4, 1.5, 1.6, 1.7, 1.8).
    @Test func cicloDeVidaDaPendencia() throws {
        try verificarPropriedade("Property 2: ciclo de vida da Pendência") { g in
            var colecao = Pendencias()
            let aberta = colecao.abrir(g.pendenciaGerada(agora: Self.agora))
            let inicial = try #require(aberta)
            let id = inicial.id
            let acoes = g.acoesNaPendencia(agora: Self.agora, quantidade: 2...14)
            var relogio = Self.agora

            for acao in acoes {
                relogio = relogio.addingTimeInterval(600)
                let antes = try #require(colecao.itens.first { $0.id == id })
                let permitida: Bool = switch (antes.situacao, acao) {
                case (.sugerida, .confirmar), (.sugerida, .descartar), (.sugerida, .editar),
                     (.aberta, .concluir), (.aberta, .adiar), (.aberta, .descartar), (.aberta, .editar),
                     (.feita, .reabrir), (.descartada, .reabrir):
                    true
                default:
                    false
                }

                if permitida {
                    let resultado = try colecao.aplicar(acao, em: id, agora: relogio)
                    #expect(resultado.antes == antes, "semente \(g.semente)")
                    let depois = resultado.depois
                    #expect((depois.concluida != nil) == (depois.situacao == .feita), "semente \(g.semente): concluida")
                    switch acao {
                    case .confirmar:
                        #expect(depois.situacao == .aberta && depois.procedencia.confianca == .alta, "semente \(g.semente)")
                    case .editar:
                        #expect(depois.situacao == .aberta && depois.procedencia.confianca == .alta && depois.procedencia.origem == .voce, "semente \(g.semente)")
                    case .concluir:
                        #expect(depois.situacao == .feita && depois.concluida == relogio, "semente \(g.semente)")
                    case .descartar:
                        #expect(depois.situacao == .descartada, "semente \(g.semente)")
                    case .reabrir:
                        #expect(depois.situacao == .aberta, "semente \(g.semente)")
                    case .adiar(let ate):
                        #expect(depois.situacao == .aberta && depois.esperarAte == ate, "semente \(g.semente)")
                    }
                } else {
                    let copia = colecao
                    #expect(throws: TransicaoInvalida.self) {
                        _ = try colecao.aplicar(acao, em: id, agora: relogio)
                    }
                    #expect(colecao == copia, "semente \(g.semente): mudou em transição inválida")
                }

                // Visibilidade em vários instantes t.
                let atual = try #require(colecao.itens.first { $0.id == id })
                for offset in [-100_000.0, 0.0, 100_000.0, 1_000_000.0] {
                    let t = relogio.addingTimeInterval(offset)
                    let visivel = colecao.visiveis(em: t).contains { $0.id == id }
                    let esperado = atual.situacao == .aberta && (atual.esperarAte.map { $0 <= t } ?? true)
                    #expect(visivel == esperado, "semente \(g.semente): visibilidade em \(offset)")
                }
            }
        }
    }

    /// Task 2.4 — Property 5: os grupos da aba são uma partição (Req 1.12).
    @Test func osGruposDaAbaSaoUmaParticao() {
        verificarPropriedade("Property 5: os grupos da aba são uma partição") { g in
            var colecao = Pendencias()
            for _ in 0..<g.inteiro(em: 0...25) {
                colecao.abrir(g.pendenciaGerada(agora: Self.agora))
            }
            let grupos = colecao.grupos(em: Self.agora, fuso: saoPaulo)
            let todos = grupos.todos
            // Nenhuma Pendência aparece duas vezes.
            #expect(Set(todos.map(\.id)).count == todos.count, "semente \(g.semente): repetiu item entre grupos")

            let seteDias = Self.agora.addingTimeInterval(-7 * 86_400)
            let esperados = Set(colecao.itens.compactMap { item -> Pendencia.ID? in
                switch item.situacao {
                case .sugerida, .aberta: return item.id
                case .feita: return item.concluida.map { $0 >= seteDias && $0 <= Self.agora } == true ? item.id : nil
                case .descartada: return nil
                }
            })
            #expect(Set(todos.map(\.id)) == esperados, "semente \(g.semente): partição incorreta")
            #expect(grupos.paraConfirmar.allSatisfy { $0.situacao == .sugerida }, "semente \(g.semente)")
            #expect(grupos.feitasRecentes.allSatisfy { $0.situacao == .feita }, "semente \(g.semente)")
            #expect((grupos.atrasadas + grupos.hoje + grupos.esperandoResposta + grupos.proximas).allSatisfy { $0.situacao == .aberta }, "semente \(g.semente)")
        }
    }

    /// Task 3.10 (parte de Pendências) — Property 4: a poda guarda só o que deve (Req 1.10).
    @Test func aPodaDePendenciasGuardaSoOQueDeve() {
        verificarPropriedade("Property 4: poda de Pendências") { g in
            var colecao = Pendencias()
            for _ in 0..<g.inteiro(em: 0...30) {
                colecao.abrir(g.pendenciaGerada(agora: Self.agora))
            }
            let antes = colecao.itens
            colecao.podar(em: Self.agora)

            let teto: TimeInterval = 90 * 86_400
            let esperadas = antes.filter { item in
                switch item.situacao {
                case .feita:
                    let ref = item.concluida ?? item.procedencia.mudado ?? item.procedencia.registrado
                    return Self.agora.timeIntervalSince(ref) <= teto
                case .descartada:
                    let ref = item.procedencia.mudado ?? item.procedencia.registrado
                    return Self.agora.timeIntervalSince(ref) <= teto
                case .sugerida, .aberta:
                    return true
                }
            }
            #expect(colecao.itens == esperadas, "semente \(g.semente)")
        }
    }
}
