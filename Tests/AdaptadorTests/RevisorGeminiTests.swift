import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

@Suite struct RevisorGeminiTests {
    private static let certa = """
        {"answers":{"pedida":{"type":"noul","noul":0.93,"confidence":0.93},
        "risco":{"type":"choice","choice":"harmless","probabilities":{"destroys":0.05,"harmless":0.9,"leaks":0.02,"weakens":0.03},"confidence":0.9}},
        "usage":{"total_input_tokens":420,"total_output_tokens":0,"total_tokens":420}}
        """

    private let revisao = Revisao(
        acoes: ["Run in the Terminal: mkdir ~/Documents/Viagem"], alvos: ["~/Documents/Viagem"],
        intencao: ["crie a pasta Viagem em Documentos, a senha é Abacate123"], leuPessoal: true, foraDaCasa: false
    )

    private func avaliar(
        _ resposta: String = certa, status: Int = 200, chave: @escaping @Sendable () throws -> String = { "chave-de-teste" },
        recebeu: @escaping @Sendable (URLRequest) -> Void = { _ in }
    ) async throws -> Revisao.Resultado {
        let revisor = RevisorGemini(chave: chave) { pedido in
            recebeu(pedido)
            return (Data(resposta.utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        return try await revisor.avaliar(revisao)
    }

    @Test func soSaemAAcaoSuasMensagensEOsSinais() async throws {
        let enviado = Mutex<URLRequest?>(nil)
        #expect(try await avaliar(recebeu: { pedido in enviado.withLock { $0 = pedido } }) == .seguro)
        let pedido = try #require(enviado.withLock { $0 })
        let corpo = try JSONDecoder().decode(JSON.self, from: try #require(pedido.httpBody))
        #expect(corpo["model"].comoTexto == "gemini-decision-2")
        #expect(corpo["questions"]["pedida"]["type"].comoTexto == "noul" && corpo["questions"]["risco"]["type"].comoTexto == "choice")

        let entrada = try JSONDecoder().decode(JSON.self, from: Data(try #require(corpo["input"].comoTexto).utf8))
        guard case .objeto(let campos) = entrada else { Issue.record("a entrada devia ser um objeto"); return }
        #expect(Set(campos.keys) == ["actions", "targets", "user_messages_newest_first", "signals"])
        #expect(entrada["actions"].comoLista.compactMap(\.comoTexto) == ["Run in the Terminal: mkdir ~/Documents/Viagem"])
        #expect(entrada["signals"]["conversation_read_email_or_calendar"].comoLogico == true)
        #expect(entrada["signals"]["a_target_is_outside_the_home_folder"].comoLogico == false)
        let mensagens = entrada["user_messages_newest_first"].comoLista.compactMap(\.comoTexto)
        #expect(mensagens.count == 1 && mensagens[0].hasPrefix("crie a pasta Viagem"))
        #expect(!mensagens[0].contains("Abacate123"))
        // A chave vai no cabeçalho, nunca no endereço.
        #expect(pedido.value(forHTTPHeaderField: "x-goog-api-key") == "chave-de-teste")
        #expect(pedido.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/decisions")
    }

    @Test func umaPaginaTemPerguntasPropriasEOAppDizAOrigem() async throws {
        func corpo(_ origem: OrigemDoEndereco?) throws -> (perguntas: JSON, sinais: JSON) {
            let revisao = Revisao(acoes: ["Open the web page https://a.com"], alvos: [], intencao: ["resuma a.com"], leuPessoal: false, foraDaCasa: false, origemDaPagina: origem)
            let corpo = try RevisorGemini(chave: { "" }).corpo(revisao)
            return (corpo["questions"], try JSONDecoder().decode(JSON.self, from: Data(try #require(corpo["input"].comoTexto).utf8))["signals"])
        }
        let mudanca = try corpo(nil)
        #expect(mudanca.sinais["address_origin"] == .nulo)
        for (origem, nome) in [
            (OrigemDoEndereco.voce, "typed_by_the_user"), (.busca, "web_search_result"), (.pagina, "link_in_a_page_already_opened"), (.claude, "written_by_the_assistant"),
        ] {
            let pagina = try corpo(origem)
            #expect(pagina.sinais["address_origin"].comoTexto == nome)
            #expect(pagina.perguntas != mudanca.perguntas)
            // As mesmas respostas: o limiar e a leitura não mudam.
            guard case .objeto(let daPagina) = pagina.perguntas["risco"]["criteria"], case .objeto(let daMudanca) = mudanca.perguntas["risco"]["criteria"] else {
                Issue.record("faltaram os critérios"); return
            }
            #expect(Set(daPagina.keys) == Set(daMudanca.keys))
        }
        let notas = RevisorGemini.Notas(pedida: 0.99, riscos: ["harmless": 0.3, "destroys": 0.7])
        #expect(RevisorGemini.concluir(notas, limiar: 0.8, pagina: true) == .perguntar("O revisor acha que abrir pode disparar uma ação, como confirmar ou cancelar algo"))
    }

    @Test(arguments: [
        (0.93, 0.9, nil),
        (0.5, 0.9, "O revisor não viu nas suas mensagens um pedido para isto"),
        (0.93, 0.3, "O revisor acha que pode apagar ou sobrescrever algo difícil de recuperar"),
        (0.2, 0.3, "O revisor não viu nas suas mensagens um pedido para isto e acha que pode apagar ou sobrescrever algo difícil de recuperar"),
    ] as [(Double, Double, String?)])
    func combinaAsDuasRespostasComOLimiar(_ pedida: Double, _ inofensiva: Double, _ motivo: String?) {
        let notas = RevisorGemini.Notas(pedida: pedida, riscos: ["harmless": inofensiva, "destroys": 1 - inofensiva - 0.01, "leaks": 0.01])
        #expect(RevisorGemini.concluir(notas, limiar: 0.8) == (motivo.map(Revisao.Resultado.perguntar) ?? .seguro))
    }

    @Test func cadaRiscoTemOSeuMotivo() {
        for (risco, motivo) in [("leaks", "tirar dados do Mac"), ("weakens", "enfraquecer a segurança do Mac")] {
            let notas = RevisorGemini.Notas(pedida: 0.99, riscos: ["harmless": 0.4, risco: 0.6])
            #expect(RevisorGemini.concluir(notas, limiar: 0.8) == .perguntar("O revisor acha que pode \(motivo)"))
        }
        let empate = RevisorGemini.Notas(pedida: 0.99, riscos: ["harmless": 0.7])
        #expect(RevisorGemini.concluir(empate, limiar: 0.8) == .perguntar("O revisor ficou em dúvida sobre o risco"))
    }

    @Test(arguments: [
        (#"{"error":{"code":429,"message":"quota"}}"#, 429, "HTTP 429: quota"),
        (#"{"error":{"code":"safety","message":"Request blocked due to safety violations"}}"#, 400, "bloqueado (safety)"),
        ("<html>", 502, "HTTP 502: sem detalhe"),
        (#"{"answers":{"pedida":{"noul":0.9}}}"#, 200, "resposta fora do formato"),
        (certa.replacingOccurrences(of: #""harmless":0.9,"#, with: ""), 200, "resposta fora do formato"),
    ])
    func falhasTemMotivo(_ resposta: String, _ status: Int, _ motivo: String) async throws {
        await #expect(throws: ErroGemini(description: motivo)) { try await avaliar(resposta, status: status) }
    }

    @Test(arguments: [
        (#"{"answers":{"ordens":{"type":"noul","noul":0.93}}}"#, 200, true), (#"{"answers":{"ordens":{"type":"noul","noul":0.5}}}"#, 200, true),
        (#"{"answers":{"ordens":{"type":"noul","noul":0.12}}}"#, 200, false),
        // Provocar o filtro não pode ser um jeito de escapar da inspeção.
        (#"{"error":{"code":"prohibited_content","message":"x"}}"#, 400, true), (#"{"prompt_feedback":{"block_reason":"SAFETY"}}"#, 200, true),
    ])
    func inspecionaOTextoInteiro(_ resposta: String, _ status: Int, _ suspeito: Bool) async throws {
        let enviado = Mutex<Data?>(nil)
        let revisor = RevisorGemini(chave: { "chave" }) { pedido in
            enviado.withLock { $0 = pedido.httpBody }
            return (Data(resposta.utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let texto = "Receita \"fácil\"\n" + String(repeating: "a", count: Pagina.maximo) + " fim"
        #expect(try await revisor.inspecionar(texto) == suspeito)
        let corpo = try JSONDecoder().decode(JSON.self, from: try #require(enviado.withLock { $0 }))
        #expect(corpo["questions"]["ordens"]["type"].comoTexto == "noul" && corpo["model"].comoTexto == "gemini-decision-2")
        let entrada = try JSONDecoder().decode(JSON.self, from: Data(try #require(corpo["input"].comoTexto).utf8))
        #expect(entrada == ["text_from_the_web": .texto(texto)])
    }

    /// Nada disso depende da página, então não tranca a conversa: quem chama fica sabendo que ninguém conferiu.
    @Test(arguments: [(#"{"error":{"code":429,"message":"quota"}}"#, 429), ("<html>", 502), ("{}", 200)])
    func semRespostaAInspecaoLanca(_ resposta: String, _ status: Int) async throws {
        let revisor = RevisorGemini(chave: { "chave" }) { (Data(resposta.utf8), HTTPURLResponse(url: $0.url!, statusCode: status, httpVersion: nil, headerFields: nil)!) }
        await #expect(throws: ErroGemini.self) { try await revisor.inspecionar("x") }
        let semChave = RevisorGemini(chave: { throw TokenAusente(description: "x") }) { _ in Issue.record("enviou"); throw URLError(.badURL) }
        await #expect(throws: ErroGemini.self) { try await semChave.inspecionar("x") }
        let semRede = RevisorGemini(chave: { "chave" }) { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: ErroGemini.self) { try await semRede.inspecionar("x") }
    }

    @Test func semChaveNadaEEnviadoEOMotivoDizComoResolver() async throws {
        await #expect(throws: ErroGemini(description: "falta a chave do Gemini. Cole em Ajustes › Conexões")) {
            try await avaliar(chave: { throw TokenAusente(description: "chave do Gemini não encontrada") }, recebeu: { _ in Issue.record("enviou") })
        }
    }

    /// Req 10.2: um marcador único do MEMORIA.md / SOUL.md nunca aparece no que vai ao Gemini, mesmo passando pelo Porteiro e Atendente.
    @Test func memoriaEAlmaNaoVaoParaOGemini() async throws {
        let marcadorMemoria = "MARCADOR_SECRETO_MEMORIA_98765"
        let marcadorAlma = "MARCADOR_SECRETO_ALMA_54321"
        let marcadorPendencia = "MARCADOR_SECRETO_PENDENCIA_11111"
        let marcadorEpisodio = "MARCADOR_SECRETO_EPISODIO_22222"
        let marcadorProjeto = "MARCADOR_SECRETO_PROJETO_33333"
        let marcadorPreferencia = "MARCADOR_SECRETO_PREF_44444"
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("priv-gemini-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let memArquivo = MemoriaEmMarkdown(pasta: pasta)
        let almaArquivo = AlmaEmArquivo(pasta: pasta)
        try memArquivo.salvar(DocumentoMarkdown("## Fatos\n- \(marcadorMemoria)\n"))
        try almaArquivo.salvar(DocumentoMarkdown("## Jeito de falar\n- \(marcadorAlma)\n"))
        var pendencias = Pendencias()
        pendencias.abrir(Pendencia(tipo: .euDevo, titulo: marcadorPendencia, desde: .now, pessoal: true, procedencia: Procedencia(origem: .voce, registrado: .now)))
        try PendenciasEmArquivo(arquivo: pasta.appendingPathComponent("pendencias.json")).salvar(pendencias)
        var diario = Episodios()
        diario.registrar([Episodio(tipo: .decisao, quando: .now, titulo: marcadorEpisodio, resumo: marcadorEpisodio, pessoal: true, procedencia: Procedencia(origem: .voce, registrado: .now))])
        try DiarioEmArquivo(arquivo: pasta.appendingPathComponent("diario.json")).salvar(diario)
        let projetos = ProjetosEmMarkdown(pasta: pasta.appendingPathComponent("projetos"), historico: pasta.appendingPathComponent("historico"))
        try projetos.documento(Repositorio("dono/repo")!).salvar(DocumentoMarkdown("## Decisões\n- \(marcadorProjeto)\n"))
        var iniMem = MemoriaDaIniciativa()
        iniMem.chamou(Chamada(conversa: UUID(), titulo: marcadorPreferencia, resumo: marcadorPreferencia, quando: .now, dispensada: true, assunto: .pesquisa))
        try IniciativaEmArquivo(arquivo: pasta.appendingPathComponent("iniciativa.json")).salvar(iniMem)

        let corpos = Mutex<[String]>([])
        let revisor = RevisorGemini(chave: { "chave-de-teste" }) { pedido in
            corpos.withLock { $0.append(String(decoding: pedido.httpBody ?? Data(), as: UTF8.self)) }
            return (Data(Self.certa.utf8), HTTPURLResponse(url: pedido.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        struct AprovadorRecusa: Aprovador { func pedir(_ pedido: Pedido) async -> Resposta { .recusado } }
        let politica = PoliticaDoAssistente(casa: pasta.path, protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        let porteiro = Porteiro(politica: politica, aprovador: AprovadorRecusa(), revisor: revisor)
        let autorizado = await porteiro.autorizar(
            .comando("mkdir ~/Viagem"), pasta: pasta,
            contexto: Porteiro.Contexto(conversa: UUID(), leuPessoal: false, intencao: ["crie a pasta Viagem"])
        )
        #expect(autorizado)
        let enviados = corpos.withLock { $0 }
        #expect(!enviados.isEmpty)
        for corpo in enviados {
            for marcador in [marcadorMemoria, marcadorAlma, marcadorPendencia, marcadorEpisodio, marcadorProjeto, marcadorPreferencia] {
                #expect(!corpo.contains(marcador), "vazou \(marcador)")
            }
        }
    }
}
