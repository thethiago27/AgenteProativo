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
    ])
    func livres(_ texto: String) { #expect(comando(texto) == .permitir) }

    @Test(arguments: [
        "npm install left-pad", "rm -rf dist", "cat /etc/passwd", "cat ../../segredo", "cat ~/.zshrc", "npm test; ls",
        "npm test | tail", "echo $(whoami)", "npm test > saida.txt", "npm test & ls", "git -c core.pager=x log",
        "git diff --output=/tmp/x", "python -c 'print(1)'", "ls \\\n/etc", "cat 'aberta",
    ])
    func perguntam(_ texto: String) {
        guard case .perguntar = comando(texto) else { Issue.record("\(texto) devia perguntar"); return }
    }

    @Test(arguments: [
        "git push", "git -C . push origin main", "npm publish", "curl http://x.com", "npm test && gh pr merge 1",
        "ls; curl x", "echo $(security dump-keychain)", "/usr/bin/curl x", "env A=1 sudo ls", "cat a | xargs curl",
        "git config core.hooksPath x", "'curl' x",
    ])
    func proibidosMesmoComAprovacoes(_ texto: String) {
        guard case .negar = comando(texto, aprovacoes: 99) else { Issue.record("\(texto) devia ser negado"); return }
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
