import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite("OficinaEtapaTests")
struct OficinaEtapaTests {
    private let repo = Repositorio("dono/app")!

    private func montarRepositorioTemporario() async throws -> (origem: URL, raiz: URL, shaBase: String) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("oficina-etapa-\(UUID().uuidString)")
        let origem = base.appendingPathComponent("origem.git")
        let trabalho = base.appendingPathComponent("trabalho")
        let raiz = base.appendingPathComponent("oficina")
        try FileManager.default.createDirectory(at: origem, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: trabalho, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)

        let env = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(),
            "LC_ALL": "C", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
        ]
        _ = try await Comando.rodar("/usr/bin/git", ["init", "--bare", "-b", "main", origem.path], ambiente: env)
        _ = try await Comando.rodar("/usr/bin/git", ["clone", origem.path, trabalho.path], ambiente: env)
        try "inicial\n".write(to: trabalho.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "add", "."], ambiente: env)
        _ = try await Comando.rodar(
            "/usr/bin/git",
            ["-C", trabalho.path, "-c", "user.name=T", "-c", "user.email=t@t", "commit", "-m", "init"],
            ambiente: env
        )
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "push", "origin", "main"], ambiente: env)
        let sha = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "rev-parse", "HEAD"], ambiente: env)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (origem, raiz, sha)
    }

    private func resposta(_ url: URL, status: Int, json: String) -> (Data, URLResponse) {
        let resp = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
        return (Data(json.utf8), resp)
    }

    private struct PostEnviado: Decodable, Sendable {
        let draft: Bool
        let body: String
        let head: String
    }

    @Test func erro422EmEtapaEmiteApenasUmPostDraftSemFallbackPublicado() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }

        let posts = Mutex<[PostEnviado]>([])
        let github = ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/user") {
                return self.resposta(req.url!, status: 200, json: #"{"login":"bot-app"}"#)
            }
            if req.httpMethod == "GET", path.hasSuffix("/pulls") {
                return self.resposta(req.url!, status: 200, json: "[]")
            }
            if req.httpMethod == "POST", path.hasSuffix("/pulls") {
                if let body = req.httpBody,
                   let obj = try? JSONDecoder().decode(PostEnviado.self, from: body) {
                    posts.withLock { $0.append(obj) }
                }
                return self.resposta(req.url!, status: 422, json: #"{"message":"Draft pull requests are not supported"}"#)
            }
            return self.resposta(req.url!, status: 200, json: #"{"default_branch":"main"}"#)
        }

        let oficina = OficinaGit(github: github, raiz: raiz) { _ in origem.path }
        let marca = Plano.marca(plano: UUID(), etapa: UUID(), tentativa: 1)
        let evento = Evento(
            id: "ev-422", assunto: "etapa", repositorio: repo, tipo: .pedido,
            titulo: "Etapa 422", detalhe: "d", url: "", autorConfiavel: true,
            exigirRascunho: true, marcaDaEtapa: marca
        )
        let bancada = try await oficina.clonar(evento, base: "main")
        try "mudanca\n".write(to: bancada.pasta.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        _ = try await oficina.arquivosAlterados(em: bancada)

        do {
            _ = try await oficina.publicar(bancada, evento: evento, resumo: "Resumo da etapa")
            Issue.record("Deveria bloquear em HTTP 422")
        } catch let erro as ErroDePublicacaoDeEtapa {
            guard case .rascunhoRecusado = erro else {
                Issue.record("Esperado rascunhoRecusado, veio \(erro)")
                return
            }
        }

        // EXATAMENTE um POST, com draft=true e Marca fora do resumo!
        let registrados = posts.withLock { $0 }
        #expect(registrados.count == 1)
        #expect(registrados[0].draft == true)
        #expect(registrados[0].body.contains(marca))
        #expect(registrados[0].body.hasSuffix(marca))
    }

    @Test func respostaPerdidaNoPostReconciliaPelaMarcaSemDuplicar() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }

        let marca = Plano.marca(plano: UUID(), etapa: UUID(), tentativa: 1)
        let evento = Evento(
            id: "ev-perdido", assunto: "etapa", repositorio: repo, tipo: .pedido,
            titulo: "Etapa perdida", detalhe: "d", url: "", autorConfiavel: true,
            exigirRascunho: true, marcaDaEtapa: marca
        )

        let postCriadoNoServidor = Mutex<(branch: String, sha: String, body: String)?>(nil)
        let contagemPost = Mutex(0)
        let shaRef = Mutex("")

        let github = ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/user") {
                return self.resposta(req.url!, status: 200, json: #"{"login":"bot-app"}"#)
            }
            if req.httpMethod == "GET", path.hasSuffix("/pulls") {
                if let criado = postCriadoNoServidor.withLock({ $0 }) {
                    let json = """
                    [{"number":88,"html_url":"https://github.com/dono/app/pull/88","state":"open","draft":true,"body":\(String(decoding: try JSONEncoder().encode(criado.body), as: UTF8.self)),"user":{"login":"bot-app"},"head":{"ref":"\(criado.branch)","sha":"\(criado.sha)"}}]
                    """
                    return self.resposta(req.url!, status: 200, json: json)
                }
                return self.resposta(req.url!, status: 200, json: "[]")
            }
            if req.httpMethod == "POST", path.hasSuffix("/pulls") {
                contagemPost.withLock { $0 += 1 }
                let obj = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]) ?? [:]
                let branch = obj["head"] as? String ?? ""
                let body = obj["body"] as? String ?? ""
                let sha = shaRef.withLock { $0 }
                postCriadoNoServidor.withLock { $0 = (branch, sha, body) }
                // Simula queda de rede depois de o servidor criar o PR!
                throw URLError(.networkConnectionLost)
            }
            return self.resposta(req.url!, status: 200, json: #"{"default_branch":"main"}"#)
        }

        let oficina = OficinaGit(github: github, raiz: raiz) { _ in origem.path }
        let bancada = try await oficina.clonar(evento, base: "main")
        try "novo\n".write(to: bancada.pasta.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        _ = try await oficina.arquivosAlterados(em: bancada)

        // Commit local para conhecermos o SHA real que o `enviar` vai dar push? No teste, capturamos via HEAD após enviar:
        // Como `enviar` faz commit dentro de `publicar`, lemos o sha real do ref do bare repo no transporte!
        let oficinaReal = OficinaGit(github: ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/user") {
                return self.resposta(req.url!, status: 200, json: #"{"login":"bot-app"}"#)
            }
            if req.httpMethod == "GET", path.hasSuffix("/pulls") {
                if let criado = postCriadoNoServidor.withLock({ $0 }) {
                    let shaAtual = (try? await Comando.rodar("/usr/bin/git", ["--git-dir", origem.path, "rev-parse", "refs/heads/\(criado.branch)"], ambiente: ["PATH": "/usr/bin:/bin"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? criado.sha
                    let json = """
                    [{"number":88,"html_url":"https://github.com/dono/app/pull/88","state":"open","draft":true,"body":\(String(decoding: try JSONEncoder().encode(criado.body), as: UTF8.self)),"user":{"login":"bot-app"},"head":{"ref":"\(criado.branch)","sha":"\(shaAtual)"}}]
                    """
                    return self.resposta(req.url!, status: 200, json: json)
                }
                return self.resposta(req.url!, status: 200, json: "[]")
            }
            if req.httpMethod == "POST", path.hasSuffix("/pulls") {
                contagemPost.withLock { $0 += 1 }
                let obj = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]) ?? [:]
                postCriadoNoServidor.withLock { $0 = (obj["head"] as? String ?? "", "", obj["body"] as? String ?? "") }
                throw URLError(.networkConnectionLost)
            }
            return self.resposta(req.url!, status: 200, json: #"{"default_branch":"main"}"#)
        }, raiz: raiz) { _ in origem.path }
        _ = shaRef
        _ = oficina

        let pr = try await oficinaReal.publicar(bancada, evento: evento, resumo: "ok")
        #expect(pr.numero == 88)
        #expect(contagemPost.withLock { $0 } == 1)

        // Reinício / nova chamada com o mesmo PR já aberto reutiliza sem emitir nenhum POST!
        let recuperado = try await oficinaReal.recuperarPRPorMarca(em: repo, marca: marca, autorEsperado: "bot-app")
        #expect(recuperado?.pr.numero == 88)
        #expect(contagemPost.withLock { $0 } == 1)
    }

    @Test func prDeOutroAutorSHADiferenteEPublicadoBloqueiamRecuperacao() async throws {
        let marca = Plano.marca(plano: UUID(), etapa: UUID(), tentativa: 1)
        let bodyJSON = String(decoding: try JSONEncoder().encode("texto\n\n\(marca)"), as: UTF8.self)

        func fazerOficina(_ pullsJSON: String) -> OficinaGit {
            let github = ClienteGitHub(token: { "tok" }) { req in
                if req.url?.path.hasSuffix("/user") == true {
                    return self.resposta(req.url!, status: 200, json: #"{"login":"bot-app"}"#)
                }
                return self.resposta(req.url!, status: 200, json: pullsJSON)
            }
            return OficinaGit(github: github, raiz: FileManager.default.temporaryDirectory)
        }

        // 1. Outro autor -> bloqueia!
        let outroAutor = fazerOficina("""
        [{"number":11,"html_url":"https://github.com/dono/app/pull/11","state":"open","draft":true,"body":\(bodyJSON),"user":{"login":"intruso"},"head":{"ref":"agente/x","sha":"abc123"}}]
        """)
        await #expect(throws: ErroDePublicacaoDeEtapa.self) {
            _ = try await outroAutor.recuperarPRPorMarca(em: repo, marca: marca, shaEsperado: "abc123")
        }

        // 2. SHA diferente -> bloqueia!
        let shaDiferente = fazerOficina("""
        [{"number":12,"html_url":"https://github.com/dono/app/pull/12","state":"open","draft":true,"body":\(bodyJSON),"user":{"login":"bot-app"},"head":{"ref":"agente/x","sha":"outro-sha"}}]
        """)
        await #expect(throws: ErroDePublicacaoDeEtapa.self) {
            _ = try await shaDiferente.recuperarPRPorMarca(em: repo, marca: marca, shaEsperado: "abc123")
        }

        // 3. PR publicado (draft: false) -> bloqueia!
        let publicado = fazerOficina("""
        [{"number":13,"html_url":"https://github.com/dono/app/pull/13","state":"open","draft":false,"body":\(bodyJSON),"user":{"login":"bot-app"},"head":{"ref":"agente/x","sha":"abc123"}}]
        """)
        do {
            _ = try await publicado.recuperarPRPorMarca(em: repo, marca: marca, shaEsperado: "abc123")
            Issue.record("Deveria bloquear PR publicado")
        } catch ErroDePublicacaoDeEtapa.prPublicado(let numero) {
            #expect(numero == 13)
        }
    }

    @Test func eventosAntigosSemNovosCamposDecodificamNormalmente() throws {
        let jsonAntigo = """
        {"id":"1","assunto":"a","repositorio":"dono/app","tipo":"pedido","titulo":"T","detalhe":"D","url":"","autorConfiavel":true}
        """
        let evento = try JSONDecoder().decode(Evento.self, from: Data(jsonAntigo.utf8))
        #expect(evento.id == "1")
        #expect(evento.exigirRascunho == nil)
        #expect(evento.marcaDaEtapa == nil)
        #expect(evento.commitDeOrigem == nil)
    }

    // MARK: Nova tentativa da mesma etapa

    /// Um GitHub com os PRs que o teste puser nele. Aceita criar e editar.
    private final class GitHubDeMentira: Sendable {
        struct PR: Sendable {
            let numero: Int
            let branch: String
            var corpo: String
            var rascunho = true
            var autor = "bot-app"
            var sha = "sha-velho"
        }
        let prs = Mutex<[PR]>([])
        let pedidos = Mutex<[String]>([])

        var cliente: ClienteGitHub {
            ClienteGitHub(token: { "tok" }) { [self] req in
                let path = req.url?.path ?? ""
                let metodo = req.httpMethod ?? "GET"
                let enviado = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]) ?? [:]
                if metodo != "GET" { pedidos.withLock { $0.append("\(metodo) \(path)") } }
                func json(_ pr: PR) -> [String: Any] {
                    [
                        "number": pr.numero, "html_url": "https://github.com/dono/app/pull/\(pr.numero)", "state": "open", "draft": pr.rascunho,
                        "body": pr.corpo, "user": ["login": pr.autor], "head": ["ref": pr.branch, "sha": pr.sha],
                    ]
                }
                let resposta: Any
                if path.hasSuffix("/user") {
                    resposta = ["login": "bot-app"]
                } else if metodo == "POST", path.hasSuffix("/pulls") {
                    resposta = prs.withLock { prs in
                        prs.append(PR(numero: 90 + prs.count, branch: enviado["head"] as? String ?? "", corpo: enviado["body"] as? String ?? ""))
                        return json(prs.last!)
                    }
                } else if metodo == "PATCH", let numero = Int(path.split(separator: "/").last ?? "") {
                    resposta = prs.withLock { prs in
                        let posicao = prs.firstIndex { $0.numero == numero }!
                        if let corpo = enviado["body"] as? String { prs[posicao].corpo = corpo }
                        return json(prs[posicao])
                    }
                } else if path.hasSuffix("/pulls") {
                    resposta = prs.withLock { $0.map(json) }
                } else {
                    resposta = ["default_branch": "main"]
                }
                let http = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (try JSONSerialization.data(withJSONObject: resposta), http)
            }
        }
    }

    private func evento(_ titulo: String, marca: String, branch: String? = nil) -> Evento {
        Evento(
            id: UUID().uuidString, assunto: titulo, repositorio: repo, tipo: .pedido, titulo: titulo, detalhe: "d", url: "",
            branchDoAgente: branch, autorConfiavel: true, exigirRascunho: true, marcaDaEtapa: marca
        )
    }

    /// Faz uma mudança e publica, como uma tarefa.
    private func trabalhar(_ oficina: OficinaGit, _ evento: Evento, arquivo: String, texto: String = "x\n") async throws -> PullRequest {
        let bancada = try await oficina.preparar(evento)
        try texto.write(to: bancada.pasta.appendingPathComponent(arquivo), atomically: true, encoding: .utf8)
        _ = try await oficina.arquivosAlterados(em: bancada)
        return try await oficina.publicar(bancada, evento: evento, resumo: "Resumo")
    }

    @Test func segundaTentativaAproveitaOPRDaPrimeira() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }
        let github = GitHubDeMentira()
        let oficina = OficinaGit(github: github.cliente, raiz: raiz) { _ in origem.path }
        let (plano, etapa) = (UUID(), UUID())
        let marcas = (1...2).map { Plano.marca(plano: plano, etapa: etapa, tentativa: $0) }

        let primeiro = try await trabalhar(oficina, evento("Etapa", marca: marcas[0]), arquivo: "a.txt")
        let segundo = try await trabalhar(oficina, evento("Etapa", marca: marcas[1], branch: primeiro.branch), arquivo: "b.txt")

        #expect(segundo == primeiro)
        #expect(github.pedidos.withLock { $0 } == ["POST /repos/dono/app/pulls", "PATCH /repos/dono/app/pulls/90"])
        // A Marca passa a ser a da tentativa nova: é por ela que o app acha o PR depois de reabrir.
        let corpo = try #require(github.prs.withLock { $0.first?.corpo })
        #expect(corpo.contains("Resumo") && corpo.contains(marcas[1]) && !corpo.contains(marcas[0]))
        #expect(try await oficina.recuperarPRPorMarca(em: repo, marca: marcas[1])?.pr == primeiro)
    }

    @Test func segundaTentativaNaoTomaPRDeOutraEtapaDeOutroAutorNemPublicado() async throws {
        let (plano, etapa) = (UUID(), UUID())
        let nova = Plano.marca(plano: plano, etapa: etapa, tentativa: 2)
        let daEtapa = Plano.marca(plano: plano, etapa: etapa, tentativa: 1)
        for pr in [
            GitHubDeMentira.PR(numero: 1, branch: "agente/e", corpo: Plano.marca(plano: plano, etapa: UUID(), tentativa: 1)),
            GitHubDeMentira.PR(numero: 1, branch: "agente/e", corpo: daEtapa, rascunho: true, autor: "intruso"),
            GitHubDeMentira.PR(numero: 1, branch: "agente/e", corpo: daEtapa, rascunho: false),
        ] {
            let (origem, raiz, _) = try await montarRepositorioTemporario()
            defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }
            _ = try await Comando.rodar("/usr/bin/git", ["--git-dir", origem.path, "branch", "agente/e", "main"], ambiente: ["PATH": "/usr/bin:/bin"])
            let github = GitHubDeMentira()
            github.prs.withLock { $0 = [pr] }
            let oficina = OficinaGit(github: github.cliente, raiz: raiz) { _ in origem.path }
            await #expect(throws: ErroDePublicacaoDeEtapa.self) {
                _ = try await trabalhar(oficina, evento("Etapa", marca: nova, branch: "agente/e"), arquivo: "a.txt")
            }
            #expect(github.pedidos.withLock { $0 }.isEmpty)
        }
    }

    // MARK: Trabalho das etapas anteriores

    private func git(_ argumentos: String...) async throws -> String {
        try await Comando.rodar("/usr/bin/git", argumentos, ambiente: [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "LC_ALL": "C", "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_AUTHOR_NAME": "T", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "T", "GIT_COMMITTER_EMAIL": "t@t",
        ])
    }

    private func dependente(_ titulo: String, de branches: [String]) -> Evento {
        Evento(
            id: UUID().uuidString, assunto: titulo, repositorio: repo, tipo: .pedido, titulo: titulo, detalhe: "d", url: "", autorConfiavel: true,
            exigirRascunho: true, marcaDaEtapa: Plano.marca(plano: UUID(), etapa: UUID(), tentativa: 1), branchesDeOrigem: branches
        )
    }

    @Test func etapaDependenteRecebeOTrabalhoAindaNaoIntegrado() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }
        let github = GitHubDeMentira()
        let oficina = OficinaGit(github: github.cliente, raiz: raiz) { _ in origem.path }
        func existe(_ nome: String, em bancada: Bancada) -> Bool {
            FileManager.default.fileExists(atPath: bancada.pasta.appendingPathComponent(nome).path)
        }

        let a = try await trabalhar(oficina, dependente("A", de: []), arquivo: "a.txt")
        let b = try await trabalhar(oficina, dependente("B", de: []), arquivo: "b.txt")
        let depois = dependente("C", de: [a.branch, b.branch, "agente/ja-apagado"])
        let bancada = try await oficina.preparar(depois)
        #expect(existe("a.txt", em: bancada) && existe("b.txt", em: bancada))
        // Só o que a etapa mudou passa pela política e entra no resumo dela.
        try "c\n".write(to: bancada.pasta.appendingPathComponent("c.txt"), atomically: true, encoding: .utf8)
        #expect(try await oficina.arquivosAlterados(em: bancada) == ["c.txt"])
        let pr = try await oficina.publicar(bancada, evento: depois, resumo: "Resumo")
        let corpo = try #require(github.prs.withLock { $0.first { $0.numero == pr.numero }?.corpo })
        #expect(corpo.contains("`\(a.branch)`") && corpo.contains("`\(b.branch)`"))
        #expect(try await git("--git-dir", origem.path, "ls-tree", "--name-only", pr.branch) == "README.md\na.txt\nb.txt\nc.txt\n")
        // Sem dependência, a etapa segue partindo só do branch principal.
        #expect(try await !existe("a.txt", em: oficina.preparar(dependente("D", de: []))))
    }

    /// O clone é raso: o ponto em que os dois branches se separaram pode ficar de fora dele.
    @Test func juntaBranchesQueSeSepararamHaMuitosCommits() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }
        // Com `file://`, o git respeita a profundidade também num repositório local.
        let oficina = OficinaGit(github: GitHubDeMentira().cliente, raiz: raiz) { _ in "file://\(origem.path)" }
        let a = try await trabalhar(oficina, dependente("A", de: []), arquivo: "a.txt")
        let trabalho = origem.deletingLastPathComponent().appendingPathComponent("trabalho").path
        for numero in 0..<60 { _ = try await git("-C", trabalho, "commit", "--quiet", "--allow-empty", "-m", "c\(numero)") }
        _ = try await git("-C", trabalho, "push", "--quiet", "origin", "main")

        let bancada = try await oficina.preparar(dependente("B", de: [a.branch]))
        #expect(FileManager.default.fileExists(atPath: bancada.pasta.appendingPathComponent("a.txt").path))
    }

    @Test func conflitoComAEtapaAnteriorBloqueiaComOMotivo() async throws {
        let (origem, raiz, _) = try await montarRepositorioTemporario()
        defer { try? FileManager.default.removeItem(at: origem.deletingLastPathComponent()) }
        let oficina = OficinaGit(github: GitHubDeMentira().cliente, raiz: raiz) { _ in origem.path }
        let a = try await trabalhar(oficina, dependente("A", de: []), arquivo: "README.md", texto: "um\n")
        let b = try await trabalhar(oficina, dependente("B", de: []), arquivo: "README.md", texto: "dois\n")
        do {
            _ = try await oficina.preparar(dependente("C", de: [a.branch, b.branch]))
            Issue.record("Deveria bloquear")
        } catch let erro as ErroDePublicacaoDeEtapa {
            #expect(erro.description.contains(ErroDePublicacaoDeEtapa.marcadorDeBloqueio))
            #expect(erro.description.contains("README.md") && erro.description.contains(b.branch))
        }
        // Nada fica para trás na pasta das tarefas além do que os testes acima deixaram.
        #expect(try FileManager.default.contentsOfDirectory(atPath: raiz.path).count == 2)
    }
}
