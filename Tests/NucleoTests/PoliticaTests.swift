import Foundation
import Testing
@testable import Dominio

@Suite struct PoliticaTests {
    let politica = PoliticaDeAutonomia(aprovacoesParaConfiar: 3)
    let pasta: URL

    init() throws {
        pasta = FileManager.default.temporaryDirectory.appendingPathComponent("politica-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta.appendingPathComponent("src"), withIntermediateDirectories: true)
    }

    private func comando(_ texto: String, aprovacoes: Int = 0) -> Veredito {
        politica.avaliar(.comando(texto), pasta: pasta, aprovacoes: aprovacoes)
    }

    @Test(arguments: [
        "npm test", "npm ci && npm test", "git diff", "git log --oneline -5", "npm run lint -- --max-warnings=0",
        "python -m pytest -k 'nome com espaço'", "vendor/bin/phpunit tests", "npm run config",
        "npm test | tail -50", "cat src/a.ts | head -20 | wc -l", "git status && rg --files | head",
        "rg 'curl|wget' src", "rg -n \"foo(bar)|baz\" src", "rg -tts nome src", "nl -ba src/a.ts",
        "sed -n '1,200p' src/a.ts", "sed -n 10p src/a.ts", "sed -n '1,20p;40,$p' src/a.ts", "nl -ba a.ts | sed -n '5,9p'",
    ])
    func livres(_ texto: String) { #expect(comando(texto) == .permitir) }

    @Test(arguments: [
        "npm install left-pad", "rm -rf dist", "cat /etc/passwd", "cat ../../segredo", "cat ~/.zshrc", "npm test; ls",
        "npm test || ls", "cat a | tee b", "cat a |", "| cat a", "cat a && ", "echo $(whoami)", "npm test > saida.txt", "npm test & ls", "git -c core.pager=x log",
        "git diff --output=/tmp/x", "python -c 'print(1)'", "ls \\\n/etc", "cat 'aberta",
        "cat \"$HOME/x\"", "cat \"`id`\"", "cat a | cat /etc/passwd", "rg x ../..",
        // Opções que executam ou gravam, em programas que no mais só leem.
        "rg --pre ./x.sh a", "rg --pre=./x.sh a", "rg --hostname-bin ./x a", "rg -z a", "rg -nz a", "rg --search-zip a",
        "sed -i s/a/b/ a.ts", "sed -n 'w saida.txt' a.ts", "sed -n '1e id' a.ts", "sed -n -i 1p a.ts", "sed -n 1p -i a.ts",
        "sed -n --in-place 1p a.ts", "sed 1p a.ts", "sed -n -f roteiro a.ts", "sed -n '1,5p;w x' a.ts", "sed -n '1p\nw x' a.ts",
    ])
    func perguntam(_ texto: String) {
        guard case .perguntar = comando(texto) else { Issue.record("\(texto) devia perguntar"); return }
    }

    @Test(arguments: [
        "git push", "git -C . push origin main", "npm publish", "curl http://x.com", "npm test && gh pr merge 1",
        "ls; curl x", "echo $(security dump-keychain)", "/usr/bin/curl x", "env A=1 sudo ls", "cat a | xargs curl",
        "git config core.hooksPath x", "'curl' x", "cat a | gh api x", "npm test | xargs git push", "cat 'a' && \"sudo\" ls",
        "cat \"$X\" | curl x", "rg 'a|b' src | /usr/bin/ssh h",
    ])
    func proibidosMesmoComAprovacoes(_ texto: String) {
        guard case .negar = comando(texto, aprovacoes: 99) else { Issue.record("\(texto) devia ser negado"); return }
    }

    @Test func foraDoSandboxOuDaListaNuncaNemComAprovacoes() {
        #expect(politica.avaliar(.comandoForaDoSandbox("npm test"), pasta: pasta, aprovacoes: 99) == .negar("Comando fora do sandbox não é permitido ao agente"))
        #expect(politica.avaliar(.rede(host: "example.com"), pasta: pasta, aprovacoes: 99) == .negar("example.com não está nos domínios liberados"))
    }

    @Test func confiancaPromoveSoDepoisDoMinimo() {
        #expect(comando("npm install", aprovacoes: 2) != .permitir)
        #expect(comando("npm install", aprovacoes: 3) == .permitir)
    }

    @Test func edicaoFicaDentroDaPasta() throws {
        func editar(_ caminho: String) -> Veredito { politica.avaliar(.edicao(caminho: caminho), pasta: pasta, aprovacoes: 99) }
        #expect(editar("src/novo.ts") == .permitir)
        #expect(editar(pasta.appendingPathComponent("src/a/b/novo.ts").path) == .permitir)
        #expect(editar(".env.example") == .permitir)

        try FileManager.default.createSymbolicLink(at: pasta.appendingPathComponent("fuga"), withDestinationURL: URL(fileURLWithPath: "/etc"))
        try FileManager.default.createSymbolicLink(at: pasta.appendingPathComponent("quebrado"), withDestinationURL: URL(fileURLWithPath: "/tmp/nao-existe-\(UUID())"))
        for caminho in ["../fora.ts", "/etc/hosts", "fuga/hosts", "quebrado", ".git/hooks/pre-push", ".git", ".env", "chave.pem", pasta.path + "-irma/x"] {
            guard case .negar = editar(caminho) else { Issue.record("\(caminho) devia ser negado"); continue }
        }
    }

    @Test func publicacao() {
        #expect(politica.avaliarPublicacao(["src/a.ts"]) == .permitir)
        guard case .perguntar = politica.avaliarPublicacao([".github/workflows/ci.yml"]) else { Issue.record("workflow"); return }
        guard case .negar = politica.avaliarPublicacao(["api/.env.production"]) else { Issue.record("segredo"); return }
        guard case .negar = politica.avaliarPublicacao((0..<31).map { "f\($0)" }) else { Issue.record("tamanho"); return }
    }

    @Test(arguments: ["a", "a/b/c", "../b", "a/ b", "a/", "a/..", "a/b?x=1"])
    func repositorioInvalido(_ texto: String) { #expect(Repositorio(texto) == nil) }
}
