import Aplicacao
import Dominio
import Foundation

/// Lê um PR do GitHub via pedidos condicionais (ETag em memória), sem baixar logs nem diff e descartando corpos de comentários e revisões (Req 4).
public struct LeitorDePR: Sendable {
    public static let formato = "application/vnd.github+json"
    public static let maximoDePaginas = 10

    private let github: ClienteGitHub

    public init(github: ClienteGitHub) {
        self.github = github
    }

    public func contaAtual() async throws -> String {
        do {
            return try await github.usuario()
        } catch let erro as ErroGitHub {
            throw mapearErro(erro, contexto: "identificar a conta do GitHub")
        } catch let erro as URLError where Self.ehOffline(erro) {
            throw ErroDeFonteDeAcompanhamento.semInternet("Sem conexão com a internet.")
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("\(error)")
        }
    }

    public func ler(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        let conta = try await contaAtual()
        var pedidos = 1
        var respostas304 = 0

        func consultar(_ caminho: String, _ consulta: [String: String] = [:]) async throws -> (Data, String?) {
            let guardado = cache.obter(conta: conta, url: caminho, parametros: consulta, formato: Self.formato)
            pedidos += 1
            let resp: RespostaCondicionalGitHub
            do {
                resp = try await github.obterCondicional(caminho, consulta, etag: guardado?.etag)
            } catch let erro as ErroGitHub {
                throw erro
            } catch let erro as URLError where Self.ehOffline(erro) {
                throw ErroDeFonteDeAcompanhamento.semInternet("Sem conexão com a internet.")
            }
            if resp.status == 304, let guardado {
                respostas304 += 1
                return (guardado.dados, guardado.linkProxima)
            }
            if let etag = resp.etag {
                cache.guardar(
                    EntradaDeCacheHTTP(etag: etag, dados: resp.dados, status: resp.status, linkProxima: resp.linkProxima),
                    conta: conta, url: caminho, parametros: consulta, formato: Self.formato
                )
            }
            return (resp.dados, resp.linkProxima)
        }

        // 1. PR
        let caminhoPR = "repos/\(repo)/pulls/\(numero)"
        let prDTO: PRDTO
        do {
            let (dadosPR, _) = try await consultar(caminhoPR)
            prDTO = try Self.decodificador.decode(PRDTO.self, from: dadosPR)
        } catch let erro as ErroGitHub {
            throw mapearErro(erro, contexto: "ler o PR \(repo)#\(numero)", permissao: "Pull requests (read)")
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("Não consegui decodificar o PR \(repo)#\(numero): \(error)")
        }

        let situacao: SituacaoDoPR
        switch prDTO.state.lowercased() {
        case "open": situacao = .aberto
        case "closed": situacao = prDTO.merged == true ? .integrado : .fechado
        default:
            return ResultadoDaFonte(
                leitura: Acompanhamento.Leitura(
                    conta: conta,
                    facetas: [
                        .pr: .incompleta(motivo: "Estado do PR desconhecido: \(prDTO.state)"),
                        .checks: .incompleta(motivo: "PR sem estado interpretável"),
                        .revisoes: .incompleta(motivo: "PR sem estado interpretável"),
                        .comentarios: .incompleta(motivo: "PR sem estado interpretável"),
                    ],
                    campos: .pr(FatosDoPR(
                        repo: repo, numero: numero, commit: prDTO.head.sha, autor: prDTO.user.login,
                        situacao: .aberto, rascunho: prDTO.draft ?? false, conflito: nil, atrasado: false,
                        workflowAtivo: false, tentativas: [], interacoes: []
                    ))
                ),
                pedidos: pedidos, respostas304: respostas304
            )
        }

        let mergeableState = prDTO.mergeable_state?.lowercased()
        let conflito: Bool?
        if prDTO.mergeable == nil || mergeableState == "unknown" {
            conflito = nil
        } else if prDTO.mergeable == false || mergeableState == "dirty" {
            conflito = true
        } else {
            conflito = false
        }
        let atrasado = mergeableState == "behind"
        let sha = prDTO.head.sha

        var estadoChecks: EstadoDaFaceta = .completa
        var workflowAtivo = false
        var tentativas: [TentativaDoPR] = []

        // 2. Workflows e Runs + Jobs do commit atual (sem baixar logs nem diff).
        do {
            var workflowsPorID: [Int: String] = [:]
            var temAtivo = false
            for pagina in 1...Self.maximoDePaginas {
                let (dados, proxima) = try await consultar("repos/\(repo)/actions/workflows", ["per_page": "100", "page": "\(pagina)"])
                let resp = try Self.decodificador.decode(WorkflowsDTO.self, from: dados)
                for wf in resp.workflows {
                    workflowsPorID[wf.id] = wf.path.isEmpty ? wf.name : wf.path
                    if wf.state.lowercased() == "active" { temAtivo = true }
                }
                if proxima == nil && resp.workflows.count < 100 { break }
                if pagina == Self.maximoDePaginas && proxima != nil {
                    estadoChecks = .incompleta(motivo: "Workflows passaram de \(Self.maximoDePaginas) páginas.")
                }
            }
            workflowAtivo = temAtivo

            if estadoChecks == .completa {
                var runs: [RunDTO] = []
                for pagina in 1...Self.maximoDePaginas {
                    let (dados, proxima) = try await consultar(
                        "repos/\(repo)/actions/runs",
                        ["head_sha": sha, "per_page": "100", "page": "\(pagina)"]
                    )
                    let resp = try Self.decodificador.decode(RunsDTO.self, from: dados)
                    runs.append(contentsOf: resp.workflow_runs.filter { $0.head_sha == sha })
                    if proxima == nil && resp.workflow_runs.count < 100 { break }
                    if pagina == Self.maximoDePaginas && proxima != nil {
                        estadoChecks = .incompleta(motivo: "Execuções do Actions passaram de \(Self.maximoDePaginas) páginas.")
                    }
                }

                if estadoChecks == .completa {
                    outer: for run in runs {
                        let arquivo = workflowsPorID[run.workflow_id] ?? run.path ?? run.name ?? "workflow-\(run.workflow_id)"
                        let evento = run.event ?? "unknown"
                        let numTentativa = run.run_attempt ?? 1

                        for pagina in 1...Self.maximoDePaginas {
                            let (dados, proxima) = try await consultar(
                                "repos/\(repo)/actions/runs/\(run.id)/jobs",
                                ["per_page": "100", "page": "\(pagina)"]
                            )
                            let resp = try Self.decodificador.decode(JobsDTO.self, from: dados)
                            for job in resp.jobs {
                                guard let estado = Self.mapearEstadoDoCheck(status: job.status, conclusion: job.conclusion) else {
                                    estadoChecks = .incompleta(motivo: "Estado de check desconhecido (\(job.status)/\(job.conclusion ?? "nil")).")
                                    break outer
                                }
                                let trabalho = Trabalho(arquivo: arquivo, evento: evento, nome: job.name)
                                tentativas.append(TentativaDoPR(
                                    commit: run.head_sha, execucao: run.id, tentativa: numTentativa,
                                    check: CheckDoPR(trabalho: trabalho, estado: estado)
                                ))
                            }
                            if proxima == nil && resp.jobs.count < 100 { break }
                            if pagina == Self.maximoDePaginas && proxima != nil {
                                estadoChecks = .incompleta(motivo: "Trabalhos do Actions passaram de \(Self.maximoDePaginas) páginas.")
                                break outer
                            }
                        }
                    }
                }
            }
        } catch let erro as ErroGitHub where erro.limiteAtingido || erro.status == 401 {
            throw mapearErro(erro, contexto: "ler checks do Actions")
        } catch let erro as ErroGitHub where erro.status == 403 {
            estadoChecks = .incompleta(motivo: "Falta permissão do token: Actions (read).")
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            estadoChecks = .incompleta(motivo: "\(error)")
        }

        // 3. Revisões (retendo só id, autor, tipo, data, estado e possuiTexto — descartando corpo).
        var estadoRevisoes: EstadoDaFaceta = .completa
        var interacoes: [InteracaoDoPR] = []
        do {
            for pagina in 1...Self.maximoDePaginas {
                let (dados, proxima) = try await consultar("repos/\(repo)/pulls/\(numero)/reviews", ["per_page": "100", "page": "\(pagina)"])
                let lista = try Self.decodificador.decode([ReviewDTO].self, from: dados)
                for rev in lista {
                    guard let decisao = Self.mapearDecisao(rev.state) else {
                        if rev.state.uppercased() == "PENDING" { continue }
                        estadoRevisoes = .incompleta(motivo: "Estado de revisão desconhecido: \(rev.state)")
                        break
                    }
                    let possuiTexto = !(rev.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                    interacoes.append(InteracaoDoPR(
                        id: rev.id,
                        autor: rev.user?.login ?? "unknown",
                        robo: (rev.user?.type?.lowercased() == "bot") || (rev.user?.login.hasSuffix("[bot]") == true),
                        data: rev.submitted_at ?? .distantPast,
                        decisao: decisao,
                        possuiTexto: possuiTexto
                    ))
                }
                if estadoRevisoes != .completa { break }
                if proxima == nil && lista.count < 100 { break }
                if pagina == Self.maximoDePaginas && proxima != nil {
                    estadoRevisoes = .incompleta(motivo: "Revisões passaram de \(Self.maximoDePaginas) páginas.")
                }
            }
        } catch let erro as ErroGitHub where erro.limiteAtingido || erro.status == 401 {
            throw mapearErro(erro, contexto: "ler revisões")
        } catch let erro as ErroGitHub where erro.status == 403 {
            estadoRevisoes = .incompleta(motivo: "Falta permissão do token: Pull requests (read).")
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            estadoRevisoes = .incompleta(motivo: "\(error)")
        }

        // 4. Comentários (issue comments + review comments, sem guardar o corpo).
        var estadoComentarios: EstadoDaFaceta = .completa
        do {
            for caminho in ["repos/\(repo)/issues/\(numero)/comments", "repos/\(repo)/pulls/\(numero)/comments"] {
                for pagina in 1...Self.maximoDePaginas {
                    let (dados, proxima) = try await consultar(caminho, ["per_page": "100", "page": "\(pagina)"])
                    let lista = try Self.decodificador.decode([CommentDTO].self, from: dados)
                    for com in lista {
                        let possuiTexto = !(com.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                        interacoes.append(InteracaoDoPR(
                            id: com.id,
                            autor: com.user?.login ?? "unknown",
                            robo: (com.user?.type?.lowercased() == "bot") || (com.user?.login.hasSuffix("[bot]") == true),
                            data: com.created_at,
                            decisao: nil,
                            possuiTexto: possuiTexto
                        ))
                    }
                    if proxima == nil && lista.count < 100 { break }
                    if pagina == Self.maximoDePaginas && proxima != nil {
                        estadoComentarios = .incompleta(motivo: "Comentários passaram de \(Self.maximoDePaginas) páginas.")
                        break
                    }
                }
                if estadoComentarios != .completa { break }
            }
        } catch let erro as ErroGitHub where erro.limiteAtingido || erro.status == 401 {
            throw mapearErro(erro, contexto: "ler comentários")
        } catch let erro as ErroGitHub where erro.status == 403 {
            estadoComentarios = .incompleta(motivo: "Falta permissão do token: Issues/Pull requests (read).")
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            estadoComentarios = .incompleta(motivo: "\(error)")
        }

        // 5. Revalidar SHA ao terminar consultas paginadas (evita misturar revisões — Req 2.10, Task 13.2).
        var estadoPR: EstadoDaFaceta = .completa
        do {
            let (dadosReconf, _) = try await consultar(caminhoPR)
            let prDepois = try Self.decodificador.decode(PRDTO.self, from: dadosReconf)
            if prDepois.head.sha != sha {
                estadoPR = .incompleta(motivo: "O commit do PR mudou durante a leitura (\(sha) → \(prDepois.head.sha)).")
            }
        } catch let erro as ErroGitHub where erro.limiteAtingido || erro.status == 401 {
            throw mapearErro(erro, contexto: "revalidar o PR")
        } catch {
            estadoPR = .incompleta(motivo: "Não foi possível revalidar o commit do PR: \(error)")
        }

        let fatos = FatosDoPR(
            repo: repo, numero: numero, commit: sha, autor: prDTO.user.login,
            situacao: situacao, rascunho: prDTO.draft ?? false,
            conflito: conflito, atrasado: atrasado, workflowAtivo: workflowAtivo,
            tentativas: tentativas, interacoes: interacoes
        )
        let leitura = Acompanhamento.Leitura(
            conta: conta,
            facetas: [
                .pr: estadoPR,
                .checks: estadoChecks,
                .revisoes: estadoRevisoes,
                .comentarios: estadoComentarios,
            ],
            campos: .pr(fatos)
        )
        return ResultadoDaFonte(leitura: leitura, pedidos: pedidos, respostas304: respostas304)
    }

    // MARK: Mapeamentos

    static func mapearEstadoDoCheck(status: String, conclusion: String?) -> EstadoDoCheck? {
        switch status.lowercased() {
        case "queued", "pending", "requested": return .fila
        case "in_progress": return .emAndamento
        case "waiting": return .exigeAprovacao
        case "completed":
            guard let conclusion = conclusion?.lowercased() else { return nil }
            switch conclusion {
            case "success": return .sucesso
            case "neutral": return .neutro
            case "skipped": return .pulado
            case "failure", "startup_failure", "stale": return .falha
            case "cancelled": return .cancelado
            case "timed_out": return .tempoEsgotado
            case "action_required": return .exigeAprovacao
            default: return nil
            }
        default:
            return nil
        }
    }

    static func mapearDecisao(_ state: String) -> DecisaoDaRevisao? {
        switch state.uppercased() {
        case "APPROVED": .aprovada
        case "CHANGES_REQUESTED": .mudancas
        case "DISMISSED": .dispensada
        case "COMMENTED": .comentario
        default: nil
        }
    }

    private func mapearErro(_ erro: ErroGitHub, contexto: String, permissao: String? = nil) -> ErroDeFonteDeAcompanhamento {
        if erro.limiteAtingido {
            return .esperarFonte(ate: erro.esperaAte ?? Date().addingTimeInterval(300),
                                 motivo: "Limite de pedidos do GitHub atingido ao \(contexto).")
        }
        switch erro.status {
        case 401:
            return .semAcesso("Token do GitHub inválido ou expirado.")
        case 403:
            if let permissao {
                return .faltaPermissao("Falta permissão do token: \(permissao).")
            }
            return .semAcesso("Sem acesso ao \(contexto): \(erro.mensagem)")
        case 404, 410:
            return .semAcesso("Não encontrado ao \(contexto): \(erro.mensagem)")
        default:
            return .erroPassageiro("Erro do GitHub (\(erro.status)) ao \(contexto): \(erro.mensagem)")
        }
    }

    private static func ehOffline(_ erro: URLError) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed].contains(erro.code)
    }

    private static let decodificador: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    // MARK: DTOs

    private struct UserDTO: Decodable {
        let login: String
        let type: String?
    }

    private struct HeadDTO: Decodable {
        let sha: String
    }

    private struct PRDTO: Decodable {
        let state: String
        let merged: Bool?
        let draft: Bool?
        let mergeable: Bool?
        let mergeable_state: String?
        let head: HeadDTO
        let user: UserDTO
    }

    private struct WorkflowsDTO: Decodable {
        struct Item: Decodable {
            let id: Int
            let name: String
            let path: String
            let state: String
        }
        let workflows: [Item]
    }

    private struct RunsDTO: Decodable {
        let workflow_runs: [RunDTO]
    }

    private struct RunDTO: Decodable {
        let id: Int
        let workflow_id: Int
        let name: String?
        let path: String?
        let event: String?
        let head_sha: String
        let run_attempt: Int?
    }

    private struct JobsDTO: Decodable {
        struct JobDTO: Decodable {
            let id: Int
            let name: String
            let status: String
            let conclusion: String?
        }
        let jobs: [JobDTO]
    }

    private struct ReviewDTO: Decodable {
        let id: Int
        let user: UserDTO?
        let state: String
        let body: String?
        let submitted_at: Date?
    }

    private struct CommentDTO: Decodable {
        let id: Int
        let user: UserDTO?
        let body: String?
        let created_at: Date
    }
}
