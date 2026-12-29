import Foundation
import Testing
@testable import Dominio

/// Exemplo reproduzível da seção 4 do guia: sequência de 9 leituras de PR, da referência inicial ao encerramento.
@Test func sequenciaDasNoveLeiturasDePR() {
    let repo = Repositorio("exemplo/app")!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao)

    let build = Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "build")
    let testes = Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "testes")

    func leitura(_ sha: String, checks: [(Trabalho, EstadoDoCheck, Int, Int)], conflito: Bool? = false, checksIncompleta: Bool = false) -> Acompanhamento.Leitura {
        let tentativas = checks.map { TentativaDoPR(commit: sha, execucao: $2, tentativa: $3, check: .init(trabalho: $0, estado: $1)) }
        let fatos = FatosDoPR(
            repo: repo, numero: 42, commit: sha, autor: "autor", situacao: .aberto,
            rascunho: true, conflito: conflito, atrasado: false, workflowAtivo: true,
            tentativas: tentativas, interacoes: []
        )
        let facetas: [Faceta: EstadoDaFaceta] = [
            .pr: .completa,
            .checks: checksIncompleta ? .incompleta(motivo: "HTTP 503") : .completa,
            .revisoes: .completa,
            .comentarios: .completa,
        ]
        return Acompanhamento.Leitura(conta: "octocat", facetas: facetas, campos: .pr(fatos))
    }

    // 1. Build e testes pendentes -> criar referência, sem aviso.
    let r1 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .emAndamento, 1, 1), (testes, .emAndamento, 1, 1)]), geracaoAtual: monitor.geracao, agora: t0)
    #expect(r1.entrega == nil)
    #expect(monitor.referencia != nil)
    #expect(monitor.entregas.isEmpty)

    // 2. Testes falharam, build pendente -> abrir ocorrência 1 de testes e avisar.
    let r2 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .emAndamento, 1, 1), (testes, .falha, 1, 1)]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60))
    #expect(r2.entrega != nil)
    #expect(r2.comparacao?.abriu.count == 1)
    #expect(r2.comparacao?.abriu.first?.ocorrencia == 1)
    #expect(monitor.entregas.count == 1)

    // 3. Build avançou (sucesso), mesma falha em testes -> silêncio.
    let r3 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .sucesso, 1, 1), (testes, .falha, 1, 1)]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120))
    #expect(r3.entrega == nil)
    #expect(r3.execucao.resultado == .silencio)

    // 4. Surgiram conflitos, mesma falha -> avisar só sobre o conflito novo.
    let r4 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .sucesso, 1, 1), (testes, .falha, 1, 1)], conflito: true), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(180))
    #expect(r4.entrega != nil)
    #expect(r4.comparacao?.abriu.count == 1)
    #expect(r4.comparacao?.abriu.first?.chave.valor.contains("conflito") == true)
    #expect(monitor.entregas.count == 2)

    // 5. API de checks incompleta -> preservar bloqueios e referência, registrar indisponibilidade.
    let refAntes5 = monitor.referencia
    let condAntes5 = monitor.condicoes
    let r5 = monitor.aplicar(leitura: leitura("r1", checks: [], conflito: true, checksIncompleta: true), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(240))
    #expect(r5.entrega == nil)
    #expect(r5.execucao.resultado == .incompleta)
    #expect(monitor.referencia == refAntes5)
    #expect(monitor.condicoes == condAntes5)

    // 6. Testes verdes, conflito continua -> resolver testes sem repetir o conflito.
    let r6 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .sucesso, 1, 1), (testes, .sucesso, 2, 1)], conflito: true), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(300))
    #expect(r6.entrega == nil)
    #expect(r6.comparacao?.resolveu.count == 1)
    #expect(monitor.condicoesAbertas.count == 1)

    // 7. Testes voltaram a falhar em r1 -> abrir ocorrência 2 de testes.
    let r7 = monitor.aplicar(leitura: leitura("r1", checks: [(build, .sucesso, 1, 1), (testes, .falha, 3, 1)], conflito: true), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(360))
    #expect(r7.entrega != nil)
    #expect(r7.comparacao?.abriu.count == 1)
    #expect(r7.comparacao?.abriu.first?.ocorrencia == 2)
    #expect(monitor.entregas.count == 3)

    // 8. Nova revisão r2 com checks pendentes e sem conflito -> resolve r1 e conflito, aguarda r2.
    let r8 = monitor.aplicar(leitura: leitura("r2", checks: [(build, .emAndamento, 4, 1), (testes, .fila, 4, 1)], conflito: false), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(420))
    #expect(r8.entrega == nil)
    #expect(monitor.condicoesAbertas.isEmpty)
    #expect(!monitor.pendentesAtuais.isEmpty)

    // 9. r2 completa, verde, sem bloqueios e pronta -> encerrar monitor com entrega indicando rascunho.
    let r9 = monitor.aplicar(leitura: leitura("r2", checks: [(build, .sucesso, 4, 1), (testes, .sucesso, 4, 1)], conflito: false), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(480))
    #expect(r9.entrega != nil)
    #expect(r9.comparacao?.desfecho == .prontoParaRevisao(rascunho: true))
    #expect(monitor.estado == .concluido(.prontoParaRevisao(rascunho: true)))
    #expect(r9.entrega?.textoEmCodigo.contains("rascunho") == true)
    #expect(monitor.entregas.count == 4)
}

@Test func cemLeiturasEquivalentesEmSilencioEBloqueioNaReferenciaInicial() {
    let repo = Repositorio("exemplo/app")!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao)

    let checkFalho = TentativaDoPR(
        commit: "r1", execucao: 1, tentativa: 1,
        check: .init(trabalho: .init(arquivo: "ci.yml", evento: "pull_request", nome: "test"), estado: .falha)
    )
    let leitura = Acompanhamento.Leitura(
        conta: "octocat",
        facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
        campos: .pr(FatosDoPR(
            repo: repo, numero: 42, commit: "r1", autor: "autor", situacao: .aberto,
            rascunho: false, conflito: false, atrasado: false, workflowAtivo: true,
            tentativas: [checkFalho], interacoes: []
        ))
    )

    // Referência inicial já tem bloqueio -> abre como ocorrência 1, sem entrega.
    let inicial = monitor.aplicar(leitura: leitura, geracaoAtual: monitor.geracao, agora: t0)
    #expect(inicial.entrega == nil)
    #expect(monitor.condicoesAbertas.count == 1)
    #expect(monitor.condicoesAbertas.first?.ocorrencia == 1)

    // 100 leituras equivalentes seguem em silêncio, sem entregas.
    for i in 1...100 {
        let res = monitor.aplicar(leitura: leitura, geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(Double(i * 60)))
        #expect(res.entrega == nil)
        #expect(res.execucao.resultado == .silencio)
    }
    #expect(monitor.entregas.isEmpty)
    #expect(monitor.contadores.verificacoes == 101)
}

@Test func prIntegradoOuFechadoEncerraComEntrega() {
    let repo = Repositorio("exemplo/app")!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    for situacao in [SituacaoDoPR.integrado, .fechado] {
        var monitor = Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 7), criterio: .prontoParaRevisao)
        let aberta = Acompanhamento.Leitura(
            conta: "octocat",
            facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
            campos: .pr(FatosDoPR(
                repo: repo, numero: 7, commit: "r1", autor: "autor", situacao: .aberto,
                rascunho: false, conflito: true, atrasado: false, workflowAtivo: false, tentativas: [], interacoes: []
            ))
        )
        monitor.aplicar(leitura: aberta, geracaoAtual: monitor.geracao, agora: t0)

        let terminal = Acompanhamento.Leitura(
            conta: "octocat",
            facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
            campos: .pr(FatosDoPR(
                repo: repo, numero: 7, commit: "r1", autor: "autor", situacao: situacao,
                rascunho: false, conflito: false, atrasado: false, workflowAtivo: false, tentativas: [], interacoes: []
            ))
        )
        let res = monitor.aplicar(leitura: terminal, geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60))
        #expect(res.entrega != nil)
        #expect(monitor.estado == .concluido(situacao == .integrado ? .integrado : .fechado))
    }
}

@Test func limiteDeDezMilChavesParaSemAvancarReferencia() {
    var monitor = Acompanhamento(conta: "u", alvo: .rss(url: "https://exemplo.org/feed.xml"), criterio: .rss)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    // Preenche 10.000 chaves já vistas na geração.
    monitor.referencia = Referencia(impressao: "ref-anterior", data: t0, campos: .rss(.init(itens: [])))
    monitor.novidadesVistas = Set((0..<Acompanhamento.maximoDeChavesPorGeracao).map { "item-\($0)" })

    let leituraExtra = Acompanhamento.Leitura(
        conta: "u", facetas: [.principal: .completa],
        campos: .rss(.init(itens: ["item-estouro"]))
    )
    let res = monitor.aplicar(leitura: leituraExtra, geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60))
    #expect(res.entrega == nil)
    #expect(res.execucao.resultado == .limiteDeChaves)
    #expect(monitor.estado == .parado(.limiteDeChaves))
    #expect(monitor.referencia?.impressao == "ref-anterior")
}
