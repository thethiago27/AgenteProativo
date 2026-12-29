import Foundation
import Testing
@testable import Dominio

struct HipotesesDesfazerTests {
    /// Property 8: desfazer o registro volta exatamente ao que era.
    @Test func propriedade8DesfazerORegistroVoltaExatamenteAoQueEra() {
        var mudancas: Set<Int> = []
        verificarPropriedade("Property 8: desfazer o registro volta exatamente ao que era") { g in
            var (hipoteses, agora) = g.cadernoDeHipoteses()
            let semente: Comment = "semente \(g.semente)"
            let antes = hipoteses

            guard case .nova(let nova) = try? hipoteses.registrar(
                texto: "registrada só neste teste \(g.semente)", comoConfirmar: "", projeto: nil, pessoas: [], pessoal: false,
                procedencia: g.procedenciaDoAcervo(), em: agora
            ) else {
                // Só o teto de abertas impede um texto novo.
                #expect(antes.itens.count { $0.situacao == .aberta } >= Hipoteses.maximoDeAbertas, semente)
                return
            }
            var semMudanca = hipoteses
            let desfeita = semMudanca.desfazer(nova)
            #expect(desfeita, semente)
            #expect(semMudanca.itens == antes.itens, semente)
            #expect(semMudanca.proximoNumero == antes.proximoNumero + 1, semente)

            let mudanca = g.inteiro(em: 0...2)
            mudancas.insert(mudanca)
            switch mudanca {
            case 0:
                _ = try? hipoteses.concluir(nova.id, como: .confirmada, evidencias: [g.referenciaDeEvidencia()], em: agora)
            case 1:
                _ = try? hipoteses.concluir(nova.id, como: .descartada, evidencias: [], em: agora)
            default:
                _ = try? hipoteses.concluir(nova.id, como: .refutada, evidencias: [g.referenciaDeEvidencia()], em: agora)
                _ = try? hipoteses.reabrir(nova.id)
                // Reaberta sem Evidência nenhuma, ela voltaria a ser igual à registrada.
                #expect(hipoteses.itens.last?.evidencias.isEmpty == false, semente)
            }
            let mudado = hipoteses
            let desfezDepoisDeMudar = hipoteses.desfazer(nova)
            #expect(!desfezDepoisDeMudar, semente)
            #expect(hipoteses == mudado, semente)
        }
        #expect(mudancas == [0, 1, 2])
    }
}
