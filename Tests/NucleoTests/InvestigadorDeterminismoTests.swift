import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

struct InvestigadorDeterminismoTests {
    /// Property 4: a mesma memória dá a mesma resposta.
    @Test func propriedade4AMesmaMemoriaDaAMesmaResposta() async throws {
        try await verificarPropriedadeAsync("Property 4: a mesma memória dá a mesma resposta", iteracoes: 400) { g in
            let retrato = g.retratoDaMemoria()
            let trechos = g.trechos()
            let alcance = g.alcances()
            let pedido = g.pedidoDeInvestigacao(retrato, pessoais: g.logico())
            var embaralhado = retrato
            embaralhado.episodios.shuffle(using: &g.rng)
            embaralhado.topicos.shuffle(using: &g.rng)
            embaralhado.pendencias.shuffle(using: &g.rng)
            embaralhado.planos.shuffle(using: &g.rng)
            embaralhado.registros.shuffle(using: &g.rng)
            embaralhado.prsDoAgente.shuffle(using: &g.rng)
            embaralhado.acompanhamentos.shuffle(using: &g.rng)
            embaralhado.hipoteses.shuffle(using: &g.rng)
            var outrosTrechos = trechos
            outrosTrechos.shuffle(using: &g.rng)

            func responder(_ retrato: RetratoDaMemoria, _ trechos: [Achado]) async throws -> String {
                let consultas = Consultas(buscador: BuscadorFixo(achados: trechos), estadoDoAgente: { Estado() })
                let investigador = Investigador(acervo: AcervoFixo(fixo: retrato), consultas: consultas)
                return try await investigador.responder(pedido, alcance: alcance).texto(aPartirDe: 3)
            }
            let primeira = try await responder(retrato, trechos)
            let deNovo = try await responder(retrato, trechos)
            let trocada = try await responder(embaralhado, outrosTrechos)

            let semente: Comment = "semente \(g.semente), \(pedido)"
            #expect(primeira == deNovo, semente)
            #expect(primeira == trocada, semente)
        }
    }
}
