import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct IndiceMarcadoTests {
    /// Property 7: Nenhum título de Assunto marcado entra no Índice (Req 6.7).
    @Test func nenhumTituloDeAssuntoMarcadoEntraNoIndice() throws {
        try verificarPropriedade("Property 7: títulos de assuntos marcados fora do índice", iteracoes: 120) { g in
            let chats = g.assuntos(quantidade: 2...12, mensagensPorAssunto: 1...8)
            let fuso = g.fusoVariado()
            let fora = g.escolher(chats).id

            let (texto, codigos) = Instrucoes.indice(chats, fora: fora, fuso: fuso)
            let porID = Dictionary(uniqueKeysWithValues: chats.map { ($0.id, $0) })

            for chat in chats where chat.marcado {
                let limpo = Instrucoes.limpo(chat.titulo)
                if !chat.titulo.isEmpty {
                    #expect(!texto.contains(chat.titulo), "semente \(g.semente): vazou título \(chat.titulo)")
                }
                if !limpo.isEmpty {
                    #expect(!texto.contains(limpo), "semente \(g.semente): vazou título limpo \(limpo)")
                }
            }

            guard !texto.isEmpty else { return }
            let inicio = try #require(texto.range(of: "<assuntos>\n"))
            let fim = try #require(texto.range(of: "\n</assuntos>"))
            let linhas = String(texto[inicio.upperBound..<fim.lowerBound]).components(separatedBy: "\n")

            for (indice, linha) in linhas.enumerated() {
                let codigo = "A\(indice + 1)"
                let id = try #require(codigos[codigo])
                let chat = try #require(porID[id])
                if chat.marcado {
                    #expect(linha.hasSuffix(" · (marcado)"), "semente \(g.semente): linha de marcado=\(linha)")
                }
            }
        }
    }
}
