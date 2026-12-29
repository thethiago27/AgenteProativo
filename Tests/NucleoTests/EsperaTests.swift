import Foundation
import Testing
@testable import Dominio

@Test func esperaProgressiva() {
    verificarPropriedade("7. Espera") { g in
        let agora = Date(timeIntervalSince1970: 0)
        let base = Double(g.inteiro(em: 1...900))
        var ultima = agora
        for erros in 1...30 {
            let proxima = EsperaDoAcompanhamento.proxima(errosSeguidos: erros, base: base, esperaDaFonte: nil, agora: agora)
            #expect(proxima >= ultima && proxima > agora)
            #expect(proxima.timeIntervalSince(agora) <= 21600)
            ultima = proxima
        }
        #expect(EsperaDoAcompanhamento.proxima(errosSeguidos: 3, base: base, esperaDaFonte: .distantFuture, agora: agora) == .distantFuture)
    }
}

@Test func limitesDoMonitor() {
    for (valor, erros, analises, minutos) in [(-1,1,0,5), (7,7,7,7), (100,10,50,60)] {
        let limites = LimitesDoAcompanhamento(errosSeguidos: valor, analises: valor, esperaPelosChecksEmMinutos: valor)
        #expect(limites.errosSeguidos == erros)
        #expect(limites.analises == analises)
        #expect(limites.esperaPelosChecksEmMinutos == minutos)
    }
}
