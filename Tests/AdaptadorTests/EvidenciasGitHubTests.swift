import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite("EvidenciasGitHubTests")
struct EvidenciasGitHubTests {
    private let repo = Repositorio("dono/app")!

    private func http(_ url: URL, status: Int = 200, body: String) -> (Data, URLResponse) {
        let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        return (Data(body.utf8), resp)
    }

    @Test func testaLogsDeTestesSuiteVaziaPuladaFalhaSucessoTruncadoDesconhecidoESHAErrado() async throws {
        // Testes unitários do parser e integração com transporte falso do GitHub.
        #expect({
            if case .reprovado = EvidenciasNoGitHub.analisarLogDeTestes("Test run with 0 tests passed", truncado: false) { return true }
            return false
        }())
        #expect({
            if case .reprovado = EvidenciasNoGitHub.analisarLogDeTestes("===== 3 skipped in 0.1s =====", truncado: false) { return true }
            return false
        }())
        #expect({
            if case .reprovado = EvidenciasNoGitHub.analisarLogDeTestes("Executed 5 tests, with 2 failures", truncado: false) { return true }
            return false
        }())
        #expect({
            if case .aprovado(let n, _) = EvidenciasNoGitHub.analisarLogDeTestes("Test run with 14 tests in 2 suites passed", truncado: false) { return n == 14 }
            return false
        }())
        #expect({
            if case .semEvidencia = EvidenciasNoGitHub.analisarLogDeTestes("build finished ok", truncado: false) { return true }
            return false
        }())
        #expect({
            if case .semEvidencia = EvidenciasNoGitHub.analisarLogDeTestes("chunk cortado...", truncado: true) { return true }
            return false
        }())

        // Fluxo completo via EvidenciasNoGitHub: sucesso, tentativa errada, SHA errado, log truncado, acesso revogado e CI sem jobs.
        let modo = Mutex("sucesso")
        let chamouLogs = Mutex(0)

        let github = ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            let atual = modo.withLock { $0 }

            if atual == "semAcesso" {
                return self.http(req.url!, status: 403, body: #"{"message":"Resource not accessible"}"#)
            }
            if path.hasSuffix("/user") {
                return self.http(req.url!, status: 200, body: #"{"login":"bot"}"#)
            }
            if path.hasSuffix("/pulls/5") {
                return self.http(req.url!, status: 200, body: """
                {"number":5,"html_url":"https://github.com/dono/app/pull/5","state":"open","draft":true,"mergeable":true,"mergeable_state":"clean","head":{"ref":"agente/x","sha":"sha-ok"},"base":{"repo":{"full_name":"dono/app"}},"user":{"login":"bot"}}
                """)
            }
            if path.hasSuffix("/actions/workflows") {
                return self.http(req.url!, status: 200, body: #"{"workflows":[{"id":1,"name":"CI","path":".github/workflows/ci.yml","state":"active"}]}"#)
            }
            if path.hasSuffix("/actions/runs") {
                if atual == "ciSemJobs" {
                    return self.http(req.url!, status: 200, body: #"{"workflow_runs":[]}"#)
                }
                let runSHA = atual == "shaErradoRun" ? "sha-outro" : "sha-ok"
                return self.http(req.url!, status: 200, body: """
                {"workflow_runs":[{"id":100,"workflow_id":1,"event":"pull_request","head_sha":"\(runSHA)","run_attempt":2,"status":"completed","conclusion":"success"}]}
                """)
            }
            if path.contains("/attempts/2/jobs") {
                let jobAttempt = atual == "tentativaErrada" ? 1 : 2
                let jobSHA = atual == "shaErradoJob" ? "sha-velho" : "sha-ok"
                let conclusao = atual == "pulada" ? "skipped" : "success"
                return self.http(req.url!, status: 200, body: """
                {"jobs":[{"id":500,"name":"swift-test","head_sha":"\(jobSHA)","run_attempt":\(jobAttempt),"status":"completed","conclusion":"\(conclusao)"}]}
                """)
            }
            if path.hasSuffix("/actions/jobs/500/logs") {
                chamouLogs.withLock { $0 += 1 }
                switch atual {
                case "vazia": return self.http(req.url!, status: 200, body: "collected 0 items")
                case "falha": return self.http(req.url!, status: 200, body: "Test run with 3 tests failed")
                case "desconhecido": return self.http(req.url!, status: 200, body: "tudo lindo sem formato")
                case "truncado": return self.http(req.url!, status: 200, body: String(repeating: "x", count: 400))
                default: return self.http(req.url!, status: 200, body: "Test run with 9 tests in 1 suites passed")
                }
            }
            if path.hasSuffix("/reviews") || path.hasSuffix("/comments") {
                return self.http(req.url!, status: 200, body: "[]")
            }
            return self.http(req.url!, status: 404, body: #"{"message":"not found"}"#)
        }

        let leitorPR = LeitorDePR(github: github)
        let evidencias = EvidenciasNoGitHub(github: github, leitorDePR: leitorPR, maximoDeBytes: 120)

        // 0. Acompanhamento comum (LeitorDePR) NUNCA baixa logs (Req 4.12)!
        var cachePR = CacheDeLeitura()
        _ = try await leitorPR.ler(repo, numero: 5, cache: &cachePR)
        #expect(chamouLogs.withLock { $0 } == 0)

        // 1. Sucesso
        let ok = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .aprovado(let n, _) = ok { return n == 9 }; return false }())
        #expect(chamouLogs.withLock { $0 } == 1)

        // 2. Suíte vazia
        modo.withLock { $0 = "vazia" }
        let vazia = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .reprovado = vazia { return true }; return false }())

        // 3. Pulada
        modo.withLock { $0 = "pulada" }
        let pulada = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .reprovado = pulada { return true }; return false }())

        // 4. Falha
        modo.withLock { $0 = "falha" }
        let falha = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .reprovado = falha { return true }; return false }())

        // 5. Formato desconhecido
        modo.withLock { $0 = "desconhecido" }
        let desc = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .semEvidencia = desc { return true }; return false }())

        // 6. Log truncado
        modo.withLock { $0 = "truncado" }
        let trunc = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .semEvidencia = trunc { return true }; return false }())

        // 7. SHA errado no job e tentativa errada
        modo.withLock { $0 = "shaErradoJob" }
        let shaErrado = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .reprovado = shaErrado { return true }; return false }())

        modo.withLock { $0 = "tentativaErrada" }
        let tentErrada = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .reprovado = tentErrada { return true }; return false }())

        // 8. CI sem jobs não aprova!
        modo.withLock { $0 = "ciSemJobs" }
        let ciSem = try await evidencias.ciDoPR(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .semTrabalhos = ciSem { return true }; return false }())
        let semExecucoes = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        #expect({ if case .semExecucoes = semExecucoes { return true }; return false }())

        // 9. Acesso revogado
        modo.withLock { $0 = "semAcesso" }
        await #expect(throws: ErroDeEvidencia.self) {
            _ = try await evidencias.evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        }
    }

    // MARK: Logs como o GitHub os entrega

    /// O GitHub põe a hora em cada linha, e os programas de teste colorem a saída.
    private func comHora(_ log: String) -> String {
        "\u{FEFF}" + log.split(separator: "\n", omittingEmptySubsequences: false).map { "2026-12-28T10:11:12.1234567Z \($0)" }.joined(separator: "\n")
    }

    private func aprovados(_ log: String) -> Int? {
        if case let .aprovado(n, _) = EvidenciasNoGitHub.analisarLogDeTestes(log, truncado: false) { n } else { nil }
    }

    private func reprovou(_ log: String) -> Bool {
        if case .reprovado = EvidenciasNoGitHub.analisarLogDeTestes(log, truncado: false) { true } else { false }
    }

    @Test func reconheceJestVitestEGoComAHoraDoGitHubECores() {
        #expect(aprovados(comHora("Test Suites: 2 passed, 2 total\nTests:       10 passed, 10 total\nTime: 1 s")) == 10)
        #expect(aprovados(comHora("\u{1B}[1mTests:       \u{1B}[22m\u{1B}[1m\u{1B}[32m7 passed\u{1B}[39m\u{1B}[22m, 7 total")) == 7)
        #expect(aprovados(comHora("\u{1B}[2m      Tests \u{1B}[22m \u{1B}[1m\u{1B}[32m12 passed\u{1B}[39m\u{1B}[22m\u{1B}[90m (12)\u{1B}[39m")) == 12)
        #expect(reprovou(comHora("Tests:       1 failed, 9 passed, 10 total")))
        #expect(reprovou(comHora("      Tests  1 failed | 11 passed (12)")))

        #expect(aprovados(comHora("=== RUN   TestA\n--- PASS: TestA (0.00s)\n--- PASS: TestB (0.00s)\nPASS\nok  \texemplo/x\t0.5s")) == 2)
        #expect(reprovou(comHora("--- PASS: TestA (0.00s)\n--- FAIL: TestB (0.00s)\nFAIL")))
        #expect(reprovou(comHora("--- SKIP: TestA (0.00s)\nok  \texemplo/x\t0.5s")))
    }

    @Test func pacoteGoSemTestesNaoReprovaOsOutros() {
        #expect(aprovados("?   \texemplo/cmd\t[no test files]\n--- PASS: TestA (0.00s)\nok  \texemplo/x\t0.5s") == 1)
        #expect(reprovou("?   \texemplo/cmd\t[no test files]"))
        // Sem `-v`, o Go só diz quais pacotes passaram.
        #expect(aprovados("?   \texemplo/cmd\t[no test files]\nok  \texemplo/x\t0.5s\nok  \texemplo/y\t(cached)") == 2)
        #expect(aprovados("ok  \texemplo/x\t0.5s [no tests to run]") == nil)
        #expect(reprovou("ok  \texemplo/x\t0.5s\nFAIL\texemplo/y [build failed]\nFAIL"))
    }

    /// Um commit com vários trabalhos de CI. O nome diz o log de cada um; nulo é um trabalho pulado.
    private func evidencias(_ trabalhos: [(nome: String, log: String?)]) -> EvidenciasNoGitHub {
        let github = ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/pulls/5") {
                return self.http(req.url!, body: """
                {"number":5,"html_url":"u","state":"open","draft":true,"head":{"ref":"agente/x","sha":"sha-ok"},"base":{"repo":{"full_name":"dono/app"}},"user":{"login":"bot"}}
                """)
            }
            if path.hasSuffix("/actions/runs") {
                return self.http(req.url!, body: """
                {"workflow_runs":[{"id":100,"workflow_id":1,"event":"pull_request","head_sha":"sha-ok","run_attempt":1,"status":"completed","conclusion":"success"}]}
                """)
            }
            if path.hasSuffix("/jobs") {
                let jobs = trabalhos.enumerated().map { indice, trabalho in
                    """
                    {"id":\(indice),"name":"\(trabalho.nome)","head_sha":"sha-ok","run_attempt":1,"status":"completed","conclusion":"\(trabalho.log == nil ? "skipped" : "success")"}
                    """
                }
                return self.http(req.url!, body: "{\"jobs\":[\(jobs.joined(separator: ","))]}")
            }
            let id = Int(path.split(separator: "/").dropLast().last ?? "") ?? 0
            return self.http(req.url!, body: trabalhos[id].log ?? "")
        }
        return EvidenciasNoGitHub(github: github)
    }

    @Test func trabalhoSemTestesNaoAnulaOQueRodou() async throws {
        let testes = "Test run with 9 tests in 1 suites passed"
        func ler(_ trabalhos: [(nome: String, log: String?)]) async throws -> EvidenciaDeTestes {
            try await evidencias(trabalhos).evidenciasDeTestes(em: repo, numero: 5, shaEsperado: "sha-ok")
        }
        for trabalhos: [(nome: String, log: String?)] in [
            [("lint", "tudo certo"), ("build", testes)],
            [("deploy", nil), ("build", testes)],
        ] {
            let lido = try await ler(trabalhos)
            #expect({ if case .aprovado(9, _) = lido { true } else { false } }(), "\(lido)")
        }
        // Ninguém rodou testes, ou um deles falhou: segue sem aprovar.
        let nenhum = try await ler([("lint", "tudo certo"), ("build", "compilou")])
        #expect({ if case .semEvidencia = nenhum { true } else { false } }(), "\(nenhum)")
        let falhou = try await ler([("lint", "tudo certo"), ("build", testes), ("api", "Test run with 3 tests failed")])
        #expect({ if case .reprovado = falhou { true } else { false } }(), "\(falhou)")
        // Com o nome dizendo que é de testes, ele tem que mostrar que rodou.
        let mudo = try await ler([("test-a", testes), ("test-b", "tudo certo")])
        #expect({ if case .semEvidencia = mudo { true } else { false } }(), "\(mudo)")
    }
}
