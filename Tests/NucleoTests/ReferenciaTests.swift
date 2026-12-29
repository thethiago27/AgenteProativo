import Foundation
import Testing
@testable import Dominio

func leituraPR(_ fatos: FatosDoPR, conta: String = "u") -> Acompanhamento.Leitura {
    .init(conta: conta, facetas: [.pr: .completa, .checks: .completa, .comentarios: .completa, .revisoes: .completa],
          campos: .pr(fatos))
}

@Test func referenciaSoComLeituraCompleta() throws {
    try verificarPropriedade("5. Referência") { g in
        let inicio = Date(timeIntervalSince1970: Double(g.inteiro(em: 1...999)))
        var monitor = Acompanhamento(conta: "u", alvo: .pr(Repositorio("org/r")!, numero: 1), criterio: .prontoParaRevisao)
        let geracao = monitor.geracao
        monitor.aplicar(leitura: leituraPR(prDeTeste("a")), geracaoAtual: geracao, agora: inicio)
        let referencia = monitor.referencia
        #expect(referencia != nil)

        // Geração diferente, mapa de facetas vazio, faceta omitida, faceta incompleta, fonte errada e PR diferente preservam a referência.
        monitor.aplicar(leitura: leituraPR(prDeTeste("b")), geracaoAtual: UUID(), agora: inicio)
        monitor.aplicar(leitura: .init(conta: "u", facetas: [:], campos: .pr(prDeTeste("b"))), geracaoAtual: geracao, agora: inicio)
        monitor.aplicar(leitura: .init(conta: "u", facetas: [.pr: .completa, .revisoes: .completa, .comentarios: .completa], campos: .pr(prDeTeste("b"))), geracaoAtual: geracao, agora: inicio)
        monitor.aplicar(leitura: .init(conta: "u", facetas: [.pr: .completa, .checks: .incompleta(motivo: "erro"), .revisoes: .completa, .comentarios: .completa], campos: .pr(prDeTeste("b"))), geracaoAtual: geracao, agora: inicio)
        monitor.aplicar(leitura: .init(conta: "u", facetas: [.principal: .completa], campos: .rss(.init(itens: []))),
                        geracaoAtual: geracao, agora: inicio)
        let prOutroNumero = FatosDoPR(
            repo: Repositorio("org/r")!, numero: 99, commit: "b", autor: "autor", situacao: .aberto,
            rascunho: true, conflito: false, atrasado: false, workflowAtivo: true, tentativas: [], interacoes: []
        )
        monitor.aplicar(leitura: leituraPR(prOutroNumero), geracaoAtual: geracao, agora: inicio)
        #expect(monitor.referencia == referencia)

        // Troca de SHA no minuto 14 (840s) reinicia espera; sobrevive a reinício JSON; só vence 15 min depois (1740s).
        monitor.aplicar(leitura: leituraPR(prDeTeste("b")), geracaoAtual: geracao, agora: inicio.addingTimeInterval(840))
        monitor = try JSONDecoder().decode(Acompanhamento.self, from: JSONEncoder().encode(monitor))
        monitor.aplicar(leitura: leituraPR(prDeTeste("b")), geracaoAtual: geracao, agora: inicio.addingTimeInterval(900))
        #expect(monitor.entregas.isEmpty)
        monitor.aplicar(leitura: leituraPR(prDeTeste("b")), geracaoAtual: geracao, agora: inicio.addingTimeInterval(1740))
        #expect(monitor.entregas.count == 1)

        // Nova geração nasce sem entrega para bloqueios preexistentes.
        monitor.iniciarNovaGeracao(conta: "outra")
        #expect(monitor.referencia == nil)
        let comFalha = TentativaDoPR(commit: "c", execucao: 1, tentativa: 1, check: .init(trabalho: .init(arquivo: "ci.yml", evento: "push", nome: "test"), estado: .falha))
        let resNova = monitor.aplicar(leitura: leituraPR(prDeTeste("c", [comFalha]), conta: "outra"), geracaoAtual: monitor.geracao, agora: inicio.addingTimeInterval(2000))
        #expect(resNova.entrega == nil)
        #expect(monitor.referencia != nil)
        #expect(monitor.condicoesAbertas.count == 1)
    }
}
