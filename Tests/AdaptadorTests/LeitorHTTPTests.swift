import CoreText
import Foundation
import Network
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// Um site só deste Mac, que responde byte a byte o que o teste mandar.
private final class SiteLocal: Sendable {
    enum Resposta: Sendable {
        case http(Int, [String: String], Data)
        /// Manda dados até o outro lado desistir, com estes campos no cabeçalho.
        case semFim([String: String])
        case muda
    }

    let porta: UInt16
    private let escuta: NWListener
    private let recebidos = Mutex<[String]>([])
    /// O cabeçalho inteiro de cada pedido, na ordem.
    var pedidos: [String] { recebidos.withLock { $0 } }
    var caminhos: [String] { pedidos.map { String($0.split(separator: " ")[1]) } }

    init(_ site: [String: Resposta]) async throws {
        let parametros = NWParameters.tcp
        parametros.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        escuta = try NWListener(using: parametros)
        let fila = DispatchQueue(label: "site-local")
        let (pronta, sinal) = AsyncStream.makeStream(of: UInt16.self)
        escuta.stateUpdateHandler = { [escuta] in
            if case .ready = $0 { sinal.yield(escuta.port?.rawValue ?? 0) }
            if case .failed = $0 { sinal.finish() }
        }
        let anotar = Mutex<(@Sendable (String) -> Void)?>(nil)
        let guardar: @Sendable (String) -> Void = { pedido in anotar.withLock { $0 }?(pedido) }
        escuta.newConnectionHandler = { conexao in
            conexao.start(queue: fila)
            conexao.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { dados, _, _, _ in
                let pedido = String(decoding: dados ?? Data(), as: UTF8.self)
                guard pedido.contains(" ") else { return conexao.cancel() }
                guardar(pedido)
                switch site[String(pedido.split(separator: " ")[1])] ?? .http(404, [:], Data()) {
                case .http(let status, let campos, let corpo):
                    conexao.send(content: Self.cabecalho(status, campos) + corpo, contentContext: .finalMessage, completion: .contentProcessed { _ in conexao.cancel() })
                case .semFim(let campos):
                    conexao.send(content: Self.cabecalho(200, campos), completion: .idempotent)
                    Self.encher(conexao)
                case .muda: break
                }
            }
        }
        escuta.start(queue: fila)
        var porta: UInt16 = 0
        for await pronta in pronta { porta = pronta; break }
        self.porta = porta
        anotar.withLock { $0 = { [weak self] pedido in self?.recebidos.withLock { $0.append(pedido) } } }
    }

    deinit { escuta.cancel() }

    private static func cabecalho(_ status: Int, _ campos: [String: String]) -> Data {
        Data(("HTTP/1.1 \(status) X\r\n" + campos.map { "\($0): \($1)\r\n" }.joined() + "Connection: close\r\n\r\n").utf8)
    }

    private static func encher(_ conexao: NWConnection) {
        conexao.send(content: Data(repeating: 0x61, count: 65_536), completion: .contentProcessed { erro in if erro == nil { encher(conexao) } })
    }

    func url(_ caminho: String) -> URL { URL(string: "http://127.0.0.1:\(porta)\(caminho)")! }
}

@Suite struct LeitorHTTPTests {
    private static let html = ["Content-Type": "text/html; charset=utf-8"]

    /// Finge que o site local está na internet. O que o `Navegador` confere em cada salto está em `NavegadorTests`.
    private func ler(
        _ site: SiteLocal, _ caminho: String, maximoDeBytes: Int = 5_000_000, prazo: TimeInterval = 10, conferir: @escaping @Sendable (URL) throws -> URL = { $0 }
    ) async throws -> (pagina: Pagina, endereco: URL) {
        try await LeitorHTTP(maximoDeBytes: maximoDeBytes, prazo: prazo, resolver: { _ in ["93.184.215.14"] }).ler(site.url(caminho), conferir: conferir)
    }

    private func falha(_ operacao: () async throws -> Void) async -> String {
        do { try await operacao(); return "não falhou" } catch { return "\(error)" }
    }

    @Test func cadaSaltoEConferidoESegueSemCookies() async throws {
        let site = try await SiteLocal([
            "/a": .http(302, ["Location": "/b?x=1", "Set-Cookie": "id=1; Path=/"], Data()), "/b?x=1": .http(301, ["Location": "c"], Data()),
            "/c": .http(200, Self.html, Data("<title>T</title><p>Olá, <a href='d'>d</a></p>".utf8)),
        ])
        let conferidos = Mutex<[String]>([])
        let (pagina, final) = try await ler(site, "/a") { url in
            conferidos.withLock { $0.append(url.path()) }
            return url
        }
        #expect(pagina.titulo == "T" && pagina.texto == "Olá, [d](\(site.url("/d")))")
        #expect(final == site.url("/c"))
        #expect(conferidos.withLock { $0 } == ["/b", "/c"] && site.caminhos == ["/a", "/b?x=1", "/c"])
        for pedido in site.pedidos.map({ $0.lowercased() }) {
            #expect(pedido.hasPrefix("get ") && pedido.contains("pagereader") && !pedido.contains("cookie:") && !pedido.contains("referer:"))
        }
    }

    @Test func umSaltoRecusadoNaoVaiParaARede() async throws {
        let site = try await SiteLocal(["/a": .http(302, ["Location": "/segredo"], Data()), "/segredo": .http(200, Self.html, Data("x".utf8))])
        await #expect(throws: EnderecoDaWeb.Recusa.self) { try await ler(site, "/a") { try EnderecoDaWeb($0.absoluteString).url } }
        #expect(site.caminhos == ["/a"])
    }

    @Test func umaVoltaSemFimPara() async throws {
        let site = try await SiteLocal(["/a": .http(302, ["Location": "/a"], Data())])
        #expect(await falha { _ = try await ler(site, "/a") } == "O site redirecionou vezes demais.")
        #expect(site.pedidos.count == LeitorHTTP.maximoDeRedirecionamentos + 1)
    }

    /// Um nome público pode apontar para o roteador ou para um serviço deste Mac.
    @Test func umNomeQueLevaARedeLocalNemConecta() async throws {
        let site = try await SiteLocal(["/": .http(200, Self.html, Data("x".utf8))])
        for ips in [["127.0.0.1"], ["93.184.215.14", "192.168.0.1"], ["::1"], ["fe80::1%en0"], ["::ffff:10.0.0.1"], []] {
            await #expect(throws: FalhaNaWeb.self) { try await LeitorHTTP(resolver: { _ in ips }).ler(site.url("/")) { $0 } }
        }
        // Com o DNS do sistema.
        await #expect(throws: FalhaNaWeb.self) { try await LeitorHTTP().ler(URL(string: "http://localhost:\(site.porta)/")!) { $0 } }
        #expect(site.pedidos.isEmpty)
    }

    @Test func tamanhoETempoTemLimite() async throws {
        let site = try await SiteLocal([
            "/declarada": .semFim(["Content-Type": "text/plain", "Content-Length": "900000000"]), "/semfim": .semFim(["Content-Type": "text/plain"]), "/muda": .muda,
            "/cabe": .http(200, ["Content-Type": "text/plain"], Data(repeating: 0x61, count: 1_000_000)),
        ])
        #expect(try await ler(site, "/cabe", maximoDeBytes: 1_000_000).pagina.cortada)
        for caminho in ["/declarada", "/semfim"] {
            let motivo = await falha { _ = try await ler(site, caminho, maximoDeBytes: 1_000_000) }
            #expect(motivo == "A página passa de 1 MB.", "\(caminho)")
        }
        let demora = await ContinuousClock().measure {
            #expect(await falha { _ = try await ler(site, "/muda", prazo: 1) } == "A página demorou demais para responder.")
        }
        #expect(demora < .seconds(8))
        // Desistir no meio não é uma falha da página.
        await #expect(throws: PrazoEsgotado.self) { try await comPrazo(.milliseconds(300)) { _ = try await ler(site, "/muda") } }
    }

    @Test func errosETiposQueNaoSaoTexto() async throws {
        let site = try await SiteLocal([
            "/senha": .http(401, ["WWW-Authenticate": "Basic realm=\"x\""], Data()), "/imagem": .http(200, ["Content-Type": "image/png"], Data([1, 2])),
            "/binario": .http(200, [:], Data([0x61, 0, 0x62])),
        ])
        #expect(await falha { _ = try await ler(site, "/nada") } == "O site respondeu HTTP 404.")
        #expect(await falha { _ = try await ler(site, "/senha") } == "O site respondeu HTTP 401.")
        #expect(await falha { _ = try await ler(site, "/imagem") } == "Não leio este tipo de arquivo: image/png.")
        #expect(await falha { _ = try await ler(site, "/binario") } == "Não leio este tipo de arquivo: desconhecido.")
        #expect(site.pedidos.allSatisfy { !$0.lowercased().contains("authorization:") })
    }

    /// A capa de uma matéria passa pelas mesmas travas da página.
    @Test func umaImagemTemAsMesmasTravasDeUmaPagina() async throws {
        let site = try await SiteLocal([
            "/a": .http(302, ["Location": "/b.png", "Set-Cookie": "id=1; Path=/"], Data()), "/b.png": .http(200, ["Content-Type": "image/png"], Data([1, 0, 2])),
            "/fora": .http(302, ["Location": "http://192.168.0.1/x.png"], Data()), "/semfim": .semFim(["Content-Type": "image/png"]),
        ])
        let leitor = LeitorHTTP(maximoDeBytes: 1_000_000, prazo: 10, resolver: { _ in ["93.184.215.14"] })
        #expect(try await leitor.baixarImagem(site.url("/a")) { $0 } == Data([1, 0, 2]))
        #expect(site.pedidos.allSatisfy { $0.contains("Accept: image/*") && !$0.lowercased().contains("cookie:") && !$0.lowercased().contains("referer:") })
        await #expect(throws: EnderecoDaWeb.Recusa.self) { try await leitor.baixarImagem(site.url("/fora")) { try EnderecoDaWeb($0.absoluteString).url } }
        await #expect(throws: FalhaNaWeb.self) { try await leitor.baixarImagem(site.url("/semfim")) { $0 } }
        await #expect(throws: FalhaNaWeb.self) { try await leitor.baixarImagem(site.url("/nada")) { $0 } }
        let antes = site.pedidos.count
        await #expect(throws: FalhaNaWeb.self) { try await LeitorHTTP(resolver: { _ in ["127.0.0.1"] }).baixarImagem(site.url("/b.png")) { $0 } }
        #expect(site.pedidos.count == antes)
    }

    @Test(arguments: [
        ("text/html; charset=ISO-8859-1", "<p>ação</p>", String.Encoding.isoLatin1, "ação"),
        ("text/html", "<meta charset=\"windows-1252\"><p>ação “x”</p>", .windowsCP1252, "ação “x”"),
        ("text/html", "<p>ação</p>", .windowsCP1252, "ação"), ("text/html; charset=\"utf-8\"", "<p>ação 日本</p>", .utf8, "ação 日本"),
        ("text/plain", "a <b> &amp;", .utf8, "a <b> &amp;"), ("application/json", #"{"a":"<p>"}"#, .utf8, #"{"a":"<p>"}"#),
        ("application/ld+json; charset=utf-8", "{}", .utf8, "{}"), ("", "<!doctype html><html><p>oi</p>", .utf8, "oi"),
    ])
    func leOTextoNaCodificacaoCerta(_ tipo: String, _ corpo: String, _ codificacao: String.Encoding, _ texto: String) throws {
        let dados = try #require(corpo.data(using: codificacao))
        #expect(try LeitorHTTP.converter(dados, tipo: tipo, endereco: URL(string: "https://a.com/")!).texto == texto)
    }

    @Test func leOTextoDeUmPDF() throws {
        let dados = NSMutableData()
        var folha = CGRect(x: 0, y: 0, width: 400, height: 200)
        let contexto = try #require(CGContext(consumer: CGDataConsumer(data: dados)!, mediaBox: &folha, [kCGPDFContextTitle: "Contrato"] as CFDictionary))
        for texto in ["Primeira folha", "Segunda folha"] {
            contexto.beginPDFPage(nil)
            contexto.textPosition = CGPoint(x: 20, y: 100)
            let fonte = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: texto, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): fonte])), contexto)
            contexto.endPDFPage()
        }
        contexto.closePDF()
        let pagina = try LeitorHTTP.converter(dados as Data, tipo: "application/octet-stream", endereco: URL(string: "https://a.com/")!)
        #expect(pagina.titulo == "Contrato" && pagina.texto.contains("Primeira folha") && pagina.texto.contains("Segunda folha"))
        #expect(throws: FalhaNaWeb.self) { try LeitorHTTP.converter(Data("%PDF-1.7 quebrado".utf8), tipo: "application/pdf", endereco: URL(string: "https://a.com/")!) }
    }

    /// Com a internet de verdade: DNS, certificado e um redirecionamento. Rode com `AGENTE_REDE=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AGENTE_REDE"] != nil, "Defina AGENTE_REDE"))
    func abreUmaPaginaDeVerdade() async throws {
        let conferir: @Sendable (URL) throws -> URL = { try EnderecoDaWeb($0.absoluteString).url }
        #expect(try await LeitorHTTP().ler(URL(string: "https://example.com/")!, conferir: conferir).pagina.titulo == "Example Domain")
        let (pagina, final) = try await LeitorHTTP().ler(URL(string: "https://swift.org/blog")!, conferir: conferir)
        #expect(final.host()?.hasSuffix("swift.org") == true && pagina.texto.contains("](https://"))
        await #expect(throws: FalhaNaWeb.self) { try await LeitorHTTP().ler(URL(string: "https://expired.badssl.com/")!, conferir: conferir) }
    }

    // MARK: Acompanhamento de páginas

    /// Um corte no meio da página pareceria um item novo, um trecho apagado ou um preço que sumiu.
    @Test func acompanhamentoLeAPaginaInteira() async throws {
        let enchimento = String(repeating: "<p>Mais uma linha da página, com texto comum.</p>", count: 1_500)
        let itens = (0..<1_200).map { "<item><guid>https://exemplo.org/noticias/item-\($0)</guid></item>" }.joined()
        let site = try await SiteLocal([
            "/loja": .http(200, Self.html, Data("<title>Loja</title>\(enchimento)<p>Mac Mini M4 por R$ 4.990,00</p>".utf8)),
            "/guia": .http(200, Self.html, Data("<h1>Guia</h1>\(enchimento)<h2>Uso</h2><p>Rode o app.</p>".utf8)),
            "/feed": .http(200, ["Content-Type": "application/rss+xml"], Data("<rss><channel>\(itens)</channel></rss>".utf8)),
            "/enorme": .http(200, Self.html, Data("<h2>Uso</h2><p>Rode o app.</p>\(String(repeating: enchimento, count: 25))".utf8)),
        ])
        // O navegador do assistente continua cortando: o texto dele vai para o Claude.
        #expect(try await ler(site, "/loja").pagina.cortada)

        let http = LeitorHTTP(maximoDeTexto: LeitorDePaginasWeb.maximoDeTexto, resolver: { _ in ["93.184.215.14"] })
        let texto = try await http.ler(site.url("/loja")) { $0 }.pagina
        #expect(!texto.cortada && LeitorDePaginasWeb.extrairPreco(de: texto.texto, produto: "Mac Mini M4", variante: nil, moeda: "BRL") == 499_000)
        let guia = try await http.ler(site.url("/guia")) { $0 }.pagina
        #expect(LeitorDePaginasWeb.extrairTrecho(de: guia.texto, titulo: "Uso")?.count == 1)
        let feed = try await http.ler(site.url("/feed")) { $0 }.pagina
        #expect(LeitorDePaginasWeb.extrairFeed(de: feed.texto)?.count == 1_200)
        #expect(try await http.ler(site.url("/enorme")) { $0 }.pagina.cortada)
    }

    /// Req 8.4: sem internet, o acompanhamento espera sem contar erro. Um site que não existe conta.
    @Test func semInternetNaoEErroDaPagina() async throws {
        func erro(conectado: Bool) async -> ErroDeFonteDeAcompanhamento? {
            let leitor = LeitorDePaginasWeb(leitorHTTP: LeitorHTTP(resolver: { _ in [] }, conectado: { conectado }))
            do {
                _ = try await leitor.lerPagina(url: "https://exemplo.org/", titulo: "Uso")
                return nil
            } catch { return error as? ErroDeFonteDeAcompanhamento }
        }
        #expect(await erro(conectado: false) == .semInternet("Sem conexão com a internet."))
        #expect(await { if case .erroPassageiro = await erro(conectado: true) { true } else { false } }())
    }
}
