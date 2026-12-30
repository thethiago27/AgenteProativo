import Aplicacao
import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ErroGitHub: Error, CustomStringConvertible {
    public let status: Int
    public let mensagem: String
    public let esperaAte: Date?
    public let limiteAtingido: Bool

    public init(status: Int, mensagem: String, esperaAte: Date? = nil, limiteAtingido: Bool = false) {
        self.status = status
        self.mensagem = mensagem
        self.esperaAte = esperaAte
        self.limiteAtingido = limiteAtingido
    }

    public var description: String { "GitHub \(status): \(mensagem)" }
}

public struct RespostaCondicionalGitHub: Sendable {
    public let status: Int
    public let etag: String?
    public let dados: Data
    public let linkProxima: String?

    public init(status: Int, etag: String?, dados: Data, linkProxima: String? = nil) {
        self.status = status
        self.etag = etag
        self.dados = dados
        self.linkProxima = linkProxima
    }
}

/// Um repositório para você marcar na aba Conexões.
public struct RepositorioDoGitHub: Identifiable, Hashable, Sendable {
    public let id: Repositorio
    public let privado: Bool
}

public struct ClienteGitHub: Sendable {
    /// Abre a página do GitHub com as permissões de que o agente precisa já marcadas. Falta só escolher os repositórios.
    /// Sem `workflows`, para o GitHub barrar mudança na automação.
    public static let criarToken = URL(string: """
        https://github.com/settings/personal-access-tokens/new?name=Agente+Proativo&description=Corrige+e+abre+PRs+em+rascunho&expires_in=366\
        &contents=write&pull_requests=write&actions=read&issues=read&vulnerability_alerts=read
        """)!

    private let token: @Sendable () throws -> String
    private let transporte: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let anotador: (any Anotador)?
    private let raiz = URL(string: "https://api.github.com")!

    public init(
        token: @escaping @Sendable () throws -> String,
        transporte: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) },
        anotador: (any Anotador)? = nil
    ) {
        self.token = token
        self.transporte = transporte
        self.anotador = anotador
    }

    func obter<T: Decodable>(_ caminho: String, _ consulta: [String: String] = [:]) async throws -> T {
        try Self.decodificador.decode(T.self, from: try await chamar("GET", caminho, consulta))
    }

    func enviar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: some Encodable) async throws -> T {
        try Self.decodificador.decode(T.self, from: try await chamar(metodo, caminho, corpo: try JSONEncoder().encode(corpo)))
    }

    func apagar(_ caminho: String) async throws { _ = try await chamar("DELETE", caminho) }

    func texto(_ caminho: String) async throws -> String { String(decoding: try await chamar("GET", caminho), as: UTF8.self) }

    func dados(_ caminho: String, _ consulta: [String: String] = [:]) async throws -> Data { try await chamar("GET", caminho, consulta) }

    /// Lê até `maximoDeBytes` de um recurso (usado para logs de testes sob demanda sem persistência em disco).
    public func dadosLimitados(_ caminho: String, maximoDeBytes: Int) async throws -> (dados: Data, truncado: Bool) {
        let bruto = try await chamar("GET", caminho)
        if bruto.count > maximoDeBytes {
            return (Data(bruto.prefix(maximoDeBytes)), true)
        }
        return (bruto, false)
    }

    /// Pedido GET condicional com If-None-Match (Req 4.8–4.11). Trata 304 sem lançar erro.
    public func obterCondicional(
        _ caminho: String, _ consulta: [String: String] = [:], etag: String? = nil
    ) async throws -> RespostaCondicionalGitHub {
        var url = raiz.appendingPathComponent(caminho)
        if !consulta.isEmpty {
            url.append(queryItems: consulta.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.httpMethod = "GET"
        pedido.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        pedido.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        pedido.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let etag, !etag.isEmpty {
            pedido.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let inicio = Date()
        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await transporte(pedido)
        } catch {
            if !(error is CancellationError) {
                registrarNaTrilha(metodo: "GET", caminho: caminho, status: nil, http: nil, corpo: nil, inicio: inicio, falhou: true, erro: error)
            }
            throw error
        }
        let http = resposta as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        if status == 304 {
            registrarNaTrilha(metodo: "GET", caminho: caminho, status: 304, http: http, corpo: nil, inicio: inicio, falhou: false, erro: nil)
            return RespostaCondicionalGitHub(
                status: 304,
                etag: http?.value(forHTTPHeaderField: "ETag") ?? etag,
                dados: Data(),
                linkProxima: Self.extrairProxima(http?.value(forHTTPHeaderField: "Link"))
            )
        }
        guard (200..<300).contains(status) else {
            let erro = Self.erro(status: status, dados: dados, http: http)
            registrarNaTrilha(metodo: "GET", caminho: caminho, status: status, http: http, corpo: nil, inicio: inicio, falhou: true, erro: erro)
            throw erro
        }
        registrarNaTrilha(metodo: "GET", caminho: caminho, status: status, http: http, corpo: nil, inicio: inicio, falhou: false, erro: nil)
        return RespostaCondicionalGitHub(
            status: status,
            etag: http?.value(forHTTPHeaderField: "ETag"),
            dados: dados,
            linkProxima: Self.extrairProxima(http?.value(forHTTPHeaderField: "Link"))
        )
    }

    private static func erro(status: Int, dados: Data, http: HTTPURLResponse?) -> ErroGitHub {
        struct Falha: Decodable { let message: String }
        let mensagem = (try? JSONDecoder().decode(Falha.self, from: dados))?.message ?? "sem detalhe"
        let retryAfter = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
        let remaining = http?.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init)
        let reset = http?.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
        let limite = status == 429 || (status == 403 && (remaining == 0 || retryAfter != nil || mensagem.localizedCaseInsensitiveContains("rate limit")))
        let espera: Date? = if let retryAfter {
            Date().addingTimeInterval(max(1, retryAfter))
        } else if limite {
            reset
        } else {
            nil
        }
        return ErroGitHub(status: status, mensagem: mensagem, esperaAte: espera, limiteAtingido: limite)
    }

    private static func extrairProxima(_ link: String?) -> String? {
        guard let link else { return nil }
        for parte in link.split(separator: ",") {
            let pedacos = parte.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pedacos.count >= 2, pedacos.contains("rel=\"next\"") else { continue }
            let url = pedacos[0]
            if url.hasPrefix("<"), url.hasSuffix(">") {
                return String(url.dropFirst().dropLast())
            }
        }
        return nil
    }

    /// De quem é o token.
    public func usuario() async throws -> String {
        struct Resposta: Decodable { let login: String }
        let resposta: Resposta = try await obter("user")
        return resposta.login
    }

    /// Onde você pode gravar, do mexido há menos tempo ao mais antigo. Para em mil, que já não cabem numa lista.
    public func repositorios() async throws -> [RepositorioDoGitHub] {
        struct Item: Decodable {
            struct Permissoes: Decodable { let push: Bool? }
            let full_name: String
            let `private`: Bool
            let archived: Bool?
            let permissions: Permissoes?
        }
        let porPagina = 100
        var lista: [RepositorioDoGitHub] = []
        for pagina in 1...10 {
            let itens: [Item] = try await obter("user/repos", ["per_page": "\(porPagina)", "sort": "pushed", "page": "\(pagina)"])
            lista += itens.filter { $0.archived != true && $0.permissions?.push == true }
                .compactMap { item in Repositorio(item.full_name).map { RepositorioDoGitHub(id: $0, privado: item.private) } }
            if itens.count < porPagina { break }
        }
        return lista
    }

    /// Confere se o token enxerga o repositório.
    public func branchPrincipal(de repositorio: Repositorio) async throws -> String {
        struct Resposta: Decodable { let default_branch: String }
        let resposta: Resposta = try await obter("repos/\(repositorio)")
        return resposta.default_branch
    }

    /// Recursos que o token não lê. A fonte trata como lista vazia, então o diagnóstico precisa avisar.
    public func semAcesso(em repositorio: Repositorio) async -> [String] {
        var faltando: [String] = []
        for (nome, caminho) in [("Actions", "actions/runs"), ("Issues", "issues"), ("Dependabot alerts", "dependabot/alerts")] {
            do { _ = try await texto("repos/\(repositorio)/\(caminho)") } catch { faltando.append(nome) }
        }
        return faltando
    }

    /// Credencial para um único comando git, sem aparecer em argumentos nem em arquivo.
    func ambienteDoGit() throws -> [String: String] {
        let basica = Data("x-access-token:\(try token())".utf8).base64EncodedString()
        return [
            "GIT_CONFIG_COUNT": "1",
            "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
            "GIT_CONFIG_VALUE_0": "AUTHORIZATION: basic \(basica)",
        ]
    }

    private func chamar(_ metodo: String, _ caminho: String, _ consulta: [String: String] = [:], corpo: Data? = nil) async throws -> Data {
        var url = raiz.appendingPathComponent(caminho)
        if !consulta.isEmpty {
            url.append(queryItems: consulta.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        }
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.httpMethod = metodo
        pedido.httpBody = corpo
        pedido.setValue("Bearer \(try token())", forHTTPHeaderField: "Authorization")
        pedido.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        pedido.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")

        let inicio = Date()
        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await transporte(pedido)
        } catch {
            if !(error is CancellationError) {
                registrarNaTrilha(metodo: metodo, caminho: caminho, status: nil, http: nil, corpo: corpo, inicio: inicio, falhou: true, erro: error)
            }
            throw error
        }
        let http = resposta as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Falha: Decodable { let message: String }
            let mensagem = (try? JSONDecoder().decode(Falha.self, from: dados))?.message ?? "sem detalhe"
            let erro = ErroGitHub(status: status, mensagem: mensagem)
            registrarNaTrilha(metodo: metodo, caminho: caminho, status: status, http: http, corpo: corpo, inicio: inicio, falhou: true, erro: erro)
            throw erro
        }
        registrarNaTrilha(metodo: metodo, caminho: caminho, status: status, http: http, corpo: corpo, inicio: inicio, falhou: false, erro: nil)
        return dados
    }

    private func registrarNaTrilha(
        metodo: String, caminho: String, status: Int?, http: HTTPURLResponse?,
        corpo: Data?, inicio: Date, falhou: Bool, erro: (any Error)?
    ) {
        guard let anotador else { return }
        var campos: [String: String] = [
            "metodo": metodo,
            "caminho": caminho,
            "cache": status == 304 ? "sim" : "nao",
        ]
        if let status { campos["status"] = "\(status)" }
        if let restante = http?.value(forHTTPHeaderField: "X-RateLimit-Remaining"), !restante.isEmpty {
            campos["limiteRestante"] = restante
        }
        if let erro { campos["erro"] = "\(erro)" }
        var conteudo: [String: String] = [:]
        if metodo != "GET", anotador.querConteudo, let corpo, !corpo.isEmpty {
            conteudo["pedido"] = String(decoding: corpo, as: UTF8.self)
        }
        let resumoStatus = status.map { "HTTP \($0)" } ?? "falhou"
        anotador.anotar(PassoDaTrilha(
            tipo: .github,
            rastro: ContextoDaTrilha.atual(),
            descricao: "GitHub \(metodo) \(caminho): \(resumoStatus)",
            campos: campos,
            duracao: Date().timeIntervalSince(inicio),
            falhou: falhou,
            conteudo: conteudo
        ))
    }

    private static let decodificador: JSONDecoder = {
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        return decodificador
    }()
}
