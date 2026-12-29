import Foundation
import Testing
@testable import Dominio

@Test func gatilhoUmaVez() {
    verificarPropriedade("9. Apresentação única") { g in
        let modo = g.escolher([ModoDoGatilho.desligado, .observacao, .apresentacao])
        let comparacao = g.escolher([GatilhoDaLicao.Comparacao.prefixo, .conteudo])
        let nativa = g.logico()
        let regra = GatilhoDaLicao(ferramenta: "ler", campo: "nome", comparacao: comparacao, texto: "AÇÃO", modo: modo)
        #expect(regra.invalidez(ferramentas: [:]) != nil)
        #expect(regra.invalidez(ferramentas: ["ler": ["outro"]]) != nil)
        #expect(regra.invalidez(ferramentas: ["ler": ["nome"]]) == nil)

        if comparacao == .prefixo {
            #expect(!regra.combina(valor: "outra ação"))
            #expect(regra.combina(valor: "acao local"))
        } else {
            #expect(regra.combina(valor: "outra acao local"))
        }

        var apresentada = false
        var apresentacoes = 0
        for _ in 0..<5 {
            let decisao = regra.decidir(ferramenta: "ler", argumentos: ["nome": "acao local"], nativa: nativa, apresentada: apresentada)
            let esperada: DecisaoDoGatilho
            if modo == .desligado {
                esperada = .nada
            } else if modo == .observacao || nativa {
                esperada = .registrar
            } else {
                esperada = apresentada ? .nada : .apresentar
            }
            #expect(decisao == esperada)
            if decisao == .apresentar {
                apresentada = true
                apresentacoes += 1
            }
        }
        #expect(apresentacoes <= 1)
    }
}
