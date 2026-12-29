import Foundation
import Testing
@testable import Dominio

@Test func alvoDoPR() throws {
    let repo = try #require(Repositorio("org/r"))
    for entrada in ["org/r#42", "https://github.com/org/r/pull/42"] {
        #expect(AlvoDeAcompanhamento(pr: entrada) == .pr(repo, numero: 42))
    }
    for entrada in ["org/r#0", "org/r#-1", "../r#1", "org/r#2#3", "https://github.com.evil/org/r/pull/1", "https://github.com/org/r/issues/42"] {
        #expect(AlvoDeAcompanhamento(pr: entrada) == nil)
    }
}

@Test func alvosPessoaisEDescricoes() throws {
    let repo = try #require(Repositorio("exemplo/app"))
    let publicos: [AlvoDeAcompanhamento] = [
        .pr(repo, numero: 12),
        .release(repo),
        .rss(url: "https://exemplo.org/feed"),
        .pagina(url: "https://exemplo.org/docs", titulo: "Guia"),
        .preco(url: "https://loja.exemplo.org", produto: "Monitor", variante: nil, moeda: "BRL", limiteEmCentavos: 200_000),
    ]
    let pessoais: [AlvoDeAcompanhamento] = [
        .email(conta: "eu@exemplo.com", conversa: "c1", participante: "ana@exemplo.com"),
        .reuniao(calendario: "Trabalho", evento: "e1", ocorrencia: Date(timeIntervalSince1970: 1_800_000_000)),
    ]
    for alvo in publicos {
        #expect(!alvo.pessoal)
        #expect(!alvo.descricao.isEmpty)
    }
    for alvo in pessoais {
        #expect(alvo.pessoal)
        #expect(!alvo.descricao.isEmpty)
    }
}

@Test func leituraExigeFacetasExatas() {
    let fatos = FatosDaLeitura.rss(.init(itens: ["b", "a", "a"]))
    for facetas: [Faceta: EstadoDaFaceta] in [[:], [.principal: .incompleta(motivo: "erro")], [.principal: .completa, .pr: .completa]] {
        #expect(!Acompanhamento.Leitura(conta: "u", facetas: facetas, campos: fatos).completa)
    }
    #expect(Acompanhamento.Leitura(conta: "u", facetas: [.principal: .completa], campos: fatos).completa)
    #expect(fatos == .rss(.init(itens: ["a", "b"])))
}

@Test func limitesDoAcompanhamentoNasFaixas() {
    let padrao = LimitesDoAcompanhamento()
    #expect(padrao.errosSeguidos == 3)
    #expect(padrao.analises == 10)
    #expect(padrao.esperaPelosChecksEmMinutos == 15)

    let abaixo = LimitesDoAcompanhamento(errosSeguidos: 0, analises: -5, esperaPelosChecksEmMinutos: 1)
    #expect(abaixo.errosSeguidos == 1)
    #expect(abaixo.analises == 0)
    #expect(abaixo.esperaPelosChecksEmMinutos == 5)

    let acima = LimitesDoAcompanhamento(errosSeguidos: 99, analises: 99, esperaPelosChecksEmMinutos: 999)
    #expect(acima.errosSeguidos == 10)
    #expect(acima.analises == 50)
    #expect(acima.esperaPelosChecksEmMinutos == 60)
}
