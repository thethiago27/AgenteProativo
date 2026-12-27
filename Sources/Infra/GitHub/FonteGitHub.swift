import Aplicacao
import Dominio
import Foundation

/// Observa CI quebrado, issues novas e dependências vulneráveis.
public struct FonteGitHub: FonteDeEventos {
    private let github: ClienteGitHub
    private let repositorios: [Repositorio]
    private let janela: TimeInterval

    /// `janela` limita o passado, para o primeiro uso não despejar meses de histórico.
    public init(github: ClienteGitHub, repositorios: [Repositorio], janela: TimeInterval = 2 * 86_400) {
        self.github = github
        self.repositorios = repositorios
        self.janela = janela
    }

    public func buscar() async throws -> [Evento] {
        var eventos: [Evento] = []
        var falha: (any Error)?
        // Um repositório com problema não pode calar os outros.
        for repositorio in repositorios {
            do { eventos += try await buscar(repositorio) } catch { falha = error }
        }
        if eventos.isEmpty, let falha { throw falha }
        return eventos
    }

    private func buscar(_ repositorio: Repositorio) async throws -> [Evento] {
        let desde = Date().addingTimeInterval(-janela)
        let principal = try await github.branchPrincipal(de: repositorio)
        return try await execucoes(repositorio, principal: principal, desde: desde)
            + issues(repositorio, desde: desde)
            + vulnerabilidades(repositorio)
    }

    // MARK: CI

    struct Execucoes: Decodable { let workflow_runs: [Execucao] }
    struct Execucao: Decodable {
        struct Origem: Decodable { let full_name: String }
        let id: Int
        let name: String?
        let workflow_id: Int
        let head_branch: String?
        let conclusion: String?
        let created_at: Date
        let html_url: String
        let head_repository: Origem?
    }

    private func execucoes(_ repositorio: Repositorio, principal: String, desde: Date) async throws -> [Evento] {
        let resposta: Execucoes = try await ausenteVazio(Execucoes(workflow_runs: [])) {
            try await github.obter("repos/\(repositorio)/actions/runs", ["status": "completed", "per_page": "50"])
        }
        var eventos: [Evento] = []
        for execucao in Self.falhasAtuais(resposta.workflow_runs, repositorio: repositorio, principal: principal, desde: desde) {
            let branch = execucao.head_branch ?? principal
            let doAgente = branch.hasPrefix(Evento.prefixoDeBranch)
            eventos.append(Evento(
                id: "\(repositorio)/run/\(execucao.id)",
                assunto: "\(repositorio)/ci/\(branch)/\(execucao.workflow_id)",
                repositorio: repositorio, tipo: .ciFalhou,
                titulo: "\(execucao.name ?? "CI") falhou em \(branch)",
                detalhe: await falha(repositorio, execucao: execucao.id), url: execucao.html_url,
                branchDoAgente: doAgente ? branch : nil, autorConfiavel: true
            ))
        }
        return eventos
    }

    /// A execução mais recente de cada workflow e branch. Falha já corrigida por uma execução posterior não conta.
    static func falhasAtuais(_ execucoes: [Execucao], repositorio: Repositorio, principal: String, desde: Date) -> [Execucao] {
        var conferidos: Set<String> = []
        return execucoes.sorted { $0.created_at > $1.created_at }.filter { execucao in
            // Fork pode ter um branch com o mesmo nome. Só vale o que roda código deste repositório.
            guard let branch = execucao.head_branch, execucao.created_at >= desde,
                  execucao.head_repository?.full_name.lowercased() == repositorio.description.lowercased(),
                  branch == principal || branch.hasPrefix(Evento.prefixoDeBranch),
                  conferidos.insert("\(execucao.workflow_id)/\(branch)").inserted
            else { return false }
            return execucao.conclusion == "failure"
        }
    }

    private func falha(_ repositorio: Repositorio, execucao: Int) async -> String {
        struct Etapa: Decodable { let name: String; let conclusion: String? }
        struct Trabalho: Decodable { let id: Int; let name: String; let conclusion: String?; let steps: [Etapa]? }
        struct Trabalhos: Decodable { let jobs: [Trabalho] }

        guard let resposta: Trabalhos = try? await github.obter("repos/\(repositorio)/actions/runs/\(execucao)/jobs"),
              let trabalho = resposta.jobs.first(where: { $0.conclusion == "failure" })
        else { return "Sem detalhes da falha." }
        let etapa = trabalho.steps?.first { $0.conclusion == "failure" }?.name ?? "desconhecida"
        let log = (try? await github.texto("repos/\(repositorio)/actions/jobs/\(trabalho.id)/logs")) ?? "indisponível"
        return "Trabalho: \(trabalho.name)\nEtapa: \(etapa)\nFim do log:\n\(log.suffix(6_000))"
    }

    // MARK: Issues

    private func issues(_ repositorio: Repositorio, desde: Date) async throws -> [Evento] {
        struct Vazio: Decodable {}
        struct Issue: Decodable {
            let id: Int
            let number: Int
            let title: String
            let body: String?
            let html_url: String
            let created_at: Date
            let author_association: String
            let pull_request: Vazio?
        }
        let lista: [Issue] = try await ausenteVazio([]) {
            try await github.obter("repos/\(repositorio)/issues", ["state": "open", "since": desde.formatted(.iso8601), "per_page": "50"])
        }
        return lista.filter { $0.pull_request == nil && $0.created_at >= desde }.map { issue in
            Evento(
                id: "\(repositorio)/issue/\(issue.id)", assunto: "\(repositorio)/issue/\(issue.number)",
                repositorio: repositorio, tipo: .issue, titulo: "#\(issue.number) \(issue.title)",
                detalhe: String((issue.body ?? "Sem descrição.").prefix(6_000)), url: issue.html_url,
                autorConfiavel: ["OWNER", "MEMBER", "COLLABORATOR"].contains(issue.author_association)
            )
        }
    }

    // MARK: Dependências

    private func vulnerabilidades(_ repositorio: Repositorio) async throws -> [Evento] {
        struct Pacote: Decodable { let name: String; let ecosystem: String }
        struct Dependencia: Decodable { let package: Pacote; let manifest_path: String }
        struct Versao: Decodable { let identifier: String }
        struct Falha: Decodable { let severity: String; let vulnerable_version_range: String; let first_patched_version: Versao? }
        struct Alerta: Decodable {
            let number: Int
            let html_url: String
            let dependency: Dependencia
            let security_vulnerability: Falha
        }
        let alertas: [Alerta] = try await ausenteVazio([]) {
            try await github.obter("repos/\(repositorio)/dependabot/alerts", ["state": "open", "severity": "high,critical", "per_page": "30"])
        }
        // Só campos estruturados. O texto do aviso é escrito por terceiros e fica de fora.
        return alertas.compactMap { alerta in
            guard let corrigida = alerta.security_vulnerability.first_patched_version?.identifier else { return nil }
            let pacote = alerta.dependency.package
            return Evento(
                id: "\(repositorio)/alerta/\(alerta.number)",
                assunto: "\(repositorio)/dependencia/\(alerta.dependency.manifest_path)/\(pacote.name)",
                repositorio: repositorio, tipo: .dependenciaVulneravel,
                titulo: "Atualizar \(pacote.name) (\(alerta.security_vulnerability.severity))",
                detalhe: """
                Pacote: \(pacote.name) (\(pacote.ecosystem))
                Arquivo: \(alerta.dependency.manifest_path)
                Versões afetadas: \(alerta.security_vulnerability.vulnerable_version_range)
                Primeira versão corrigida: \(corrigida)
                """,
                url: alerta.html_url, autorConfiavel: true
            )
        }
    }

    /// Recurso desligado no repositório ou fora do alcance do token vira lista vazia.
    private func ausenteVazio<T>(_ vazio: T, _ operacao: () async throws -> T) async throws -> T {
        do { return try await operacao() } catch let erro as ErroGitHub where [403, 404, 410].contains(erro.status) { return vazio }
    }
}
