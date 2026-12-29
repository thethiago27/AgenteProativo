import Foundation
import Testing
@testable import Dominio

@Test func cruzamentosDePreco() {
    verificarPropriedade("6. Cruzamentos") { g in
        var monitor = Acompanhamento(conta: "u", alvo: .preco(url: "https://example.org", produto: "p",
            variante: nil, moeda: "BRL", limiteEmCentavos: 100), criterio: .preco(limiteEmCentavos: 100))
        var anterior = 0, avisos = 0
        for preco in (0..<20).map({ _ in g.inteiro(em: 98...102) }) {
            let valor = FatosDePreco(produto: "p", variante: nil, moeda: "BRL", centavos: preco)
            monitor.aplicar(leitura: .init(conta: "u", facetas: [.principal: .completa], campos: .preco(valor)),
                            geracaoAtual: monitor.geracao, agora: .distantPast)
            if anterior >= 100 && preco < 100 { avisos += 1 }
            anterior = preco
            #expect(monitor.entregas.count == avisos)
        }
    }
}
