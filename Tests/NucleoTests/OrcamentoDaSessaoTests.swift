import Foundation
import Testing
@testable import Dominio

@Suite struct OrcamentoDaSessaoTests {
    /// Property 8: A Sessão só é trocada quando vale a pena (Req 7.4, 7.5, 7.6).
    @Test func aSessaoSoETrocadaQuandoValeAPena() {
        verificarPropriedade("Property 8: troca de sessão quando vale a pena", iteracoes: 200) { g in
            let teto = g.inteiro(em: AjustesDaConversa.minimoDoTeto...AjustesDaConversa.maximoDoTeto)
            let quarto = teto / 4
            let orcamento = OrcamentoDaSessao(teto: teto)

            // Escolhe valores tanto aleatórios quanto perto dos limites (teto, inicial + quarto).
            let respostas = g.escolher([0, 0, 1, 2, g.inteiro(em: 1...20)])
            let inicial = g.escolher([0, teto / 2, teto - quarto, teto, teto + 10_000, g.inteiro(em: 0...(teto * 2))])
            let atual = g.escolher([
                0,
                max(0, teto - 1),
                teto,
                teto + 1,
                max(0, inicial + quarto - 1),
                inicial + quarto,
                inicial + quarto + 1,
                inicial,
                g.inteiro(em: 0...(teto * 3)),
            ])

            let resultado = orcamento.trocar(respostas: respostas, atual: atual, inicial: inicial)
            let esperado = respostas > 0 && atual >= teto && (atual - inicial) >= quarto

            #expect(resultado == esperado, "semente \(g.semente): teto=\(teto) r=\(respostas) atual=\(atual) ini=\(inicial)")

            // Nunca sem resposta, abaixo do teto ou com crescimento menor que um quarto.
            if respostas == 0 || atual < teto || atual - inicial < quarto {
                #expect(!resultado, "semente \(g.semente)")
            }

            // Nunca sem crescimento (atual == inicial), qualquer que seja o tamanho.
            #expect(!orcamento.trocar(respostas: max(1, respostas), atual: inicial, inicial: inicial), "semente \(g.semente)")

            // Monótona em `atual`: aumentar `atual` nunca passa de verdadeiro para falso.
            if resultado {
                let maior = atual + g.inteiro(em: 1...50_000)
                #expect(orcamento.trocar(respostas: respostas, atual: maior, inicial: inicial), "semente \(g.semente)")
            }
        }
    }
}
