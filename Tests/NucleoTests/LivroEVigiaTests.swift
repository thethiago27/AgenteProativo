import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct LivroEVigiaTests {
    private let relogio = Relogio()

    /// Task 7.3 — Testes do Livro: editar deixa Confiança alta, Desfazer volta e arquivo estragado não é sobrescrito (Req 1.9, 1.11).
    @Test func livroEditaDesfazENaoSobrescreveEstragado() async throws {
        let arquivo = PendenciasFalsas()
        let livro = Livro(arquivo: arquivo, agora: { [relogio] in relogio.agora })

        let proc = Procedencia(origem: .vigia(chave: "email:x@1"), registrado: relogio.agora, confianca: .media)
        let aberta = try #require(try await livro.abrir(Pendencia(
            tipo: .meDevem, titulo: "Orçamento", detalhe: "Pedido inicial", desde: relogio.agora, procedencia: proc
        )))

        // Editar deixa origem você e Confiança alta.
        let mudanca = try await livro.aplicar(.editar(titulo: "Orçamento atualizado", detalhe: "Com frete", prazo: nil), em: aberta.id)
        #expect(mudanca.depois.titulo == "Orçamento atualizado")
        #expect(mudanca.depois.procedencia.origem == .voce && mudanca.depois.procedencia.confianca == .alta)

        // Desfazer volta ao estado anterior.
        #expect(try await livro.desfazer(mudanca) == true)
        #expect(try await livro.ler().itens.first?.titulo == "Orçamento")

        // Arquivo estragado não é sobrescrito.
        let estragado = PendenciasFalsas(estragado: true)
        let livroEstragado = Livro(arquivo: estragado, agora: { [relogio] in relogio.agora })
        await #expect(throws: CocoaError.self) { _ = try await livroEstragado.ler() }
        await #expect(throws: CocoaError.self) {
            _ = try await livroEstragado.abrir(Pendencia(tipo: .euDevo, titulo: "Teste", desde: relogio.agora, procedencia: proc))
        }
        #expect(estragado.gravacoes == 0)
    }

    /// Task 7.3 — Testes do Vigia: Conferir agora, fonte que falha, seguimentoEmDias, desfecho de PR e sem motor (Req 2.2, 2.3, 2.16, 2.18).
    @Test func vigiaConfereFontesRespeitaSeguimentoEFalhaIsolada() async throws {
        let arquivo = PendenciasFalsas()
        let livro = Livro(arquivo: arquivo, agora: { [relogio] in relogio.agora })
        let repo = Repositorio("acme/api")!
        let prId = UUID()
        let prURL = "https://github.com/acme/api/pull/7"

        // E-mail de 5 dias atrás (entra com seguimentoEmDias = 5, não entraria com 6).
        let email5d = Trecho(
            tipo: .email, titulo: "Proposta", texto: "De: Você <voce@x.com>\n\nPoderia enviar a proposta?",
            escopo: Escopo.pessoal, etiquetas: ["e-mail enviado"],
            data: relogio.agora.addingTimeInterval(-5 * 86_400), origem: "gmail:v/c1"
        )
        let desfechos = Caixa<[EstadoDoPR]>([])
        struct FalhaAgenda: Error {}

        var estadoAgente = Estado()
        estadoAgente.historico = [Registro(
            id: prId, quando: relogio.agora.addingTimeInterval(-2 * 86_400),
            evento: Evento(id: "e1", assunto: "a1", repositorio: repo, tipo: .pedido, titulo: "Corrigir cache", detalhe: "", url: "", autorConfiavel: true),
            situacao: .publicado, detalhe: "ok", pullRequest: PullRequest(numero: 7, url: prURL, branch: "agente/cache")
        )]

        let estadoFixo = estadoAgente
        let fontes = FontesDoVigia(
            emails: { _ in [email5d] },
            agenda: { _ in throw FalhaAgenda() },
            estado: { estadoFixo },
            prs: { prs in
                prs.map { EstadoDoPR(registro: $0.registro, repositorio: $0.repositorio, numero: $0.numero, titulo: $0.titulo, url: $0.url, criadoEm: $0.criadoEm, situacao: .aceito) }
            },
            revisoes: {
                [PRPedido(repositorio: repo, numero: 9, titulo: "Novo endpoint", url: "https://github.com/acme/api/pull/9", autor: "Ana", criadoEm: self.relogio.agora)]
            }
        )

        // Com seguimentoEmDias = 6, o e-mail de 5 dias ainda não abre.
        let vigia6 = Vigia(livro: livro, fontes: fontes, seguimentoEmDias: 6, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        let b1 = await vigia6.conferir()
        #expect(b1.conferiu && b1.falhas["agenda"] != nil && b1.falhas["e-mail"] == nil && b1.falhas["GitHub"] == nil)
        #expect(try await livro.ler().itens.filter { $0.tipo == .meDevem }.isEmpty)
        #expect(try await livro.ler().itens.contains { $0.chave == "pr:https://github.com/acme/api/pull/9" })

        // Com seguimentoEmDias = 5, o e-mail abre e o desfecho do PR é avisado.
        let vigia5 = Vigia(
            livro: livro, fontes: fontes, seguimentoEmDias: 5,
            aoDesfechoDePR: { estado in desfechos.valor.withLock { $0.append(estado) } },
            agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }
        )
        let b2 = await vigia5.conferir()
        #expect(b2.abertas == 1)
        #expect(try await livro.ler().itens.contains { $0.tipo == .meDevem && $0.pessoal })
        #expect(desfechos.valor.withLock { $0.count == 1 && $0[0].situacao == .aceito })

        // Com Acompanhar pendências desligado, não faz nada.
        try await livro.acompanhar(false)
        let b3 = await vigia5.conferir()
        #expect(!b3.conferiu)
    }

    /// Task 17.4 — Vigia guarda data válida, motivo da falha por fonte e último estado dos PRs do agente (Req 23.9, 23.10).
    @Test func vigiaGuardaEstadoDasFontesEPRsDoAgenteParaOQuadro() async throws {
        let arquivo = PendenciasFalsas()
        let livro = Livro(arquivo: arquivo, agora: { [relogio] in relogio.agora })
        let repo = Repositorio("acme/api")!
        let prId = UUID()
        struct FalhaGitHub: Error {}

        var estadoAgente = Estado()
        estadoAgente.historico = [Registro(
            id: prId, quando: relogio.agora.addingTimeInterval(-3600),
            evento: Evento(id: "e1", assunto: "a1", repositorio: repo, tipo: .pedido, titulo: "Corrigir build", detalhe: "", url: "", autorConfiavel: true),
            situacao: .publicado, detalhe: "ok", pullRequest: PullRequest(numero: 12, url: "https://github.com/acme/api/pull/12", branch: "agente/build")
        )]
        let estadoFixo = estadoAgente

        // 1ª passada: GitHub ok, guarda data válida e último estado do PR do agente.
        let fontesOk = FontesDoVigia(
            emails: { _ in [] },
            agenda: { _ in [] },
            estado: { estadoFixo },
            prs: { prs in
                prs.map {
                    EstadoDoPR(
                        registro: $0.registro, repositorio: $0.repositorio, numero: $0.numero,
                        titulo: $0.titulo, url: $0.url, criadoEm: $0.criadoEm,
                        situacao: .aberto, branch: "agente/build", rascunho: true
                    )
                }
            },
            revisoes: { [] }
        )
        let vigia1 = Vigia(livro: livro, fontes: fontesOk, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        _ = await vigia1.conferir()
        let apos1 = try await livro.ler()
        let dataValida = try #require(apos1.fontesDoVigia?["GitHub"]?.ultimaAtualizacaoValida)
        #expect(apos1.fontesDoVigia?["GitHub"]?.motivoDaFalha == nil)
        #expect(apos1.prsDoAgente?.count == 1)
        #expect(apos1.prsDoAgente?.first?.branch == "agente/build")
        #expect(apos1.prsDoAgente?.first?.rascunho == true)

        // 2ª passada: GitHub falha — mantém a última data válida e o último estado do PR, mas registra motivoDaFalha.
        relogio.avancar(3600)
        let fontesFalha = FontesDoVigia(
            emails: { _ in [] },
            agenda: { _ in [] },
            estado: { estadoFixo },
            prs: { _ in throw FalhaGitHub() },
            revisoes: { throw FalhaGitHub() }
        )
        let vigia2 = Vigia(livro: livro, fontes: fontesFalha, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        _ = await vigia2.conferir()
        let apos2 = try await livro.ler()
        #expect(apos2.fontesDoVigia?["GitHub"]?.ultimaAtualizacaoValida == dataValida)
        #expect(apos2.fontesDoVigia?["GitHub"]?.motivoDaFalha != nil)
        #expect(apos2.prsDoAgente?.count == 1)
    }

    @Test func diarioRegistraCorrigeEsqueceENaoSobrescreveEstragado() async throws {
        let arquivo = DiarioFalso()
        let diario = Diario(arquivo: arquivo, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        let ep = Episodio(
            tipo: .decisao, quando: relogio.agora, titulo: "Usar SQLite", resumo: "Simples e local.",
            procedencia: Procedencia(origem: .conversa([]), registrado: relogio.agora, confianca: .media)
        )
        try await diario.registrar([ep])
        #expect(try await diario.corrigir(ep.id, titulo: "Usar SQLite local", resumo: "Sem servidor externo.") == true)
        let lido = try #require(try await diario.ler().itens.first)
        #expect(lido.titulo == "Usar SQLite local" && lido.procedencia.origem == .voce && lido.procedencia.confianca == .alta)
        #expect(try await diario.esquecer(ep.id) == true)
        #expect(try await diario.ler().itens.isEmpty)

        let estragado = DiarioFalso(estragado: true)
        let diarioEstragado = Diario(arquivo: estragado, agora: { [relogio] in relogio.agora })
        await #expect(throws: CocoaError.self) { try await diarioEstragado.registrar([ep]) }
        #expect(estragado.gravacoes == 0)
    }
}
