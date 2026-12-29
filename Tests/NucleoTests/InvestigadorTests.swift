import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

struct InvestigadorTests {
    /// 21/09/2026, em UTC.
    private static let agora = Date(timeIntervalSince1970: 1_790_000_000)
    private static let repo = Repositorio("thiago/agente")!
    private var dia: TimeInterval { 86_400 }

    private func procedencia(_ confianca: Confianca = .media) -> Procedencia {
        Procedencia(origem: .conversa([UUID()]), registrado: Self.agora - dia, confianca: confianca)
    }

    private func retrato() -> RetratoDaMemoria {
        var retrato = RetratoDaMemoria(agora: Self.agora, fuso: TimeZone(identifier: "UTC")!)
        retrato.episodios = [
            Episodio(
                tipo: .decisao, quando: Self.agora - dia, titulo: "Índice em SQLite", resumo: "A busca roda sem o modelo.",
                pessoas: ["Ana"], projeto: Self.repo.description, decisoes: ["Guardar o índice em SQLite"], procedencia: procedencia()
            ),
        ]
        retrato.topicos = [TopicoDoAcervo(
            documento: .projeto(Self.repo), secao: "Decisões", texto: "Um arquivo de índice só", procedencia: procedencia(.alta)
        )]
        return retrato
    }

    private func investigador(
        _ retrato: RetratoDaMemoria, trechos: [Achado] = [], indiceQuebrado: Bool = false
    ) -> Investigador {
        let consultas = Consultas(
            buscador: BuscadorFixo(achados: trechos, quebrado: indiceQuebrado), estadoDoAgente: { Estado() }
        )
        return Investigador(acervo: AcervoFixo(fixo: retrato), consultas: consultas)
    }

    private func responder(
        _ pedido: PedidoDeInvestigacao, _ retrato: RetratoDaMemoria, trechos: [Achado] = [],
        alcance: AlcanceDaInvestigacao = .doAssunto(pessoais: false), assuntos: [AssuntoLigavel] = []
    ) async throws -> ResultadoDaInvestigacao {
        try await investigador(retrato, trechos: trechos).responder(pedido, alcance: alcance, assuntos: assuntos)
    }

    private func trecho(_ tipo: TipoDeTrecho, _ titulo: String, _ texto: String, _ pontos: Double, dias: Double = 1) -> Achado {
        let escopo = TipoDeTrecho.pessoais.contains(tipo) ? Escopo.pessoal : Self.repo.description
        return Achado(
            trecho: Trecho(
                tipo: tipo, titulo: titulo, texto: texto, escopo: escopo, etiquetas: [], data: Self.agora - dias * dia,
                origem: titulo
            ),
            pontuacao: pontos, posicaoPorSentido: nil, posicaoPorPalavra: nil
        )
    }

    private func recusa(_ pedido: PedidoDeInvestigacao, _ retrato: RetratoDaMemoria) async -> String {
        do {
            _ = try await responder(pedido, retrato)
            return "não recusou"
        } catch {
            return "\(error)"
        }
    }

    @Test func decisoesMostramPorQuePessoasEDeOndeVieram() async throws {
        let pedido = PedidoDeInvestigacao.decisoes(pergunta: nil, projeto: nil, periodo: nil, pessoais: false, limite: 10)
        let texto = try await responder(pedido, retrato()).texto(aPartirDe: 1)
        #expect(texto.contains("Decisões registradas: 2 de 2."))
        #expect(texto.contains("[Decisão · 20/09/2026 · thiago/agente · Diário, decisão · conversa, Confiança média] Guardar o índice em SQLite"))
        #expect(texto.contains("Por quê: A busca roda sem o modelo."))
        #expect(texto.contains("Pessoas: Ana"))
        #expect(texto.contains("Memória do projeto, Decisões · conversa, Confiança alta] Um arquivo de índice só"))
        #expect(texto.contains("Por quê: sem justificativa registrada"))
        #expect(texto.hasSuffix("</investigacao>"))
    }

    @Test func umPeriodoDeUmDiaPegaSoAqueleDiaEOVazioSugereBuscarMemoria() async throws {
        let inicio = Date(timeIntervalSince1970: 1_789_862_400) // 20/09/2026 00:00 UTC
        let umDia = DateInterval(start: inicio, duration: dia)
        let doDia = try await responder(
            .decisoes(pergunta: nil, projeto: nil, periodo: umDia, pessoais: false, limite: 10), retrato()
        ).texto(aPartirDe: 1)
        #expect(doDia.contains("entre 20/09/2026 e 20/09/2026"))
        #expect(doDia.contains("Guardar o índice em SQLite"))
        let antes = try await responder(
            .decisoes(pergunta: "orçamento do cliente", projeto: nil, periodo: nil, pessoais: false, limite: 10), retrato()
        ).texto(aPartirDe: 1)
        #expect(antes.contains("Não achei decisão registrada Ligadas a \"orçamento do cliente\""))
        #expect(antes.contains("`buscar_memoria`"))
    }

    @Test func argumentosForaDaFaixaSaoRecusadosComOAceito() async {
        let vazio = retrato()
        #expect(await recusa(.decisoes(pergunta: nil, projeto: nil, periodo: nil, pessoais: false, limite: 21), vazio) == "O `limite` vai de 1 a 20.")
        #expect(await recusa(.validar(hipotese: "x", pessoais: false, limite: 16), vazio) == "O `limite` vai de 1 a 15.")
        #expect(await recusa(.contradicoes(projeto: nil, tema: nil, pessoais: false, limite: 0), vazio) == "O `limite` vai de 1 a 15.")
        #expect(await recusa(.relacoes(alvo: "Ana", pessoais: false, limite: 41), vazio) == "O `limite` vai de 1 a 40.")
        #expect(await recusa(.esforco(descricao: "x", projeto: nil, pessoais: false, limite: 21), vazio) == "O `limite` vai de 1 a 20.")
        #expect(await recusa(.retomada(descricao: nil, projeto: nil, dias: 31, pessoais: false), vazio) == "O `dias` vai de 1 a 30.")
        #expect(await recusa(.validar(hipotese: "  ", pessoais: false, limite: 5), vazio).hasPrefix("Faltou a `hipotese`"))
        #expect(await recusa(.relacoes(alvo: "", pessoais: false, limite: 5), vazio).hasPrefix("Faltou o `alvo`"))
        #expect(await recusa(.esforco(descricao: " ", projeto: nil, pessoais: false, limite: 5), vazio).hasPrefix("Faltou a `descricao`"))
        #expect(await recusa(.bloqueios(objetivo: nil, projeto: "só-um-nome", pessoais: false), vazio) == "O projeto é `dono/repo`.")
        #expect(await recusa(.resultado(pr: nil, repositorio: nil, pergunta: nil), vazio).hasPrefix("Diga o `pr`"))
        #expect(await recusa(.resultado(pr: "quarenta", repositorio: nil, pergunta: nil), vazio).hasPrefix("O `pr` é"))
    }

    @Test func aMemoriaVaziaDizOQueProcurouEmCadaFerramenta() async throws {
        let vazio = RetratoDaMemoria(agora: Self.agora, fuso: TimeZone(identifier: "UTC")!)
        let pedidos: [PedidoDeInvestigacao] = [
            .decisoes(pergunta: nil, projeto: nil, periodo: nil, pessoais: false, limite: 10),
            .validar(hipotese: "o cache está frio", pessoais: false, limite: 10),
            .contradicoes(projeto: nil, tema: nil, pessoais: false, limite: 8),
            .relacoes(alvo: "cache", pessoais: false, limite: 25),
            .esforco(descricao: "cache do build", projeto: nil, pessoais: false, limite: 10),
            .resultado(pr: nil, repositorio: "thiago/agente", pergunta: nil),
            .retomada(descricao: nil, projeto: nil, dias: 14, pessoais: false),
            .bloqueios(objetivo: nil, projeto: nil, pessoais: false),
        ]
        for pedido in pedidos {
            let resultado = try await responder(pedido, vazio)
            let texto = resultado.texto(aPartirDe: 1)
            #expect(texto.contains("`buscar_memoria`"), "\(pedido)")
            #expect(texto.contains("</investigacao>"), "\(pedido)")
            #expect(!resultado.temPessoal && resultado.cartao == nil && resultado.achados.isEmpty, "\(pedido)")
        }
    }

    @Test func umaFonteOuOIndiceQueFalhaEDitoNoFimEOResto() async throws {
        var comFalha = retrato()
        comFalha.falhas = [FalhaDaFonte(fonte: "Pendências", motivo: "arquivo estragado")]
        let investigador = investigador(comFalha, indiceQuebrado: true)
        let texto = try await investigador.responder(
            .relacoes(alvo: "Ana", pessoais: false, limite: 10), alcance: .doAssunto(pessoais: false)
        ).texto(aPartirDe: 1)
        #expect(texto.contains("Entendi \"Ana\" como a pessoa Ana."))
        #expect(texto.contains("Não consegui ler: Pendências (arquivo estragado); Índice ("))
        #expect(texto.contains("A resposta pode estar incompleta.\n</investigacao>"))
    }

    @Test func relacoesTrazemOsTrechosDoIndiceNumeradosDaConversa() async throws {
        let trechos = [trecho(.conversa, "Conversa sobre SQLite", "o índice sqlite ficou rápido", 9)]
        let resultado = try await responder(
            .relacoes(alvo: "sqlite índice", pessoais: false, limite: 10), retrato(), trechos: trechos
        )
        let texto = resultado.texto(aPartirDe: 7)
        #expect(resultado.achados.map(\.trecho.titulo) == ["Conversa sobre SQLite"])
        #expect(texto.contains("Documentos, encontrados no Índice:\n[7] conversa · 20/09/2026 · thiago/agente"))
        #expect(texto.contains("Entendi \"sqlite índice\" como um tema."))
    }

    @Test func validarMostraOSinalPedeAClassificacaoEDaOCartaoSoNumAssunto() async throws {
        var comHipotese = retrato()
        comHipotese.hipoteses = [
            Hipotese(numero: 3, texto: "O índice SQLite está lento", criada: Self.agora - dia, procedencia: procedencia()),
        ]
        comHipotese.pendencias = [Pendencia(
            tipo: .euDevo, titulo: "Medir o índice SQLite", desde: Self.agora - 3 * dia, situacao: .feita,
            concluida: Self.agora - dia, procedencia: procedencia()
        )]
        let pedido = PedidoDeInvestigacao.validar(hipotese: "h3", pessoais: false, limite: 10)
        let resultado = try await responder(pedido, comHipotese, trechos: [trecho(.doc, "Notas do índice SQLite", "lento", 5)])
        let texto = resultado.texto(aPartirDe: 1)
        #expect(texto.contains("Hipótese H3 (aberta · anotada em 20/09/2026 · sem projeto): O índice SQLite está lento"))
        #expect(texto.contains("Pendência feita"))
        #expect(texto.contains("Trechos do Índice:\n[1] doc"))
        #expect(texto.contains("</investigacao>\nDiga quais Evidências apoiam e quais contradizem"))
        let cartao = try #require(resultado.cartao)
        #expect(cartao.numero == 3 && cartao.situacao == .aguardando)
        #expect(cartao.porFonte == ["Diário": 1, "Pendência": 1, "Índice": 1])
        #expect(cartao.evidencias.count == 3)

        for alcance in [AlcanceDaInvestigacao.daSessaoSozinha(pessoais: false, comPendencias: true), .doClaudeCode] {
            #expect(try await responder(pedido, comHipotese, alcance: alcance).cartao == nil)
        }
        let semNumero = try await responder(.validar(hipotese: "H9", pessoais: false, limite: 5), comHipotese)
        #expect(semNumero.texto(aPartirDe: 1).contains("Não achei a hipótese H9. Abertas ao alcance: H3."))
        #expect(semNumero.cartao == nil)
        let avulsa = try await responder(.validar(hipotese: "índice sqlite lento", pessoais: false, limite: 5), comHipotese)
        #expect(avulsa.texto(aPartirDe: 1).contains("Evidências para: \"índice sqlite lento\""))
        #expect(avulsa.cartao == nil)
    }

    @Test func contradicoesDizemQueSaoParesParaConferirEOndeResolver() async throws {
        var comPar = retrato()
        comPar.hipoteses = [
            Hipotese(numero: 1, texto: "cache do build frio quebra", situacao: .confirmada, criada: Self.agora - 9 * dia,
                     concluida: Self.agora - 8 * dia, procedencia: procedencia()),
            Hipotese(numero: 2, texto: "cache do build frio não quebra", situacao: .refutada, criada: Self.agora - 3 * dia,
                     concluida: Self.agora - 2 * dia, procedencia: procedencia()),
        ]
        let texto = try await responder(.contradicoes(projeto: nil, tema: "cache build", pessoais: false, limite: 8), comPar)
            .texto(aPartirDe: 1)
        #expect(texto.contains("Hipótese confirmada contra refutada. Resolver em Ajustes › Memória › Hipóteses."))
        #expect(texto.contains("Mais novo: "))
        #expect(texto.contains("</investigacao>\nCada um é um par para conferir"))
    }

    @Test func oResultadoMostraARegraOVigiaEOPRForaDoHistorico() async throws {
        var comRegistro = retrato()
        let evento = Evento(
            id: "ci:1", assunto: "ci", repositorio: Self.repo, tipo: .ciFalhou, titulo: "CI falhou na main", detalhe: "log",
            url: "", autorConfiavel: true
        )
        let pr = PullRequest(numero: 4, url: "https://github.com/thiago/agente/pull/4", branch: "agente/4")
        comRegistro.registros = [
            Registro(quando: Self.agora - 40 * dia, evento: evento, situacao: .publicado, detalhe: "corrigi", pullRequest: pr),
        ]
        let texto = try await responder(.resultado(pr: "thiago/agente#4", repositorio: nil, pergunta: nil), comRegistro)
            .texto(aPartirDe: 1)
        #expect(texto.contains("Problema: CI falhou · CI falhou na main"))
        #expect(texto.contains("Feito: publicado, PR https://github.com/thiago/agente/pull/4"))
        #expect(texto.contains("Estado do PR: sem leitura."))
        #expect(texto.contains("Veredito: sem evidência. Regra: "))
        #expect(texto.contains("O Vigia só acompanha os PRs dos últimos 30 dias."))
        #expect(texto.contains("</investigacao>\nUsei a última leitura do Vigia e do Plano"))

        let outro = try await responder(.resultado(pr: "thiago/agente#99", repositorio: nil, pergunta: nil), comRegistro)
            .texto(aPartirDe: 1)
        #expect(outro.contains("guarda os 200 Registros mais novos, e o PR thiago/agente#99 não está entre eles"))
    }

    @Test func aRetomadaPoeConversasSolucoesEDocumentosAntesEFicaComCinco() async throws {
        let trechos = [
            trecho(.memoria, "nota um", "índice", 20), trecho(.doc, "documento", "índice", 19), trecho(.regra, "regra", "índice", 18),
            trecho(.conversa, "conversa", "índice", 17), trecho(.solucao, "solução", "índice", 16),
            trecho(.estilo, "estilo", "índice", 15), trecho(.memoria, "nota dois", "índice", 14),
            trecho(.conversa, "antiga", "índice", 13, dias: 25),
        ]
        let assuntos = [AssuntoLigavel(codigo: "A2", titulo: "Índice")]
        let pedido = PedidoDeInvestigacao.retomada(descricao: nil, projeto: nil, dias: 14, pessoais: false)
        let resultado = try await responder(pedido, retrato(), trechos: trechos, assuntos: assuntos)
        let texto = resultado.texto(aPartirDe: 1)
        #expect(Set(resultado.achados.map(\.trecho.titulo)) == ["documento", "conversa", "solução", "nota um", "regra"])
        #expect(texto.contains("Próximo passo: nenhum próximo passo registrado."))
        #expect(texto.contains("Assuntos que podem ajudar (leia com `ver_assunto`): A2."))
        #expect(!texto.contains("Índice\n"))
        let sozinha = try await responder(
            pedido, retrato(), trechos: trechos, alcance: .daSessaoSozinha(pessoais: false, comPendencias: true), assuntos: assuntos
        ).texto(aPartirDe: 1)
        #expect(!sozinha.contains("Assuntos que podem ajudar"))
    }

    @Test func osBloqueiosMostramACategoriaAOrigemEOProximoPasso() async throws {
        var comObjetivo = retrato()
        comObjetivo.topicos.append(TopicoDoAcervo(documento: .projeto(Self.repo), secao: "Objetivos", texto: "Publicar o índice novo"))
        comObjetivo.pendencias = [Pendencia(
            tipo: .meDevem, titulo: "Revisão do índice pela Ana", pessoas: ["Ana"], projeto: Self.repo.description,
            desde: Self.agora - 5 * dia, procedencia: procedencia()
        )]
        let texto = try await responder(.bloqueios(objetivo: "índice novo", projeto: nil, pessoais: false), comObjetivo)
            .texto(aPartirDe: 1)
        #expect(texto.contains("- Objetivo (Memória de thiago/agente): Publicar o índice novo"))
        #expect(texto.contains("• depende de outra pessoa: "))
        #expect(texto.contains("[Pendência · 16/09/2026 · thiago/agente] Revisão do índice pela Ana · desde 16/09/2026"))
    }

    @Test func muitasDecisoesSaoCortadasInteirasEContadas() async throws {
        var cheio = retrato()
        cheio.episodios = (0..<40).map { numero in
            Episodio(
                tipo: .decisao, quando: Self.agora - Double(numero) * 3_600, titulo: "decisão \(numero)",
                resumo: String(repeating: "motivo longo ", count: 60), procedencia: procedencia()
            )
        }
        let texto = try await responder(
            .decisoes(pergunta: nil, projeto: nil, periodo: nil, pessoais: false, limite: 20), cheio
        ).texto(aPartirDe: 1)
        #expect(texto.count <= Corte.maximoDaResposta)
        #expect(texto.contains("ficaram de fora. Estreite com `pergunta`, `projeto`, `de` e `ate`."))
        #expect(texto.contains("decisão 0\n"))
    }

    @Test func oAcervoDoAppLeTudoSemGravarEUmaFonteQuebradaNaoDerrubaAsOutras() async throws {
        let documento = DocumentoFalso(ModeloInicial.memoria + "\n## Trabalho\n\n- Uso SQLite\n")
        let fichas = FichasFalsas()
        let diario = DiarioFalso(Episodios(), estragado: true)
        let pendencias = PendenciasFalsas()
        var hipoteses = Hipoteses()
        _ = try hipoteses.registrar(
            texto: "o cache quebra", comoConfirmar: "", projeto: nil, pessoas: [], pessoal: false, procedencia: procedencia(),
            em: Self.agora
        )
        let caderno = HipotesesFalsas(hipoteses)
        let projetos = ProjetosFalsos()
        let antes = documento.documento.texto
        let acervo = AcervoDoApp(
            diario: Diario(arquivo: diario), livro: Livro(arquivo: pendencias),
            caderno: Caderno(arquivo: documento, fichas: fichas),
            projetos: CadernoDeProjetos(arquivos: projetos, conhecidos: { [Self.repo] }), condutor: nil,
            estado: { Estado() }, agendador: nil, acompanhador: nil, hipoteses: CadernoDeHipoteses(arquivo: caderno)
        )
        let retrato = await acervo.retrato(agora: Self.agora, fuso: TimeZone(identifier: "UTC")!)
        #expect(retrato.topicos.contains { $0.texto == "Uso SQLite" && $0.procedencia != nil })
        #expect(retrato.hipoteses.map(\.codigo) == ["H1"])
        #expect(retrato.falhas.map(\.fonte) == ["Diário"])
        #expect(retrato.agente != nil)
        #expect(documento.documento.texto == antes)
        #expect(fichas.gravacoes == 0 && caderno.gravacoes == 0)
        #expect(pendencias.estado.withLock { $0.gravacoes } == 0)
        #expect(diario.estado.withLock { $0.gravacoes } == 0)
        // Sem componente nenhum, tudo vazio e sem falha.
        let nada = await AcervoDoApp(
            diario: nil, livro: nil, caderno: nil, projetos: nil, condutor: nil, estado: { nil }, agendador: nil,
            acompanhador: nil, hipoteses: nil
        ).retrato(agora: Self.agora, fuso: .gmt)
        #expect(nada.falhas.isEmpty && nada.topicos.isEmpty && nada.agente == nil)
    }
}
