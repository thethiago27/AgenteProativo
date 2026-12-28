import Foundation

/// A pasta `CODEX_HOME` só dos subagentes: login, configuração e nada mais.
///
/// Com ela separada, o seu `~/.codex` não entra: nem `AGENTS.md`, nem plugins, hooks, servidores MCP ou regras
/// de aprovação. O app reescreve a configuração sempre que ela difere da esperada.
struct CasaDoCodex: Sendable {
    let pasta: URL
    /// Além da pasta da tarefa. Serve para o cache do npm.
    var pastasGravaveis: [URL] = []
    /// Só para os testes, que trocam o servidor da OpenAI por um falso.
    var acrescimo = ""

    var configuracao: URL { pasta.appendingPathComponent("config.toml") }
    private var guarda: URL { pasta.appendingPathComponent("guarda.sh") }

    enum Perfil: String { case ler, editar }

    /// Deixa a pasta como o app espera, mantendo o login e a confiança já gravada na guarda.
    func preparar() throws {
        let arquivos = FileManager.default
        try arquivos.createDirectory(at: pasta, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try gravar(Self.roteiroDaGuarda, em: guarda)
        let atual = (try? String(contentsOf: configuracao, encoding: .utf8)) ?? ""
        let sobra = atual.hasPrefix(base) ? atual.dropFirst(base.count) : "?"
        let intacta = sobra.isEmpty || (sobra.hasPrefix("\n[hooks.state.") && sobra.split(separator: "\n").count == 2)
        if !intacta { try gravar(base, em: configuracao) }
    }

    /// Hooks só rodam depois de aceitos. Este foi escrito pelo próprio app, na pasta do próprio app.
    func confiar(chave: String, resumo: String) throws {
        try gravar("\(base)\n[hooks.state.\(Self.aspas(chave))]\ntrusted_hash = \(Self.aspas(resumo))\n", em: configuracao)
    }

    private func gravar(_ texto: String, em arquivo: URL) throws {
        if (try? String(contentsOf: arquivo, encoding: .utf8)) == texto { return }
        try Data(texto.utf8).write(to: arquivo, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: arquivo.path)
    }

    // MARK: Conteúdo

    /// O pedido de aprovação que chega ao app não diz se o comando quer sair do sandbox, mas o hook recebe
    /// `sandbox_permissions` quando ele quer. Qualquer sinal disso, ou qualquer falha, vira recusa.
    private static let roteiroDaGuarda = """
        #!/bin/sh
        /usr/bin/grep -q '"sandbox_permissions"'
        case $? in
          1) exit 0 ;;
          0) echo 'Rodar fora do sandbox não é permitido. Siga dentro dele ou por outro caminho.' >&2; exit 2 ;;
          *) exit 1 ;;
        esac

        """

    private var base: String {
        let negadas = PastasProtegidas.lista.map { "\(Self.aspas($0)) = \"deny\"" } + ["\(Self.aspas(pasta.path)) = \"deny\""]
        let liberadas = pastasGravaveis.map { "\(Self.aspas($0.path)) = \"write\"" }
        return """
            # Escrito pelo Agente Proativo. Mudanças feitas aqui são desfeitas.
            web_search = "disabled"
            approvals_reviewer = "user"
            default_permissions = "ler"
            project_doc_max_bytes = 0
            allow_login_shell = false
            check_for_update_on_startup = false
            \(acrescimo)
            [analytics]
            enabled = false
            [feedback]
            enabled = false
            [history]
            persistence = "none"
            [agents]
            enabled = false
            [skills]
            include_instructions = false
            [skills.bundled]
            enabled = false

            [features]
            hooks = true
            # Sem terminal, a entrada de todo programa nasce fechada. O Codex não pede aprovação para digitar num
            # programa aberto, e um `git log` liberado viraria um `less` aceitando `!comando`.
            unified_exec_tty = false
            apps = false
            plugins = false
            remote_plugin = false
            browser_use = false
            computer_use = false
            image_generation = false
            view_image = false
            shell_snapshot = false
            memories = false
            goals = false
            tool_suggest = false

            [permissions.ler]
            extends = ":read-only"
            [permissions.ler.filesystem]
            \(negadas.joined(separator: "\n"))

            [permissions.editar]
            extends = ":workspace"
            [permissions.editar.filesystem]
            ":slash_tmp" = "read"
            \((liberadas + negadas).joined(separator: "\n"))

            [[hooks.PermissionRequest]]
            [[hooks.PermissionRequest.hooks]]
            type = "command"
            command = \(Self.aspas("/bin/sh '\(guarda.path)'"))
            timeout = 10
            onFailure = "block"

            """
    }

    /// Um texto JSON também é um texto TOML válido.
    private static func aspas(_ texto: String) -> String {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.withoutEscapingSlashes]
        return (try? codificador.encode(texto)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
