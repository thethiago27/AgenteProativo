import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

private final class ServidorGitHubFalso: Sendable {
    struct Resposta: Sendable {
        let status: Int
        let corpo: Data
        let etag: String?
        let link: String?
        let headers: [String: String]

        init(status: Int = 200, json: Any? = nil, etag: String? = nil, link: String? = nil, headers: [String: String] = [:]) {
            self.status = status
            if let json {
                self.corpo = try! JSONSerialization.data(withJSONObject: json)
            } else {
                self.corpo = Data()
            }
            self.etag = etag
            self.link = link
            self.headers = headers
        }
    }

    private let handler: @Sendable (URLRequest, Int) -> Resposta
    let chamadas = Mutex<[URLRequest]>([])

    init(_ handler: @escaping @Sendable (URLRequest, Int) -> Resposta) {
        self.handler = handler
    }

    func cliente(token: String = "token-teste") -> ClienteGitHub {
        ClienteGitHub(token: { token }) { [self] req in
            let indice = chamadas.withLock { lista -> Int in
                lista.append(req)
                return lista.count
            }
            let r = handler(req, indice)
            var h = r.headers
            if let etag = r.etag { h["ETag"] = etag }
            if let link = r.link { h["Link"] = link }
            let http = HTTPURLResponse(url: req.url!, statusCode: r.status, httpVersion: nil, headerFields: h)!
            return (r.corpo, http)
        }
    }
}

@Suite("LeitorDePRTests")
struct LeitorDePRTests {
    private let repo = Repositorio("exemplo/app")!

    @Test func condicional304ComIfNoneMatchESemLogsNemDiff() async throws {
        let servidor = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            let inm = req.value(forHTTPHeaderField: "If-None-Match")
            // Nunca baixa logs nem diff!
            #expect(!path.contains("/logs"))
            #expect(!path.contains("/files"))
            #expect(req.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")

            if path == "/user" {
                return .init(json: ["login": "octocat"])
            }
            if path == "/repos/exemplo/app/pulls/42" {
                if inm == "\"etag-pr\"" { return .init(status: 304, etag: "\"etag-pr\"") }
                return .init(json: [
                    "state": "open", "merged": false, "draft": true,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "sha1"], "user": ["login": "autor", "type": "User"],
                ], etag: "\"etag-pr\"")
            }
            if path == "/repos/exemplo/app/actions/workflows" {
                if inm == "\"etag-wf\"" { return .init(status: 304, etag: "\"etag-wf\"") }
                return .init(json: [
                    "workflows": [["id": 10, "name": "CI", "path": ".github/workflows/ci.yml", "state": "active"]],
                ], etag: "\"etag-wf\"")
            }
            if path == "/repos/exemplo/app/actions/runs" {
                if inm == "\"etag-runs\"" { return .init(status: 304, etag: "\"etag-runs\"") }
                return .init(json: [
                    "workflow_runs": [
                        ["id": 101, "workflow_id": 10, "event": "pull_request", "head_sha": "sha1", "run_attempt": 1],
                        ["id": 102, "workflow_id": 10, "event": "pull_request", "head_sha": "sha1", "run_attempt": 2],
                    ],
                ], etag: "\"etag-runs\"")
            }
            if path == "/repos/exemplo/app/actions/runs/101/jobs" {
                return .init(json: [
                    "jobs": [
                        ["id": 1, "name": "test (macos-15, swift 6.0)", "status": "completed", "conclusion": "failure"],
                        ["id": 2, "name": "test (macos-15, swift 6.2)", "status": "completed", "conclusion": "failure"],
                    ],
                ], etag: "\"etag-j101\"")
            }
            if path == "/repos/exemplo/app/actions/runs/102/jobs" {
                if inm == "\"etag-j102\"" { return .init(status: 304, etag: "\"etag-j102\"") }
                return .init(json: [
                    "jobs": [
                        ["id": 3, "name": "test (macos-15, swift 6.0)", "status": "completed", "conclusion": "success"],
                        ["id": 4, "name": "test (macos-15, swift 6.2)", "status": "completed", "conclusion": "failure"],
                    ],
                ], etag: "\"etag-j102\"")
            }
            if path == "/repos/exemplo/app/pulls/42/reviews" {
                if inm == "\"etag-rev\"" { return .init(status: 304, etag: "\"etag-rev\"") }
                return .init(json: [
                    ["id": 500, "user": ["login": "bia", "type": "User"], "state": "CHANGES_REQUESTED", "body": "Ajuste X", "submitted_at": "2026-12-28T10:00:00Z"],
                    ["id": 501, "user": ["login": "bia", "type": "User"], "state": "DISMISSED", "body": "", "submitted_at": "2026-12-28T11:00:00Z"],
                    ["id": 502, "user": ["login": "carlos", "type": "User"], "state": "APPROVED", "body": "   ", "submitted_at": "2026-12-28T12:00:00Z"],
                ], etag: "\"etag-rev\"")
            }
            if path == "/repos/exemplo/app/issues/42/comments" {
                return .init(json: [
                    ["id": 600, "user": ["login": "ana", "type": "User"], "body": "Comentário com texto secreto", "created_at": "2026-12-28T10:05:00Z"],
                    ["id": 601, "user": ["login": "ana", "type": "User"], "body": "  ", "created_at": "2026-12-28T10:06:00Z"],
                ], etag: "\"etag-ic\"")
            }
            if path == "/repos/exemplo/app/pulls/42/comments" {
                return .init(json: [], etag: "\"etag-pc\"")
            }
            return .init(status: 404, json: ["message": "not found"])
        }

        let leitor = LeitorDePR(github: servidor.cliente())
        var cache = CacheDeLeitura()

        // 1ª leitura: sem If-None-Match (nenhum 304).
        let r1 = try await leitor.ler(repo, numero: 42, cache: &cache)
        #expect(r1.leitura.completa)
        #expect(r1.respostas304 >= 1) // revalidação do SHA no fim já acerta 304 do PR!
        guard case let .pr(fatos1) = r1.leitura.campos else { Issue.record("Esperava fatos de PR"); return }
        // Matriz semelhante separada, e tentativa mais recente vence (6.0 -> sucesso, 6.2 -> falha).
        #expect(fatos1.checks.count == 2)
        #expect(fatos1.checks.first { $0.trabalho.nome == "test (macos-15, swift 6.0)" }?.estado == .sucesso)
        #expect(fatos1.checks.first { $0.trabalho.nome == "test (macos-15, swift 6.2)" }?.estado == .falha)
        // Revisão dispensada e aprovação posterior registradas; corpo descartado; possuiTexto preservado.
        #expect(fatos1.interacoes.first { $0.id == 501 }?.decisao == .dispensada)
        #expect(fatos1.interacoes.first { $0.id == 502 }?.decisao == .aprovada)
        #expect(fatos1.interacoes.first { $0.id == 502 }?.possuiTexto == false)
        #expect(fatos1.interacoes.first { $0.id == 600 }?.possuiTexto == true)
        #expect(fatos1.interacoes.first { $0.id == 601 }?.possuiTexto == false)
        // Texto do comentário nunca entra na forma canônica.
        let canonico = FormaCanonica.json(r1.leitura.campos, versao: 1)
        #expect(!canonico.contains("Comentário com texto secreto"))
        #expect(!canonico.contains("Ajuste X"))

        // 2ª leitura: usa If-None-Match e recebe 304 produzindo a mesma leitura!
        let r2 = try await leitor.ler(repo, numero: 42, cache: &cache)
        #expect(r2.leitura == r1.leitura)
        #expect(r2.respostas304 >= 4)
    }

    @Test func paginasForaDeOrdemE304ApenasDoPR() async throws {
        let chamadasPR = Mutex(0)
        let invertido = Mutex(false)
        let servidor = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            let page = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value ?? "1"
            let inm = req.value(forHTTPHeaderField: "If-None-Match")
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/1" {
                let n = chamadasPR.withLock { $0 += 1; return $0 }
                if n > 1 && inm == "\"pr1\"" { return .init(status: 304, etag: "\"pr1\"") }
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s1"], "user": ["login": "autor", "type": "User"],
                ], etag: "\"pr1\"")
            }
            if path == "/repos/exemplo/app/actions/workflows" {
                return .init(json: ["workflows": [["id": 1, "name": "CI", "path": "ci.yml", "state": "active"]]])
            }
            if path == "/repos/exemplo/app/actions/runs" {
                return .init(json: ["workflow_runs": [["id": 10, "workflow_id": 1, "event": "push", "head_sha": "s1", "run_attempt": 1]]])
            }
            if path == "/repos/exemplo/app/actions/runs/10/jobs" {
                let inv = invertido.withLock { $0 }
                let jA: [String: Any] = ["id": 1, "name": "job-a", "status": "completed", "conclusion": "success"]
                let jB: [String: Any] = ["id": 2, "name": "job-b", "status": "completed", "conclusion": "success"]
                if page == "1" {
                    return .init(json: ["jobs": [inv ? jB : jA]], link: "<https://api.github.com/repos/exemplo/app/actions/runs/10/jobs?page=2>; rel=\"next\"")
                }
                return .init(json: ["jobs": [inv ? jA : jB]])
            }
            if path == "/repos/exemplo/app/pulls/1/reviews" { return .init(json: []) }
            if path.hasSuffix("/comments") { return .init(json: []) }
            return .init(status: 404)
        }

        let leitor = LeitorDePR(github: servidor.cliente())
        var cache = CacheDeLeitura()
        let r1 = try await leitor.ler(repo, numero: 1, cache: &cache)
        invertido.withLock { $0 = true }
        let r2 = try await leitor.ler(repo, numero: 1, cache: &cache)
        // Mesmo com 304 apenas no PR e páginas em ordem invertida nos jobs, as leituras são idênticas!
        #expect(r1.leitura.completa && r2.leitura.completa)
        #expect(r1.leitura == r2.leitura)
    }

    @Test func semWorkflowAtivoSeparadoDeChecksDesconhecidosEPaginasTruncadas() async throws {
        // Caso 1: PR aberto sem workflow ativo -> completa com checks vazio (Sem checks).
        let servSemWF = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/2" {
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s2"], "user": ["login": "autor", "type": "User"],
                ])
            }
            if path == "/repos/exemplo/app/actions/workflows" { return .init(json: ["workflows": []]) }
            if path == "/repos/exemplo/app/actions/runs" { return .init(json: ["workflow_runs": []]) }
            return .init(json: [])
        }
        var c1 = CacheDeLeitura()
        let rSemWF = try await LeitorDePR(github: servSemWF.cliente()).ler(repo, numero: 2, cache: &c1)
        #expect(rSemWF.leitura.completa)

        // Caso 2: Check com conclusão desconhecida -> faceta .checks incompleta!
        let servDesc = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/2" {
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s2"], "user": ["login": "autor", "type": "User"],
                ])
            }
            if path == "/repos/exemplo/app/actions/workflows" {
                return .init(json: ["workflows": [["id": 1, "name": "CI", "path": "ci.yml", "state": "active"]]])
            }
            if path == "/repos/exemplo/app/actions/runs" {
                return .init(json: ["workflow_runs": [["id": 10, "workflow_id": 1, "event": "push", "head_sha": "s2", "run_attempt": 1]]])
            }
            if path == "/repos/exemplo/app/actions/runs/10/jobs" {
                return .init(json: ["jobs": [["id": 1, "name": "j", "status": "completed", "conclusion": "alien_status"]]])
            }
            return .init(json: [])
        }
        var c2 = CacheDeLeitura()
        let rDesc = try await LeitorDePR(github: servDesc.cliente()).ler(repo, numero: 2, cache: &c2)
        #expect(!rDesc.leitura.completa)
        if case .incompleta = rDesc.leitura.facetas[.checks] {} else { Issue.record("Esperava checks incompleta") }

        // Caso 3: Mais de 10 páginas -> faceta incompleta (truncada).
        let servTrunc = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/2" {
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s2"], "user": ["login": "autor", "type": "User"],
                ])
            }
            if path == "/repos/exemplo/app/actions/workflows" { return .init(json: ["workflows": []]) }
            if path == "/repos/exemplo/app/actions/runs" { return .init(json: ["workflow_runs": []]) }
            if path == "/repos/exemplo/app/pulls/2/reviews" {
                return .init(json: [], link: "<https://api.github.com/repos/exemplo/app/pulls/2/reviews?page=99>; rel=\"next\"")
            }
            return .init(json: [])
        }
        var c3 = CacheDeLeitura()
        let rTrunc = try await LeitorDePR(github: servTrunc.cliente()).ler(repo, numero: 2, cache: &c3)
        #expect(!rTrunc.leitura.completa)
        if case .incompleta = rTrunc.leitura.facetas[.revisoes] {} else { Issue.record("Esperava revisões incompleta") }
    }

    @Test func mudancaDeSHAEntreConsultasFaltaPermissaoEMudancaDeConta() async throws {
        // 1. SHA muda entre a 1ª leitura do PR e a revalidação final -> faceta .pr incompleta!
        let contadorPR = Mutex(0)
        let servSHA = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/3" {
                let n = contadorPR.withLock { $0 += 1; return $0 }
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": n == 1 ? "sha-old" : "sha-new"],
                    "user": ["login": "autor", "type": "User"],
                ])
            }
            if path == "/repos/exemplo/app/actions/workflows" { return .init(json: ["workflows": []]) }
            if path == "/repos/exemplo/app/actions/runs" { return .init(json: ["workflow_runs": []]) }
            return .init(json: [])
        }
        var c1 = CacheDeLeitura()
        let rSHA = try await LeitorDePR(github: servSHA.cliente()).ler(repo, numero: 3, cache: &c1)
        #expect(!rSHA.leitura.completa)
        if case .incompleta = rSHA.leitura.facetas[.pr] {} else { Issue.record("Esperava PR incompleto por troca de SHA") }

        // 2. Falta permissão Actions (403) -> faceta .checks incompleta explicando permissão.
        let servPerm = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            if path == "/user" { return .init(json: ["login": "octocat"]) }
            if path == "/repos/exemplo/app/pulls/3" {
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s3"], "user": ["login": "autor", "type": "User"],
                ])
            }
            if path.contains("/actions/") {
                return .init(status: 403, json: ["message": "Resource not accessible by personal access token"])
            }
            return .init(json: [])
        }
        var c2 = CacheDeLeitura()
        let rPerm = try await LeitorDePR(github: servPerm.cliente()).ler(repo, numero: 3, cache: &c2)
        #expect(!rPerm.leitura.completa)
        if case let .incompleta(motivo) = rPerm.leitura.facetas[.checks] {
            #expect(motivo.localizedCaseInsensitiveContains("permissão"))
        } else {
            Issue.record("Esperava falta de permissão em checks")
        }

        // 3. Mudança de conta não reutiliza cache da conta anterior.
        let contaAtual = Mutex("octocat")
        let primeiraDaOutra = Mutex(true)
        let servConta = ServidorGitHubFalso { req, _ in
            let path = req.url!.path
            let c = contaAtual.withLock { $0 }
            if path == "/user" { return .init(json: ["login": c]) }
            if path == "/repos/exemplo/app/pulls/3" {
                if c == "outra" {
                    let ehPrimeira = primeiraDaOutra.withLock { v in let r = v; v = false; return r }
                    if ehPrimeira {
                        #expect(req.value(forHTTPHeaderField: "If-None-Match") == nil)
                    }
                }
                return .init(json: [
                    "state": "open", "merged": false, "draft": false,
                    "mergeable": true, "mergeable_state": "clean",
                    "head": ["sha": "s3"], "user": ["login": "autor", "type": "User"],
                ], etag: "\"etag-\(c)\"")
            }
            if path == "/repos/exemplo/app/actions/workflows" { return .init(json: ["workflows": []]) }
            if path == "/repos/exemplo/app/actions/runs" { return .init(json: ["workflow_runs": []]) }
            return .init(json: [])
        }
        var c3 = CacheDeLeitura()
        let leitorConta = LeitorDePR(github: servConta.cliente())
        let l1 = try await leitorConta.ler(repo, numero: 3, cache: &c3)
        #expect(l1.leitura.conta == "octocat")
        contaAtual.withLock { $0 = "outra" }
        let l2 = try await leitorConta.ler(repo, numero: 3, cache: &c3)
        #expect(l2.leitura.conta == "outra")
    }
}
