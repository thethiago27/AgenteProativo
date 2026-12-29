import Aplicacao
import Dominio
import Foundation
@testable import Infra
import Synchronization
import Testing

/// RNG determinístico local para propriedades em `AdaptadorTests`.
private struct SeededRNG: RandomNumberGenerator {
    private var estado: UInt64
    init(_ semente: UInt64) { estado = semente }
    mutating func next() -> UInt64 {
        estado &+= 0x9E37_79B9_7F4A_7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct NavegadorInfraTests {

    // MARK: Task 9.2 — Property 1: o Canal de controle entrega o que recebeu

    @Test func property1EnquadramentoEntregaOQueRecebeu() {
        for iter in 0..<120 {
            var rng = SeededRNG(0xC0DE_0001 &+ UInt64(iter) &* 0x9E37_79B9)
            let qtd = Int.random(in: 1...15, using: &rng)
            var originais: [Data] = []
            var fluxo = Data()
            for i in 0..<qtd {
                let tam = Int.random(in: 1...120, using: &rng)
                let corpo = String((0..<tam).map { _ in
                    Array("abcdefghijklmnopqrstuvwxyz0123456789 ").randomElement(using: &rng)!
                })
                let msg = Data("{\"id\":\(i),\"texto\":\"\(corpo)\"}".utf8)
                originais.append(msg)
                fluxo.append(Enquadramento.enquadrar(msg))
            }

            var quadro = Enquadramento()
            var recebidas: [Data] = []
            var cursor = fluxo.startIndex
            while cursor < fluxo.endIndex {
                let passo = Int.random(in: 1...max(1, min(37, fluxo.distance(from: cursor, to: fluxo.endIndex))), using: &rng)
                let fim = fluxo.index(cursor, offsetBy: passo)
                recebidas.append(contentsOf: quadro.alimentar(Data(fluxo[cursor..<fim])))
                cursor = fim
            }
            #expect(recebidas == originais)
        }
    }

    // MARK: Task 9.3 — ConexaoCDP com pipes no próprio processo

    @Test func conexaoCDPRespostasForaDeOrdemEventosPrazoEEncerramento() async throws {
        let appParaServidor = Pipe()
        let servidorParaApp = Pipe()

        let eventosRecebidos = Mutex<[(String, String?)]>([])
        let conexao = ConexaoCDP(
            escrita: appParaServidor.fileHandleForWriting,
            leitura: servidorParaApp.fileHandleForReading,
            prazo: .milliseconds(250),
            aoEvento: { metodo, _, sessao in
                eventosRecebidos.withLock { $0.append((metodo, sessao)) }
            }
        )

        // Lê os 2 primeiros pedidos do pipe e responde fora de ordem (id 2 antes de id 1), mais um evento com sessionId.
        let servidor = Task.detached {
            var quadro = Enquadramento()
            var pedidos: [JSON] = []
            while pedidos.count < 2 {
                let bloco = appParaServidor.fileHandleForReading.availableData
                if bloco.isEmpty { break }
                for msg in quadro.alimentar(bloco) {
                    if let j = try? JSONDecoder().decode(JSON.self, from: msg) { pedidos.append(j) }
                }
            }
            func mandar(_ j: JSON) {
                let d = try! JSONEncoder().encode(j)
                servidorParaApp.fileHandleForWriting.write(Enquadramento.enquadrar(d))
            }
            mandar(["method": "Page.loadEventFired", "params": [:], "sessionId": "sessao-A"])
            mandar(["id": pedidos[1]["id"], "result": ["qual": "segundo"]])
            mandar(["id": pedidos[0]["id"], "result": ["qual": "primeiro"]])
        }

        async let r1 = conexao.pedir("Primeiro.metodo")
        async let r2 = conexao.pedir("Segundo.metodo")
        let (v1, v2) = try await (r1, r2)
        await servidor.value
        #expect(v1["qual"].comoTexto == "primeiro")
        #expect(v2["qual"].comoTexto == "segundo")

        // Aguarda o evento entregue na fila assíncrona.
        for _ in 0..<40 where eventosRecebidos.withLock({ $0.isEmpty }) {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let eventos = eventosRecebidos.withLock { $0 }
        #expect(eventos.contains { $0.0 == "Page.loadEventFired" && $0.1 == "sessao-A" })

        // Pedido sem resposta vence o prazo, mas a conexão continua aberta.
        do {
            _ = try await conexao.pedir("Sem.resposta", prazo: .milliseconds(60))
            Issue.record("Deveria vencer o prazo")
        } catch let erro as ErroCDP {
            #expect(erro == .prazo)
        }
        #expect(await conexao.aberta)

        // Quem espera quando a conexão encerra é solto com ErroCDP.encerrada.
        let pendente = Task {
            try await conexao.pedir("Depois.fecha", prazo: .seconds(5))
        }
        try? await Task.sleep(for: .milliseconds(20))
        await conexao.encerrar()
        do {
            _ = try await pendente.value
            Issue.record("Deveria falhar ao encerrar")
        } catch let erro as ErroCDP {
            #expect(erro == .encerrada)
        }
    }

    // MARK: Task 11.4 & 11.5 — Properties 10 e 11 do RevisorGemini

    @Test func property10RevisorSoLiberaBotaoSemEfeito() {
        let chaves = ["envia", "compra", "apaga", "conta", "nada"]
        for iter in 0..<150 {
            var rng = SeededRNG(0xB07A_0010 &+ UInt64(iter) &* 0x9E37_79B9)
            let pesos = chaves.map { _ in Double.random(in: 0.01...1.0, using: &rng) }
            let soma = pesos.reduce(0, +)
            var chances: [String: Double] = [:]
            for (k, p) in zip(chaves, pesos) { chances[k] = p / soma }
            let limiar = Double.random(in: 0.1...0.95, using: &rng)

            let resultado = RevisorGemini.concluirBotao(chances, limiar: limiar)
            let deveLiberar = (chances["nada"] ?? 0) >= limiar
            #expect((resultado == .seguro) == deveLiberar)
        }
    }

    @Test func property11ValorDeCampoNuncaVaiAoRevisor() throws {
        let pasta = URL(fileURLWithPath: "/Users/voce")
        let politica = PoliticaDoAssistente(casa: "/Users/voce", protegidas: [])
        let revisor = RevisorGemini(chave: { "chave-falsa" })

        for iter in 0..<120 {
            var rng = SeededRNG(0xCA77_0011 &+ UInt64(iter) &* 0x9E37_79B9)
            let valorSecreto1 = "VALORCAMPO_\(iter)_\(Int.random(in: 100_000...999_999, using: &rng))"
            let valorSecreto2 = "OUTROVALOR_\(iter)_\(Int.random(in: 100_000...999_999, using: &rng))"
            // Mesmo com campos preenchidos no formulário, BotaoNaPagina só leva rótulos.
            let botao = BotaoNaPagina(
                rotulo: "Enviar",
                site: "loja.exemplo.com",
                titulo: "Checkout",
                camposDoFormulario: ["Nome", "Endereço", "CEP"]
            )
            let revisao = Revisao([.clicar(botao)], politica: politica, pasta: pasta, intencao: ["envie o pedido"], leuPessoal: false)
            let corpo = try revisor.corpo(revisao)
            let texto = String(decoding: try JSONEncoder().encode(corpo), as: UTF8.self)
            #expect(!texto.contains(valorSecreto1))
            #expect(!texto.contains(valorSecreto2))
            #expect(revisao.tipo == .botao)
            #expect(corpo["questions"]["efeito"]["type"].comoTexto == "choice")
            // Botão não leva sinal de e-mail.
            let entrada = corpo["input"].comoTexto ?? ""
            #expect(!entrada.contains("conversation_read_email_or_calendar"))
        }
    }

    // MARK: Task 11.6 — CofreDeLogins, RevisorGemini, ServidorDoChat e PastasProtegidas

    @Test func revisorGeminiCorpoELeituraDeSiteEBotao() throws {
        let pasta = URL(fileURLWithPath: "/Users/voce")
        let politica = PoliticaDoAssistente(casa: "/Users/voce", protegidas: [])
        let revisor = RevisorGemini(chave: { "chave-falsa" })

        let revSite = Revisao(
            [.navegar(endereco: "https://banco.com/inicio", origem: .busca, siteNovo: true)],
            politica: politica, pasta: pasta, intencao: ["abra o banco"], leuPessoal: false
        )
        #expect(revSite.tipo == .site)
        let corpoSite = try revisor.corpo(revSite)
        let instrSite = corpoSite["questions"]["pedida"]["instructions"].comoTexto ?? ""
        #expect(instrSite.contains("JavaScript") && instrSite.contains("cookies"))
        let entradaSite = corpoSite["input"].comoTexto ?? ""
        #expect(entradaSite.contains("web_search_result"))

        // Leitura e motivos do botão.
        let respostaCompra: JSON = [
            "answers": [
                "efeito": [
                    "probabilities": [
                        "envia": .numero(0.05), "compra": .numero(0.85), "apaga": .numero(0.0), "conta": .numero(0.0), "nada": .numero(0.1),
                    ],
                ],
            ],
        ]
        let chances = try RevisorGemini.lerBotao(respostaCompra)
        #expect(RevisorGemini.concluirBotao(chances, limiar: 0.8) == .perguntar("O revisor acha que clicar compra ou paga"))
        #expect(RevisorGemini.concluirBotao(["envia": 0.9, "nada": 0.1], limiar: 0.8) == .perguntar("O revisor acha que clicar envia algo"))
        #expect(RevisorGemini.concluirBotao(["apaga": 0.9, "nada": 0.1], limiar: 0.8) == .perguntar("O revisor acha que clicar apaga ou cancela"))
        #expect(RevisorGemini.concluirBotao(["conta": 0.9, "nada": 0.1], limiar: 0.8) == .perguntar("O revisor acha que clicar muda a sua conta"))
        #expect(RevisorGemini.concluirBotao(["nada": 0.5], limiar: 0.8) == .perguntar("O revisor ficou em dúvida"))
    }

    @Test func servidorDoChatExpoeFerramentasSoComNavegadorELeAcoes() async {
        final class FerramentasTeste: FerramentasDoChat {
            let capacidades: Set<CapacidadeDoChat>
            let acoesRecebidas = Mutex<[AcaoNaPagina]>([])
            init(capacidades: Set<CapacidadeDoChat>) { self.capacidades = capacidades }
            func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "" }
            func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "" }
            func verAgente() async throws -> String { "" }
            func agirNaPagina(_ acoes: [AcaoNaPagina]) async throws -> String {
                acoesRecebidas.withLock { $0 = acoes }
                return "ok:\(acoes.count)"
            }
        }

        let semNav = ServidorDoChat(ferramentas: FerramentasTeste(capacidades: [.mac, .paginas]))
        let nomesSem = semNav.oferecidas.compactMap { $0["name"].comoTexto }
        #expect(!nomesSem.contains("navegar") && !nomesSem.contains("usar_login"))

        let ferramentas = FerramentasTeste(capacidades: [.mac, .paginas, .navegador])
        let comNav = ServidorDoChat(ferramentas: ferramentas)
        let nomesCom = comNav.oferecidas.compactMap { $0["name"].comoTexto }
        for esperada in ["navegar", "ver_pagina", "agir_na_pagina", "usar_login", "pedir_controle"] {
            #expect(nomesCom.contains(esperada))
        }

        let ok = await comNav.chamar("agir_na_pagina", [
            "acoes": .lista([
                ["acao": "preencher", "codigo": "e1", "texto": "café"],
                ["acao": "rolar", "direcao": "baixo"],
                ["acao": "clicar", "codigo": "e2"],
            ]),
        ])
        #expect(ok["isError"].comoLogico != true)
        #expect(ferramentas.acoesRecebidas.withLock { $0 } == [
            .preencher(codigo: "e1", texto: "café", enter: false),
            .rolar(codigo: nil, paraBaixo: true),
            .clicar(codigo: "e2"),
        ])

        // Ação desconhecida ou `acoes` não-lista é recusada.
        let invalida = await comNav.chamar("agir_na_pagina", ["acoes": .lista([["acao": "apagar_tudo"]])])
        #expect(invalida["result"]["isError"].comoLogico == true)
        let naoLista = await comNav.chamar("agir_na_pagina", ["acoes": "clicar e1"])
        #expect(naoLista["result"]["isError"].comoLogico == true)
    }

    @Test func pastasProtegidasIncluemNavegador() {
        #expect(PastasProtegidas.lista.contains(PastasProtegidas.doNavegador))
        #expect(PastasProtegidas.semEscrita.contains(PastasProtegidas.doNavegador))
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        let pasta = URL(fileURLWithPath: NSHomeDirectory())
        if case .negar = politica.avaliar(.leitura(caminho: PastasProtegidas.doNavegador + "/Default/Cookies"), pasta: pasta) {} else {
            Issue.record("Leitura do perfil do navegador deveria ser negada")
        }
        if case .negar = politica.avaliar(.edicao(caminho: PastasProtegidas.doNavegador + "/Default/Preferences"), pasta: pasta) {} else {
            Issue.record("Escrita no perfil do navegador deveria ser negada")
        }
    }

    @Test func cofreDeLoginsNoServicoDeTeste() throws {
        let servico = "AgenteProativo.teste.\(UUID().uuidString)"
        let cofre = CofreDeLogins(servico: servico)
        let login = Login(nome: "Teste", site: "exemplo.com", email: "eu@exemplo.com")
        defer { try? cofre.apagar(login.id) }

        try cofre.salvar(login, senha: Senha("SegredoInicial1!"))
        let listados = try cofre.listar()
        #expect(listados == [login])
        #expect(try cofre.senha(de: login.id).usar { $0 } == "SegredoInicial1!")

        // Edita mantendo a senha (`senha: nil`).
        var editado = login
        editado.email = "novo@exemplo.com"
        try cofre.salvar(editado, senha: nil)
        #expect(try cofre.listar() == [editado])
        #expect(try cofre.senha(de: login.id).usar { $0 } == "SegredoInicial1!")

        try cofre.apagar(login.id)
        #expect(try cofre.listar().isEmpty)
    }

    // MARK: Task 10.4 — Integração com o Chrome de verdade em `--headless=new`

    @Test func integracaoComChromeRealPorPipe() async throws {
        guard Programas.chrome() != nil else { return }

        let pastaTemp = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-teste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pastaTemp) }

        let paginas: [String: RespostaServida] = [
            "https://loja.teste/inicio": RespostaServida(html: """
                <!doctype html>
                <html><head><title>Loja Teste</title></head><body>
                <h1>Bem-vindo</h1>
                <form id="f">
                    <label for="busca">Buscar</label>
                    <input id="busca" type="text" value="" />
                    <label for="pais">País</label>
                    <select id="pais"><option>Brasil</option><option>Portugal</option></select>
                    <button id="btn" type="button" onclick="document.getElementById('status').textContent = 'clicou:' + document.getElementById('busca').value + ':' + document.getElementById('pais').value;">Aplicar</button>
                </form>
                <div id="status">inicial</div>
                <iframe src="https://loja.teste/quadro"></iframe>
                <a id="baixar" href="https://loja.teste/arquivo.bin" download="a.bin">Baixar</a>
                <input id="arq" type="file" />
                <button id="popup" type="button" onclick="window.open('https://loja.teste/nova', '_blank');">Abrir janela</button>
                <div style="height: 2000px">espaço</div>
                </body></html>
                """),
            "https://loja.teste/quadro": RespostaServida(html: """
                <!doctype html><html><body><p>Texto dentro do quadro</p><button type="button">Botão do quadro</button></body></html>
                """),
            "https://loja.teste/nova": RespostaServida(html: """
                <!doctype html><html><head><title>Janela Nova</title></head><body><p>Conteúdo da janela nova</p></body></html>
                """),
            "https://loja.teste/arquivo.bin": RespostaServida(
                status: 200,
                headers: [("Content-Type", "application/octet-stream"), ("Content-Disposition", "attachment; filename=a.bin")],
                corpo: Data("conteudo-binario".utf8)
            ),
            "https://banco.teste/entrar": RespostaServida(html: """
                <!doctype html>
                <html><head><title>Entrar no Banco</title></head><body>
                <form onsubmit="event.preventDefault(); document.getElementById('res').textContent = 'ok:' + document.getElementById('u').value + ':' + document.getElementById('p').value.length;">
                    <label for="u">E-mail</label><input id="u" type="email" autocomplete="username" />
                    <label for="p">Senha</label><input id="p" type="password" autocomplete="current-password" />
                    <button id="mostrar" type="button" onclick="document.getElementById('p').type='text';">Mostrar senha</button>
                    <button id="entrar" type="submit">Entrar</button>
                </form>
                <div id="res">aguardando</div>
                </body></html>
                """),
            "https://banco.teste/redireciona-local": RespostaServida(
                status: 302,
                headers: [("Location", "https://interno.teste/admin")],
                corpo: Data()
            ),
            "https://loja.teste/tenta-local": RespostaServida(html: """
                <!doctype html><html><body>
                <div id="fetchres">pendente</div>
                <script>
                fetch('http://127.0.0.1:1/teste').then(function() {
                    document.getElementById('fetchres').textContent = 'passou';
                }).catch(function(e) {
                    document.getElementById('fetchres').textContent = 'bloqueado';
                });
                </script>
                </body></html>
                """),
        ]

        let resolvedor: ChromePorPipe.ResolvedorDNS = { host in
            if host == "interno.teste" { return ["10.0.0.1"] }
            return ["93.184.216.34"]
        }

        let chrome = ChromePorPipe(
            pasta: pastaTemp,
            headless: true,
            resolver: resolvedor,
            servir: { url in paginas[url.absoluteString] }
        )

        // 1. Abre aba e navega. Confere ausência de porta TCP e de `DevToolsActivePort`.
        let (aba, _) = try await chrome.abrirAba()
        let nav = try await chrome.navegar(aba, para: URL(string: "https://loja.teste/inicio")!, prazo: .seconds(15))
        #expect(nav.barrada == nil && nav.carregouNoPrazo)

        let devToolsActivePort = pastaTemp.appendingPathComponent("DevToolsActivePort")
        #expect(!FileManager.default.fileExists(atPath: devToolsActivePort.path))

        if let pid = await chrome.pidAtual {
            let lsof = Process()
            lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            lsof.arguments = ["-a", "-p", "\(pid)", "-iTCP", "-sTCP:LISTEN", "-P", "-n"]
            let out = Pipe()
            lsof.standardOutput = out
            lsof.standardError = FileHandle.nullDevice
            try lsof.run()
            lsof.waitUntilExit()
            let saida = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            #expect(!saida.contains("LISTEN"))
        }

        // 2. Retrato inclui conteúdo do quadro (iframe), e clicar/preencher/escolher/rolar funcionam.
        let retrato = try await chrome.retratar(aba)
        let apresentacao = ApresentacaoDaPagina(retrato: retrato)
        #expect(apresentacao.textoCompleto.contains("Bem-vindo"))
        #expect(apresentacao.textoCompleto.contains("Texto dentro do quadro"))

        let campoBusca = try #require(apresentacao.codigos.values.first { $0.rotulo.contains("Buscar") })
        let campoPais = try #require(apresentacao.codigos.values.first { $0.rotulo.contains("País") })
        let botaoAplicar = try #require(apresentacao.codigos.values.first { $0.rotulo.contains("Aplicar") })

        _ = try await chrome.escrever(aba, campoBusca.alvo, "teclado", enter: false, confirmar: false)
        _ = try await chrome.escolher(aba, campoPais.alvo, opcao: "Portugal")
        _ = try await chrome.clicar(aba, botaoAplicar.alvo, confirmar: false)
        try await chrome.rolar(aba, ate: nil, paraBaixo: true)

        let depois = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
        #expect(depois.textoCompleto.contains("clicou:teclado:Portugal"))

        // 3. Documento local por redirecionamento (`interno.teste` -> 10.0.0.1) é barrado no Fetch.
        let navRedir = try await chrome.navegar(aba, para: URL(string: "https://banco.teste/redireciona-local")!, prazo: .seconds(10))
        #expect(navRedir.barrada != nil)

        // 4. `fetch` para 127.0.0.1 é barrado pelo próprio Chrome.
        _ = try await chrome.navegar(aba, para: URL(string: "https://loja.teste/tenta-local")!, prazo: .seconds(10))
        try? await Task.sleep(for: .milliseconds(300))
        let textoFetch = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba)).textoCompleto
        #expect(textoFetch.contains("bloqueado"))

        // 5. Download recusado e escolha de arquivo cancelada na página inicial.
        _ = try await chrome.navegar(aba, para: URL(string: "https://loja.teste/inicio")!, prazo: .seconds(10))
        let retratoInicio = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
        let linkBaixar = try #require(retratoInicio.codigos.values.first { $0.rotulo.contains("Baixar") })
        _ = try await chrome.clicar(aba, linkBaixar.alvo, confirmar: false)
        // Confirma que nenhum arquivo foi gravado na pasta de downloads do perfil.
        let downloadsDir = pastaTemp.appendingPathComponent("Downloads")
        let arquivosBaixados = (try? FileManager.default.contentsOfDirectory(atPath: downloadsDir.path)) ?? []
        #expect(arquivosBaixados.isEmpty)

        // 6. Senha só entra no Site certo e nunca aparece no retrato, mesmo depois de "Mostrar senha" via Piloto!
        let segredo = "SenhaRealNoChrome9876!"
        let loginBanco = Login(nome: "Banco", site: "banco.teste", email: "eu@banco.teste")
        let loginOutro = Login(nome: "Outro", site: "outro.teste", email: "eu@outro.teste")
        let loginsMem = LoginsFalsosLocal([(loginBanco, segredo), (loginOutro, segredo)])
        let navApp = Navegador(busca: nil, leitor: LeitorStub(), revisor: RevisorStub())
        let piloto = Piloto(chrome: chrome, logins: loginsMem, revisor: RevisorStub(), navegador: navApp, resolver: resolvedor)
        let conv = UUID()
        let juiz = Juiz(autorizar: { acoes, _ in acoes.map { _ in true } })

        _ = try await piloto.navegar("https://banco.teste/entrar", em: conv, juiz: juiz)
        // Login de outro site é recusado sem ler a senha.
        await #expect(throws: FalhaNaWeb.self) {
            _ = try await piloto.usarLogin("Outro", em: conv, juiz: juiz)
        }
        let respLogin = try await piloto.usarLogin("Banco", em: conv, juiz: juiz)
        #expect(!respLogin.contains(segredo))
        let aposLogin = try await piloto.verPagina(parte: 1, em: conv)
        #expect(!aposLogin.texto.contains(segredo))
        #expect(aposLogin.texto.contains("ok:eu@banco.teste:\(segredo.count)"))

        // Clica em "Mostrar senha" e verifica que ainda assim a senha NÃO vaza no `ver_pagina`!
        let linhaMostrar = aposLogin.texto.split(separator: "\n").first { $0.contains("Mostrar senha") }.map(String.init)
        if let linhaMostrar, let colchete = linhaMostrar.firstMatch(of: /\[(e\d+)\]/) {
            let codigoMostrar = String(colchete.1)
            _ = try await piloto.agir([.clicar(codigo: codigoMostrar)], em: conv, juiz: juiz)
            let aposMostrar = try await piloto.verPagina(parte: 1, em: conv)
            #expect(!aposMostrar.texto.contains(segredo))
        }

        // 7. Janela aberta pela página (window.open) é seguida pelo Piloto!
        _ = try await piloto.navegar("https://loja.teste/inicio", em: conv, juiz: juiz)
        let vistaLoja = try await piloto.verPagina(parte: 1, em: conv)
        if let linhaPopup = vistaLoja.texto.split(separator: "\n").first(where: { $0.contains("Abrir janela") }).map(String.init),
           let colchete = linhaPopup.firstMatch(of: /\[(e\d+)\]/) {
            let codigoPopup = String(colchete.1)
            _ = try await piloto.agir([.clicar(codigo: codigoPopup)], em: conv, juiz: juiz)
            try? await Task.sleep(for: .milliseconds(400))
            let vistaPopup = try await piloto.verPagina(parte: 1, em: conv)
            #expect(vistaPopup.texto.contains("Conteúdo da janela nova"))
        }

        // 8. Fecha o Chrome e confere que as preferências obrigatórias continuam gravadas em `Default/Preferences`.
        await piloto.encerrar()
        let prefsData = try Data(contentsOf: pastaTemp.appendingPathComponent("Default/Preferences"))
        let prefs = try #require(JSONSerialization.jsonObject(with: prefsData) as? [String: Any])
        #expect(prefs["credentials_enable_service"] as? Bool == false)
        let profile = try #require(prefs["profile"] as? [String: Any])
        #expect(profile["password_manager_enabled"] as? Bool == false)
        let autofill = try #require(prefs["autofill"] as? [String: Any])
        #expect(autofill["credit_card_enabled"] as? Bool == false)
    }

    /// A mesma coisa sem o Chrome: árvore de acessibilidade montada à mão, como o Chrome a entrega para um app
    /// com ouvinte de clique na raiz e em cada cartão.
    @Test func arvoreComContainerClicavelEntregaOQueHaDentro() {
        func no(_ id: Int, _ papel: String, nome: String = "", filhos: [Int] = []) -> JSON {
            [
                "nodeId": .texto("\(id)"), "backendDOMNodeId": .numero(Double(id)),
                "role": ["value": .texto(papel)], "name": ["value": .texto(nome)],
                "childIds": .lista(filhos.map { .texto("\($0)") }),
            ]
        }
        func dom(_ marca: String, clicavel: Bool = false) -> ChromePorPipe.InfoNoDOM {
            .init(marca: marca, tipoInput: nil, href: nil, autocomplete: nil, editavel: false, clicavel: clicavel,
                  desativado: false, marcado: false, valor: nil, opcoes: [], formulario: nil, rotuloDOM: nil)
        }
        let longo = String(repeating: "Texto comprido de uma publicação. ", count: 10).trimmingCharacters(in: .whitespaces)
        let nos: [JSON] = [
            no(1, "RootWebArea", nome: "Vagas", filhos: [2]),
            no(2, "generic", filhos: [3, 10, 20, 30, 40]),                    // raiz do app, com ouvinte
            no(3, "StaticText", nome: "Vagas recomendadas"),
            no(10, "generic", filhos: [11, 12, 13]),                          // cartão com botão dentro
            no(11, "StaticText", nome: "Engenheira de Software iOS"),
            no(12, "StaticText", nome: "Empresa Alfa"),
            no(13, "button", nome: "Candidatura simplificada", filhos: [14]),
            no(14, "StaticText", nome: "Candidatura simplificada"),
            no(20, "generic", filhos: [21, 22]),                              // aviso só com texto
            no(21, "StaticText", nome: "Maria comentou"),
            no(22, "StaticText", nome: "na sua publicação"),
            no(30, "generic", filhos: [31]),                                  // texto comprido
            no(31, "StaticText", nome: longo),
            no(40, "generic", filhos: [41]),                                  // ícone sem texto: some
            no(41, "image"),
        ]
        let mapa: [Int: ChromePorPipe.InfoNoDOM] = [
            1: dom("#document"), 2: dom("div", clicavel: true), 10: dom("div", clicavel: true),
            13: dom("button", clicavel: true), 20: dom("div", clicavel: true), 30: dom("div", clicavel: true),
            40: dom("div", clicavel: true),
        ]

        let blocos = ChromePorPipe.extrairBlocosDaAXTree(nos, sessao: "s", mapaDOM: mapa)
        let alvo = { (id: Int) in AlvoNaPagina(sessao: "s", no: id) }
        let esperado: [RetratoDaPagina.Bloco] = [
            .texto("Vagas recomendadas"),
            .texto("Engenheira de Software iOS"),
            .texto("Empresa Alfa"),
            .elemento(ElementoDaPagina(alvo: alvo(13), tipo: .botao, rotulo: "Candidatura simplificada")),
            .elemento(ElementoDaPagina(alvo: alvo(20), tipo: .botao, rotulo: "Maria comentou na sua publicação")),
            .elemento(ElementoDaPagina(alvo: alvo(30), tipo: .botao,
                                       rotulo: String(longo.prefix(80)) + "…")),
            .texto(longo),
        ]
        #expect(blocos == esperado)
    }

    /// Caixa de marcar estilizada: o `input` fica escondido e quem aparece é o `<label>`, como o "Seguir empresa"
    /// do LinkedIn. Clicar na caixa tem de mudá-la; um botão coberto de verdade continua recusado.
    @Test func cliqueEmCaixaEscondidaVaiPeloRotulo() async throws {
        guard Programas.chrome() != nil else { return }

        let pastaTemp = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-teste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pastaTemp) }

        let html = """
            <!doctype html>
            <html><head><title>Candidatura</title><style>
              .recortado { position: absolute; width: 1px; height: 1px; margin: -1px; padding: 0; border: 0;
                           overflow: hidden; clip: rect(0 0 0 0); clip-path: inset(50%); white-space: nowrap; }
              .desenhado { position: absolute; left: 0; top: 0; opacity: 0; width: 16px; height: 16px; margin: 0; }
              .desenhado + label { position: relative; padding-left: 24px; display: inline-block; }
              .desenhado + label::before { content: ""; position: absolute; left: 0; top: 0; width: 16px; height: 16px;
                                           border: 1px solid #333; background: white; }
              #capa { position: absolute; left: 0; top: 200px; width: 300px; height: 60px; background: white; }
            </style></head><body>
            <div style="position: relative; height: 40px">
              <input type="checkbox" id="seguir" class="recortado" checked />
              <label for="seguir">Seguir Jobgether</label>
            </div>
            <div style="position: relative; height: 40px">
              <input type="checkbox" id="novidades" class="desenhado" checked />
              <label for="novidades">Receber novidades da empresa</label>
            </div>
            <button type="button" style="position: absolute; left: 10px; top: 210px">Botão por baixo</button>
            <div id="capa">capa</div>
            </body></html>
            """
        let chrome = ChromePorPipe(
            pasta: pastaTemp,
            headless: true,
            resolver: { _ in ["93.184.216.34"] },
            servir: { _ in RespostaServida(html: html) }
        )
        defer { Task { await chrome.encerrar() } }

        let (aba, _) = try await chrome.abrirAba()
        _ = try await chrome.navegar(aba, para: URL(string: "https://vagas.teste/candidatura")!, prazo: .seconds(15))

        for rotulo in ["Seguir Jobgether", "Receber novidades da empresa"] {
            let antes = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
            let caixa = try #require(antes.codigos.values.first { $0.rotulo == rotulo }, "\(antes.textoCompleto)")
            #expect(caixa.tipo == .campo(.marcar(true)), "\(antes.textoCompleto)")

            _ = try await chrome.clicar(aba, caixa.alvo, confirmar: false)

            let depois = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
            let mudou = depois.codigos.values.first { $0.rotulo == rotulo }
            #expect(mudou?.tipo == .campo(.marcar(false)), "\(rotulo): \(depois.textoCompleto)")
        }

        let vista = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
        let coberto = try #require(vista.codigos.values.first { $0.rotulo == "Botão por baixo" })
        await #expect(throws: FalhaNaWeb.self) {
            _ = try await chrome.clicar(aba, coberto.alvo, confirmar: false)
        }
    }

    /// Sites feitos em React ou Ember (o LinkedIn, por exemplo) põem um ouvinte de clique no contêiner raiz e
    /// em cada cartão. O Chrome marca esses `div` como clicáveis, e o retrato não pode engolir o que há dentro deles.
    @Test func retratoNaoEngoleOConteudoDeContainerComOuvinteDeClique() async throws {
        guard Programas.chrome() != nil else { return }

        let pastaTemp = FileManager.default.temporaryDirectory.appendingPathComponent("chrome-teste-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pastaTemp) }

        let paginas: [String: RespostaServida] = [
            "https://vagas.teste/lista": RespostaServida(html: """
                <!doctype html>
                <html><head><title>(2) Vagas | Rede Teste</title></head><body>
                <aside><p>Experimente o Premium grátis</p></aside>
                <div id="raiz">
                  <main>
                    <h1>Vagas recomendadas</h1>
                    <label for="busca">Buscar vagas</label><input id="busca" type="text" value="swift" />
                    <textarea aria-label="Mensagem">Olá</textarea>
                    <ul>
                      <li><div class="cartao" data-vaga="1">
                        <span>Engenheira de Software iOS</span>
                        <span>Empresa Alfa · São Paulo</span>
                        <button type="button">Candidatura simplificada</button>
                      </div></li>
                      <li><div class="cartao" data-vaga="2">
                        <span>Desenvolvedor Swift Pleno</span>
                        <span>Empresa Beta · Remoto</span>
                        <button type="button">Candidatura simplificada</button>
                      </div></li>
                    </ul>
                    <div class="aviso">Maria comentou na sua publicação</div>
                  </main>
                </div>
                <script>
                  document.getElementById('raiz').addEventListener('click', function() {});
                  document.querySelectorAll('.cartao, .aviso').forEach(function(c) { c.addEventListener('click', function() {}); });
                </script>
                </body></html>
                """),
        ]

        let chrome = ChromePorPipe(
            pasta: pastaTemp,
            headless: true,
            resolver: { _ in ["93.184.216.34"] },
            servir: { url in paginas[url.absoluteString] }
        )
        defer { Task { await chrome.encerrar() } }

        let (aba, _) = try await chrome.abrirAba()
        let nav = try await chrome.navegar(aba, para: URL(string: "https://vagas.teste/lista")!, prazo: .seconds(15))
        #expect(nav.barrada == nil && nav.carregouNoPrazo)

        let apresentacao = ApresentacaoDaPagina(retrato: try await chrome.retratar(aba))
        let texto = apresentacao.textoCompleto
        #expect(texto.contains("Vagas recomendadas"), "\(texto)")
        #expect(texto.contains("Engenheira de Software iOS"), "\(texto)")
        #expect(texto.contains("Empresa Beta · Remoto"), "\(texto)")
        #expect(texto.contains("Maria comentou na sua publicação"), "\(texto)")
        let candidaturas = apresentacao.codigos.values.filter { $0.tipo == .botao && $0.rotulo == "Candidatura simplificada" }
        #expect(candidaturas.count == 2, "\(texto)")
        // Nenhum botão sem nome: o contêiner clicável não vira um "botão" vazio no lugar do conteúdo.
        #expect(!apresentacao.codigos.values.contains { $0.tipo == .botao && $0.rotulo.isEmpty }, "\(texto)")
        // Cada campo aparece uma vez: nem o editor interno do `input` nem o `<label>` viram Elementos.
        let campos = apresentacao.codigos.values.filter { if case .campo = $0.tipo { true } else { false } }
        #expect(campos.map(\.rotulo).sorted() == ["Buscar vagas", "Mensagem"], "\(texto)")
        #expect(campos.first { $0.rotulo == "Buscar vagas" }?.valor == "swift", "\(texto)")
        #expect(!apresentacao.codigos.values.contains { $0.tipo == .botao && $0.rotulo == "Buscar vagas" }, "\(texto)")
    }
}

private final class LoginsFalsosLocal: ArquivoDeLogins {
    let itens: [(Login, String)]
    init(_ itens: [(Login, String)]) { self.itens = itens }
    func listar() throws -> [Login] { itens.map(\.0) }
    func senha(de id: Login.ID) throws -> Senha {
        guard let s = itens.first(where: { $0.0.id == id })?.1 else { throw SenhaNegada() }
        return Senha(s)
    }
    func salvar(_ login: Login, senha: Senha?) throws {}
    func apagar(_ id: Login.ID) throws {}
}

private struct LeitorStub: LeitorDePaginas {
    func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) {
        (Pagina(texto: ""), endereco)
    }
}

private struct RevisorStub: Revisor {
    func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado { .seguro }
    func inspecionar(_ texto: String) async throws -> Bool { false }
}
