import Foundation
import Testing
@testable import Dominio

@Suite struct MoldeTests {
    let pasta = URL(fileURLWithPath: "/Users/voce/Library/Caches/AgenteProativo/chat")
    let politica = PoliticaDoAssistente(
        casa: "/Users/voce", protegidas: ["~/.ssh"], semEscrita: ["~/.ssh", "~/Library/Application Support/AgenteProativo"]
    )

    private func molde(_ acao: Acao) -> Molde? { Molde.de(acao, politica: politica, pasta: pasta) }
    private func molde(_ comando: String) -> Molde? { molde(.comando(comando)) }

    @Test func instalarQualquerPacoteEOMesmoMolde() {
        #expect(molde("brew install jq") == Molde(operacao: "brew install", pastas: []))
        #expect(molde("brew install jq") == molde("brew install wget"))
        #expect(molde("npm install -g pnpm") == molde("npm install -g typescript"))
    }

    @Test func outraOperacaoOuOutrasOpcoesSaoOutroMolde() {
        #expect(molde("brew uninstall jq") == Molde(operacao: "brew uninstall", pastas: []))
        #expect(molde("brew install --cask firefox") == Molde(operacao: "brew install --cask", pastas: []))
        #expect(molde("npm install -g pnpm") != molde("npm install pnpm"))
        // Apagar o que sobra no destino não é a cópia que você aprovou.
        #expect(molde("rsync -a --delete ~/projeto/ ~/Downloads/copia/") == Molde(operacao: "rsync --delete -a", pastas: ["~/projeto", "~/Downloads"]))
        #expect(molde("rsync -a ~/projeto/ ~/Downloads/copia/") == Molde(operacao: "rsync -a", pastas: ["~/projeto", "~/Downloads"]))
        // Com `PATH` na frente, rodaria outro `brew`.
        #expect(molde("HOMEBREW_NO_AUTO_UPDATE=1 brew install jq") == Molde(operacao: "HOMEBREW_NO_AUTO_UPDATE=1 brew install", pastas: []))
        #expect(molde("PATH=/tmp/x brew install jq") != molde("brew install jq"))
    }

    @Test func moverEntreAsMesmasPastasEOMesmoMolde() {
        let esperado = Molde(operacao: "mv", pastas: ["~/Downloads", "~/Documents"])
        #expect(molde("mv ~/Downloads/a.pdf ~/Documents") == esperado)
        #expect(molde("mv ~/Downloads/Fotos/b.jpg ~/Documents/Viagem/") == esperado)
        #expect(molde(#"mv "$HOME/Downloads/c d.pdf" ~/Documents"#) == esperado)
        #expect(molde(#"mv ~/Downloads/Minha\ Pasta/e.pdf ~/Documents"#) == esperado)
        // Outra pasta, ou o caminho contrário, é outra permissão.
        #expect(molde("mv ~/Downloads/a.pdf ~/Desktop") == Molde(operacao: "mv", pastas: ["~/Downloads", "~/Desktop"]))
        #expect(molde("mv ~/Documents/a.pdf ~/Downloads") != esperado)
    }

    @Test func foraDaPastaPessoalEDentroDaLibrary() {
        #expect(molde("cp /tmp/a.txt /tmp/b.txt") == Molde(operacao: "cp", pastas: ["/tmp"]))
        // A Library guarda os dados de todos os apps: o molde desce um nível.
        #expect(molde(.edicao(caminho: "~/Library/Preferences/com.exemplo.plist")) == Molde(operacao: "editar", pastas: ["~/Library/Preferences"]))
        #expect(molde(.edicao(caminho: "~/Library/Application Support/Code/User/settings.json"))
            == Molde(operacao: "editar", pastas: ["~/Library/Application Support"]))
        #expect(molde("mkdir ~/Viagem") == Molde(operacao: "mkdir", pastas: ["~/Viagem"]))
    }

    @Test func editarEMoverParaALixeira() {
        #expect(molde(.edicao(caminho: "~/Downloads/notas/a.txt")) == Molde(operacao: "editar", pastas: ["~/Downloads"]))
        #expect(molde(.edicao(caminho: "/Users/voce/Downloads/b.txt")) == Molde(operacao: "editar", pastas: ["~/Downloads"]))
        #expect(molde(.lixeira(caminho: "~/Downloads/a.pdf")) == Molde(operacao: "lixeira", pastas: ["~/Downloads"]))
        #expect(molde(.lixeira(caminho: "~/Downloads/a.pdf")) != molde(.lixeira(caminho: "~/Documents/a.pdf")))
    }

    @Test(arguments: [
        // Compostos: não dá para saber tudo o que roda.
        "cat a; ls b", "echo x > ~/a.txt", "mkdir ~/a && touch ~/a/b",
        // As exceções, que perguntam sempre.
        "rm ~/Downloads/a.pdf", "curl -O https://exemplo.com/a.zip", "open ~/Downloads/a.pdf", "brew services start postgresql",
        "git config core.hooksPath ~/ganchos",
        // Rodam um código escrito na hora, ou mudam o Mac de mil jeitos.
        "python3 organizar.py", "sh -c 'mkdir x'", "make install", "npm run build", "defaults write com.apple.dock autohide -bool true",
        // Outro programa com o mesmo nome, ou um embrulho na frente.
        "./brew install jq", "/opt/homebrew/bin/brew install jq", "env brew install jq", "timeout 60 brew install jq",
        // O subcomando não dá para saber.
        "git -C ~/projeto commit -m x",
        // Livre ou negado: não passa pelo molde.
        "ls ~/Downloads", "sudo ls", "cp ~/.ssh/id_rsa /tmp",
    ])
    func comandoSemMolde(_ texto: String) {
        #expect(molde(texto) == nil, "\(texto) não devia virar molde")
    }

    @Test(arguments: [
        Acao.rede(host: "exemplo.com"), .comandoForaDoSandbox("mkdir ~/x"), .edicao(caminho: "~/.zshrc"),
        .edicao(caminho: "~/Library/LaunchAgents/x.plist"), .lixeira(caminho: "~/.zprofile"), .leitura(caminho: "~/a.txt"),
        .outra(ferramenta: "WebFetch"), .edicao(caminho: "~/.ssh/config"),
    ])
    func acaoSemMolde(_ acao: Acao) {
        #expect(molde(acao) == nil, "\(acao) não devia virar molde")
    }

    @Test func textoDaAbaPermissoes() {
        #expect(Molde(operacao: "mv", pastas: ["~/Downloads", "~/Documents"]).texto == "mv ~/Downloads → ~/Documents")
        #expect(Molde(operacao: "brew install", pastas: []).texto == "brew install")
    }
}
