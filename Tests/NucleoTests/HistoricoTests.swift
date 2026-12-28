import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct HistoricoTests {
    /// Property 6: Desfazer um registro sobre o documento resultante devolve o texto byte a byte igual ao original (Req 6.3, 9.5).
    @Test func desfazerEAVoltaExata() {
        verificarPropriedade("Property 6: Desfazer é a volta exata", iteracoes: 120) { g in
            let original = g.documentoMarkdown(comComentarios: true, comContinuacao: true, comSecoesVazias: true, comParagrafos: true)
            let mudancas = g.mudancasValidas(para: original, quantidade: 1...6)
            let (alterado, resultados) = original.comAplicadas(mudancas)
            var revertido = alterado
            let desfeito = revertido.reverter(resultados)

            #expect(revertido.texto == original.texto, "semente \(g.semente)\noriginal:\n\(original.texto)\nrevertido:\n\(revertido.texto)")
            #expect(desfeito.revertidos == resultados.count && desfeito.mantidos == 0, "semente \(g.semente)")
        }
    }

    @Test func desfazerMantemTopicosEditadosDepoisEContaQuantosFicaram() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let historico = HistoricoFalso()
        let caderno = Caderno(arquivo: arquivo, historico: historico)

        _ = try await caderno.aplicar([
            .acrescentar(secao: "Gostos", texto: "Café sem açúcar"),
            .acrescentar(secao: "Rotina", texto: "Acorda às 6h"),
        ], de: .consolidador)
        let registro = try #require(await caderno.registrosRecentes().first)

        // A pessoa editou "Café sem açúcar" depois na janela.
        let editado = arquivo.documento.texto.replacingOccurrences(of: "Café sem açúcar", with: "Café bem forte")
        _ = try await caderno.salvarTexto(editado)

        let resultado = try await caderno.desfazer(registro: registro)
        #expect(resultado == DocumentoMarkdown.ResultadoDoDesfazer(revertidos: 1, mantidos: 1))
        #expect(arquivo.documento.topicos(da: "Gostos").map(\.texto) == ["Café bem forte"])
        #expect(arquivo.documento.topicos(da: "Rotina").isEmpty)
    }
}
