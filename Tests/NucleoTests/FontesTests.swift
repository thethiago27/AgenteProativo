import Foundation
import Testing
@testable import Dominio

@Test func linhasPreservamOrdemEDuplicatas() {
    #expect(Comparador.diferenca(["a","b","a"], ["a","a","b"]) == (1,1))
    #expect(Comparador.diferenca([], ["a","a"]) == (2,0))
}

@Test func rssNaoRepeteItem() {
    var anteriores = [Condicao]()
    for (indice, itens) in [["a"], ["b","a"], [], ["a","b"]].enumerated() {
        let resultado = Comparador.comparar(criterio: .rss, referencia: nil, anteriores: anteriores,
            leitura: .init(conta: "u", facetas: [.principal: .completa], campos: .rss(.init(itens: itens))),
            geracaoNova: indice == 0, inicioDaEspera: nil, esperaPelosChecks: 900, agora: .distantPast)
        #expect(resultado.abriu.count == (indice == 1 ? 1 : 0))
        anteriores = resultado.condicoes
    }
}
