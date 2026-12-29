import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct IndiceDeAssuntosTests {
    private func dataHora(_ data: Date, fuso: TimeZone) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let c = calendario.dateComponents([.day, .month, .hour, .minute], from: data)
        return String(format: "%02d/%02d %02d:%02d", c.day ?? 0, c.month ?? 0, c.hour ?? 0, c.minute ?? 0)
    }

    /// Property 6: O Índice de assuntos tem a forma e os limites combinados (Req 6.4, 6.5, 6.6, 6.8).
    @Test func oIndiceDeAssuntosTemAFormaEOsLimitesCombinados() throws {
        try verificarPropriedade("Property 6: forma e limites do índice de assuntos", iteracoes: 120) { g in
            let chats = g.assuntos(quantidade: 0...15, mensagensPorAssunto: 0...10)
            let fuso = g.fusoVariado()
            let fora = (!chats.isEmpty && g.logico(chance: 0.8)) ? g.escolher(chats).id : g.uuidDaSemente()

            let (texto, codigos) = Instrucoes.indice(chats, fora: fora, fuso: fuso)
            let esperados = chats
                .filter { $0.id != fora && !$0.mensagens.isEmpty }
                .sorted { ($0.atualizado, $0.id.uuidString) > ($1.atualizado, $1.id.uuidString) }

            if esperados.isEmpty {
                #expect(texto.isEmpty, "semente \(g.semente)")
                #expect(codigos.isEmpty, "semente \(g.semente)")
                return
            }

            // Um só `<assuntos>` e um só `</assuntos>`.
            #expect(texto.components(separatedBy: "<assuntos>").count == 2, "semente \(g.semente)")
            #expect(texto.components(separatedBy: "</assuntos>").count == 2, "semente \(g.semente)")

            let inicio = try #require(texto.range(of: "<assuntos>\n"), "semente \(g.semente)")
            let fim = try #require(texto.range(of: "\n</assuntos>"), "semente \(g.semente)")
            let interior = String(texto[inicio.upperBound..<fim.lowerBound])
            let linhas = interior.components(separatedBy: "\n")

            // Até 10 linhas e até 1.500 caracteres juntos.
            #expect(linhas.count >= 1 && linhas.count <= 10, "semente \(g.semente)")
            #expect(interior.count <= 1_500, "semente \(g.semente)")
            #expect(codigos.count == linhas.count, "semente \(g.semente)")

            // Prefixo dos outros Assuntos ordenados pela mensagem mais nova.
            for (indice, linha) in linhas.enumerated() {
                let chat = esperados[indice]
                let codigo = "A\(indice + 1)"
                #expect(codigos[codigo] == chat.id, "semente \(g.semente)")
                #expect(chat.id != fora && !chat.mensagens.isEmpty, "semente \(g.semente)")

                let quando = dataHora(chat.atualizado, fuso: fuso)
                let prefixo = "[\(codigo)] \(quando) · \(chat.origem.rotulo) · "
                #expect(linha.hasPrefix(prefixo), "semente \(g.semente): linha=\(linha) esperado=\(prefixo)")

                let cauda = String(linha.dropFirst(prefixo.count))
                if chat.marcado {
                    #expect(cauda == "(marcado)", "semente \(g.semente)")
                } else {
                    #expect(cauda == Instrucoes.limpo(chat.titulo), "semente \(g.semente)")
                }
            }

            // Também confere a parada por limite de caracteres quando o teto é apertado.
            let tetoCurto = g.inteiro(em: 90...300)
            let (textoCurto, codigosCurtos) = Instrucoes.indice(chats, fora: fora, fuso: fuso, maximoCaracteres: tetoCurto)
            if !textoCurto.isEmpty {
                let iniC = try #require(textoCurto.range(of: "<assuntos>\n"))
                let fimC = try #require(textoCurto.range(of: "\n</assuntos>"))
                let mioloC = String(textoCurto[iniC.upperBound..<fimC.lowerBound])
                #expect(mioloC.count <= tetoCurto, "semente \(g.semente)")
                let linhasC = mioloC.components(separatedBy: "\n")
                #expect(linhasC.count == codigosCurtos.count && linhasC.count <= linhas.count, "semente \(g.semente)")
                #expect(linhasC == Array(linhas.prefix(linhasC.count)), "semente \(g.semente)")
            }
        }
    }
}
