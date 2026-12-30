import Dominio
import Foundation
import Testing

@Suite("Limpeza de segredos da Trilha")
struct LimpezaSegredosTests {
    @Test("Property 2: nenhum segredo de formato conhecido chega ao arquivo")
    func nenhumSegredoChegaAoArquivo() {
        verificarPropriedade("nenhum segredo de formato conhecido chega ao arquivo", iteracoes: 100) { g in
            let tipo: TipoDePasso = g.logico(chance: 0.2) ? .protocolo : g.escolher(TipoDePasso.allCases)
            let desc = g.textoComSegredos(tamanhoAlvo: g.inteiro(em: 20...400), incluirPEMCortada: g.logico(chance: 0.3))
            let campo = g.textoComSegredos(tamanhoAlvo: g.inteiro(em: 20...2_500), incluirPEMCortada: g.logico(chance: 0.3))
            let cont = g.textoComSegredos(tamanhoAlvo: g.inteiro(em: 20...3_000), incluirPEMCortada: g.logico(chance: 0.4))

            let passo = PassoDaTrilha(
                tipo: tipo,
                rastro: .app,
                descricao: desc.texto,
                campos: ["c": campo.texto],
                conteudo: ["corpo": cont.texto]
            )
            let limpo = LimpezaDaTrilha.preparar(passo)
            let todosProibidos = desc.segredos + campo.segredos + cont.segredos

            for segredo in todosProibidos {
                #expect(!limpo.descricao.contains(segredo), "Segredo vazou na descrição: \(segredo)")
                for (_, v) in limpo.campos {
                    #expect(!v.contains(segredo), "Segredo vazou em campo: \(segredo)")
                }
                for (_, v) in limpo.conteudo {
                    #expect(!v.contains(segredo), "Segredo vazou no conteúdo: \(segredo)")
                }
            }
        }
    }

    @Test("Property 2 (bordas): segredos perto de 100.000, de 4x o limite e PEM cortada")
    func segredosPertoDosLimites() {
        var g = Gerador(semente: 0xBEEF_1234)
        let limite = PassoDaTrilha.maximoDoTexto

        // Segredo cruzando o limite de 100.000
        let token1 = "ghp_" + g.cadeiaAleatoria(tamanho: 30)
        let textoNaBorda = String(repeating: "a", count: limite - 11) + " " + token1 + " fim"
        let passo1 = PassoDaTrilha(tipo: .texto, descricao: "borda", conteudo: ["t": textoNaBorda])
        let limpo1 = LimpezaDaTrilha.preparar(passo1)
        #expect(!limpo1.conteudo["t"]!.contains(token1))
        #expect(!limpo1.conteudo["t"]!.contains(String(token1.prefix(15))))

        // Segredo perto de 4x o limite
        let token2 = "sk-" + g.cadeiaAleatoria(tamanho: 30)
        let textoEm4x = String(repeating: "b", count: 4 * limite - 16) + " " + token2 + " extra"
        let passo2 = PassoDaTrilha(tipo: .texto, descricao: "4x", conteudo: ["t": textoEm4x])
        let limpo2 = LimpezaDaTrilha.preparar(passo2)
        #expect(!limpo2.conteudo["t"]!.contains(token2))

        // PEM cortada no meio na borda de 4x o limite
        let mioloPem = "MIIECortadaBorda" + g.cadeiaAleatoria(tamanho: 40)
        let textoPem = String(repeating: "c", count: limite - 40) + "\n-----BEGIN PRIVATE KEY-----\n" + mioloPem
        let passo3 = PassoDaTrilha(tipo: .texto, descricao: "pem", conteudo: ["t": textoPem])
        let limpo3 = LimpezaDaTrilha.preparar(passo3)
        #expect(!limpo3.conteudo["t"]!.contains(mioloPem))
        #expect(limpo3.conteudo["t"]!.contains(Segredos.marca))

        // Protocolo (limite 1.000.000) com segredo no meio
        let tokenProto = "AIza" + g.cadeiaAleatoria(tamanho: 32)
        let passo4 = PassoDaTrilha(
            tipo: .protocolo,
            descricao: "proto",
            conteudo: ["linha": String(repeating: "x", count: 105_000) + " " + tokenProto + " fim"]
        )
        let limpo4 = LimpezaDaTrilha.preparar(passo4)
        #expect(!limpo4.conteudo["linha"]!.contains(tokenProto))
        #expect(limpo4.conteudo["linha"]!.contains(Segredos.marca))
    }
}
