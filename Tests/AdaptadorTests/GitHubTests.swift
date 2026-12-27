import Foundation
import Testing
@testable import Dominio
@testable import Infra

@Suite struct GitHubTests {
    private let repositorio = Repositorio("dono/projeto")!

    @Test func soAFalhaMaisRecenteDoProprioRepositorio() throws {
        func execucao(_ id: Int, _ branch: String, _ resultado: String, minuto: Int, origem: String = "Dono/Projeto") -> String {
            """
            {"id":\(id),"name":"CI","workflow_id":1,"head_branch":"\(branch)","conclusion":"\(resultado)",
             "created_at":"2026-12-27T10:\(minuto):00Z","html_url":"u","head_repository":{"full_name":"\(origem)"}}
            """
        }
        let json = "{\"workflow_runs\":[" + [
            execucao(1, "main", "failure", minuto: 10), execucao(2, "main", "success", minuto: 20),
            execucao(3, "agente/x", "failure", minuto: 30), execucao(4, "agente/x", "failure", minuto: 25),
            execucao(5, "outra", "failure", minuto: 40), execucao(6, "agente/y", "failure", minuto: 41, origem: "estranho/projeto"),
        ].joined(separator: ",") + "]}"
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        let execucoes = try decodificador.decode(FonteGitHub.Execucoes.self, from: Data(json.utf8)).workflow_runs
        let falhas = FonteGitHub.falhasAtuais(execucoes, repositorio: repositorio, principal: "main", desde: .distantPast)
        #expect(falhas.map(\.id) == [3])
    }

    @Test func clonaComitaEEnviaSemExporOGit() async throws {
        let raiz = FileManager.default.temporaryDirectory.appendingPathComponent("oficina-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: raiz) }
        let remoto = raiz.appendingPathComponent("remoto.git").path
        let semente = raiz.appendingPathComponent("semente").path
        try FileManager.default.createDirectory(atPath: semente, withIntermediateDirectories: true)
        let ambiente = ["PATH": "/usr/bin:/bin", "HOME": raiz.path]
        func git(_ argumentos: String...) async throws -> String { try await Comando.rodar("/usr/bin/git", argumentos, ambiente: ambiente) }
        _ = try await git("init", "--quiet", "--bare", "-b", "main", remoto)
        _ = try await git("init", "--quiet", "-b", "main", semente)
        try Data("oi\n".utf8).write(to: URL(fileURLWithPath: semente + "/a.txt"))
        _ = try await git("-C", semente, "add", ".")
        _ = try await git("-C", semente, "-c", "user.name=t", "-c", "user.email=t@t", "commit", "--quiet", "-m", "inicial")
        _ = try await git("-C", semente, "push", "--quiet", remoto, "main")

        let oficina = OficinaGit(github: ClienteGitHub(token: { "segredo" }), raiz: raiz.appendingPathComponent("tarefas"), endereco: { _ in "file://" + remoto })
        let evento = Evento(id: "1", assunto: "1", repositorio: repositorio, tipo: .issue, titulo: "#7 Correção: ação não salva!", detalhe: "", url: "", autorConfiavel: true)
        let bancada = try await oficina.clonar(evento, base: "main")
        #expect(bancada.branch.hasPrefix("agente/7-correcao-acao-nao-salva-"))
        #expect(try await oficina.arquivosAlterados(em: bancada).isEmpty)

        // Dentro da pasta existe só um ponteiro. O agente não alcança hooks nem configuração.
        var ehPasta: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: bancada.pasta.path + "/.git", isDirectory: &ehPasta) && !ehPasta.boolValue)
        try Data("isca".utf8).write(to: bancada.pasta.appendingPathComponent(".git"))

        try Data("tchau\n".utf8).write(to: bancada.pasta.appendingPathComponent("a.txt"))
        try Data("novo\n".utf8).write(to: bancada.pasta.appendingPathComponent("arquivo novo ã.txt"))
        #expect(try await Set(oficina.arquivosAlterados(em: bancada)) == ["a.txt", "arquivo novo ã.txt"])

        try await oficina.enviar(bancada, evento: evento)
        #expect(try await git("--git-dir", remoto, "show", "\(bancada.branch):a.txt") == "tchau\n")
        #expect(try await git("--git-dir", remoto, "show", "main:a.txt") == "oi\n")

        let controle = try String(contentsOf: bancada.raiz.appendingPathComponent("controle.git/config"), encoding: .utf8)
        #expect(!controle.contains("AUTHORIZATION") && !controle.contains("segredo"))
        await oficina.descartar(bancada)
        #expect(!FileManager.default.fileExists(atPath: bancada.raiz.path))
    }

    @Test func ambienteDoAgenteNaoLevaCredenciais() {
        let limpo = Ambiente.semCredenciais(["PATH": "/bin", "HOME": "/h", "ANTHROPIC_API_KEY": "x", "GITHUB_TOKEN": "x", "AWS_SECRET_ACCESS_KEY": "x"])
        #expect(limpo == ["PATH": "/bin", "HOME": "/h"])
    }

    @Test func leDataComMilissegundos() {
        let esperada = Date(timeIntervalSince1970: 1_798_365_600)
        #expect(MotorACP.data("2026-12-27T10:00:00.000Z") == esperada)
        #expect(MotorACP.data("2026-12-27T10:00:00Z") == esperada)
        #expect(MotorACP.data(.nulo) == nil)
    }
}
