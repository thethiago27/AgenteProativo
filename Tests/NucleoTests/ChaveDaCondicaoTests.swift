import Foundation
import Testing
@testable import Dominio

@Test func chaveDaCondicaoEstavelSobPermutacaoETentativas() {
    verificarPropriedade("2. Chave estável") { g in
        let (fatos, tentativas, interacoes) = g.fatosDoPR(situacao: .aberto)
        let tentativasAlteradas = tentativas.map { t in
            TentativaDoPR(commit: t.commit, execucao: t.execucao + 10_000, tentativa: t.tentativa + 5, check: t.check)
        }.shuffled(using: &g.rng)
        let outro = FatosDoPR(
            repo: fatos.repo, numero: fatos.numero, commit: fatos.commit, autor: fatos.autor,
            situacao: fatos.situacao, rascunho: fatos.rascunho, conflito: fatos.conflito,
            atrasado: fatos.atrasado, workflowAtivo: fatos.workflowAtivo,
            tentativas: tentativasAlteradas, interacoes: interacoes.shuffled(using: &g.rng)
        )
        let chaves1 = Set(Comparador.pr(fatos, conta: "octocat", aguardando: false).ativas.keys)
        let chaves2 = Set(Comparador.pr(outro, conta: "octocat", aguardando: false).ativas.keys)
        #expect(chaves1 == chaves2)
    }
}

@Test func matrizParecidaGeraChavesDiferentesEMesmaIdentidadeGeraUmaChave() {
    verificarPropriedade("2. Variantes de matriz") { g in
        let repo = Repositorio("exemplo/app")!
        let t1 = Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "test (macos-15, swift 6.0)")
        let t2 = Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "test (macos-15, swift 6.2)")
        let exec1 = g.inteiro(em: 1...500)
        let exec2 = exec1 + g.inteiro(em: 1...500)
        let tentativas = [
            TentativaDoPR(commit: "sha1", execucao: exec1, tentativa: 1, check: .init(trabalho: t1, estado: .falha)),
            TentativaDoPR(commit: "sha1", execucao: exec2, tentativa: 2, check: .init(trabalho: t1, estado: .falha)),
            TentativaDoPR(commit: "sha1", execucao: exec1, tentativa: 1, check: .init(trabalho: t2, estado: .falha)),
        ].shuffled(using: &g.rng)

        let fatos = FatosDoPR(
            repo: repo, numero: 10, commit: "sha1", autor: "autor", situacao: .aberto,
            rascunho: false, conflito: false, atrasado: false, workflowAtivo: true,
            tentativas: tentativas, interacoes: []
        )
        let avaliacao = Comparador.pr(fatos, conta: "octocat", aguardando: false)
        // Mesma identidade com 2 tentativas -> 1 chave; variante diferente -> 2a chave.
        #expect(avaliacao.ativas.count == 2)
    }
}
