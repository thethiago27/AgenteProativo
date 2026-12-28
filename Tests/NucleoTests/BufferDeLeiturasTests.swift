import Foundation
import Testing
@testable import Dominio

@Suite struct BufferDeLeiturasTests {
    /// Property 8: O buffer guarda no máximo 30.000 caracteres e sempre o maior sufixo (as mais novas) que cabe no teto (Req 7.5).
    @Test func bufferGuardaOSufixoMaisNovoNoTeto() {
        verificarPropriedade("Property 8: buffer de Leituras", iteracoes: 120) { g in
            let sequencia = g.leituras(quantidade: 1...25)
            var buffer = BufferDeLeituras()
            for leitura in sequencia { buffer.adicionar(leitura) }

            #expect(buffer.totalDeCaracteres <= BufferDeLeituras.maximo, "semente \(g.semente)")

            // Calcula o maior sufixo da sequência cujo total cabe no teto.
            var esperado: [Leitura] = []
            var soma = 0
            for leitura in sequencia.reversed() {
                if soma + leitura.texto.count <= BufferDeLeituras.maximo {
                    esperado.insert(leitura, at: 0)
                    soma += leitura.texto.count
                } else {
                    break
                }
            }
            #expect(buffer.itens == esperado, "semente \(g.semente)")
        }
    }

    @Test func descartarRemoveSoAsLeiturasUsadas() {
        var buffer = BufferDeLeituras()
        let a = Leitura(fonte: "e-mail", texto: "um", quando: .now)
        let b = Leitura(fonte: "agenda", texto: "dois", quando: .now)
        let c = Leitura(fonte: "página", texto: "três", quando: .now)
        buffer.adicionar(a)
        buffer.adicionar(b)
        let usadas = buffer.itens
        // Chegou outra leitura enquanto a Passada rodava.
        buffer.adicionar(c)
        buffer.descartar(usadas)
        #expect(buffer.itens == [c])
    }
}
