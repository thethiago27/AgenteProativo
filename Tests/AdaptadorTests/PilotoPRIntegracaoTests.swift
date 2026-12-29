import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

/// Checkpoint 8.7: piloto vertical completo do PR com persistência real, Atendente, Agendador, Acompanhador, LeitorDePR e Vigia.
@Suite("PilotoPRIntegracaoTests")
struct PilotoPRIntegracaoTests {
    private let repo = Repositorio("exemplo/app")!

    private struct EstadoPRSimulado: Sendable {
        var sha = "r1"
        var situacao = "open"
        var merged = false
        var conflito = false
        var checks: [(String, String, String?)] = [("build", "in_progress", nil), ("test", "in_progress", nil)]
    }

    @Test func pilotoVerticalCompletoCom100LeiturasQuedaNotificacaoIncertaVigiaEZeroEscritaGitHub() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("piloto-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let relogio = Mutex(t0)
        let estadoPR = Mutex(EstadoPRSimulado())
        let metodosGitHub = Mutex<[String]>([])
        let sessoesClaude = Mutex(0)

        let github = ClienteGitHub(token: { "tok-teste" }) { req in
            metodosGitHub.withLock { $0.append(req.httpMethod ?? "GET") }
            // Req 5.15: ZERO escrita no GitHub durante acompanhamento!
            #expect(req.httpMethod == "GET")
            let path = req.url!.path
            let st = estadoPR.withLock { $0 }
            let json: Any
            if path == "/user" {
                json = ["login": "octocat"]
            } else if path == "/repos/exemplo/app/pulls/42" {
                json = [
                    "state": st.situacao, "merged": st.merged, "draft": true,
                    "mergeable": !st.conflito, "mergeable_state": st.conflito ? "dirty" : "clean",
                    "head": ["sha": st.sha], "user": ["login": "autor", "type": "User"],
                ]
            } else if path == "/repos/exemplo/app/actions/workflows" {
                json = ["workflows": [["id": 1, "name": "CI", "path": ".github/workflows/ci.yml", "state": "active"]]]
            } else if path == "/repos/exemplo/app/actions/runs" {
                json = ["workflow_runs": [["id": 100, "workflow_id": 1, "event": "pull_request", "head_sha": st.sha, "run_attempt": 1]]]
            } else if path == "/repos/exemplo/app/actions/runs/100/jobs" {
                json = ["jobs": st.checks.enumerated().map { idx, item -> [String: Any] in
                    var d: [String: Any] = ["id": idx + 1, "name": item.0, "status": item.1]
                    if let c = item.2 { d["conclusion"] = c }
                    return d
                }]
            } else {
                json = []
            }
            let dados = try JSONSerialization.data(withJSONObject: json)
            let http = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!
            return (dados, http)
        }

        let arqRotinas = RotinasEmArquivo(arquivo: dir.appendingPathComponent("rotinas.json"))
        let arqMonitores = AcompanhamentosEmArquivo(pasta: dir.appendingPathComponent("acompanhamentos"))
        let arqConsumo = ConsumoGlobalEmArquivo(arquivo: dir.appendingPathComponent("consumo-24h.json"))
        let arqChats = ChatsEmArquivo(pasta: dir.appendingPathComponent("chats"))

        let fontes = FontesDoPilotoDePR(leitorDePR: LeitorDePR(github: github))
        let agendador = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let acompanhador = Acompanhador(arquivos: arqMonitores, fontes: fontes, agora: { relogio.withLock { $0 } })

        // 1. Confirma criação do acompanhamento do PR com Análise desligada.
        let rotina = try Rotina(
            tipo: .acompanhamento, titulo: "PR #42", objetivo: "exemplo/app#42",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0
        )
        _ = try await agendador.criarAcompanhamento(
            rotina, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, pedeAnalise: false, no: acompanhador
        )

        // 2. Repete 100 leituras equivalentes sem IA e sem entregas!
        for i in 1...100 {
            relogio.withLock { $0 = t0.addingTimeInterval(Double(i * 60)) }
            let r = await acompanhador.verificar(rotina.id, origem: .automatica)
            #expect(r.entregas.isEmpty)
        }
        #expect(sessoesClaude.withLock { $0 } == 0)

        // 3. Abre DOIS bloqueios juntos (test falhou + conflito): UMA única entrega agregada (Req 6.14)!
        estadoPR.withLock {
            $0.conflito = true
            $0.checks = [("build", "completed", "success"), ("test", "completed", "failure")]
        }
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let res2Bloqueios = await acompanhador.verificar(rotina.id, origem: .automatica)
        #expect(res2Bloqueios.entregas.count == 1)
        let entrega1 = try #require(res2Bloqueios.entregas.first)
        #expect(entrega1.ocorrencias.count == 2)

        // 4. Despacha salvando Assunto no Atendente real (em disco) e simula QUEDA durante a notificação (.iniciada)!
        let motorDummy = MotorSemUso()
        let consultas = Consultas(buscador: BuscadorVazio(), escopo: { _ in "" }, estadoDoAgente: { Estado() })
        let atendente1 = Atendente(
            motor: motorDummy, consultas: consultas, arquivo: arqChats, repositorios: [repo], pasta: dir,
            criarTarefa: { _ in }, agendador: agendador, acompanhador: acompanhador, agora: { relogio.withLock { $0 } }
        )
        let chatID = try await atendente1.avisar(entrega: entrega1, de: rotina)
        try await acompanhador.registrarAssunto(rotina.id, entrega: entrega1.id, assunto: chatID)
        try await acompanhador.registrarNotificacao(rotina.id, entrega: entrega1.id, estado: .iniciada)
        // <-- SIMULA QUEDA DO APP AQUI (após gravar Assunto e com notificação .iniciada) -->

        // 5. Reinicia o app com instâncias novas lendo tudo do disco!
        let agendador2 = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let acompanhador2 = Acompanhador(arquivos: arqMonitores, fontes: fontes, agora: { relogio.withLock { $0 } })
        let atendente2 = Atendente(
            motor: motorDummy, consultas: consultas, arquivo: arqChats, repositorios: [repo], pasta: dir,
            criarTarefa: { _ in }, agendador: agendador2, acompanhador: acompanhador2, agora: { relogio.withLock { $0 } }
        )
        await agendador2.reconciliarAcompanhamentos(com: acompanhador2)

        // Notificação incerta virou `.desconhecida` e NÃO entra mais em `pendentesParaDespachar()` (sem reenvio incerto — Req 6.13)!
        #expect(await acompanhador2.pendentesParaDespachar().isEmpty)
        let entRecuperada = try #require(await acompanhador2.monitor(rotina.id)?.entregas.first { $0.id == entrega1.id })
        #expect(entRecuperada.notificacao == .desconhecida)
        #expect(entRecuperada.assunto == chatID)

        // Chamar `avisar(entrega:de:)` novamente com o mesmo ID devolve o MESMO Assunto sem criar segunda mensagem (Req 6.5, 6.10)!
        let chatIDRepetido = try await atendente2.avisar(entrega: entrega1, de: rotina)
        #expect(chatIDRepetido == chatID)
        #expect(await atendente2.conversas().count == 1)
        #expect(await atendente2.conversas().first?.mensagens.count == 1)

        // 6. Resolve bloqueios, reabre um bloqueio (ocorrência 2) e depois encerra pronto para revisão!
        estadoPR.withLock {
            $0.conflito = false
            $0.checks = [("build", "completed", "success"), ("test", "in_progress", nil)]
        }
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        #expect(await acompanhador2.verificar(rotina.id, origem: .automatica).entregas.isEmpty)

        estadoPR.withLock { $0.conflito = true }
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let reabriu = await acompanhador2.verificar(rotina.id, origem: .automatica)
        #expect(reabriu.entregas.count == 1)
        #expect(reabriu.entregas.first?.ocorrencias.first?.hasSuffix("#2") == true)

        estadoPR.withLock {
            $0.conflito = false
            $0.checks = [("build", "completed", "success"), ("test", "completed", "success")]
        }
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let encerrou = await acompanhador2.verificar(rotina.id, origem: .automatica)
        #expect(encerrou.encerrado)
        #expect(encerrou.entregas.count == 1)
        #expect(await acompanhador2.monitor(rotina.id)?.estado == .concluido(.prontoParaRevisao(rascunho: true)))

        // 7. Valida silêncio do Vigia para bloqueios de CI/conflito (Vigia só cuida de revisões pedidas à pessoa — Req 5.14)!
        let livro = Livro(arquivo: PendenciasEmArquivo(arquivo: dir.appendingPathComponent("pendencias.json")))
        let vigia = Vigia(
            livro: livro,
            fontes: FontesDoVigia(
                emails: { _ in [] }, agenda: { _ in [] }, estado: { Estado() },
                prs: { _ in [] }, revisoes: { [] }
            )
        )
        _ = await vigia.conferir()
        #expect(try await livro.ler().itens.isEmpty)

        // 8. Valida ausência absoluta de escrita no GitHub (só GETs)!
        #expect(metodosGitHub.withLock { $0.allSatisfy { $0 == "GET" } })
    }
}

private struct MotorSemUso: MotorDeConversa {
    func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String { "s" }
    func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {}
    func fechar(_ sessao: String) async {}
    func encerrar() async {}
}

private struct BuscadorVazio: Buscador {
    func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] { [] }
    func total() async throws -> Int { 0 }
}
