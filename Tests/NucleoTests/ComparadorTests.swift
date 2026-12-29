import Foundation
import Testing
@testable import Dominio

@Test func ocorrenciasPorChave() {
    verificarPropriedade("3. Ciclo das condições") { g in
        var estado = [Condicao]()
        let chave = ChaveDaCondicao(["u", "a|b"])
        #expect(chave != ChaveDaCondicao(["u|a", "b"]))
        var numero = 0, aberta = false
        for passo in 0..<25 {
            let ativa = g.logico()
            var fatos = Comparador.Avaliacao()
            if ativa { fatos.incluir(chave, .bloqueio) }
            fatos.incluir(.init(["item"]), .novidade)
            let inicial = passo == 0
            let resultado = Comparador.reconciliar(fatos, anteriores: estado, inicial: inicial)
            if ativa && !aberta { numero += 1 }
            #expect(resultado.abriu.count == (ativa && !aberta && !inicial ? 1 : 0))
            #expect(resultado.resolveu.contains(chave) == (aberta && !ativa))
            estado = resultado.condicoes
            #expect((estado.first { $0.chave == chave }?.ocorrencia ?? 0) == numero)
            aberta = ativa
        }
    }
}

@Test func agregacaoFacetaIncompletaECemLeiturasSilenciosas() {
    verificarPropriedade("3. Agregação, faceta incompleta e silêncio") { g in
        let agora = Date(timeIntervalSince1970: 1_800_000_000)
        var monitor = Acompanhamento(
            conta: "octocat", alvo: .pr(Repositorio("exemplo/app")!, numero: 7), criterio: .prontoParaRevisao
        )
        let repo = Repositorio("exemplo/app")!
        let check1 = Trabalho(arquivo: "ci.yml", evento: "pull_request", nome: "build")
        let check2 = Trabalho(arquivo: "ci.yml", evento: "pull_request", nome: "test")

        // Referência inicial: pendente em andamento.
        let inicial = FatosDoPR(
            repo: repo, numero: 7, commit: "r1", autor: "autor", situacao: .aberto, rascunho: true,
            conflito: false, atrasado: false, workflowAtivo: true,
            tentativas: [
                .init(commit: "r1", execucao: 1, tentativa: 1, check: .init(trabalho: check1, estado: .emAndamento)),
                .init(commit: "r1", execucao: 1, tentativa: 1, check: .init(trabalho: check2, estado: .emAndamento)),
            ],
            interacoes: []
        )
        monitor.aplicar(leitura: leituraPR(inicial, conta: "octocat"), geracaoAtual: monitor.geracao, agora: agora)
        #expect(monitor.entregas.isEmpty)

        // Dois bloqueios abrem juntos: gera UMA única entrega agregada.
        let doisFalham = FatosDoPR(
            repo: repo, numero: 7, commit: "r1", autor: "autor", situacao: .aberto, rascunho: true,
            conflito: true, atrasado: false, workflowAtivo: true,
            tentativas: [
                .init(commit: "r1", execucao: 1, tentativa: 1, check: .init(trabalho: check1, estado: .falha)),
                .init(commit: "r1", execucao: 1, tentativa: 1, check: .init(trabalho: check2, estado: .falha)),
            ],
            interacoes: []
        )
        let app2 = monitor.aplicar(leitura: leituraPR(doisFalham, conta: "octocat"), geracaoAtual: monitor.geracao, agora: agora.addingTimeInterval(60))
        #expect(monitor.entregas.count == 1)
        #expect(app2.entrega?.ocorrencias.count == 3)

        // Faceta incompleta preserva todas as condições sem abrir nem resolver.
        let condicoesAntes = monitor.condicoes
        let incompleta = Acompanhamento.Leitura(
            conta: "octocat",
            facetas: [.pr: .completa, .checks: .incompleta(motivo: "502"), .revisoes: .completa, .comentarios: .completa],
            campos: .pr(inicial)
        )
        monitor.aplicar(leitura: incompleta, geracaoAtual: monitor.geracao, agora: agora.addingTimeInterval(120))
        #expect(monitor.condicoes == condicoesAntes)
        #expect(monitor.entregas.count == 1)

        // Repetições equivalentes seguem em silêncio.
        let repeticoes = g.inteiro(em: 5...15)
        for i in 0..<repeticoes {
            let res = monitor.aplicar(
                leitura: leituraPR(doisFalham, conta: "octocat"),
                geracaoAtual: monitor.geracao,
                agora: agora.addingTimeInterval(Double(180 + i * 60))
            )
            #expect(res.entrega == nil)
        }
        #expect(monitor.entregas.count == 1)
    }
}
