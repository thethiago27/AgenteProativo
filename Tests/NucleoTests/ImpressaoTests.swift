import Foundation
import Testing
@testable import Dominio

@Test func impressaoEstavelRSS() {
    verificarPropriedade("1. Normalização RSS") { g in
        let (itens, embaralhado) = g.feedRSS()
        let fatos = FatosDaLeitura.rss(.init(itens: itens))
        let outra = FatosDaLeitura.rss(.init(itens: embaralhado))
        let hash = Impressao.de(fatos, versao: 1)
        #expect(hash.count == 64)
        #expect(hash == Impressao.de(outra, versao: 1))
        #expect(hash != Impressao.de(fatos, versao: 2))
        #expect(hash != Impressao.de(.rss(.init(itens: itens + ["https://exemplo.org/post/novo-unico"])), versao: 1))
    }
}

@Test func impressaoEstavelPRIgnoraOrdemEVolateis() {
    verificarPropriedade("1. Normalização PR") { g in
        let (fatos, tentativas, interacoes) = g.fatosDoPR(situacao: .aberto)
        // Permuta coleções e troca IDs voláteis de tentativa/execução mantendo a ordem relativa das tentativas.
        let tentativasAlteradas = tentativas.map { t in
            TentativaDoPR(commit: t.commit, execucao: t.execucao + 50_000, tentativa: t.tentativa + 10, check: t.check)
        }.shuffled(using: &g.rng)
        let fatosEquivalentes = FatosDoPR(
            repo: fatos.repo, numero: fatos.numero, commit: fatos.commit, autor: fatos.autor,
            situacao: fatos.situacao, rascunho: fatos.rascunho, conflito: fatos.conflito,
            atrasado: fatos.atrasado, workflowAtivo: fatos.workflowAtivo,
            tentativas: tentativasAlteradas, interacoes: interacoes.shuffled(using: &g.rng)
        )
        #expect(Impressao.de(.pr(fatos), versao: 1) == Impressao.de(.pr(fatosEquivalentes), versao: 1))

        // Mudar um campo observado (atrasado ou commit) altera a impressão.
        let fatosDiferentes = FatosDoPR(
            repo: fatos.repo, numero: fatos.numero, commit: fatos.commit, autor: fatos.autor,
            situacao: fatos.situacao, rascunho: fatos.rascunho, conflito: fatos.conflito,
            atrasado: !fatos.atrasado, workflowAtivo: fatos.workflowAtivo,
            tentativas: tentativas, interacoes: interacoes
        )
        #expect(Impressao.de(.pr(fatos), versao: 1) != Impressao.de(.pr(fatosDiferentes), versao: 1))
    }
}
