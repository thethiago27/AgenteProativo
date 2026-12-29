import Foundation
import Testing
@testable import Dominio

@Test func quadroMantemSecoesIndependentesEMarcaAtraso() throws {
    let tValida = Date(timeIntervalSince1970: 1_800_000_000)
    let tFalha = tValida.addingTimeInterval(300)
    let repo = try #require(Repositorio("exemplo/app"))
    let cron = try ExpressaoCron("0 * * * *")
    let rotina = try Rotina(
        tipo: .alerta, titulo: "PR #10", objetivo: "pronto", cron: cron,
        umaVez: false, origem: .pedido, criada: tValida
    )
    let monitor = Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 10), criterio: .prontoParaRevisao)
    let prAgente = EstadoDePRDoAgente(
        repositorio: repo, numero: 11, url: "https://github.com/exemplo/app/pull/11",
        branch: "agente/ajuste", rascunho: true, situacao: .aberto, atualizadoEm: tValida
    )
    let pendencia = Pendencia(
        tipo: .revisao, titulo: "Revisar PR #12", projeto: repo.description,
        desde: tValida, procedencia: Procedencia(origem: .vigia(chave: "pr:12"), registrado: tValida)
    )
    let plano = Plano(
        id: UUID(), versao: 1, objetivo: "Atualizar dependências",
        etapas: [Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "PR em rascunho", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)]
    )

    // Só a seção de Pendências falhou após a última atualização válida; as demais seguem normais.
    let fontes: [SecaoDoQuadro.Tipo: EstadoDaFonte] = [
        .projetos: EstadoDaFonte(fonte: "Memórias", ultimaAtualizacaoValida: tValida),
        .prs: EstadoDaFonte(fonte: "GitHub", ultimaAtualizacaoValida: tValida, ultimaFalhaEm: tValida.addingTimeInterval(-60), motivoDaFalha: "Falha antiga"),
        .pendencias: EstadoDaFonte(fonte: "Vigia", ultimaAtualizacaoValida: tValida, ultimaFalhaEm: tFalha, motivoDaFalha: "Sem conexão"),
        .objetivos: EstadoDaFonte(fonte: "Condutor", ultimaAtualizacaoValida: tValida),
    ]

    let quadro = Quadro.montar(
        projetos: [ResumoDeProjetoNoQuadro(repositorio: repo, licoes: 4, tarefasRecentes: 2)],
        prsAcompanhados: [(rotina, monitor)],
        prsDoAgente: [prAgente],
        pendencias: [pendencia],
        planos: [plano],
        fontes: fontes
    )

    #expect(quadro.secoes.map(\.tipo) == [.projetos, .prs, .pendencias, .objetivos])
    #expect(quadro.secao(.projetos)?.atrasado == false)
    #expect(quadro.secao(.projetos)?.itens.count == 1)

    // Falha anterior à última atualização válida não marca atraso.
    #expect(quadro.secao(.prs)?.atrasado == false)
    #expect(quadro.secao(.prs)?.itens.count == 2)

    // Falha posterior marca atraso preservando os últimos dados.
    #expect(quadro.secao(.pendencias)?.atrasado == true)
    #expect(quadro.secao(.pendencias)?.motivoDoAtraso == "Sem conexão")
    #expect(quadro.secao(.pendencias)?.itens.count == 1)

    #expect(quadro.secao(.objetivos)?.atrasado == false)
    #expect(quadro.secao(.objetivos)?.itens.count == 1)
}

@Test func relatorioComDivergenciasFiltraProjetosForaDoEscopo() throws {
    let permitido = try #require(Repositorio("exemplo/permitido"))
    let proibido = try #require(Repositorio("exemplo/proibido"))

    let a1 = Afirmacao(id: UUID(), texto: "Usa Swift 6.2", fonte: "Package.swift", projeto: permitido)
    let a2 = Afirmacao(id: UUID(), texto: "Tem cobertura 100%", fonte: "CI", projeto: permitido)
    let a3 = Afirmacao(id: UUID(), texto: "Segredo de outro repo", fonte: "README", projeto: proibido)
    let parecer = ParecerDeEspecialista(afirmacoes: [a1, a2, a3])

    let divergencias = [
        Divergencia(afirmacao: a2.id, motivo: "Faltam testes de adaptador."),
        Divergencia(afirmacao: a3.id, motivo: "Não deveria constar."),
    ]
    let relatorio = Relatorio.montar(parecer, conferencia: divergencias, projetos: [permitido])
    #expect(relatorio.parecer.afirmacoes == [a1, a2])
    #expect(relatorio.divergencias == [Divergencia(afirmacao: a2.id, motivo: "Faltam testes de adaptador.")])
}

@Test func quadroMostraPlanoEPRParadosComoParados() throws {
    let repo = try #require(Repositorio("exemplo/app"))
    let agora = Date(timeIntervalSince1970: 1_800_000_000)
    func plano(_ situacao: SituacaoDoPlano, _ mudar: (inout Etapa) -> Void = { _ in }) -> Plano {
        var etapa = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "x", criterios: [.ciAprovado], dependeDe: [], orcamentoDeTentativas: 2)
        mudar(&etapa)
        return Plano(id: UUID(), versao: 1, objetivo: "Objetivo", etapas: [etapa], situacao: situacao)
    }
    func situacoes(_ planos: [Plano], _ prs: [(rotina: Rotina, monitor: Acompanhamento)] = []) -> (planos: [String], prs: [String]) {
        let quadro = Quadro.montar(projetos: [], prsAcompanhados: prs, prsDoAgente: [], pendencias: [], planos: planos, fontes: [:])
        return (quadro.secao(.objetivos)?.itens.map(\.situacao) ?? [], quadro.secao(.prs)?.itens.map(\.situacao) ?? [])
    }

    let planos = [
        plano(.ativo), plano(.pausado), plano(.cancelado),
        plano(.concluido) { $0.estado = .aprovada; $0.veredito = .aprovado },
        // Bloqueada sem gastar as tentativas: faltou acesso ou o rascunho foi recusado.
        plano(.ativo) { $0.estado = .bloqueada; $0.tentativas = 1 },
        // Pausado ganha de bloqueado: é o que a pessoa escolheu.
        plano(.pausado) { $0.estado = .bloqueada },
    ]
    #expect(situacoes(planos).planos == ["em andamento", "pausado", "cancelado", "concluído", "bloqueado", "pausado"])

    func acompanhado(_ estado: EstadoDoAcompanhamento? = nil, _ mudar: (inout Rotina) -> Void = { _ in }) throws -> (rotina: Rotina, monitor: Acompanhamento) {
        var rotina = try Rotina(
            tipo: .acompanhamento, titulo: "PR", objetivo: "pronto", cron: try ExpressaoCron("0 * * * *"), umaVez: false, origem: .pedido, criada: agora
        )
        mudar(&rotina)
        var monitor = Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 10), criterio: .prontoParaRevisao)
        if let estado { monitor.estado = estado }
        return (rotina, monitor)
    }
    let prs = [
        try acompanhado(), try acompanhado { $0.pausar() }, try acompanhado { $0.encerrar() },
        try acompanhado(.parado(.semAcesso("401"))), try acompanhado(.concluido(.integrado)),
    ]
    #expect(situacoes([], prs).prs == ["acompanhando", "pausado", "encerrado", "parado", "encerrado"])
}

/// Req 23.5: a falha de uma Fonte não some porque as outras responderam depois.
@Test func secaoComVariasFontesMostraAQueFalhou() throws {
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    let github = EstadoDaFonte(fonte: "GitHub", ultimaAtualizacaoValida: t.addingTimeInterval(600))
    let agenda = EstadoDaFonte(fonte: "agenda", ultimaAtualizacaoValida: t.addingTimeInterval(300))
    let email = EstadoDaFonte(fonte: "e-mail", ultimaAtualizacaoValida: t, ultimaFalhaEm: t.addingTimeInterval(600), motivoDaFalha: "Sem acesso")
    let nunca = EstadoDaFonte(fonte: "arquivos", ultimaFalhaEm: t, motivoDaFalha: "Sem pasta")

    #expect(EstadoDaFonte.juntar([]) == nil)
    #expect(EstadoDaFonte.juntar([agenda, github]) == github)
    #expect(EstadoDaFonte.juntar([github, email, agenda]) == email)
    let duas = try #require(EstadoDaFonte.juntar([github, email, nunca]))
    #expect(duas.atrasado && duas.fonte == "arquivos, e-mail" && duas.ultimaAtualizacaoValida == nil)
    #expect(duas.motivoDaFalha == "arquivos: Sem pasta; e-mail: Sem acesso")
}
