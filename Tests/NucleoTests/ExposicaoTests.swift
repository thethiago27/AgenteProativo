import Foundation
import Testing
@testable import Dominio

@Test func exposicoesDistintas() {
    verificarPropriedade("10. Deduplicação") { g in
        let id = IdentidadeDaLicao(id: UUID(), revisao: g.inteiro(em: 1...100))
        let turno = UUID()
        let entradas = (0..<15).map { _ in
            Exposicao(identidade: id, projeto: Repositorio("org/r")!, sinal: g.escolher(Sinal.allCases),
                      canal: .tarefa, turno: turno, motivo: "teste", data: .distantPast, registro: nil, situacao: nil)
        }
        let dedup = Exposicao.unicas(entradas)
        #expect(dedup.count == Set(entradas.map(\.sinal)).count)

        // Revisão diferente ou turno diferente não colidem.
        let outraRevisao = Exposicao(
            identidade: IdentidadeDaLicao(id: id.id, revisao: id.revisao + 1),
            projeto: Repositorio("org/r")!, sinal: .inclusao, canal: .tarefa,
            turno: turno, motivo: "nova revisão", data: .distantPast, registro: nil, situacao: nil
        )
        let outroTurno = Exposicao(
            identidade: id, projeto: Repositorio("org/r")!, sinal: .inclusao, canal: .tarefa,
            turno: UUID(), motivo: "outro turno", data: .distantPast, registro: nil, situacao: nil
        )
        let combinadas = Exposicao.unicas(dedup + [outraRevisao, outroTurno])
        #expect(combinadas.count == dedup.count + 2)
    }
}
