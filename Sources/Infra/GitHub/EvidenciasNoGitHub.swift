import Aplicacao
import Dominio
import Foundation

/// Implementa `LeitorDeEvidencias` sobre o GitHub, separando metadados/CI (`LeitorDePR` e API de PR)
/// da leitura limitada de logs sob demanda para `.testesPassaram`, sem nunca persistir logs brutos (Req 4.12, 21.*).
public struct EvidenciasNoGitHub: LeitorDeEvidencias {
    /// Limite máximo de bytes baixados de um log de job de testes sob demanda.
    public static let maximoDeBytesDeLog = 512 * 1024

    private let github: ClienteGitHub
    private let leitorDePR: LeitorDePR
    private let oficina: OficinaGit
    private let maximoDeBytes: Int

    public init(
        github: ClienteGitHub,
        leitorDePR: LeitorDePR? = nil,
        oficina: OficinaGit? = nil,
        maximoDeBytes: Int = EvidenciasNoGitHub.maximoDeBytesDeLog
    ) {
        self.github = github
        self.leitorDePR = leitorDePR ?? LeitorDePR(github: github)
        self.oficina = oficina ?? OficinaGit(github: github, raiz: FileManager.default.temporaryDirectory)
        self.maximoDeBytes = maximoDeBytes
    }

    // MARK: Recuperação por Marca (Req 20.7, 20.8, 20.16)

    public func buscarPRPorMarca(em repositorio: Repositorio, marca: String) async throws -> EstadoDoPRVerificado? {
        do {
            let autor = try await github.usuario()
            guard let achado = try await oficina.recuperarPRPorMarca(
                em: repositorio, marca: marca, autorEsperado: autor,
                branchEsperado: nil, shaEsperado: nil, exigirRascunho: true
            ) else {
                return nil
            }
            return EstadoDoPRVerificado(
                repositorio: repositorio,
                numero: achado.pr.numero,
                url: achado.pr.url,
                branch: achado.pr.branch,
                sha: achado.sha,
                aberto: true,
                rascunho: true,
                autor: autor
            )
        } catch let erro as ErroDePublicacaoDeEtapa {
            throw ErroDeEvidencia.recuperacaoBloqueada(erro.description)
        } catch let erro as ErroGitHub {
            throw mapearErroGitHub(erro)
        } catch {
            throw ErroDeEvidencia.erroPassageiro("\(error)")
        }
    }

    // MARK: Metadados do PR (Req 21.2, 21.3)

    public func estadoDoPR(em repositorio: Repositorio, numero: Int) async throws -> EstadoDoPRVerificado {
        struct Usuario: Decodable { let login: String }
        struct Ref: Decodable {
            struct Repo: Decodable { let full_name: String? }
            let ref: String
            let sha: String
            let repo: Repo?
        }
        struct BaseRef: Decodable {
            struct Repo: Decodable { let full_name: String? }
            let repo: Repo?
        }
        struct PRDTO: Decodable {
            let number: Int
            let html_url: String
            let state: String
            let draft: Bool?
            let user: Usuario?
            let head: Ref
            let base: BaseRef?
        }

        do {
            let dto: PRDTO = try await github.obter("repos/\(repositorio)/pulls/\(numero)")
            let repoReal = dto.base?.repo?.full_name.flatMap(Repositorio.init) ?? repositorio
            return EstadoDoPRVerificado(
                repositorio: repoReal,
                numero: dto.number,
                url: dto.html_url,
                branch: dto.head.ref,
                sha: dto.head.sha,
                aberto: dto.state.lowercased() == "open",
                rascunho: dto.draft == true,
                autor: dto.user?.login ?? ""
            )
        } catch let erro as ErroGitHub {
            throw mapearErroGitHub(erro)
        } catch {
            throw ErroDeEvidencia.erroPassageiro("\(error)")
        }
    }

    // MARK: CI via LeitorDePR (zero logs — Req 4.12, 21.4–21.6)

    public func ciDoPR(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> ResultadoDeCIVerificado {
        let resultado: ResultadoDaFonte
        do {
            var cache = CacheDeLeitura()
            resultado = try await leitorDePR.ler(repositorio, numero: numero, cache: &cache)
        } catch let erro as ErroDeFonteDeAcompanhamento {
            switch erro {
            case .semAcesso(let m), .faltaPermissao(let m): throw ErroDeEvidencia.semAcesso(m)
            case .esperarFonte(let ate, let m): throw ErroDeEvidencia.esperaDaFonte(ate, motivo: m)
            case .semInternet(let m), .erroPassageiro(let m): throw ErroDeEvidencia.erroPassageiro(m)
            }
        } catch let erro as ErroGitHub {
            throw mapearErroGitHub(erro)
        } catch {
            throw ErroDeEvidencia.erroPassageiro("\(error)")
        }

        if case let .incompleta(motivo) = resultado.leitura.facetas[.pr] {
            return .semEvidencia(motivo: "Leitura do PR incompleta: \(motivo)")
        }
        if case let .incompleta(motivo) = resultado.leitura.facetas[.checks] {
            return .semEvidencia(motivo: "Leitura dos checks incompleta: \(motivo)")
        }
        guard case let .pr(fatos) = resultado.leitura.campos else {
            return .semEvidencia(motivo: "Leitura não trouxe fatos do PR.")
        }
        if fatos.commit != shaEsperado {
            return .shaDivergente(esperado: shaEsperado, observado: fatos.commit)
        }
        let falhas = fatos.checks.filter { check in
            switch check.estado {
            case .falha, .cancelado, .tempoEsgotado, .exigeAprovacao: true
            default: false
            }
        }
        if let primeira = falhas.first {
            return .reprovado(motivo: "Trabalho \"\(primeira.trabalho.nome)\" terminou como \(primeira.estado.rawValue).")
        }
        let pendentes = fatos.checks.filter { check in
            check.estado == .fila || check.estado == .emAndamento
        }
        if let primeiro = pendentes.first {
            return .pendente(
                motivo: "Trabalho \"\(primeiro.trabalho.nome)\" ainda está \(primeiro.estado.rawValue).",
                proximoEvento: "conclusão do CI"
            )
        }
        // Design: CI sem trabalhos nunca aprova.
        if fatos.checks.isEmpty {
            return .semTrabalhos(motivo: "CI sem trabalhos executados para o commit \(shaEsperado.prefix(8)).")
        }
        return .aprovado(motivo: "Todos os \(fatos.checks.count) trabalho(s) de CI passaram no commit \(shaEsperado.prefix(8)).")
    }

    // MARK: Evidência de testes sob demanda (Req 21.7–21.9, 21.21–21.22)

    public func evidenciasDeTestes(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> EvidenciaDeTestes {
        struct RunDTO: Decodable {
            let id: Int
            let workflow_id: Int
            let event: String?
            let head_sha: String
            let run_attempt: Int?
            let status: String?
            let conclusion: String?
        }
        struct RunsResposta: Decodable { let workflow_runs: [RunDTO] }
        struct JobDTO: Decodable {
            let id: Int
            let name: String
            let head_sha: String?
            let run_attempt: Int?
            let status: String?
            let conclusion: String?
        }
        struct JobsResposta: Decodable { let jobs: [JobDTO] }

        do {
            // Verifica que o PR realmente está nesse repositório e SHA.
            let pr = try await estadoDoPR(em: repositorio, numero: numero)
            if pr.repositorio != repositorio {
                return .reprovado(motivo: "PR #\(numero) não pertence a \(repositorio).")
            }
            if pr.sha != shaEsperado {
                return .reprovado(motivo: "PR #\(numero) mudou para o commit \(pr.sha.prefix(8)), diferente de \(shaEsperado.prefix(8)).")
            }

            let runsResp: RunsResposta = try await github.obter(
                "repos/\(repositorio)/actions/runs",
                ["head_sha": shaEsperado, "per_page": "100"]
            )
            // Verifica estritamente head_sha para impedir reutilização de outro commit.
            let runsDoCommit = runsResp.workflow_runs.filter { $0.head_sha == shaEsperado }
            if runsDoCommit.isEmpty {
                if !runsResp.workflow_runs.isEmpty {
                    return .reprovado(motivo: "Execuções retornadas são de outro commit, diferente de \(shaEsperado.prefix(8)).")
                }
                return .semExecucoes(motivo: "Nenhuma execução de Actions encontrada para o commit \(shaEsperado.prefix(8)).")
            }

            // Seleciona somente a última tentativa por (workflow_id, event).
            var ultimaPorChave: [String: RunDTO] = [:]
            for run in runsDoCommit {
                let chave = "\(run.workflow_id)|\(run.event ?? "")"
                let tentativa = run.run_attempt ?? 1
                if let anterior = ultimaPorChave[chave], (anterior.run_attempt ?? 1) >= tentativa {
                    continue
                }
                ultimaPorChave[chave] = run
            }
            let runsRecentes = ultimaPorChave.values.sorted { $0.id < $1.id }

            // Se algum run recente ainda está em execução, mantém pendente.
            if runsRecentes.contains(where: { ($0.status ?? "").lowercased() != "completed" }) {
                return .pendente(motivo: "Execução de testes ainda em andamento.", proximoEvento: "conclusão dos testes")
            }

            var jobsCandidatos: [(run: RunDTO, job: JobDTO)] = []
            for run in runsRecentes {
                let tentativa = run.run_attempt ?? 1
                let jobsResp: JobsResposta = try await github.obter(
                    "repos/\(repositorio)/actions/runs/\(run.id)/attempts/\(tentativa)/jobs",
                    ["per_page": "100"]
                )
                for job in jobsResp.jobs {
                    if let jobSHA = job.head_sha, jobSHA != shaEsperado {
                        return .reprovado(motivo: "Trabalho \"\(job.name)\" rodou no commit \(jobSHA.prefix(8)), diferente de \(shaEsperado.prefix(8)).")
                    }
                    if let jobAttempt = job.run_attempt, jobAttempt != tentativa {
                        return .reprovado(motivo: "Trabalho \"\(job.name)\" é da tentativa \(jobAttempt), diferente da atual \(tentativa).")
                    }
                    if (job.status ?? "").lowercased() != "completed" {
                        return .pendente(motivo: "Trabalho \"\(job.name)\" ainda está em andamento.", proximoEvento: "conclusão dos testes")
                    }
                    jobsCandidatos.append((run, job))
                }
            }

            if jobsCandidatos.isEmpty {
                return .semEvidencia(motivo: "Execuções sem trabalhos para inspecionar logs de testes.")
            }

            let filtradosPorNome = jobsCandidatos.filter { Self.pareceJobDeTestes($0.job.name) }
            // Sem um nome que diga quais são de testes, os que não rodam testes não contam contra os que rodam.
            let porNome = !filtradosPorNome.isEmpty
            let escolhidos = porNome ? filtradosPorNome : jobsCandidatos.filter { ($0.job.conclusion ?? "").lowercased() != "skipped" }

            var totalExecutados = 0
            var resumos: [String] = []
            var teveSemEvidencia: String?

            for (_, job) in escolhidos {
                let conclusao = (job.conclusion ?? "").lowercased()
                if conclusao == "skipped" {
                    return .reprovado(motivo: "Trabalho de testes \"\(job.name)\" foi pulado.")
                }
                if ["failure", "cancelled", "timed_out", "action_required"].contains(conclusao) {
                    return .reprovado(motivo: "Trabalho de testes \"\(job.name)\" terminou como \(conclusao).")
                }

                // Baixa log sob demanda com teto de bytes, em memória apenas (nunca grava em disco nem envia para LLM).
                let (dadosLog, truncado) = try await github.dadosLimitados(
                    "repos/\(repositorio)/actions/jobs/\(job.id)/logs",
                    maximoDeBytes: maximoDeBytes
                )
                let textoLog = String(decoding: dadosLog, as: UTF8.self)
                let analise = Self.analisarLogDeTestes(textoLog, truncado: truncado)
                switch analise {
                case .aprovado(let n, let resumo):
                    totalExecutados += n
                    resumos.append("\(job.name): \(resumo)")
                case .reprovado(let motivo):
                    return .reprovado(motivo: "\(job.name): \(motivo)")
                case .pendente(let motivo, let prox):
                    return .pendente(motivo: motivo, proximoEvento: prox)
                case .semEvidencia(let motivo), .semExecucoes(let motivo):
                    teveSemEvidencia = "\(job.name): \(motivo)"
                }
            }

            if totalExecutados > 0, teveSemEvidencia == nil || !porNome {
                return .aprovado(executados: totalExecutados, resumo: resumos.joined(separator: "; "))
            }
            if let motivo = teveSemEvidencia {
                return .semEvidencia(motivo: motivo)
            }
            return .reprovado(motivo: "Suíte de testes vazia (0 testes executados).")
        } catch let erro as ErroDeEvidencia {
            throw erro
        } catch let erro as ErroGitHub {
            throw mapearErroGitHub(erro)
        } catch {
            throw ErroDeEvidencia.erroPassageiro("\(error)")
        }
    }

    // MARK: Parser puro de logs de testes

    public static func analisarLogDeTestes(_ bruto: String, truncado: Bool) -> EvidenciaDeTestes {
        let log = semEnfeites(bruto)
        // 1. Swift Testing: "Test run with 42 tests in 3 suites passed" / "failed ... with 2 issues"
        if let m = primeiroMatch(#"(?i)Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed)"#, em: log),
           let total = Int(m[1]) {
            let estado = m[2].lowercased()
            if estado == "failed" { return .reprovado(motivo: "Swift Testing registrou falhas.") }
            if total == 0 { return .reprovado(motivo: "Suíte de testes vazia (0 testes executados).") }
            return .aprovado(executados: total, resumo: "\(total) teste(s) Swift Testing")
        }

        // 2. XCTest: "Executed 12 tests, with 0 failures"
        let xctests = todosMatches(#"(?i)Executed (\d+) tests?, with (\d+) failures?"#, em: log)
        if !xctests.isEmpty {
            let executados = xctests.compactMap { Int($0[1]) }.reduce(0, +)
            let falhas = xctests.compactMap { Int($0[2]) }.reduce(0, +)
            if falhas > 0 { return .reprovado(motivo: "XCTest teve \(falhas) falha(s).") }
            if executados == 0 { return .reprovado(motivo: "Suíte XCTest vazia (0 testes executados).") }
            return .aprovado(executados: executados, resumo: "\(executados) teste(s) XCTest")
        }

        // 3. Cargo test: "test result: ok. 15 passed; 0 failed; 0 ignored"
        let cargos = todosMatches(#"(?i)test result: (ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored"#, em: log)
        if !cargos.isEmpty {
            let passou = cargos.compactMap { Int($0[2]) }.reduce(0, +)
            let falhou = cargos.compactMap { Int($0[3]) }.reduce(0, +)
            let ignorado = cargos.compactMap { Int($0[4]) }.reduce(0, +)
            if falhou > 0 || cargos.contains(where: { $0[1].uppercased() == "FAILED" }) {
                return .reprovado(motivo: "Cargo test teve \(falhou) falha(s).")
            }
            if passou == 0 && ignorado > 0 { return .reprovado(motivo: "Suíte de testes inteiramente pulada.") }
            if passou == 0 { return .reprovado(motivo: "Suíte de testes vazia (0 testes executados).") }
            return .aprovado(executados: passou, resumo: "\(passou) teste(s) Cargo")
        }

        // 4. Jest: "Tests: 1 failed, 2 skipped, 10 passed, 13 total". Vitest: "Tests  1 failed | 10 passed (11)"
        if let m = primeiroMatch(#"(?m)^\s*Tests(?::\s+|\s{2,})(\d+ (?:failed|passed|skipped|todo)\b.*)$"#, em: log) {
            let linha = m[1]
            let falhou = primeiroInt(#"(\d+)\s+failed"#, em: linha) ?? 0
            let passou = primeiroInt(#"(\d+)\s+passed"#, em: linha) ?? 0
            let pulado = primeiroInt(#"(\d+)\s+(?:skipped|todo)"#, em: linha) ?? 0
            if falhou > 0 { return .reprovado(motivo: "Suíte JS/TS teve \(falhou) falha(s).") }
            if passou == 0 && pulado > 0 { return .reprovado(motivo: "Suíte de testes inteiramente pulada.") }
            if passou == 0 { return .reprovado(motivo: "Suíte de testes vazia.") }
            return .aprovado(executados: passou, resumo: "\(passou) teste(s) Jest/Vitest")
        }

        // 5. Pytest: "collected 0 items" / "no tests ran" / "5 passed, 1 failed, 2 skipped in 0.4s"
        if log.range(of: #"(?i)\b(?:collected 0 items|no tests ran)\b"#, options: .regularExpression) != nil {
            return .reprovado(motivo: "Suíte pytest vazia (nenhum teste executado).")
        }
        if let m = primeiroMatch(#"(?im)=+\s+([^=\n]*\b(?:passed|failed|skipped|error)\b[^=\n]*)\s+=+"#, em: log) {
            let resumo = m[1]
            let falhou = (primeiroInt(#"(\d+)\s+failed"#, em: resumo) ?? 0) + (primeiroInt(#"(\d+)\s+errors?"#, em: resumo) ?? 0)
            let passou = primeiroInt(#"(\d+)\s+passed"#, em: resumo) ?? 0
            let pulado = primeiroInt(#"(\d+)\s+skipped"#, em: resumo) ?? 0
            if falhou > 0 { return .reprovado(motivo: "Pytest teve \(falhou) falha(s).") }
            if passou == 0 && pulado > 0 { return .reprovado(motivo: "Suíte pytest inteiramente pulada.") }
            if passou == 0 { return .reprovado(motivo: "Suíte pytest vazia.") }
            return .aprovado(executados: passou, resumo: "\(passou) teste(s) pytest")
        }

        // 6. Go test. Com `-v`, uma linha por teste. Sem ele, só uma por pacote.
        let goPass = todosMatches(#"(?m)^\s*--- PASS:"#, em: log).count
        let goFail = todosMatches(#"(?m)^\s*--- FAIL:"#, em: log).count
        let goSkip = todosMatches(#"(?m)^\s*--- SKIP:"#, em: log).count
        if goFail > 0 { return .reprovado(motivo: "Go test teve \(goFail) falha(s).") }
        if primeiroMatch(#"(?m)^FAIL(?:\t.*)?$"#, em: log) != nil { return .reprovado(motivo: "Go test teve um pacote com falha.") }
        if goPass > 0 { return .aprovado(executados: goPass, resumo: "\(goPass) teste(s) Go") }
        if goSkip > 0 { return .reprovado(motivo: "Suíte Go test inteiramente pulada.") }
        let pacotes = todosMatches(#"(?m)^ok\s+\S+\s+(?:[\d.]+s|\(cached\))(?!.*\[no tests to run\])"#, em: log).count
        if pacotes > 0 { return .aprovado(executados: pacotes, resumo: "\(pacotes) pacote(s) Go") }
        if log.contains("[no test files]") { return .reprovado(motivo: "Go test sem arquivos de teste.") }

        if truncado {
            return .semEvidencia(motivo: "Log de testes truncado acima de \(maximoDeBytesDeLog) bytes sem resumo reconhecido.")
        }
        return .semEvidencia(motivo: "Log não traz uma contagem de testes reconhecida.")
    }

    /// O GitHub põe a hora no começo de cada linha, e os programas de teste colorem a saída.
    private static func semEnfeites(_ log: String) -> String {
        log.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"\x1B\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^\x{FEFF}?\d{4}-\d{2}-\d{2}T[\d:.]+Z ?"#, with: "", options: .regularExpression)
    }

    private static func pareceJobDeTestes(_ nome: String) -> Bool {
        let lower = nome.lowercased()
        return ["test", "pytest", "jest", "vitest", "rspec", "xctest", "junit", "spec"].contains { lower.contains($0) }
    }

    private func mapearErroGitHub(_ erro: ErroGitHub) -> ErroDeEvidencia {
        if erro.limiteAtingido {
            return .esperaDaFonte(erro.esperaAte ?? Date().addingTimeInterval(60), motivo: erro.description)
        }
        if [401, 403, 404].contains(erro.status) {
            return .semAcesso("Sem acesso ao GitHub (\(erro.status)): \(erro.mensagem)")
        }
        return .erroPassageiro(erro.description)
    }

    private static func primeiroMatch(_ padrao: String, em texto: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: padrao),
              let match = regex.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto))
        else { return nil }
        return (0..<match.numberOfRanges).map { idx in
            guard let r = Range(match.range(at: idx), in: texto) else { return "" }
            return String(texto[r])
        }
    }

    private static func todosMatches(_ padrao: String, em texto: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: padrao) else { return [] }
        return regex.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)).map { match in
            (0..<match.numberOfRanges).map { idx in
                guard let r = Range(match.range(at: idx), in: texto) else { return "" }
                return String(texto[r])
            }
        }
    }

    private static func primeiroInt(_ padrao: String, em texto: String) -> Int? {
        primeiroMatch(padrao, em: texto).flatMap { $0.count > 1 ? Int($0[1]) : nil }
    }
}
