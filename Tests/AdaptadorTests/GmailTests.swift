import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

/// O Google inteiro num objeto: renova o acesso, lista e abre conversas. Guarda tudo o que lhe pediram.
private final class GoogleFalso: Sendable {
    struct Conversa { var id: String; var mensagens: [JSON]; var recente = false }
    struct Situacao {
        var conversas: [Conversa] = []
        var porPagina = 50
        var renovacoes = 0
        var ferramentas: [String] = []
        var consultas: [String] = []
        var revogado = false
        var tokenVencido = false
        /// Quantos pedidos de ferramenta ainda vão bater no limite.
        var limites = 0
        var emSSE = false
        var respostaDoLogin: JSON = .nulo
        var formularios: [String] = []
    }
    let situacao = Mutex(Situacao())

    func mudar(_ mudanca: @Sendable (inout Situacao) -> Void) { situacao.withLock { mudanca(&$0) } }

    static func mensagem(
        _ id: String, _ corpo: String, de: String = "ana@x.com", assunto: String = "Viagem", marcadores: [String] = ["INBOX"], quando: Date? = nil
    ) -> JSON {
        [
            "id": .texto(id), "subject": .texto(assunto), "sender": .texto(de), "toRecipients": ["eu@x.com"], "plaintextBody": .texto(corpo),
            "addressDisplayNames": [["displayName": "Ana Souza", "emailAddress": "ana@x.com"]],
            "internalDate": .texto(quando.map { String(Int($0.timeIntervalSince1970 * 1000)) } ?? "17980000000\(id.suffix(2))"),
            "labelIds": .lista(marcadores.map(JSON.texto)),
        ]
    }

    @Sendable func transporte(_ pedido: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let corpo = pedido.httpBody ?? Data()
        func responder(_ status: Int, _ json: JSON, sse: Bool = false) throws -> (Data, HTTPURLResponse) {
            let texto = String(decoding: try JSONEncoder().encode(json), as: UTF8.self)
            let cabecalhos = ["Content-Type": sse ? "text/event-stream" : "application/json", "Mcp-Session-Id": "s1"]
            return (Data((sse ? "event: message\ndata: \(texto)\n\n" : texto).utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: cabecalhos)!)
        }
        if pedido.url!.host() == "oauth2.googleapis.com" {
            let texto = String(decoding: corpo, as: UTF8.self)
            return try situacao.withLock { atual in
                atual.formularios.append(pedido.url!.path() + "?" + texto)
                if pedido.url!.path() == "/revoke" { return try responder(200, [:]) }
                if texto.contains("grant_type=authorization_code") { return try responder(200, atual.respostaDoLogin) }
                if atual.revogado { return try responder(400, ["error": "invalid_grant"]) }
                atual.renovacoes += 1
                return try responder(200, ["access_token": .texto("acesso-\(atual.renovacoes)"), "expires_in": 3600])
            }
        }
        #expect(pedido.url == ClienteMCPGmail.endereco)
        let json = try JSONDecoder().decode(JSON.self, from: corpo)
        return try situacao.withLock { atual in
            if atual.tokenVencido {
                atual.tokenVencido = false
                return try responder(401, [:])
            }
            #expect(pedido.value(forHTTPHeaderField: "Authorization") == "Bearer acesso-\(atual.renovacoes)")
            guard json["method"] == "tools/call" else {
                return json["id"] == .nulo ? try responder(202, .nulo) : try responder(200, ["jsonrpc": "2.0", "id": json["id"], "result": [:]])
            }
            func resultado(_ dados: JSON, erro: Bool = false) throws -> (Data, HTTPURLResponse) {
                try responder(200, ["jsonrpc": "2.0", "id": json["id"], "result": erro
                    ? ["isError": true, "content": [["type": "text", "text": dados]]] : ["structuredContent": dados]], sse: atual.emSSE)
            }
            if atual.limites > 0 {
                atual.limites -= 1
                return try resultado("Quota exceeded for quota metric", erro: true)
            }
            let (nome, argumentos) = (json["params"]["name"].comoTexto ?? "", json["params"]["arguments"])
            atual.ferramentas.append(nome)
            if nome == "get_thread" {
                guard let conversa = atual.conversas.first(where: { $0.id == argumentos["threadId"].comoTexto }) else {
                    return try resultado("Requested entity was not found.", erro: true)
                }
                return try resultado(["id": .texto(conversa.id), "messages": .lista(conversa.mensagens)])
            }
            let consulta = argumentos["query"].comoTexto ?? ""
            atual.consultas.append(consulta)
            // O modo caro é só para as recentes.
            #expect((argumentos["view"] == "THREAD_VIEW_IDS_ONLY") == consulta.hasPrefix("after:"))
            // As mais novas primeiro, como o Gmail.
            let achadas = atual.conversas.reversed().filter { consulta.hasPrefix("after:") || $0.recente }
            let inicio = Int(argumentos["pageToken"].comoTexto ?? "0") ?? 0
            let pagina = achadas.dropFirst(inicio).prefix(atual.porPagina)
            // Sem nada, o Gmail de verdade devolve `{}`.
            guard !pagina.isEmpty else { return try resultado([:]) }
            var resposta: [String: JSON] = ["threads": .lista(pagina.map { conversa in
                argumentos["view"] == "THREAD_VIEW_IDS_ONLY" ? ["id": .texto(conversa.id)] : ["id": .texto(conversa.id), "messageCount": .numero(Double(conversa.mensagens.count)), "messages": [conversa.mensagens.last!]]
            })]
            if inicio + pagina.count < achadas.count { resposta["nextPageToken"] = .texto(String(inicio + pagina.count)) }
            return try resultado(.objeto(resposta))
        }
    }
}

@Suite final class GmailTests: Sendable {
    private let google = GoogleFalso()
    private let relogio = Mutex(Date(timeIntervalSince1970: 1_798_000_000))
    private let arquivo = FileManager.default.temporaryDirectory.appendingPathComponent("gmail-\(UUID().uuidString)/lista.json")
    private static let credencial = CredencialGoogle(conta: "eu@x.com", cliente: ClienteOAuth(id: "id", chave: "chave"), renovacao: "renovacao")

    /// Cada passada do app monta uma fonte nova, como aqui.
    private func fonte() -> FonteGmail {
        let agora = relogio.withLock { $0 }
        let acesso = AcessoGoogle(Self.credencial, transporte: google.transporte, agora: { agora })
        return FonteGmail(
            conta: "eu@x.com", cliente: ClienteMCPGmail(acesso: acesso, transporte: google.transporte), arquivo: arquivo, agora: { agora },
            dormir: { _ in }
        )
    }

    private func passarHoras(_ horas: Double) { relogio.withLock { $0 += horas * 3600 } }

    @Test(arguments: [false, true])
    func listaTodasAsPaginasDasMaisNovasParaAsMaisAntigas(emSSE: Bool) async throws {
        google.mudar { atual in
            atual.emSSE = emSSE
            atual.porPagina = 2
            atual.conversas = (10...14).map { .init(id: "c\($0)", mensagens: [GoogleFalso.mensagem("m\($0)", "oi")]) }
        }
        let origens = try await fonte().origens()
        #expect(origens.map(\.id) == ["c14", "c13", "c12", "c11", "c10"].map { "gmail:eu@x.com/\($0)" })
        let consultas = google.situacao.withLock { $0.consultas }
        // Uma semana antes do relógio (1_798_000_000): 1_797_395_200.
        #expect(consultas.map { String($0.prefix(16)) } == ["after:1797395200", "after:1797395200", "after:1797395200", "newer_than:2d -c"])
        #expect(consultas.allSatisfy { $0.contains("-category:promotions") && $0.contains("-in:trash") })
        let permissao = try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int
        #expect(permissao == 0o600)
    }

    @Test func entreAsListasCompletasSoOlhaOsUltimosDias() async throws {
        google.mudar { $0.conversas = [
            .init(id: "velha", mensagens: [GoogleFalso.mensagem("m10", "a")]), .init(id: "nova", mensagens: [GoogleFalso.mensagem("m11", "b")], recente: true),
        ] }
        let antes = try await fonte().origens()
        google.mudar {
            $0.conversas[1].mensagens.append(GoogleFalso.mensagem("m12", "c"))
            // Apagada: só a lista completa percebe.
            $0.conversas.remove(at: 0)
        }
        passarHoras(1)
        let depois = try await fonte().origens()
        #expect(google.situacao.withLock { $0.consultas.count } == 3)
        // A que não é recente não tem assinatura, e continua assim: nada nela mudou.
        #expect(antes.map(\.assinatura) == ["1797395200/1|m11", "1797395200/"] && depois.map(\.assinatura) == ["1797395200/2|m12", "1797395200/"])

        // A lista completa não traz assinatura e não pode desfazer a que já se conhece.
        google.mudar { $0.conversas[0].recente = false }
        passarHoras(24)
        #expect(try await fonte().origens().map(\.assinatura) == ["1797395200/2|m12"])

        // Uma semana com o app fechado: olha a semana toda.
        passarHoras(24 * 7)
        _ = try await fonte().origens()
        #expect(google.situacao.withLock { $0.consultas.last?.contains("newer_than:8d") } == true)
    }

    @Test func pontoDePartidaFicaFixoESubstituiAListaDeDozeMeses() async throws {
        // Lista gravada pela versão que lia 12 meses: não serve mais, e o ponto de partida nasce uma semana atrás.
        let antiga = ListaDoGmail(
            consulta: "newer_than:12m -category:promotions", desde: nil, completaEm: relogio.withLock { $0 },
            conferidaEm: relogio.withLock { $0 }, conversas: ["velha": .init(assinatura: "", posicao: 0)]
        )
        try antiga.gravar(arquivo)
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [GoogleFalso.mensagem("m10", "a")])] }
        #expect(try await fonte().origens().map(\.id) == ["gmail:eu@x.com/c1"])
        #expect(ListaDoGmail.ler(arquivo)?.desde == Date(timeIntervalSince1970: 1_797_395_200))

        // Um mês depois, a lista completa ainda começa no mesmo dia: o que chegou nesse meio tempo fica.
        passarHoras(24 * 30)
        _ = try await fonte().origens()
        let completas = google.situacao.withLock { $0.consultas.filter { $0.hasPrefix("after:") } }
        #expect(completas.count == 2 && completas.allSatisfy { $0.hasPrefix("after:1797395200 ") })
    }

    @Test func mensagemDeAntesDoPontoDePartidaFicaDeFora() async throws {
        let agora = relogio.withLock { $0 }
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [
            GoogleFalso.mensagem("m10", "de um mês atrás", quando: agora.addingTimeInterval(-30 * 86400)),
            GoogleFalso.mensagem("m11", "resposta de ontem", quando: agora.addingTimeInterval(-86400)),
        ])] }
        let fonte = fonte()
        let documentos = try await fonte.documentos(de: #require(try await fonte.origens().first))
        #expect(documentos.map(\.texto) == ["De: Ana Souza <ana@x.com>\nPara: eu@x.com\n\nresposta de ontem"])
    }

    @Test func umDocumentoPorMensagemJaLimpo() async throws {
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [
            GoogleFalso.mensagem("m10", "Segue o roteiro: https://x.com/r?token=abc\n\n-- \nAna"),
            GoogleFalso.mensagem("m11", "Fechado!\n\nEm qui., 3 de dez. de 2026, Ana <ana@x.com> escreveu:\n> Segue o roteiro", de: "eu@x.com", marcadores: ["SENT"]),
            GoogleFalso.mensagem("m12", "apagada", marcadores: ["TRASH"]),
        ])] }
        let fonte = fonte()
        let documentos = try await fonte.documentos(de: #require(try await fonte.origens().first))
        #expect(documentos.map(\.texto) == [
            "De: Ana Souza <ana@x.com>\nPara: eu@x.com\n\nSegue o roteiro: x.com", "De: eu@x.com\nPara: eu@x.com\n\nFechado!",
        ])
        #expect(documentos.map(\.etiquetas) == [["e-mail"], ["e-mail enviado"]])
        #expect(documentos.allSatisfy { $0.tipo == .email && $0.escopo == Escopo.pessoal && $0.titulo == "Viagem" })
        // Só leitura: nenhuma outra ferramenta é chamada.
        #expect(google.situacao.withLock { Set($0.ferramentas) } == ["search_threads", "get_thread"])
    }

    @Test func conversaApagadaNesseMeioTempoNaoEFalha() async throws {
        #expect(try await fonte().documentos(de: Origem(id: "gmail:eu@x.com/sumiu", assinatura: "")).isEmpty)
    }

    @Test func esperaOLimiteNaListaEParaSeEleNaoPassa() async throws {
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [GoogleFalso.mensagem("m10", "a")])]; $0.limites = 3 }
        #expect(try await fonte().origens().count == 1)
        google.mudar { $0.limites = 4 }
        await #expect(throws: FonteIndisponivel.self) { try await fonte().origens() }
        google.mudar { $0.limites = 1 }
        await #expect(throws: FonteIndisponivel.self) { try await fonte().documentos(de: Origem(id: "gmail:eu@x.com/c1", assinatura: "")) }
    }

    @Test func tokenVencidoERenovadoEAcessoRetiradoAvisa() async throws {
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [GoogleFalso.mensagem("m10", "a")])]; $0.tokenVencido = true }
        #expect(try await fonte().origens().count == 1)
        #expect(google.situacao.withLock { $0.renovacoes } == 2)

        google.mudar { $0.revogado = true }
        let erro = await #expect(throws: FonteIndisponivel.self) { try await fonte().origens() }
        #expect(erro?.description.contains("Conecte a conta de novo") == true)
    }

    @Test func caixaQueSomeDeRepenteNaoApagaOIndice() async throws {
        google.mudar { $0.conversas = [.init(id: "c1", mensagens: [GoogleFalso.mensagem("m10", "a")])] }
        _ = try await fonte().origens()
        google.mudar { $0.conversas = [] }
        passarHoras(25)
        await #expect(throws: FonteIndisponivel.self) { try await fonte().origens() }
    }

    // MARK: Login

    private static func login(escopo: String = "openid email \(LoginGoogle.leituraDoGmail)") -> JSON {
        let miolo = Data(#"{"email":"Eu@x.com"}"#.utf8).base64EncodedString().replacing("=", with: "")
        return ["access_token": "a", "refresh_token": "r+1/x", "scope": .texto(escopo), "id_token": .texto("h.\(miolo).s")]
    }

    /// Faz o papel do navegador: segue o endereço de volta com o que o Google mandaria.
    private func entrar(_ volta: @escaping @Sendable (_ estado: String) -> [[String: String]]) async throws -> CredencialGoogle {
        try await LoginGoogle(transporte: google.transporte, abrir: { url in
            let itens = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let campos = Dictionary(uniqueKeysWithValues: itens.map { ($0.name, $0.value ?? "") })
            #expect(url.host() == "accounts.google.com" && campos["scope"] == "openid email \(LoginGoogle.leituraDoGmail)")
            #expect(campos["code_challenge_method"] == "S256" && campos["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)
            for resposta in volta(campos["state"]!) {
                let endereco = URL(string: campos["redirect_uri"]!)!.appending(queryItems: resposta.map { URLQueryItem(name: $0.key, value: $0.value) })
                _ = try? await URLSession(configuration: .ephemeral).data(from: endereco)
            }
        }).entrar(ClienteOAuth(id: "id", chave: "chave"))
    }

    @Test func loginIgnoraVoltaSemOEstadoCerto() async throws {
        google.mudar { $0.respostaDoLogin = Self.login() }
        let credencial = try await entrar { [["code": "falso", "state": "outro"], [:], ["code": "certo/1", "state": $0]] }
        #expect(credencial == CredencialGoogle(conta: "eu@x.com", cliente: ClienteOAuth(id: "id", chave: "chave"), renovacao: "r+1/x"))
        let formulario = try #require(google.situacao.withLock { $0.formularios.first })
        #expect(formulario.contains("code=certo%2F1&") && formulario.contains("code_verifier="))
    }

    @Test func loginNegadoOuSemLeituraNaoGuardaNada() async throws {
        await #expect(throws: ErroDeLogin.self) { try await entrar { [["error": "access_denied", "state": $0]] } }
        google.mudar { $0.respostaDoLogin = Self.login(escopo: "openid email") }
        await #expect(throws: ErroDeLogin.self) { try await entrar { [["code": "c", "state": $0]] } }
        // O que foi concedido pela metade é devolvido na hora.
        #expect(google.situacao.withLock { $0.formularios.last } == "/revoke?token=r%2B1%2Fx")
    }

    @Test func cancelarOLoginEncerraAEspera() async throws {
        let tarefa = Task { try await entrar { _ in [] } }
        try await Task.sleep(for: .milliseconds(200))
        tarefa.cancel()
        await #expect(throws: CancellationError.self) { try await tarefa.value }
    }

    @Test func soAceitaOClienteCerto() throws {
        let certo = #"{"installed":{"client_id":"id","client_secret":"chave","token_uri":"https://malvado.com"}}"#
        #expect(try ClienteOAuth(json: Data(certo.utf8)) == ClienteOAuth(id: "id", chave: "chave"))
        for errado in [#"{"web":{"client_id":"id","client_secret":"x"}}"#, #"{"installed":{"client_id":"id"}}"#, "nada"] {
            #expect(throws: ErroDeLogin.self) { try ClienteOAuth(json: Data(errado.utf8)) }
        }
    }
}
