import Dominio
import Foundation
import Testing

@Suite("Linha JSON da Trilha")
struct LinhaDaTrilhaTests {
    @Test("Property 4: a linha vai e volta igual")
    func linhaVaiEVoltaIgual() {
        let fusos = [
            TimeZone(secondsFromGMT: 0)!,
            TimeZone(secondsFromGMT: -4 * 3600)!,
            TimeZone(secondsFromGMT: -3 * 3600)!,
            TimeZone(secondsFromGMT: 9 * 3600)!,
            TimeZone(secondsFromGMT: 5 * 3600 + 1800)!,
        ]

        verificarPropriedade("a linha vai e volta igual", iteracoes: 150) { g in
            let bruto = g.passoDaTrilha()
            let limpo = LimpezaDaTrilha.preparar(bruto)
            let bytes = LinhaDaTrilha.codificar(limpo)

            // Termina com um único \n e não tem outro
            #expect(bytes.last == 0x0A)
            let semFinal = bytes.dropLast()
            #expect(!semFinal.contains(0x0A))

            // Vai e volta igual
            let decodificado = LinhaDaTrilha.decodificar(bytes)
            #expect(decodificado == limpo)

            // Codificar de novo dá os mesmos bytes (chaves em ordem)
            if let decodificado {
                let recodificado = LinhaDaTrilha.codificar(decodificado)
                #expect(recodificado == bytes)
            }

            // Dia no fuso dado
            let fuso = g.escolher(fusos)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = fuso
            let comp = cal.dateComponents([.year, .month, .day], from: limpo.quando)
            let esperado = String(format: "%04d-%02d-%02d", comp.year!, comp.month!, comp.day!)
            #expect(LinhaDaTrilha.dia(de: limpo.quando, fuso: fuso) == esperado)
        }
    }

    @Test("Decodificar ignora linhas vazias, incompletas e JSON inválido; codificar omite vazios")
    func bordasDeLinha() {
        #expect(LinhaDaTrilha.decodificar(Data()) == nil)
        #expect(LinhaDaTrilha.decodificar(Data("\n".utf8)) == nil)
        #expect(LinhaDaTrilha.decodificar(Data("{\"id\":".utf8)) == nil)
        #expect(LinhaDaTrilha.decodificar(Data("{\"outro\":1}\n".utf8)) == nil)

        let simples = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "App abriu")
        let texto = String(decoding: LinhaDaTrilha.codificar(simples), as: UTF8.self)
        #expect(texto.contains("\"categoria\":\"app\""))
        #expect(!texto.contains("\"campos\""))
        #expect(!texto.contains("\"conteudo\""))
        #expect(!texto.contains("\"cortados\""))
        #expect(!texto.contains("\"duracao\""))

        let assunto = UUID()
        let comAssunto = PassoDaTrilha(
            tipo: .mensagem,
            rastro: Rastro(origem: .conversa, conversa: assunto),
            descricao: "oi"
        )
        let linhaAssunto = LinhaDaTrilha.codificar(comAssunto)
        #expect(LinhaDaTrilha.temAssunto(assunto, em: linhaAssunto))
        #expect(!LinhaDaTrilha.temAssunto(UUID(), em: linhaAssunto))
        // UUID só no texto da descrição não conta como assunto do rastro
        let soNaDescricao = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "falou de \(assunto.uuidString)")
        #expect(!LinhaDaTrilha.temAssunto(assunto, em: LinhaDaTrilha.codificar(soNaDescricao)))
    }
}
