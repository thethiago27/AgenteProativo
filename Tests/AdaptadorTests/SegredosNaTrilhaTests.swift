import Aplicacao
import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Network)
import Network
#endif
import Synchronization
import Testing
@testable import Infra

private final class AnotadorEmMemoria: Anotador, Sendable {
    private let lista = Mutex<[PassoDaTrilha]>([])
    let querConteudo: Bool
    let querProtocolo: Bool

    init(querConteudo: Bool = true, querProtocolo: Bool = false) {
        self.querConteudo = querConteudo
        self.querProtocolo = querProtocolo
    }

    func anotar(_ passo: PassoDaTrilha) {
        lista.withLock { $0.append(passo) }
    }

    var passos: [PassoDaTrilha] {
        lista.withLock { $0 }
    }
}

private func textoSerializado(de passos: [PassoDaTrilha]) -> String {
    passos.compactMap { passo -> String? in
        let preparado = LimpezaDaTrilha.preparar(passo)
        return String(decoding: LinhaDaTrilha.codificar(preparado), as: UTF8.self)
    }.joined(separator: "\n")
}

@Suite struct SegredosNaTrilhaTests {
    @Test func clienteGeminiNaoVazaChaveNemCabecalhosEmSucessoBloqueio500ESemConexao() async throws {
        let chaveSecreta = "AIzaSySegredoGemini12345678901234567890"
        let anotador = AnotadorEmMemoria(querConteudo: true)

        // 1. Sucesso (RevisorGemini)
        let revisorOk = RevisorGemini(
            chave: { chaveSecreta },
            enviar: { pedido in
                #expect(pedido.value(forHTTPHeaderField: "x-goog-api-key") == chaveSecreta)
                let corpo = #"{"answers":{"pedida":{"noul":0.95},"risco":{"probabilities":{"harmless":0.98}}}}"#
                let resp = HTTPURLResponse(url: pedido.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(corpo.utf8), resp)
            },
            anotador: anotador
        )
        let revisao = Revisao(acoes: ["Edit file"], alvos: ["a.swift"], intencao: ["edite a.swift"], leuPessoal: false, foraDaCasa: false)
        _ = try await revisorOk.avaliar(revisao)

        // 2. Bloqueio (400 com error.code = "safety")
        let clienteBloqueio = ClienteGemini(
            chave: { chaveSecreta },
            enviar: { pedido in
                let corpo = #"{"error":{"code":"safety","message":"blocked"}}"#
                let resp = HTTPURLResponse(url: pedido.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
                return (Data(corpo.utf8), resp)
            },
            anotador: anotador
        )
        await #expect(throws: ErroGemini.self) {
            _ = try await clienteBloqueio.decidir(["model": "gemini-decision-2", "input": "oi"], uso: "inspecao")
        }

        // 3. HTTP 500
        let cliente500 = ClienteGemini(
            chave: { chaveSecreta },
            enviar: { pedido in
                let corpo = #"{"error":{"message":"internal boom"}}"#
                let resp = HTTPURLResponse(url: pedido.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
                return (Data(corpo.utf8), resp)
            },
            anotador: anotador
        )
        await #expect(throws: ErroGemini.self) {
            _ = try await cliente500.decidir(["model": "gemini-decision-2", "input": "oi"], uso: "acao")
        }

        // 4. Sem conexão
        let decisorSemRede = DecisorGemini(
            chave: { chaveSecreta },
            enviar: { _ in throw URLError(.notConnectedToInternet) },
            anotador: anotador
        )
        await #expect(throws: ErroGemini.self) {
            _ = try await decisorSemRede.opinar(
                Subtarefa(papel: .investigar, resumo: "olhar arquivo", instrucoes: "leia"),
                entre: ModeloDeSubagente.catalogo
            )
        }

        let passos = anotador.passos
        #expect(passos.count == 4)
        #expect(passos[0].tipo == .chamada)
        #expect(passos[0].rastro.motor == "gemini")
        #expect(passos[0].campos["uso"] == "acao")
        #expect(passos[0].falhou == false)
        #expect(passos[0].conteudo["pedido"] != nil)
        #expect(passos[0].conteudo["resposta"] != nil)

        #expect(passos[1].falhou == true)
        #expect(passos[1].campos["motivo"]?.contains("bloqueado") == true)
        #expect(passos[1].conteudo["pedido"] != nil)

        #expect(passos[2].falhou == true)
        #expect(passos[2].campos["status"] == "500")
        #expect(passos[2].conteudo["pedido"] != nil)

        #expect(passos[3].falhou == true)
        #expect(passos[3].campos["uso"] == "decisor")
        #expect(passos[3].campos["motivo"]?.contains("sem conexão") == true)
        #expect(passos[3].conteudo["pedido"] != nil)

        let bruto = textoSerializado(de: passos)
        #expect(!bruto.contains(chaveSecreta))
        #expect(!bruto.contains("x-goog-api-key"))
    }

    @Test func clienteGitHubNaoVazaTokenNemCorpoDaRespostaNemLogDeCI() async throws {
        let tokenSecreto = "ghp_TokenGitHubSegredo1234567890123456"
        let segredoLogCI = "CONTEUDO_SECRETO_DO_LOG_DE_CI_998877"
        let corpoRespostaSecreto = "RESPOSTA_PRIVADA_DO_GITHUB_554433"
        let anotador = AnotadorEmMemoria(querConteudo: true)

        let cliente = ClienteGitHub(
            token: { tokenSecreto },
            transporte: { pedido in
                #expect(pedido.value(forHTTPHeaderField: "Authorization") == "Bearer \(tokenSecreto)")
                let url = pedido.url!
                if url.path.contains("/logs") {
                    let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["X-RateLimit-Remaining": "4990"])!
                    return (Data(segredoLogCI.utf8), resp)
                }
                if pedido.value(forHTTPHeaderField: "If-None-Match") == "\"etag-1\"" {
                    let resp = HTTPURLResponse(url: url, statusCode: 304, httpVersion: nil, headerFields: ["ETag": "\"etag-1\"", "X-RateLimit-Remaining": "4989"])!
                    return (Data(), resp)
                }
                if pedido.httpMethod == "POST" {
                    let resp = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: ["X-RateLimit-Remaining": "4988"])!
                    return (Data("{\"ok\":true,\"segredo\":\"\(corpoRespostaSecreto)\"}".utf8), resp)
                }
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["X-RateLimit-Remaining": "4991"])!
                return (Data("{\"login\":\"\(corpoRespostaSecreto)\"}".utf8), resp)
            },
            anotador: anotador
        )

        // GET 200
        _ = try await cliente.usuario()
        // GET condicional 304
        let cond = try await cliente.obterCondicional("repos/d/r/pulls", etag: "\"etag-1\"")
        #expect(cond.status == 304)
        // POST com corpo
        struct Envio: Encodable { let title: String }
        struct Retorno: Decodable { let ok: Bool }
        let _: Retorno = try await cliente.enviar("POST", "repos/d/r/issues", Envio(title: "Corrigir bug"))
        // Log de CI
        let (logDados, _) = try await cliente.dadosLimitados("repos/d/r/actions/jobs/1/logs", maximoDeBytes: 1024)
        #expect(String(decoding: logDados, as: UTF8.self) == segredoLogCI)

        let passos = anotador.passos
        #expect(passos.count == 4)
        #expect(passos.allSatisfy { $0.tipo == .github })
        #expect(passos[0].campos["metodo"] == "GET")
        #expect(passos[0].campos["status"] == "200")
        #expect(passos[0].campos["cache"] == "nao")
        #expect(passos[0].campos["limiteRestante"] == "4991")
        #expect(passos[0].conteudo.isEmpty)

        #expect(passos[1].campos["status"] == "304")
        #expect(passos[1].campos["cache"] == "sim")
        #expect(passos[1].conteudo.isEmpty)

        #expect(passos[2].campos["metodo"] == "POST")
        #expect(passos[2].conteudo["pedido"]?.contains("Corrigir bug") == true)

        #expect(passos[3].conteudo.isEmpty)

        let bruto = textoSerializado(de: passos)
        #expect(!bruto.contains(tokenSecreto))
        #expect(!bruto.contains(corpoRespostaSecreto))
        #expect(!bruto.contains(segredoLogCI))
        #expect(!bruto.contains("Authorization"))
    }

    @Test func oficinaGitFiltraCredenciaisERegistraErroSemAmbiente() async throws {
        // Testa sanitização pura de argumentos com extraheader e URL com credencial
        let limpos = OficinaGit.limparArgumentos([
            "-c", "http.https://github.com/.extraheader=AUTHORIZATION: basic dG9rZW4=",
            "clone", "https://usuario:senhaSuperSecreta@github.com/dono/repo.git",
            "-chttp.extra.extraheader=SECRET",
        ])
        #expect(limpos[1] == "http.https://github.com/.extraheader=[segredo]")
        #expect(limpos[3] == "https://[segredo]@github.com/dono/repo.git")
        #expect(limpos[4] == "-chttp.extra.extraheader=[segredo]")
        #expect(!limpos.joined(separator: " ").contains("senhaSuperSecreta"))
        #expect(!limpos.joined(separator: " ").contains("dG9rZW4="))

        // Repositório local real: clonar com sucesso e comando que falha
        let raiz = FileManager.default.temporaryDirectory.appendingPathComponent("oficina-trilha-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }

        let origem = raiz.appendingPathComponent("origem.git")
        let trabalho = raiz.appendingPathComponent("trabalho")
        let bancadas = raiz.appendingPathComponent("bancadas")
        let envMin = ["PATH": "/usr/bin:/bin", "HOME": raiz.path, "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
        _ = try await Comando.rodar("/usr/bin/git", ["init", "--bare", "-b", "main", origem.path], ambiente: envMin)
        _ = try await Comando.rodar("/usr/bin/git", ["init", "-b", "main", trabalho.path], ambiente: envMin)
        try Data("ola\n".utf8).write(to: trabalho.appendingPathComponent("README.md"))
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "add", "."], ambiente: envMin)
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "-c", "user.name=T", "-c", "user.email=t@t", "commit", "-m", "init"], ambiente: envMin)
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "push", origem.path, "HEAD:refs/heads/main"], ambiente: envMin)

        let tokenSecreto = "ghp_TokenOficinaSegredo987654321098765"
        let anotador = AnotadorEmMemoria(querConteudo: true)
        let github = ClienteGitHub(token: { tokenSecreto }, anotador: anotador)
        let oficina = OficinaGit(github: github, raiz: bancadas, endereco: { _ in origem.path }, anotador: anotador)

        let repo = try #require(Repositorio("dono/app"))
        let evento = Evento(
            id: "e1", assunto: "a1", repositorio: repo, tipo: .issue,
            titulo: "Ajuste", detalhe: "", url: "https://github.com/dono/app/issues/1",
            autorConfiavel: true
        )
        let bancada = try await oficina.clonar(evento, base: "main")
        await oficina.descartar(bancada)

        // Comando que falha (branch inexistente)
        var falhou = false
        do {
            _ = try await oficina.clonar(evento, base: "branch-que-nao-existe")
        } catch {
            falhou = true
        }
        #expect(falhou)

        let passosGit = anotador.passos.filter { $0.tipo == .git }
        #expect(passosGit.count == 2)
        #expect(passosGit[0].campos["subcomando"] == "clone")
        #expect(passosGit[0].campos["codigo"] == "0")
        #expect(passosGit[0].falhou == false)

        #expect(passosGit[1].campos["subcomando"] == "clone")
        #expect(passosGit[1].falhou == true)
        #expect(passosGit[1].campos["codigo"] != "0")
        #expect(passosGit[1].conteudo["erro"]?.isEmpty == false)

        let bruto = textoSerializado(de: passosGit)
        #expect(!bruto.contains(tokenSecreto))
        #expect(!bruto.contains("GIT_CONFIG_VALUE_0"))
    }

    #if canImport(Network)
    @Test func leitorHTTPRegistraMetadadosSemCorpoDaPagina() async throws {
        let corpoSecreto = "CORPO_DA_PAGINA_QUE_NAO_PODE_ENTRAR_NA_TRILHA_776655"
        let listener = try NWListener(using: .tcp, on: .any)
        let portaPronta = AsyncStream<UInt16> { cont in
            listener.stateUpdateHandler = { state in
                if case .ready = state, let p = listener.port?.rawValue {
                    cont.yield(p)
                    cont.finish()
                }
            }
        }
        listener.newConnectionHandler = { conn in
            conn.start(queue: .global())
            conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                let html = "<html><body>\(corpoSecreto)</body></html>"
                let resposta = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                conn.send(content: Data(resposta.utf8), completion: .contentProcessed { _ in conn.cancel() })
            }
        }
        listener.start(queue: .global())
        defer { listener.cancel() }

        var porta: UInt16 = 0
        for await p in portaPronta { porta = p }
        #expect(porta > 0)

        let anotador = AnotadorEmMemoria(querConteudo: true)
        let leitor = LeitorHTTP(resolver: { _ in ["93.184.216.34"] }, conectado: { true }, anotador: anotador)
        let url = URL(string: "http://127.0.0.1:\(porta)/artigo")!
        let (pagina, final) = try await leitor.ler(url) { $0 }
        #expect(pagina.texto.contains(corpoSecreto))
        #expect(final == url)

        let passos = anotador.passos
        #expect(passos.count == 1)
        #expect(passos[0].tipo == .pagina)
        #expect(passos[0].campos["status"] == "200")
        #expect(passos[0].campos["redirecionamentos"] == "0")
        #expect(passos[0].campos["contentType"]?.contains("text/html") == true)
        #expect(passos[0].campos["bytes"] != nil)
        #expect(passos[0].conteudo.isEmpty)

        let bruto = textoSerializado(de: passos)
        #expect(!bruto.contains(corpoSecreto))
    }
    #endif

    #if canImport(Network) && canImport(CryptoKit)
    @Test func clienteMCPGmailNuncaRegistraConsultaNemConteudoDosEmails() async throws {
        let consultaSecreta = "from:chefe@empresa.com confidencial-999"
        let assuntoSecreto = "ASSUNTO_CONFIDENCIAL_GMAIL_112233"
        let corpoEmailSecreto = "CORPO_SECRETO_DO_EMAIL_445566"
        let tokenOAuth = "ya29.TokenOAuthGmailSegredo123456"

        let anotador = AnotadorEmMemoria(querConteudo: true)
        let credencial = CredencialGoogle(conta: "eu@x.com", cliente: ClienteOAuth(id: "cid", chave: "csec"), renovacao: "ref")
        let transporte: Transporte = { pedido in
            func resp(_ json: JSON) throws -> (Data, HTTPURLResponse) {
                let data = try JSONEncoder().encode(json)
                let http = HTTPURLResponse(url: pedido.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                return (data, http)
            }
            if pedido.url?.host() == "oauth2.googleapis.com" {
                return try resp(["access_token": .texto(tokenOAuth), "expires_in": 3600])
            }
            let corpo = try JSONDecoder().decode(JSON.self, from: pedido.httpBody ?? Data())
            let id = corpo["id"]
            if corpo["method"] == "initialize" {
                return try resp(["jsonrpc": "2.0", "id": id, "result": [:]])
            }
            if corpo["method"] == "notifications/initialized" {
                return (Data(), HTTPURLResponse(url: pedido.url!, statusCode: 202, httpVersion: nil, headerFields: nil)!)
            }
            let nome = corpo["params"]["name"].comoTexto
            if nome == "search_threads" {
                return try resp([
                    "jsonrpc": "2.0", "id": id,
                    "result": ["structuredContent": ["threads": [["id": "t1"], ["id": "t2"]]]],
                ])
            }
            return try resp([
                "jsonrpc": "2.0", "id": id,
                "result": ["structuredContent": ["messages": [[
                    "id": "m1", "subject": .texto(assuntoSecreto), "sender": "chefe@empresa.com",
                    "plaintextBody": .texto(corpoEmailSecreto), "internalDate": "1798000000000",
                ]]]],
            ])
        }

        let acesso = AcessoGoogle(credencial, transporte: transporte)
        let cliente = ClienteMCPGmail(acesso: acesso, transporte: transporte, conta: "eu@x.com", anotador: anotador)

        let busca = try await cliente.buscar(consultaSecreta, pagina: nil, comResumo: false)
        #expect(busca.conversas.count == 2)
        let msgs = try await cliente.conversa("t1")
        #expect(msgs.count == 1)

        let passos = anotador.passos
        let deBusca = passos.first { $0.campos["metodo"] == "search_threads" }
        let deAbrir = passos.first { $0.campos["metodo"] == "get_thread" }
        #expect(deBusca?.tipo == .gmail)
        #expect(deBusca?.campos["conta"] == "eu@x.com")
        #expect(deBusca?.campos["quantidade"] == "2")
        #expect(deBusca?.campos["status"] == "200")
        #expect(deBusca?.conteudo.isEmpty == true)

        #expect(deAbrir?.tipo == .gmail)
        #expect(deAbrir?.campos["quantidade"] == "1")
        #expect(deAbrir?.conteudo.isEmpty == true)

        let bruto = textoSerializado(de: passos)
        #expect(!bruto.contains(consultaSecreta))
        #expect(!bruto.contains(assuntoSecreto))
        #expect(!bruto.contains(corpoEmailSecreto))
        #expect(!bruto.contains(tokenOAuth))
    }
    #endif
}
