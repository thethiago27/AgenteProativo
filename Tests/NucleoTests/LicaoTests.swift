import Foundation
import Testing
@testable import Dominio

@Suite struct LicaoTests {
    /// Task 3.9 — Property 21: a Lição sai limpa ou não sai (Req 13.9).
    @Test func aLicaoSaiLimpaOuNaoSai() throws {
        try verificarPropriedade("Property 21: a Lição sai limpa ou não sai") { g in
            let (resumo, esperada) = g.resumoComOuSemLicao()
            let extraida = Licao.extrair(de: resumo)
            if esperada == nil {
                #expect(extraida == nil, "semente \(g.semente): extraiu de resumo sem lição: \(String(describing: extraida))")
            } else {
                let texto = try #require(extraida, "semente \(g.semente): não extraiu lição de:\n\(resumo)")
                #expect(!texto.isEmpty, "semente \(g.semente)")
                #expect(!texto.contains("\n") && !texto.contains("\r"), "semente \(g.semente)")
                #expect(texto.count <= Licao.maximo, "semente \(g.semente): tamanho \(texto.count)")
                #expect(!texto.contains("https://") && !texto.contains("http://"), "semente \(g.semente): vazou link \(texto)")
                #expect(Segredos.ocultar(texto) == texto, "semente \(g.semente): vazou segredo \(texto)")
            }
        }
    }

    @Test func operacionalSecaoEExcedentes() {
        #expect(Operacional.secao(para: .publicado) == "Funcionou")
        #expect(Operacional.secao(para: .semMudanca) == "Funcionou")
        #expect(Operacional.secao(para: .falhou) == "Falhou")
        #expect(Operacional.secao(para: .ignorado) == nil)
        #expect(Operacional.secao(para: .avisado) == nil)
        #expect(Operacional.secao(para: .desfeito) == nil)

        var doc = DocumentoMarkdown(ModeloInicial.projeto(Repositorio("acme/api")!))
        var fichas: [FichaDeTopico] = []
        let base = segundaAs13
        for i in 1...25 {
            let texto = "Lição \(i)"
            doc.aplicar(.acrescentar(secao: "Funcionou", texto: texto))
            // Coloca datas fora de ordem para confirmar que vale o registro, não a posição.
            let data = base.addingTimeInterval(TimeInterval((i % 2 == 0 ? i : 100 - i) * 60))
            fichas.append(FichaDeTopico(secao: "Funcionou", texto: texto, procedencia: Procedencia(origem: .agente(tarefa: UUID()), registrado: data)))
        }
        let fichario = Fichario(criadoEm: base, fichas: fichas)
        let excedentes = Operacional.excedentes(em: doc, fichario, secao: "Funcionou")
        #expect(excedentes.count == 5)
        let (depois, _) = doc.comAplicadas(excedentes)
        #expect(depois.topicos(da: "Funcionou").count == 20)
    }
}
