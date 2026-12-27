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

public struct ClienteGitHub: Sendable {
    private let token: @Sendable () throws -> String
    private let raiz = URL(string: "https://api.github.com")!

    public init(token: @escaping @Sendable () throws -> String) { self.token = token }

    func obter<T: Decodable>(_ caminho: String, _ consulta: [String: String] = [:]) async throws -> T {
        try Self.decodificador.decode(T.self, from: try await chamar("GET", caminho, consulta))
    }

    func enviar<T: Decodable>(_ metodo: String, _ caminho: String, _ corpo: some Encodable) async throws -> T {
        try Self.decodificador.decode(T.self, from: try await chamar(metodo, caminho, corpo: try JSONEncoder().encode(corpo)))
    }

    func apagar(_ caminho: String) async throws { _ = try await chamar("DELETE", caminho) }

    func texto(_ caminho: String) async throws -> String { String(decoding: try await chamar("GET", caminho), as: UTF8.self) }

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

        let (dados, resposta) = try await URLSession.shared.data(for: pedido)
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
