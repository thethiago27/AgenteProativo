import Foundation
import Testing
@testable import Dominio

@Test func combinarCriterios() {
    verificarPropriedade("12. Vereditos") { g in
        let itens = (0..<g.inteiro(em: 0...6)).map { _ in g.escolher(VereditoDaEtapa.allCases) }
        let esperado: VereditoDaEtapa = itens.contains(.reprovado) ? .reprovado :
            itens.contains(.pendente) ? .pendente : itens.isEmpty || itens.contains(.semEvidencia) ? .semEvidencia : .aprovado
        #expect(Vereditos.combinar(itens) == esperado)
    }
}
