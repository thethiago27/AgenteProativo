import Foundation
import Testing
@testable import Dominio

@Test func escopoEfetivo() {
    verificarPropriedade("13. Interseção") { g in
        let repos = [Repositorio("a/b")!, Repositorio("c/d")!]
        func conjunto() -> PermissoesEfetivas {
            .init(ferramentas: Set(FerramentaDeLeitura.allCases.filter { _ in g.logico() }),
                  projetos: Set(repos.filter { _ in g.logico() }))
        }
        let a = conjunto(), b = conjunto(), c = conjunto(), d = conjunto()
        let escopo = PermissoesEfetivas.interseccao(perfil: a, pedido: b, modelo: c, autorizadas: d)
        let ferramentas = Set(FerramentaDeLeitura.allCases.filter { f in [a,b,c,d].allSatisfy { $0.ferramentas.contains(f) } })
        let projetos = Set(repos.filter { r in [a,b,c,d].allSatisfy { $0.projetos.contains(r) } })
        #expect(escopo.ferramentas == ferramentas)
        #expect(escopo.projetos == projetos)
        #expect(escopo.vazio == (ferramentas.isEmpty || (!b.projetos.isEmpty && projetos.isEmpty)))
    }
}
