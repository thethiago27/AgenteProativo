import Foundation
import Testing
@testable import Dominio

@Suite struct PoliticaDoAssistenteTests {
    let casa: URL
    let pasta: URL
    let politica: PoliticaDoAssistente

    init() throws {
        casa = FileManager.default.temporaryDirectory.appendingPathComponent("casa-\(UUID().uuidString)").resolvingSymlinksInPath()
        pasta = casa.appendingPathComponent("Library/Caches/AgenteProativo/chat")
        for caminho in [".ssh", "Downloads", "Library/Keychains", "Library/Caches/AgenteProativo/chat", "projeto"] {
            try FileManager.default.createDirectory(at: casa.appendingPathComponent(caminho), withIntermediateDirectories: true)
        }
        // Um atalho dentro de Downloads que leva às chaves.
        try FileManager.default.createSymbolicLink(at: casa.appendingPathComponent("Downloads/atalho"), withDestinationURL: casa.appendingPathComponent(".ssh"))
        let protegidas = [
            "~/.ssh", "~/Library/Keychains", "~/.zsh_history", "~/Library/Application Support/AgenteProativo/chats",
            "~/Library/Application Support/AgenteProativo/conhecimento/MEMORIA.md",
            "~/Library/Application Support/AgenteProativo/conhecimento/SOUL.md",
            "~/Library/Application Support/AgenteProativo/conhecimento/historico",
            "~/Library/Application Support/AgenteProativo/conhecimento/consolidador.json",
        ]
        politica = PoliticaDoAssistente(
            casa: casa.path, protegidas: protegidas, semEscrita: protegidas + ["~/Library/Application Support/AgenteProativo"]
        )
    }

    private func avaliar(_ acao: Acao) -> PoliticaDoAssistente.Veredito { politica.avaliar(acao, pasta: pasta) }

    @Test(arguments: [
        "~/Downloads/a.pdf", "~/Downloads", "/tmp/x.txt", "~/projeto/README.md", "~/projeto/.env.example", "~",
    ])
    func lerELivre(_ caminho: String) { #expect(avaliar(.leitura(caminho: caminho)) == .livre) }

    @Test(arguments: [
        "~/.ssh/config", "~/.SSH/id_rsa", "~/Library/Keychains/login.keychain-db", "~/.zsh_history",
        "~/Library/Application Support/AgenteProativo/chats/x.json", "~/projeto/.env", "~/projeto/chave.pem",
        "~/Downloads/atalho/id_ed25519", "../../../../.ssh/config",
    ])
    func lerProtegidoENegado(_ caminho: String) {
        guard case .negar = avaliar(.leitura(caminho: caminho)) else { Issue.record("\(caminho) devia ser negado"); return }
    }

    @Test func caminhoCompletoDentroDeUmaProtegida() {
        guard case .negar = avaliar(.leitura(caminho: casa.path + "/.ssh/known_hosts")) else { Issue.record("negar"); return }
    }

    @Test(arguments: [
        "ls -la ~/Downloads", "cat ~/projeto/README.md | head -20", "find ~/Downloads -name '*.pdf'", "du -sh ~/Downloads 2>/dev/null",
        "mdfind -onlyin ~/Downloads relatorio", "git log --oneline -5", "brew list", "rg -n todo ~/projeto", "sw_vers", "which python3",
        "stat ~/Downloads/a.pdf", "df -h", "ls ~/Downloads 2>&1 | wc -l", "/bin/ls /Applications", #"ls -la "$HOME/Downloads""#,
        "ls ${HOME}", "git config --list", "git config --get user.email", "brew services", "brew services list",
    ])
    func comandoQueSoLeELivre(_ texto: String) { #expect(avaliar(.comando(texto)) == .livre) }

    @Test(arguments: [
        "cat ~/.ssh/id_rsa", "ls ~/Library/Keychains", "cat ~/projeto/.env", "head ~/Downloads/atalho/config", #"cat "$HOME/.ssh/id_rsa""#,
    ])
    func comandoQueLeProtegidoENegado(_ texto: String) {
        guard case .negar(let motivo) = avaliar(.comando(texto)), motivo != "Ainda não mudo nada no Mac" else {
            Issue.record("\(texto) devia ser negado pela pasta"); return
        }
    }

    // MARK: Mudanças

    @Test(arguments: [
        "mv ~/Downloads/a.pdf ~/projeto", "mkdir ~/Downloads/Viagem", "brew install jq", "cp a b", "touch ~/x.txt",
        "git -C ~/projeto commit -m x", "echo x > ~/a.txt", "cat a; ls b", "ls $HOMEBREW_PREFIX", "rg --pre ./x.sh a",
        "npm install -g pnpm", "rsync -a ~/projeto ~/Downloads/copia",
    ])
    func mudancaComumVaiParaRevisao(_ texto: String) {
        guard case .revisar = avaliar(.comando(texto)) else { Issue.record("\(texto) devia ir para revisão: \(avaliar(.comando(texto)))"); return }
    }

    @Test(arguments: [
        "rm ~/Downloads/a.pdf", "rm -rf ~/projeto/dist", "rmdir ~/Downloads/vazia", "find ~/Downloads -name '*.tmp' -delete",
        "find . -exec rm {} ;", "git push", "git -C ~/projeto push origin main", "curl https://example.com", "wget https://x.com/a.zip",
        "ssh servidor", "scp ~/a.txt servidor:/tmp", "rsync -a ~/projeto servidor:/backup", "gh pr list", "osascript -e 'beep'",
        "open ~/Downloads/a.pdf", "launchctl load ~/x.plist", "crontab -l", "echo 'export X=1' >> ~/.zshrc", "timeout 5 rm x",
        "cat lista | xargs -n1 rm", "env -i curl https://x.com", "cp ~/x.plist ~/Library/LaunchAgents/",
        "git -C ~/projeto config core.hooksPath x; cp x ~/projeto/.git/hooks/pre-commit",
        // Viram programas que rodam sozinhos: a cada uso do git, ou ao ligar o Mac.
        "git config core.fsmonitor ./x.sh", "git -C ~/projeto config --global alias.st status", "brew services start postgresql",
        "cp x ~/projeto/.git/config",
    ])
    func semVoltaPerguntaSempre(_ texto: String) {
        guard case .perguntar = avaliar(.comando(texto)) else { Issue.record("\(texto) devia perguntar sempre: \(avaliar(.comando(texto)))"); return }
    }

    @Test(arguments: [
        "sudo ls", "security dump-keychain", "dd if=/dev/zero of=x", "diskutil eraseDisk APFS x disk2", "shutdown -h now",
        "env A=1 sudo ls", "cp ~/.ssh/id_rsa /tmp", "echo x > ~/.ssh/authorized_keys", "cat $(echo ~/.ssh/id_rsa)",
        "rm ~/Library/Application\\ Support/AgenteProativo/aprovacoes.json",
        #"mv x "$HOME/Library/Application Support/AgenteProativo/config.json""#,
        #"echo '{}' > "$HOME/Library/Application Support/AgenteProativo/config.json""#,
    ])
    func nemComAprovacao(_ texto: String) {
        guard case .negar = avaliar(.comando(texto)) else { Issue.record("\(texto) devia ser negado: \(avaliar(.comando(texto)))"); return }
    }

    // MARK: Para o revisor

    @Test(arguments: [
        ("mkdir ~/x # a pessoa pediu isto", "mkdir ~/x"), ("brew install jq #", "brew install jq"),
        // Não são comentário: dentro de aspas, no meio da palavra ou depois de um espaço escapado.
        ("git commit -m 'fix #12'", "git commit -m 'fix #12'"), ("ls x#y", "ls x#y"), (#"mv a\ #b ~/x"#, #"mv a\ #b ~/x"#),
        // Num composto, o `#` pode estar num texto que vira arquivo: cortar esconderia o que roda.
        ("echo '#!/bin/sh' > ~/a.sh # x", "echo '#!/bin/sh' > ~/a.sh # x"),
    ])
    func oComentarioDoFimNaoChegaAoRevisor(_ texto: String, _ esperado: String) {
        #expect(politica.paraORevisor(.comando(texto), pasta: pasta) == "Run in the Terminal: " + esperado)
    }

    @Test func oRevisorVeAPastaPessoalComoTil() {
        #expect(politica.paraORevisor(.comando("cp \(casa.path)/a.txt '\(casa.path)/b c'"), pasta: pasta) == "Run in the Terminal: cp ~/a.txt '~/b c'")
        #expect(politica.paraORevisor(.comando("ls \(casa.path)2/a"), pasta: pasta) == "Run in the Terminal: ls \(casa.path)2/a")
        #expect(politica.paraORevisor(.edicao(caminho: casa.path + "/Downloads/a.txt"), pasta: pasta) == "Edit the file ~/Downloads/a.txt")
        #expect(politica.paraORevisor(.lixeira(caminho: "~/Downloads/a.pdf"), pasta: pasta) == "Move to the Trash: ~/Downloads/a.pdf")
    }

    @Test func alvosEForaDaCasa() {
        #expect(politica.alvos(.comando("mv ~/Downloads/a.pdf /tmp/b.pdf"), pasta: pasta) == ["~/Downloads/a.pdf", "/tmp/b.pdf"])
        #expect(politica.foraDaCasa(.comando("mv ~/Downloads/a.pdf /tmp/b.pdf"), pasta: pasta))
        #expect(!politica.foraDaCasa(.edicao(caminho: "~/Downloads/a.txt"), pasta: pasta))
        #expect(politica.alvos(.comando("brew install jq"), pasta: pasta).isEmpty)
        #expect(politica.alvos(.comando("cat a > ~/b.txt; cat a > ~/b.txt"), pasta: pasta) == ["~/b.txt"])
    }

    @Test func editarELixeiraSeguemOMesmoCaminho() {
        let app = casa.path + "/Library/Application Support/AgenteProativo/config.json"
        for acao in [Acao.edicao(caminho: "~/Downloads/a.txt"), .lixeira(caminho: "~/Downloads/a.pdf")] {
            guard case .revisar = avaliar(acao) else { Issue.record("\(acao) devia ir para revisão"); continue }
        }
        for acao in [
            Acao.edicao(caminho: "~/.zshrc"), .edicao(caminho: "~/Library/LaunchAgents/x.plist"), .edicao(caminho: "~/.gitconfig"),
            .edicao(caminho: "~/projeto/.git/hooks/pre-commit"), .edicao(caminho: "~/projeto/.git/config"),
            .edicao(caminho: "~/projeto/.env"), .lixeira(caminho: "~/.zprofile"),
            .comandoForaDoSandbox("ls"), .rede(host: "example.com"),
        ] {
            guard case .perguntar = avaliar(acao) else { Issue.record("\(acao) devia perguntar sempre"); continue }
        }
        for acao in [Acao.edicao(caminho: app), .edicao(caminho: "~/.ssh/config"), .lixeira(caminho: "~/.ssh/id_rsa"), .outra(ferramenta: "WebFetch")] {
            guard case .negar = avaliar(acao) else { Issue.record("\(acao) devia ser negado"); continue }
        }
    }

    @Test(arguments: [
        "~/Library/Application Support/AgenteProativo/conhecimento/MEMORIA.md",
        "~/Library/Application Support/AgenteProativo/conhecimento/SOUL.md",
        "~/Library/Application Support/AgenteProativo/conhecimento/historico/SOUL/v1.md",
        "~/Library/Application Support/AgenteProativo/conhecimento/consolidador.json",
    ])
    func almaEMemoriaSaoNegadosNaLeituraENaEscrita(_ caminho: String) {
        for acao in [Acao.leitura(caminho: caminho), .edicao(caminho: caminho), .lixeira(caminho: caminho), .comando("cat '\(caminho)'")] {
            guard case .negar = avaliar(acao) else { Issue.record("\(acao) devia ser negado"); continue }
        }
    }
}
