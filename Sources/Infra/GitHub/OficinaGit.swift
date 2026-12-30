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
    private let anotador: (any Anotador)?

    public init(
        github: ClienteGitHub, raiz: URL, git: String = "/usr/bin/git",
        endereco: @escaping @Sendable (Repositorio) -> String = { "https://github.com/\($0).git" },
        anotador: (any Anotador)? = nil
    ) {
        self.github = github
        self.raiz = raiz
        self.git = git
        self.endereco = endereco
        self.anotador = anotador
    }

    public func preparar(_ evento: Evento) async throws -> Bancada {
        let base = if let branch = evento.branchDoAgente { branch } else { try await github.branchPrincipal(de: evento.repositorio) }
        let bancada = try await clonar(evento, base: base)
        do {
            for branch in evento.branchesDeOrigem ?? [] { try await juntar(branch, em: bancada, de: evento.repositorio) }
        } catch {
            await descartar(bancada)
            throw error
        }
        return bancada
    }

    /// Traz o trabalho de uma etapa anterior que ainda não entrou no branch principal. O que já entrou, com o branch apagado
    /// ou não, não muda nada.
    private func juntar(_ branch: String, em bancada: Bancada, de repositorio: Repositorio) async throws {
        guard branch.hasPrefix(Evento.prefixoDeBranch) else { return }
        let (origem, ref) = (endereco(repositorio), "refs/heads/\(branch)")
        let noRemoto = try await rodar(["ls-remote", "--heads", origem, ref], em: bancada, comToken: true)
        guard let sha = noRemoto.split(whereSeparator: \.isWhitespace).first.map(String.init) else { return }

        try await rodar(["fetch", "--quiet", "--depth", "\(Self.profundidade)", origem, ref], em: bancada, comToken: true)
        if (try? await rodar(["merge-base", "HEAD", sha], em: bancada)) == nil {
            // Os dois se separaram antes do que o clone raso alcança.
            try await rodar(["fetch", "--quiet", "--unshallow", origem, ref, "refs/heads/\(bancada.base)"], em: bancada, comToken: true)
        }
        do {
            try await rodar(Self.autoria + ["merge", "--quiet", "--no-edit", "--no-verify", sha], em: bancada)
        } catch {
            let conflitos = try await rodar(["diff", "--name-only", "--diff-filter=U", "-z"], em: bancada).split(separator: "\0")
            guard !conflitos.isEmpty else { throw error }
            throw ErroDePublicacaoDeEtapa.conflitoDeOrigem(
                "O trabalho da etapa anterior (\(branch)) conflita em \(conflitos.joined(separator: ", ")). Integre ou ajuste o PR dela e retome esta etapa."
            )
        }
    }

    func clonar(_ evento: Evento, base: String) async throws -> Bancada {
        let codigo = UUID().uuidString.prefix(8).lowercased()
        let sufixoBranch: String
        if let marca = evento.marcaDaEtapa, !marca.isEmpty {
            sufixoBranch = String(Impressao.hash(marca).prefix(8))
        } else {
            sufixoBranch = String(codigo)
        }
        let raizDaTarefa = raiz.appendingPathComponent(String(codigo))
        try FileManager.default.createDirectory(at: raizDaTarefa, withIntermediateDirectories: true)
        let bancada = Bancada(
            raiz: raizDaTarefa, pasta: raizDaTarefa.appendingPathComponent("codigo"), base: base,
            branch: evento.branchDoAgente ?? "\(Evento.prefixoDeBranch)\(Self.apelido(evento.titulo))-\(sufixoBranch)"
        )
        do {
            try await rodar([
                "clone", "--quiet", "--depth", "\(Self.profundidade)", "--branch", base,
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
        if evento.marcaDaEtapa != nil || evento.exigirRascunho == true {
            let shaEsperado = try await headSHA(em: bancada)
            let autorEsperado = try await github.usuario()
            if let marca = evento.marcaDaEtapa, !marca.isEmpty {
                if evento.branchDoAgente != nil,
                   let anterior = try await atualizarPRDaEtapa(em: evento.repositorio, branch: bancada.branch, marca: marca, autor: autorEsperado) {
                    return anterior
                }
                if let existente = try await recuperarPRPorMarca(
                    em: evento.repositorio,
                    marca: marca,
                    autorEsperado: autorEsperado,
                    branchEsperado: bancada.branch,
                    shaEsperado: shaEsperado,
                    exigirRascunho: evento.exigirRascunho ?? true
                ) {
                    return existente.pr
                }
            }
            return try await abrir(
                bancada, evento: evento, resumo: resumo,
                autorEsperado: autorEsperado, shaEsperado: shaEsperado
            )
        }
        if evento.branchDoAgente != nil, let existente = try await aberto(evento.repositorio, branch: bancada.branch) {
            return existente
        }
        return try await abrir(bancada, evento: evento, resumo: resumo, autorEsperado: nil, shaEsperado: nil)
    }

    func enviar(_ bancada: Bancada, evento: Evento) async throws {
        try await rodar(Self.autoria + [
            "commit", "--quiet", "--no-verify", "--message", evento.titulo,
        ], em: bancada)
        // Endereço explícito e sem --force: nunca sobrescreve trabalho de ninguém.
        try await rodar(["push", "--quiet", endereco(evento.repositorio), "HEAD:refs/heads/\(bancada.branch)"], em: bancada, comToken: true)
    }

    func headSHA(em bancada: Bancada) async throws -> String {
        try await rodar(["rev-parse", "HEAD"], em: bancada).trimmingCharacters(in: .whitespacesAndNewlines)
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

    /// Numa nova tentativa, o PR da anterior já recebeu o commit pelo push. Ele passa a levar a Marca nova, que é por onde o app o
    /// acha depois. Não confere o SHA: a lista do GitHub pode demorar a mostrar o commit que acabou de subir.
    private func atualizarPRDaEtapa(em repositorio: Repositorio, branch: String, marca: String, autor: String) async throws -> PullRequest? {
        let doBranch = try await listarPRsAbertosCompletos(em: repositorio).filter { $0.head.ref == branch }
        guard let pr = doBranch.first else { return nil }
        guard doBranch.count == 1 else {
            throw ErroDePublicacaoDeEtapa.recuperacaoAmbigua("Há \(doBranch.count) PRs abertos no branch \(branch).")
        }
        let corpo = pr.body ?? ""
        guard let etapa = Plano.etapaNaMarca(marca), corpo.contains(etapa) else {
            throw ErroDePublicacaoDeEtapa.prIncompativel("Já existe o PR #\(pr.number) no branch \(branch), mas sem a Marca da etapa.")
        }
        guard let login = pr.user?.login, login.caseInsensitiveCompare(autor) == .orderedSame, branch.hasPrefix(Evento.prefixoDeBranch) else {
            throw ErroDePublicacaoDeEtapa.prIncompativel("O PR #\(pr.number) da etapa não foi aberto por este app.")
        }
        guard pr.draft == true else { throw ErroDePublicacaoDeEtapa.prPublicado(numero: pr.number) }
        if !corpo.contains(marca) {
            let novo = corpo.replacingOccurrences(
                of: NSRegularExpression.escapedPattern(for: etapa) + #" tentativa=\d+ -->"#,
                with: NSRegularExpression.escapedTemplate(for: marca), options: .regularExpression
            )
            let _: PR = try await github.enviar("PATCH", "repos/\(repositorio)/pulls/\(pr.number)", ["body": novo])
        }
        return PullRequest(numero: pr.number, url: pr.html_url, branch: branch)
    }

    /// Busca um PR aberto no repositório pela Marca da etapa, validando paginação completa, autor, branch, SHA e rascunho (Req 20.6, 20.7, 20.16).
    public func recuperarPRPorMarca(
        em repositorio: Repositorio,
        marca: String,
        autorEsperado: String? = nil,
        branchEsperado: String? = nil,
        shaEsperado: String? = nil,
        exigirRascunho: Bool = true
    ) async throws -> (pr: PullRequest, sha: String)? {
        let autor = if let autorEsperado { autorEsperado } else { try await github.usuario() }
        let abertos = try await listarPRsAbertosCompletos(em: repositorio)

        let porMarca = abertos.filter { ($0.body ?? "").contains(marca) }
        let porBranch: [PRDetalhado]
        if let branchEsperado {
            porBranch = abertos.filter { $0.head.ref == branchEsperado }
        } else {
            porBranch = []
        }

        // Qualquer PR no mesmo branch ou com a mesma marca precisa ser considerado para impedir duplicação ou ambiguidade.
        var unicosPorNumero: [Int: PRDetalhado] = [:]
        for item in porMarca + porBranch {
            unicosPorNumero[item.number] = item
        }
        let candidatos = Array(unicosPorNumero.values)
        if candidatos.isEmpty { return nil }
        if candidatos.count > 1 {
            throw ErroDePublicacaoDeEtapa.recuperacaoAmbigua(
                "Foram encontrados \(candidatos.count) PRs abertos compatíveis com a Marca ou branch da etapa."
            )
        }

        let escolhido = candidatos[0]
        guard escolhido.state.lowercased() == "open" else {
            throw ErroDePublicacaoDeEtapa.prIncompativel("PR #\(escolhido.number) não está aberto.")
        }
        guard (escolhido.body ?? "").contains(marca) else {
            throw ErroDePublicacaoDeEtapa.prIncompativel(
                "Já existe o PR #\(escolhido.number) no branch \(escolhido.head.ref), mas sem a Marca da etapa."
            )
        }
        guard let login = escolhido.user?.login, login.caseInsensitiveCompare(autor) == .orderedSame else {
            throw ErroDePublicacaoDeEtapa.prIncompativel(
                "PR #\(escolhido.number) com a Marca pertence a outro autor (\(escolhido.user?.login ?? "desconhecido"))."
            )
        }
        if let branchEsperado, escolhido.head.ref != branchEsperado {
            throw ErroDePublicacaoDeEtapa.prIncompativel(
                "PR #\(escolhido.number) com a Marca está no branch \(escolhido.head.ref), diferente de \(branchEsperado)."
            )
        }
        guard escolhido.head.ref.hasPrefix(Evento.prefixoDeBranch) else {
            throw ErroDePublicacaoDeEtapa.prIncompativel(
                "PR #\(escolhido.number) com a Marca não está num branch do agente."
            )
        }
        if let shaEsperado, escolhido.head.sha != shaEsperado {
            throw ErroDePublicacaoDeEtapa.prIncompativel(
                "PR #\(escolhido.number) tem SHA \(escolhido.head.sha.prefix(8)), diferente do esperado \(shaEsperado.prefix(8))."
            )
        }
        if exigirRascunho, escolhido.draft != true {
            throw ErroDePublicacaoDeEtapa.prPublicado(numero: escolhido.number)
        }
        return (
            PullRequest(numero: escolhido.number, url: escolhido.html_url, branch: escolhido.head.ref),
            escolhido.head.sha
        )
    }

    // MARK: Pull request

    private struct PR: Decodable { let number: Int; let html_url: String }
    private struct NovoPR: Encodable { let title, head, base, body: String; let draft: Bool }

    private struct PRDetalhado: Decodable {
        struct Usuario: Decodable { let login: String }
        struct Ref: Decodable { let ref: String; let sha: String }
        let number: Int
        let html_url: String
        let state: String
        let draft: Bool?
        let body: String?
        let user: Usuario?
        let head: Ref
    }

    private func listarPRsAbertosCompletos(em repositorio: Repositorio) async throws -> [PRDetalhado] {
        var todos: [PRDetalhado] = []
        let limitePaginas = 5
        for pagina in 1...limitePaginas {
            let resposta = try await github.obterCondicional(
                "repos/\(repositorio)/pulls",
                ["state": "open", "per_page": "100", "page": "\(pagina)"]
            )
            let itens = try JSONDecoder().decode([PRDetalhado].self, from: resposta.dados)
            todos.append(contentsOf: itens)
            if resposta.linkProxima == nil {
                return todos
            }
            if pagina == limitePaginas {
                throw ErroDePublicacaoDeEtapa.consultaIncompleta(
                    "A listagem de PRs abertos de \(repositorio) excedeu \(limitePaginas) páginas; recuperação bloqueada."
                )
            }
        }
        return todos
    }

    private func aberto(_ repositorio: Repositorio, branch: String) async throws -> PullRequest? {
        let lista: [PR] = try await github.obter("repos/\(repositorio)/pulls", ["head": "\(repositorio.dono):\(branch)", "state": "open"])
        return lista.first.map { PullRequest(numero: $0.number, url: $0.html_url, branch: branch) }
    }

    private func abrir(
        _ bancada: Bancada, evento: Evento, resumo: String,
        autorEsperado: String?, shaEsperado: String?
    ) async throws -> PullRequest {
        let base = if evento.branchDoAgente == nil { bancada.base } else { try await github.branchPrincipal(de: evento.repositorio) }
        let origem = evento.tipo == .pedido ? "pedido feito no app" : evento.url
        let resumoLimpo: String
        if let marca = evento.marcaDaEtapa, !marca.isEmpty {
            resumoLimpo = resumo.replacingOccurrences(of: marca, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            resumoLimpo = resumo
        }
        var corpo = "\(resumoLimpo)\n\nOrigem: \(origem)\n\nAberto pelo Agente Proativo. Revise antes do merge."
        if let origens = evento.branchesDeOrigem, !origens.isEmpty {
            corpo += "\n\nParte do trabalho de etapas anteriores: \(origens.map { "`\($0)`" }.joined(separator: ", ")). Integre esses PRs antes deste."
        }
        // A Marca da etapa é sempre escrita fora do resumo gerado (Req 20.5).
        if let marca = evento.marcaDaEtapa, !marca.isEmpty {
            corpo += "\n\n\(marca)"
        }

        func criar(rascunho: Bool) async throws -> PR {
            try await github.enviar("POST", "repos/\(evento.repositorio)/pulls", NovoPR(
                title: evento.titulo, head: bancada.branch, base: base, body: corpo, draft: rascunho
            ))
        }

        if evento.exigirRascunho == true {
            do {
                let pr = try await criar(rascunho: true)
                return PullRequest(numero: pr.number, url: pr.html_url, branch: bancada.branch)
            } catch let erro as ErroGitHub where erro.status == 422 {
                // Para Etapas de Plano, NUNCA cair para draft=false (Req 20.14, 20.15).
                throw ErroDePublicacaoDeEtapa.rascunhoRecusado(
                    "O GitHub recusou criar o PR em rascunho (HTTP 422: \(erro.mensagem)). Etapa bloqueada sem publicar."
                )
            } catch let erro as ErroGitHub where [401, 403, 404].contains(erro.status) {
                throw erro
            } catch {
                // Resultado de POST incerto (rede/timeout/5xx): reconciliar pela Marca antes de falhar!
                if let marca = evento.marcaDaEtapa, !marca.isEmpty {
                    if let recuperado = try await recuperarPRPorMarca(
                        em: evento.repositorio,
                        marca: marca,
                        autorEsperado: autorEsperado,
                        branchEsperado: bancada.branch,
                        shaEsperado: shaEsperado,
                        exigirRascunho: true
                    ) {
                        return recuperado.pr
                    }
                }
                throw error
            }
        }

        let pr: PR
        do {
            pr = try await criar(rascunho: true)
        } catch let erro as ErroGitHub where erro.status == 422 {
            // Repositório privado em plano gratuito não aceita rascunho (apenas fora de Etapas de Plano).
            pr = try await criar(rascunho: false)
        }
        return PullRequest(numero: pr.number, url: pr.html_url, branch: bancada.branch)
    }

    // MARK: git

    /// Quantos commits o clone traz.
    private static let profundidade = 50
    private static let autoria = ["-c", "user.name=Agente Proativo", "-c", "user.email=agente-proativo@users.noreply.github.com"]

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
        let inicio = Date()
        let subcomando = Self.subcomando(de: argumentos)
        let argsLimpos = Self.limparArgumentos(argumentos).joined(separator: " ")
        do {
            let saida = try await Comando.rodar(git, completos + argumentos, ambiente: ambiente)
            anotador?.anotar(PassoDaTrilha(
                tipo: .git,
                rastro: ContextoDaTrilha.atual(),
                descricao: "git \(subcomando)",
                campos: [
                    "subcomando": subcomando,
                    "argumentos": argsLimpos,
                    "codigo": "0",
                ],
                duracao: Date().timeIntervalSince(inicio)
            ))
            return saida
        } catch let erro as ErroDeComando {
            var conteudo: [String: String] = [:]
            if anotador?.querConteudo == true, !erro.saida.isEmpty {
                conteudo["erro"] = erro.saida
            }
            anotador?.anotar(PassoDaTrilha(
                tipo: .git,
                rastro: ContextoDaTrilha.atual(),
                descricao: "git \(subcomando): saiu com \(erro.codigo)",
                campos: [
                    "subcomando": subcomando,
                    "argumentos": argsLimpos,
                    "codigo": "\(erro.codigo)",
                ],
                duracao: Date().timeIntervalSince(inicio),
                falhou: true,
                conteudo: conteudo
            ))
            throw erro
        } catch {
            anotador?.anotar(PassoDaTrilha(
                tipo: .git,
                rastro: ContextoDaTrilha.atual(),
                descricao: "git \(subcomando): falhou",
                campos: [
                    "subcomando": subcomando,
                    "argumentos": argsLimpos,
                    "erro": "\(error)",
                ],
                duracao: Date().timeIntervalSince(inicio),
                falhou: true
            ))
            throw error
        }
    }

    static func subcomando(de argumentos: [String]) -> String {
        var i = 0
        while i < argumentos.count {
            let arg = argumentos[i]
            if arg == "-c" || arg == "-C" || arg == "--git-dir" || arg == "--work-tree" {
                i += 2
                continue
            }
            if !arg.hasPrefix("-") { return arg }
            i += 1
        }
        return "git"
    }

    /// Troca valores de `-c http.*.extraheader=...` e URLs com usuário/senha por `[segredo]`.
    static func limparArgumentos(_ argumentos: [String]) -> [String] {
        var resultado: [String] = []
        var aposFlagC = false
        for arg in argumentos {
            if aposFlagC {
                aposFlagC = false
                if let eq = arg.firstIndex(of: "="),
                   arg[..<eq].lowercased().hasPrefix("http."),
                   arg[..<eq].lowercased().hasSuffix(".extraheader") {
                    resultado.append("\(arg[..<eq])=[segredo]")
                } else {
                    resultado.append(limparURL(arg))
                }
                continue
            }
            if arg == "-c" {
                aposFlagC = true
                resultado.append(arg)
                continue
            }
            if arg.hasPrefix("-c"), let eq = arg.firstIndex(of: "=") {
                let chave = arg[arg.index(arg.startIndex, offsetBy: 2)..<eq].lowercased()
                if chave.hasPrefix("http.") && chave.hasSuffix(".extraheader") {
                    resultado.append("\(arg[..<eq])=[segredo]")
                    continue
                }
            }
            resultado.append(limparURL(arg))
        }
        return resultado
    }

    private static func limparURL(_ texto: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(https?://)([^/\s@]+)@"#, options: .caseInsensitive) else { return texto }
        let faixa = NSRange(texto.startIndex..., in: texto)
        return regex.stringByReplacingMatches(in: texto, range: faixa, withTemplate: "$1[segredo]@")
    }

    private static func controle(_ bancada: Bancada) -> String { bancada.raiz.appendingPathComponent("controle.git").path }

    static func apelido(_ titulo: String) -> String {
        let limpo = titulo.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let palavras = limpo.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let apelido = palavras.joined(separator: "-").prefix(40).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return apelido.isEmpty ? "tarefa" : apelido
    }
}
