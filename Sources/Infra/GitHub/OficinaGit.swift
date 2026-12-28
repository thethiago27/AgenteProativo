import Aplicacao
import Dominio
import Foundation

/// Clona, publica e desfaz. É o único lugar com acesso de escrita ao GitHub.
///
/// O diretório `.git` fica fora da pasta do agente. Assim ele não consegue trocar hooks, remoto ou
/// configuração que depois rodariam aqui, com o token.
public struct OficinaGit: Oficina {
    private let github: ClienteGitHub
    private let raiz: URL
    private let git: String
    private let endereco: @Sendable (Repositorio) -> String

    public init(
        github: ClienteGitHub, raiz: URL, git: String = "/usr/bin/git",
        endereco: @escaping @Sendable (Repositorio) -> String = { "https://github.com/\($0).git" }
    ) {
        self.github = github
        self.raiz = raiz
        self.git = git
        self.endereco = endereco
    }

    public func preparar(_ evento: Evento) async throws -> Bancada {
        let base = if let branch = evento.branchDoAgente { branch } else { try await github.branchPrincipal(de: evento.repositorio) }
        return try await clonar(evento, base: base)
    }

    func clonar(_ evento: Evento, base: String) async throws -> Bancada {
        let codigo = UUID().uuidString.prefix(8).lowercased()
        let raizDaTarefa = raiz.appendingPathComponent(codigo)
        try FileManager.default.createDirectory(at: raizDaTarefa, withIntermediateDirectories: true)
        let bancada = Bancada(
            raiz: raizDaTarefa, pasta: raizDaTarefa.appendingPathComponent("codigo"), base: base,
            branch: evento.branchDoAgente ?? "\(Evento.prefixoDeBranch)\(Self.apelido(evento.titulo))-\(codigo)"
        )
        do {
            try await rodar([
                "clone", "--quiet", "--depth", "50", "--branch", base,
                "--separate-git-dir", Self.controle(bancada), endereco(evento.repositorio), bancada.pasta.path,
            ], comToken: true)
        } catch {
            await descartar(bancada)
            throw error
        }
        return bancada
    }

    public func arquivosAlterados(em bancada: Bancada) async throws -> [String] {
        try await rodar(["add", "--all"], em: bancada)
        return try await rodar(["diff", "--cached", "--name-only", "--no-renames", "-z"], em: bancada)
            .split(separator: "\0").map(String.init)
    }

    public func publicar(_ bancada: Bancada, evento: Evento, resumo: String) async throws -> PullRequest {
        try await enviar(bancada, evento: evento)
        if evento.branchDoAgente != nil, let existente = try await aberto(evento.repositorio, branch: bancada.branch) {
            return existente
        }
        return try await abrir(bancada, evento: evento, resumo: resumo)
    }

    func enviar(_ bancada: Bancada, evento: Evento) async throws {
        try await rodar([
            "-c", "user.name=Agente Proativo", "-c", "user.email=agente-proativo@users.noreply.github.com",
            "commit", "--quiet", "--no-verify", "--message", evento.titulo,
        ], em: bancada)
        // Endereço explícito e sem --force: nunca sobrescreve trabalho de ninguém.
        try await rodar(["push", "--quiet", endereco(evento.repositorio), "HEAD:refs/heads/\(bancada.branch)"], em: bancada, comToken: true)
    }

    public func descartar(_ bancada: Bancada) async { try? FileManager.default.removeItem(at: bancada.raiz) }

    public func desfazer(_ pullRequest: PullRequest, em repositorio: Repositorio) async throws {
        guard pullRequest.branch.hasPrefix(Evento.prefixoDeBranch) else { return }
        let _: PR = try await github.enviar("PATCH", "repos/\(repositorio)/pulls/\(pullRequest.numero)", ["state": "closed"])
        do {
            try await github.apagar("repos/\(repositorio)/git/refs/heads/\(pullRequest.branch)")
        } catch let erro as ErroGitHub where [404, 422].contains(erro.status) {
            // O branch já não existe.
        }
    }

    // MARK: Pull request

    private struct PR: Decodable { let number: Int; let html_url: String }
    private struct NovoPR: Encodable { let title, head, base, body: String; let draft: Bool }

    private func aberto(_ repositorio: Repositorio, branch: String) async throws -> PullRequest? {
        let lista: [PR] = try await github.obter("repos/\(repositorio)/pulls", ["head": "\(repositorio.dono):\(branch)", "state": "open"])
        return lista.first.map { PullRequest(numero: $0.number, url: $0.html_url, branch: branch) }
    }

    private func abrir(_ bancada: Bancada, evento: Evento, resumo: String) async throws -> PullRequest {
        let base = if evento.branchDoAgente == nil { bancada.base } else { try await github.branchPrincipal(de: evento.repositorio) }
        let origem = evento.tipo == .pedido ? "pedido feito no app" : evento.url
        let corpo = "\(resumo)\n\nOrigem: \(origem)\n\nAberto pelo Agente Proativo. Revise antes do merge."
        func criar(rascunho: Bool) async throws -> PR {
            try await github.enviar("POST", "repos/\(evento.repositorio)/pulls", NovoPR(
                title: evento.titulo, head: bancada.branch, base: base, body: corpo, draft: rascunho
            ))
        }
        let pr: PR
        do {
            pr = try await criar(rascunho: true)
        } catch let erro as ErroGitHub where erro.status == 422 {
            // Repositório privado em plano gratuito não aceita rascunho.
            pr = try await criar(rascunho: false)
        }
        return PullRequest(numero: pr.number, url: pr.html_url, branch: bancada.branch)
    }

    // MARK: git

    @discardableResult
    private func rodar(_ argumentos: [String], em bancada: Bancada? = nil, comToken: Bool = false) async throws -> String {
        // Sua configuração global fica de fora: assinatura de commit e gerenciador de senha pediriam interação.
        var ambiente = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "LC_ALL": "C",
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0",
        ]
        if comToken { ambiente.merge(try github.ambienteDoGit()) { $1 } }
        var completos = ["-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false"]
        if let bancada { completos += ["--git-dir", Self.controle(bancada), "--work-tree", bancada.pasta.path] }
        return try await Comando.rodar(git, completos + argumentos, ambiente: ambiente)
    }

    private static func controle(_ bancada: Bancada) -> String { bancada.raiz.appendingPathComponent("controle.git").path }

    static func apelido(_ titulo: String) -> String {
        let limpo = titulo.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let palavras = limpo.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let apelido = palavras.joined(separator: "-").prefix(40).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return apelido.isEmpty ? "tarefa" : apelido
    }
}
