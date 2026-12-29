import Foundation
import Testing
@testable import Dominio

func prDeTeste(_ sha: String, _ tentativas: [TentativaDoPR] = [], conflito: Bool? = false,
               atrasado: Bool = false, rascunho: Bool = true, workflowAtivo: Bool = true,
               situacao: SituacaoDoPR = .aberto,
               interacoes: [InteracaoDoPR] = []) -> FatosDoPR {
    FatosDoPR(repo: Repositorio("org/r")!, numero: 1, commit: sha, autor: "autor", situacao: situacao,
              rascunho: rascunho, conflito: conflito, atrasado: atrasado, workflowAtivo: workflowAtivo,
              tentativas: tentativas, interacoes: interacoes)
}

@Test func classificacaoDoPR() {
    verificarPropriedade("4. Critério") { g in
        let estado = g.escolher([EstadoDoCheck.falha, .cancelado, .tempoEsgotado, .exigeAprovacao,
                                 .fila, .emAndamento, .sucesso, .pulado, .neutro])
        let rascunho = g.logico()
        let trabalho = Trabalho(arquivo: "a", evento: "push", nome: "mac")
        let tentativa = TentativaDoPR(commit: "a", execucao: 1, tentativa: 1, check: .init(trabalho: trabalho, estado: estado))
        let resultado = Comparador.pr(prDeTeste("a", [tentativa], rascunho: rascunho), conta: "u", aguardando: false)
        switch estado {
        case .fila, .emAndamento:
            #expect(resultado.pendentes.count == 1)
            #expect(resultado.desfecho == nil)
        case .sucesso, .pulado, .neutro:
            #expect(resultado.desfecho == .prontoParaRevisao(rascunho: rascunho))
        default:
            #expect(resultado.ativas.count == 1)
            #expect(resultado.ativas.keys.first?.valor.contains("|a|") == true)
            #expect(resultado.desfecho == nil)
        }
        // Mudança de commit resolve bloqueios de check do commit anterior.
        #expect(Comparador.pr(prDeTeste("b", [tentativa]), conta: "u", aguardando: true).ativas.isEmpty)
    }
}

@Test func bloqueiosSemCommitRevisoesEComentarios() {
    verificarPropriedade("4. Bloqueios sem commit, revisões e comentários") { g in
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let conflito = g.logico()
        let atrasado = g.logico()
        let mudancaPedida = g.logico()
        let dispensadaDepois = g.logico()
        let comentarioTerceiro = g.logico()

        var interacoes: [InteracaoDoPR] = [
            // Autor, conta e robô não abrem novidade de comentário.
            .init(id: 1, autor: "autor", robo: false, data: t0, decisao: nil, possuiTexto: true),
            .init(id: 2, autor: "u", robo: false, data: t0, decisao: nil, possuiTexto: true),
            .init(id: 3, autor: "bot[bot]", robo: true, data: t0, decisao: nil, possuiTexto: true),
            // Aprovação não bloqueia.
            .init(id: 4, autor: "revisorA", robo: false, data: t0, decisao: .aprovada, possuiTexto: false),
        ]
        if mudancaPedida {
            interacoes.append(.init(id: 5, autor: "revisorB", robo: false, data: t0.addingTimeInterval(10), decisao: .mudancas, possuiTexto: false))
            if dispensadaDepois {
                interacoes.append(.init(id: 6, autor: "revisorB", robo: false, data: t0.addingTimeInterval(20), decisao: .dispensada, possuiTexto: false))
            }
        }
        if comentarioTerceiro {
            interacoes.append(.init(id: 7, autor: "terceiro", robo: false, data: t0.addingTimeInterval(30), decisao: nil, possuiTexto: true))
        }

        let checkVerde = TentativaDoPR(
            commit: "sha-x", execucao: 1, tentativa: 1,
            check: .init(trabalho: Trabalho(arquivo: "ci.yml", evento: "pull_request", nome: "ok"), estado: .sucesso)
        )
        let fatos = prDeTeste("sha-x", [checkVerde], conflito: conflito, atrasado: atrasado, rascunho: true, interacoes: interacoes)
        let aval = Comparador.pr(fatos, conta: "u", aguardando: false)

        let chavesBloqueio = aval.ativas.filter { $0.value == .bloqueio }.keys.map(\.valor)
        let chavesNovidade = aval.ativas.filter { $0.value == .novidade }.keys.map(\.valor)

        let esperaMudanca = mudancaPedida && !dispensadaDepois
        #expect(chavesBloqueio.count == (conflito ? 1 : 0) + (atrasado ? 1 : 0) + (esperaMudanca ? 1 : 0))
        // Bloqueios de conflito, atrasado e mudanças pedidas NÃO levam o commit.
        #expect(chavesBloqueio.allSatisfy { !$0.contains("sha-x") })
        // Comentário de terceiro é novidade e não bloqueia o desfecho pronto para revisão.
        #expect(chavesNovidade.count == (comentarioTerceiro ? 1 : 0))
        if !conflito && !atrasado && !esperaMudanca {
            #expect(aval.desfecho == .prontoParaRevisao(rascunho: true))
        } else {
            #expect(aval.desfecho == nil)
        }
    }
}

@Test func esperaPelosChecksRelogioReinicioE304() throws {
    let inicio = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(conta: "u", alvo: .pr(Repositorio("org/r")!, numero: 1), criterio: .prontoParaRevisao)
    let leituraA = Acompanhamento.Leitura(
        conta: "u",
        facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
        campos: .pr(prDeTeste("commit-antigo"))
    )
    // Commit antigo visto agora inicia espera a partir de agora (relógio local), não do passado.
    monitor.aplicar(leitura: leituraA, geracaoAtual: monitor.geracao, agora: inicio)
    #expect(monitor.esperaChecks == EsperaDeChecks(commit: "commit-antigo", observadoDesde: inicio))
    #expect(monitor.entregas.isEmpty)

    // Antes do limite (14 min 59s) com 304: ainda pendente.
    monitor.aplicar(leitura: leituraA, geracaoAtual: monitor.geracao, agora: inicio.addingTimeInterval(899), respostas304: 4)
    #expect(monitor.entregas.isEmpty)
    #expect(!monitor.estado.encerrado)

    // Reinício (round-trip JSON) preserva esperaChecks.
    monitor = try JSONDecoder().decode(Acompanhamento.self, from: JSONEncoder().encode(monitor))
    #expect(monitor.esperaChecks == EsperaDeChecks(commit: "commit-antigo", observadoDesde: inicio))

    // No limite exato (15 min = 900s), mesmo com 304 e mesma impressão, reavalia e conclui pronto para revisão.
    let res = monitor.aplicar(leitura: leituraA, geracaoAtual: monitor.geracao, agora: inicio.addingTimeInterval(900), respostas304: 4)
    #expect(res.comparacao?.desfecho == .prontoParaRevisao(rascunho: true))
    #expect(monitor.entregas.count == 1)
    #expect(monitor.estado == .concluido(.prontoParaRevisao(rascunho: true)))
}
