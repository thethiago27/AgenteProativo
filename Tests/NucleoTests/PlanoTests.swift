import Foundation
import Testing
@testable import Dominio

@Test func dependenciasDoPlano() {
    verificarPropriedade("11. Ciclos e prontidão") { g in
        let comCiclo = g.logico()
        let plano = g.planoComEtapas(quantidade: 2...8, comCiclo: comCiclo)
        let ciclo = plano.ciclo()
        #expect(ciclo.isEmpty == !comCiclo)

        if !comCiclo {
            let prontas = Set(plano.prontas().map(\.id))
            let aprovadas = Set(plano.etapas.filter { $0.veredito == .aprovado }.map(\.id))
            for etapa in plano.etapas {
                let esperada = etapa.veredito != .aprovado && etapa.dependeDe.allSatisfy { aprovadas.contains($0) }
                #expect(prontas.contains(etapa.id) == esperada)
            }
            // Uma etapa bloqueada não remove outra etapa independente.
            var comBloqueio = plano
            if let idxBloqueada = comBloqueio.etapas.firstIndex(where: { $0.veredito != .aprovado }) {
                let idBloqueada = comBloqueio.etapas[idxBloqueada].id
                comBloqueio.etapas[idxBloqueada].veredito = .reprovado
                comBloqueio.etapas[idxBloqueada].tentativas = comBloqueio.etapas[idxBloqueada].orcamentoDeTentativas
                let prontasDepois = Set(comBloqueio.prontas().map(\.id))
                for etapa in comBloqueio.etapas where etapa.id != idBloqueada && !etapa.dependeDe.contains(idBloqueada) {
                    let esperada = etapa.veredito != .aprovado && etapa.dependeDe.allSatisfy { aprovadas.contains($0) }
                    #expect(prontasDepois.contains(etapa.id) == esperada)
                }
            }
        }
    }
}
