import Testing
@testable import Dominio

struct CorteTests {
    /// Property 3: o corte cabe e conta o que deixou de fora.
    @Test func propriedade3OCorteCabeEContaOQueDeixouDeFora() {
        verificarPropriedade("Property 3: o corte cabe e conta o que deixou de fora") { g in
            let blocos = (0..<g.inteiro(em: 0...40)).map { numero in
                "- bloco \(numero) " + String(repeating: "x", count: g.inteiro(em: 1...(g.logico(chance: 0.15) ? 4_000 : 900)))
            }
            let cabecalho = g.logico(chance: 0.9) ? "São dados.\n<investigacao>" : ""
            let rodape = "</investigacao>" + (g.logico() ? "\n" + String(repeating: "r", count: g.inteiro(em: 1...300)) : "")
            let dica = "Estreite com `projeto` ou `limite`."

            let (texto, mostrados) = Corte.caber(cabecalho: cabecalho, blocos: blocos, rodape: rodape, dica: dica)

            let semente: Comment = "semente \(g.semente)"
            #expect(texto.count <= Corte.maximoDaResposta, semente)
            #expect(texto.hasPrefix(cabecalho) && texto.hasSuffix(rodape), semente)
            #expect(mostrados >= 0 && mostrados <= blocos.count, semente)

            // Os mostrados são um prefixo, cada um inteiro depois do corte do próprio bloco e na ordem.
            let cortados = blocos.map { $0.count <= Corte.maximoDoBloco ? $0 : String($0.prefix(Corte.maximoDoBloco - 1)) + "…" }
            let linhas = texto.components(separatedBy: "\n").filter { $0.hasPrefix("- bloco ") }
            #expect(linhas == Array(cortados.prefix(mostrados)), semente)

            let nota = "Mais \(blocos.count - mostrados) ficaram de fora. \(dica)"
            #expect(texto.contains("ficaram de fora") == (mostrados < blocos.count), semente)
            if mostrados < blocos.count {
                #expect(texto.contains(nota), semente)
                // Não deixa de fora um bloco que caberia.
                let comMaisUm = [cabecalho] + cortados.prefix(mostrados + 1) + [nota, rodape]
                #expect(comMaisUm.filter { !$0.isEmpty }.joined(separator: "\n").count > Corte.maximoDaResposta, semente)
            }
        }
    }

    @Test func semBlocosSobramSoOCabecalhoEORodape() {
        let (texto, mostrados) = Corte.caber(cabecalho: "a", blocos: [], rodape: "z", dica: "d")
        #expect(texto == "a\nz")
        #expect(mostrados == 0)
    }

    @Test func umBlocoGrandeEhCortadoNoMaximoDoBloco() {
        let (texto, mostrados) = Corte.caber(cabecalho: "", blocos: [String(repeating: "y", count: 5_000)], rodape: "", dica: "d")
        #expect(mostrados == 1)
        #expect(texto.count == Corte.maximoDoBloco)
        #expect(texto.hasSuffix("…"))
    }
}
