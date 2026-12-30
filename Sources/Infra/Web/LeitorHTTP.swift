import Aplicacao
import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Network)
import Network
#endif
#if canImport(PDFKit)
import PDFKit
#endif

/// Baixa uma página e a devolve em texto. Sem cookies, sem login, sem cache e sem rodar nada do que ela traz.
public struct LeitorHTTP: LeitorDeCapas {
    static let maximoDeRedirecionamentos = 5

    private let maximoDeBytes: Int
    /// Quantas letras da página valem. O que passar disso é cortado.
    private let maximoDeTexto: Int
    private let prazo: TimeInterval
    /// Os IPs de um nome.
    private let resolver: @Sendable (String) async -> [String]
    /// O Mac tem alguma rede. Sem ela, nenhum nome tem IP, e isso não diz nada sobre o site.
    private let conectado: @Sendable () async -> Bool
    private let anotador: (any Anotador)?

    public init(maximoDeBytes: Int = 5_000_000, maximoDeTexto: Int = Pagina.maximo, prazo: TimeInterval = 20, anotador: (any Anotador)? = nil) {
        self.init(maximoDeBytes: maximoDeBytes, maximoDeTexto: maximoDeTexto, prazo: prazo, resolver: Self.ips, anotador: anotador)
    }

    init(
        maximoDeBytes: Int = 5_000_000, maximoDeTexto: Int = Pagina.maximo, prazo: TimeInterval = 20,
        resolver: @escaping @Sendable (String) async -> [String], conectado: @escaping @Sendable () async -> Bool = Self.temRede,
        anotador: (any Anotador)? = nil
    ) {
        self.maximoDeBytes = maximoDeBytes
        self.maximoDeTexto = maximoDeTexto
        self.prazo = prazo
        self.resolver = resolver
        self.conectado = conectado
        self.anotador = anotador
    }

    public func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) {
        let aceita = "text/html, application/xhtml+xml, application/pdf;q=0.9, text/*;q=0.9, application/json;q=0.9, */*;q=0.1"
        let (dados, tipo, final) = try await buscar(endereco, aceita: aceita, conferir: conferir)
        return (try Self.converter(dados, tipo: tipo, endereco: final, maximo: maximoDeTexto), final)
    }

    public func baixarImagem(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> Data {
        try await buscar(endereco, aceita: "image/*", conferir: conferir).dados
    }

    private func buscar(
        _ endereco: URL, aceita: String, conferir: @Sendable (URL) throws -> URL
    ) async throws -> (dados: Data, tipo: String, endereco: URL) {
        // Uma sessão por leitura: nada de uma página chega à seguinte.
        let configuracao = URLSessionConfiguration.ephemeral
        configuracao.httpShouldSetCookies = false
        configuracao.httpCookieAcceptPolicy = .never
        configuracao.httpCookieStorage = nil
        configuracao.urlCredentialStorage = nil
        configuracao.urlCache = nil
        configuracao.timeoutIntervalForRequest = prazo
        configuracao.timeoutIntervalForResource = prazo
        let sessao = URLSession(configuration: configuracao, delegate: SemSeguir(), delegateQueue: nil)
        defer { sessao.invalidateAndCancel() }

        let inicio = Date()
        var atual = endereco
        var redirecionamentos = 0
        var ultimoStatus: Int?
        func registrar(status: Int?, tipo: String?, bytes: Int?, falhou: Bool, erro: (any Error)?) {
            guard let anotador else { return }
            var campos: [String: String] = [
                "endereco": endereco.absoluteString,
                "final": atual.absoluteString,
                "redirecionamentos": "\(redirecionamentos)",
            ]
            if let status { campos["status"] = "\(status)" }
            if let tipo, !tipo.isEmpty { campos["contentType"] = tipo }
            if let bytes { campos["bytes"] = "\(bytes)" }
            if let erro { campos["erro"] = "\(erro)" }
            let resumo = status.map { "HTTP \($0)" } ?? (falhou ? "falhou" : "ok")
            anotador.anotar(PassoDaTrilha(
                tipo: .pagina,
                rastro: ContextoDaTrilha.atual(),
                descricao: "Página \(atual.host() ?? atual.absoluteString): \(resumo)",
                campos: campos,
                duracao: Date().timeIntervalSince(inicio),
                falhou: falhou
            ))
        }
        do {
            for _ in 0...Self.maximoDeRedirecionamentos {
                try await conferirRede(atual)
                let (dados, resposta) = try await baixar(atual, aceita: aceita, por: sessao)
                ultimoStatus = resposta.statusCode
                guard (300..<400).contains(resposta.statusCode), let destino = resposta.value(forHTTPHeaderField: "Location") else {
                    guard (200..<300).contains(resposta.statusCode) else {
                        let falha = FalhaNaWeb("O site respondeu HTTP \(resposta.statusCode).")
                        registrar(status: resposta.statusCode, tipo: resposta.value(forHTTPHeaderField: "Content-Type"), bytes: 0, falhou: true, erro: falha)
                        throw falha
                    }
                    let tipo = resposta.value(forHTTPHeaderField: "Content-Type") ?? ""
                    registrar(status: resposta.statusCode, tipo: tipo, bytes: dados.count, falhou: false, erro: nil)
                    return (dados, tipo, atual)
                }
                guard let proximo = URL(string: destino, relativeTo: atual)?.absoluteURL else {
                    throw FalhaNaWeb("O site mandou para um endereço que não entendi.")
                }
                redirecionamentos += 1
                atual = try conferir(proximo)
            }
            throw FalhaNaWeb("O site redirecionou vezes demais.")
        } catch let erro as FalhaNaWeb {
            if ultimoStatus == nil || !((400..<600).contains(ultimoStatus!)) {
                registrar(status: ultimoStatus, tipo: nil, bytes: nil, falhou: true, erro: erro)
            }
            throw erro
        } catch {
            if !(error is CancellationError) {
                registrar(status: ultimoStatus, tipo: nil, bytes: nil, falhou: true, erro: error)
            }
            throw error
        }
    }

    /// Um nome público pode apontar para o seu roteador. O nome ainda poderia mudar de IP entre esta consulta e o pedido:
    /// sem cookies nem login, e com o que chega tratado como dado, o que sobra é pequeno.
    private func conferirRede(_ url: URL) async throws {
        guard let host = url.host() else { throw FalhaNaWeb("Não entendi o endereço.") }
        let ips = await resolver(host)
        guard !ips.isEmpty else {
            throw await conectado() ? FalhaNaWeb("Não achei o site \(host).") : FalhaNaWeb("Sem conexão com a internet.", semInternet: true)
        }
        guard !ips.contains(where: EnderecoDaWeb.redeLocal) else {
            throw FalhaNaWeb("\(host) aponta para a rede local ou para este Mac. Só abro páginas da internet.")
        }
    }

    private func baixar(_ url: URL, aceita: String, por sessao: URLSession) async throws -> (Data, HTTPURLResponse) {
        var pedido = URLRequest(url: url)
        // Diz que é um programa, sem dizer qual: o site não precisa saber o que você usa.
        pedido.setValue("Mozilla/5.0 (compatible; PageReader/1.0)", forHTTPHeaderField: "User-Agent")
        pedido.setValue(aceita, forHTTPHeaderField: "Accept")
        do {
            let (bytes, resposta) = try await sessao.bytes(for: pedido)
            defer { bytes.task.cancel() }
            guard let resposta = resposta as? HTTPURLResponse else { throw FalhaNaWeb("Resposta fora do comum.") }
            // O corpo de um erro ou de um redirecionamento não interessa.
            guard (200..<300).contains(resposta.statusCode) else { return (Data(), resposta) }
            let grande = FalhaNaWeb("A página passa de \(maximoDeBytes / 1_000_000) MB.")
            guard resposta.expectedContentLength <= Int64(maximoDeBytes) else { throw grande }
            var dados = Data()
            for try await byte in bytes {
                dados.append(byte)
                if dados.count > maximoDeBytes { throw grande }
            }
            return (dados, resposta)
        } catch let erro as URLError {
            // Quem pediu desistiu: não é uma falha da página.
            if erro.code == .cancelled { throw CancellationError() }
            throw FalhaNaWeb(
                erro.code == .timedOut ? "A página demorou demais para responder." : "Não consegui abrir: \(erro.localizedDescription)",
                semInternet: [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff].contains(erro.code)
            )
        }
    }

    // MARK: Conteúdo

    static func converter(_ dados: Data, tipo: String, endereco: URL, maximo: Int = Pagina.maximo) throws -> Pagina {
        let partes = tipo.lowercased().split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let formato = partes.first ?? ""
        if formato == "application/pdf" || dados.starts(with: Data("%PDF-".utf8)) { return try pdf(dados, maximo: maximo) }
        let declarado = partes.dropFirst().first { $0.hasPrefix("charset=") }.map { $0.dropFirst(8).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")) }
        let html = ["text/html", "application/xhtml+xml"].contains(formato)
        let texto = html || formato.isEmpty || formato.hasPrefix("text/")
            || ["application/json", "application/xml", "application/javascript", "application/yaml"].contains(formato)
            || formato.hasSuffix("+json") || formato.hasSuffix("+xml")
        // Sem o tipo, só é texto se não tiver um byte zero.
        guard texto, !formato.isEmpty || !dados.contains(0) else { throw FalhaNaWeb("Não leio este tipo de arquivo: \(formato.isEmpty ? "desconhecido" : formato).") }
        let conteudo = decodificar(dados, declarado: declarado ?? (html ? charsetDoHTML(dados) : nil))
        let parece = formato.isEmpty && conteudo.prefix(500).lowercased().contains("<html")
        return html || parece ? Pagina(html: conteudo, endereco: endereco, maximo: maximo) : Pagina(texto: conteudo, maximo: maximo)
    }

    /// Procura `<meta charset>` no começo, como o navegador.
    private static func charsetDoHTML(_ dados: Data) -> String? {
        String(decoding: dados.prefix(2_048), as: UTF8.self).firstMatch(of: /(?i)<meta[^>]+charset\s*=\s*["']?([A-Za-z0-9_:-]+)/).map { String($0.1) }
    }

    private static func decodificar(_ dados: Data, declarado: String?) -> String {
        #if canImport(Darwin)
        if let declarado, !["utf-8", "utf8"].contains(declarado.lowercased()) {
            let codigo = CFStringConvertIANACharSetNameToEncoding(declarado as CFString)
            if codigo != kCFStringEncodingInvalidId,
               let texto = String(data: dados, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(codigo))) { return texto }
        }
        #endif
        // Sem declarar, uma página antiga em português costuma ser Windows-1252.
        return String(data: dados, encoding: .utf8) ?? String(data: dados, encoding: .windowsCP1252) ?? String(decoding: dados, as: UTF8.self)
    }

    private static func pdf(_ dados: Data, maximo: Int) throws -> Pagina {
        #if canImport(PDFKit)
        guard let documento = PDFDocument(data: dados) else { throw FalhaNaWeb("O PDF está danificado.") }
        guard !documento.isLocked else { throw FalhaNaWeb("O PDF pede senha.") }
        var texto = ""
        for numero in 0..<documento.pageCount where texto.count <= maximo { texto += (documento.page(at: numero)?.string ?? "") + "\n\n" }
        let titulo = documento.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
        return Pagina(titulo: titulo, texto: texto, maximo: maximo)
        #else
        throw FalhaNaWeb("Não leio PDF neste sistema.")
        #endif
    }

    // MARK: Rede

    @Sendable private static func temRede() async -> Bool {
        #if canImport(Network)
        for await caminho in NWPathMonitor() { return caminho.status == .satisfied }
        #endif
        return true
    }

    private static func ips(_ host: String) async -> [String] {
        await withCheckedContinuation { continuacao in
            // `getaddrinfo` prende a thread enquanto espera.
            DispatchQueue.global(qos: .userInitiated).async {
                var pedido = addrinfo()
                pedido.ai_socktype = SOCK_STREAM
                var lista: UnsafeMutablePointer<addrinfo>?
                defer { if let lista { freeaddrinfo(lista) } }
                guard getaddrinfo(host, nil, &pedido, &lista) == 0 else { return continuacao.resume(returning: []) }
                var ips: [String] = []
                var atual = lista
                while let item = atual {
                    var texto = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(item.pointee.ai_addr, item.pointee.ai_addrlen, &texto, socklen_t(texto.count), nil, 0, NI_NUMERICHOST) == 0 {
                        ips.append(String(decoding: texto.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self))
                    }
                    atual = item.pointee.ai_next
                }
                continuacao.resume(returning: ips)
            }
        }
    }
}

/// Devolve cada redirecionamento a quem pediu, que confere o destino, e não responde a pedidos de senha.
private final class SemSeguir: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let certificado = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(certificado ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }
}
