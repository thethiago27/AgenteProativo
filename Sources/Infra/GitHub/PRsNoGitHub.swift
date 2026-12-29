import Dominio
import Foundation

/// Confere o estado dos PRs do Agente e os PRs esperando a sua revisão no GitHub.
public struct PRsNoGitHub: Sendable {
    private let github: ClienteGitHub

    public init(github: ClienteGitHub) { self.github = github }

    /// Lê `repos/{r}/pulls/{n}` para cada PR do Agente. Um 403, 404 ou 410 pula aquele PR sem derrubar os outros.
    public func estados(_ prs: [PullRequestDoAgente]) async throws -> [EstadoDoPR] {
        var lista: [EstadoDoPR] = []
        var falha: (any Error)?
        for pr in prs {
            do {
                let dados = try await github.dados("repos/\(pr.repositorio)/pulls/\(pr.numero)")
                lista.append(try Self.estado(de: dados, para: pr))
            } catch let erro as ErroGitHub where [403, 404, 410].contains(erro.status) {
                continue
            } catch {
                falha = error
            }
        }
        if lista.isEmpty, let falha { throw falha }
        return lista
    }

    /// Lê `user` uma vez por conferência e busca PRs abertos em que o login está em `requested_reviewers`.
    /// Um 403, 404 ou 410 num repositório vira lista vazia.
    public func revisoesPedidas(em repositorios: [Repositorio]) async throws -> [PRPedido] {
        guard !repositorios.isEmpty else { return [] }
        let login = try await github.usuario()
        var lista: [PRPedido] = []
        var falha: (any Error)?
        for repositorio in repositorios {
            do {
                let dados = try await github.dados("repos/\(repositorio)/pulls", ["state": "open", "per_page": "50"])
                lista += try Self.revisoes(de: dados, em: repositorio, para: login)
            } catch let erro as ErroGitHub where [403, 404, 410].contains(erro.status) {
                continue
            } catch {
                falha = error
            }
        }
        if lista.isEmpty, let falha { throw falha }
        return lista
    }

    // MARK: Tradução pura do JSON

    private static let decodificador: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static func estado(de dados: Data, para pr: PullRequestDoAgente) throws -> EstadoDoPR {
        struct Head: Decodable { let ref: String? }
        struct Resposta: Decodable {
            let state: String
            let merged_at: Date?
            let html_url: String?
            let draft: Bool?
            let head: Head?
        }
        let resposta = try decodificador.decode(Resposta.self, from: dados)
        let situacao: EstadoDoPR.Situacao = if resposta.merged_at != nil {
            .aceito
        } else if resposta.state.lowercased() == "closed" {
            .fechado
        } else {
            .aberto
        }
        return EstadoDoPR(
            registro: pr.registro,
            repositorio: pr.repositorio,
            numero: pr.numero,
            titulo: pr.titulo,
            url: resposta.html_url ?? pr.url,
            criadoEm: pr.criadoEm,
            situacao: situacao,
            branch: resposta.head?.ref ?? "",
            rascunho: resposta.draft ?? true
        )
    }

    static func revisoes(de dados: Data, em repositorio: Repositorio, para login: String) throws -> [PRPedido] {
        struct Usuario: Decodable { let login: String }
        struct Item: Decodable {
            let number: Int
            let title: String
            let html_url: String
            let created_at: Date
            let user: Usuario?
            let requested_reviewers: [Usuario]?
        }
        let itens = try decodificador.decode([Item].self, from: dados)
        return itens.compactMap { item in
            guard item.requested_reviewers?.contains(where: { $0.login.caseInsensitiveCompare(login) == .orderedSame }) == true else {
                return nil
            }
            return PRPedido(
                repositorio: repositorio,
                numero: item.number,
                titulo: item.title,
                url: item.html_url,
                autor: item.user?.login ?? "",
                criadoEm: item.created_at
            )
        }
    }
}
