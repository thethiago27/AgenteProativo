import Foundation
import Testing
@testable import Dominio

struct HipotesesJSONTests {
    /// Property 9: hipoteses.json vai e volta igual.
    @Test func propriedade9HipotesesJSONVaiEVoltaIgual() {
        var comConcluida = 0
        verificarPropriedade("Property 9: hipoteses.json vai e volta igual") { g in
            let (hipoteses, _) = g.cadernoDeHipoteses()
            if hipoteses.itens.contains(where: { $0.situacao != .aberta && !$0.evidencias.isEmpty }) { comConcluida += 1 }
            let codificador = JSONEncoder()
            codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
            let lido = try? JSONDecoder().decode(Hipoteses.self, from: codificador.encode(hipoteses))
            #expect(lido == hipoteses, "semente \(g.semente)")
            #expect(lido?.proximoNumero == hipoteses.proximoNumero, "semente \(g.semente)")
        }
        #expect(comConcluida > 10)
    }
}
