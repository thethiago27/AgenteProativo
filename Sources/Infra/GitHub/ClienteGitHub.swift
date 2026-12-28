import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ErroGitHub: Error, CustomStringConvertible {
    public let status: Int
    public let mensagem: String
    public var description: String { "GitHub \(status): \(mensagem)" }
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
    private let raiz = URL(string: "https://api.github.com")!

    public init(
        token: @escaping @Sendable () throws -> String,
        transporte: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) {
        self.token = token
        self.transporte = transporte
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

        let (dados, resposta) = try await transporte(pedido)
        let status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Falha: Decodable { let message: String }
            let mensagem = (try? JSONDecoder().decode(Falha.self, from: dados))?.message ?? "sem detalhe"
            throw ErroGitHub(status: status, mensagem: mensagem)
        }
        return dados
    }

    private static let decodificador: JSONDecoder = {
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        return decodificador
    }()
}
