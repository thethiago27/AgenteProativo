import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

/// Sessões inventadas, no formato de cada programa.
@Suite struct SessoesTests {
    private let casa: URL
    private let projetos: ProjetosLocais
    private let longa = "A causa era o relógio do CI. " + String(repeating: "Detalhe da solução. ", count: 15)

    init() throws {
        casa = FileManager.default.temporaryDirectory.appendingPathComponent("sessoes-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: casa, withIntermediateDirectories: true)
        projetos = ProjetosLocais(casa: casa, ignorarTemporarios: false)
    }

    private func gravar(_ linhas: [[String: Any]], em caminho: String) throws -> URL {
        let arquivo = casa.appendingPathComponent(caminho)
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        let texto = try linhas.map { String(decoding: try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self) }
        try Data(texto.joined(separator: "\n").utf8).write(to: arquivo)
        return arquivo
    }

    private func claude(_ tipo: String, _ conteudo: Any, extra: [String: Any] = [:]) -> [String: Any] {
        ["type": tipo, "cwd": "/codigo/site", "timestamp": "2026-12-01T10:00:00.000Z", "message": ["content": conteudo]]
            .merging(extra) { $1 }
    }

    @Test func claudeFicaSoComOPedidoEARespostaFinal() throws {
        let arquivo = try gravar([
            claude("user", "<system-reminder>contexto do programa</system-reminder>por que o teste falha no CI?"),
            claude("assistant", [["type": "thinking", "thinking": "hmm"], ["type": "text", "text": "Vou olhar os logs."]]),
            claude("assistant", [["type": "tool_use", "name": "Bash"]]),
            claude("user", [["type": "tool_result", "content": "saída enorme"]], extra: ["toolUseResult": "x"]),
            claude("assistant", [["type": "text", "text": longa]]),
            claude("user", "<local-command-stdout>ok</local-command-stdout>"),
            claude("user", "isto é de um subagente", extra: ["isSidechain": true]),
            claude("user", "<command-name>/plan</command-name><command-args>agora corrija o relógio</command-args>"),
            claude("assistant", [["type": "text", "text": "Corrigido."]]),
        ], em: "s.jsonl")

        let sessao = try FonteClaude(projetos: projetos).ler(arquivo)

        #expect(sessao.pasta == "/codigo/site")
        #expect(sessao.turnos.map(\.pedido) == ["por que o teste falha no CI?", "agora corrija o relógio"])
        #expect(sessao.turnos.map(\.resposta) == [longa, "Corrigido."])
    }

    @Test func claudeIgnoraSessaoAbertaPorPrograma() throws {
        let arquivo = try gravar([
            claude("user", "resolva a issue", extra: ["entrypoint": "sdk-ts"]),
            claude("assistant", [["type": "text", "text": longa]], extra: ["entrypoint": "sdk-ts"]),
        ], em: "s.jsonl")

        #expect(try FonteClaude(projetos: projetos).ler(arquivo).turnos.isEmpty)
    }

    @Test(arguments: [
        ["type": "tool_use", "name": "mcp__memoria__buscar_pessoal", "input": ["pergunta": "voo"]],
        ["type": "tool_use", "name": "Bash", "input": ["command": "memoria buscar --pessoal voo"]],
    ] as [[String: any Sendable]])
    func claudeParaDeIndexarDepoisDeLerEmail(uso: [String: any Sendable]) throws {
        let antes = [claude("user", "por que o teste falha no CI?"), claude("assistant", [["type": "text", "text": longa]])]
        let depois = [
            claude("assistant", [["type": "text", "text": "Seu voo é às 9h, código ABC."]]),
            claude("user", "e agora ajuste o site"), claude("assistant", [["type": "text", "text": longa]]),
        ]
        let direto = try gravar(antes + [claude("user", "que horas é meu voo?"), claude("assistant", [uso])] + depois, em: "a.jsonl")
        #expect(try FonteClaude(projetos: projetos).ler(direto).turnos.map(\.pedido) == ["por que o teste falha no CI?"])

        // Quem leu foi um subagente, num arquivo à parte. Só a hora liga os dois.
        let tarde = ["timestamp": "2026-12-01T11:00:00.000Z"]
        let conversa = try gravar(
            antes + [claude("user", "que horas é meu voo?"), claude("assistant", [["type": "tool_use", "name": "Agent"]])] + depois.map { $0.merging(tarde) { $1 } },
            em: "b.jsonl"
        )
        _ = try gravar([claude("assistant", [uso], extra: ["timestamp": "2026-12-01T10:30:00.000Z", "isSidechain": true])], em: "b/subagents/agent-1.jsonl")
        #expect(try FonteClaude(projetos: projetos).ler(conversa).turnos.map(\.pedido) == ["por que o teste falha no CI?"])
    }

    @Test func citarONomeDaFerramentaNaoCortaASessao() throws {
        let arquivo = try gravar([
            claude("user", "o que faz buscar_pessoal?"), claude("assistant", [["type": "tool_use", "name": "Read", "input": ["file_path": "buscar_pessoal.md"]]]),
            claude("assistant", [["type": "text", "text": longa]]),
        ], em: "s.jsonl")
        #expect(try FonteClaude(projetos: projetos).ler(arquivo).turnos.count == 1)
    }

    private func codex(_ tipo: String, _ corpo: [String: Any]) -> [String: Any] {
        ["type": tipo, "timestamp": "2026-12-01T10:00:00.000Z", "payload": corpo]
    }

    @Test func codexUsaOPedidoLimpoEARespostaInformada() throws {
        let arquivo = try gravar([
            codex("session_meta", ["cwd": "/codigo/site", "originator": "codex-tui", "source": "cli"]),
            codex("response_item", ["type": "message", "role": "user", "content": [["type": "input_text", "text": "contexto injetado"]]]),
            codex("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "content": [["type": "text", "text": "suba o site"]]]]),
            codex("response_item", ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "Vou compilar."]]]),
            codex("response_item", ["type": "function_call", "name": "shell"]),
            codex("event_msg", ["type": "task_complete", "last_agent_message": longa]),
        ], em: ".codex/sessions/2026/12/01/rollout-a.jsonl")
        let fonte = FonteCodex(projetos: projetos)

        #expect(fonte.arquivos().map(\.lastPathComponent) == [arquivo.lastPathComponent])
        let sessao = try fonte.ler(arquivo)
        #expect(sessao.turnos.map(\.pedido) == ["suba o site"])
        #expect(sessao.turnos.map(\.resposta) == [longa])
    }

    @Test func codexIgnoraSubagente() throws {
        let arquivo = try gravar([
            codex("session_meta", ["cwd": "/x", "originator": "codex-tui", "source": ["subagent": ["thread_spawn": [:]]]]),
            codex("event_msg", ["type": "item_completed", "item": ["type": "UserMessage", "content": [["type": "text", "text": "tarefa"]]]]),
            codex("event_msg", ["type": "task_complete", "last_agent_message": longa]),
        ], em: "rollout-b.jsonl")

        #expect(try FonteCodex(projetos: projetos).ler(arquivo).turnos.isEmpty)
    }

    @Test func kiroDeixaRaciocinioESubagenteDeFora() throws {
        func linha(_ corpo: [String: Any]) -> [String: Any] { ["timestamp": "2026-12-01T10:00:00.000Z", "payload": corpo] }
        let pasta = ".kiro/sessions/area/sess_1"
        _ = try gravar([["workspacePaths": ["/codigo/app"]]], em: pasta + "/session.json")
        let arquivo = try gravar([
            linha(["type": "user", "content": "crie a tela de login"]),
            linha(["type": "assistant", "operationType": "Reasoning", "content": "pensando"]),
            linha(["type": "sub_agent_start"]),
            linha(["type": "assistant", "operationType": "Say", "content": "fala do subagente"]),
            linha(["type": "sub_agent_complete"]),
            linha(["type": "assistant", "operationType": "Say", "content": longa]),
        ], em: pasta + "/messages.jsonl")
        let fonte = FonteKiro(projetos: projetos)

        #expect(fonte.arquivos().map { $0.resolvingSymlinksInPath().path } == [arquivo.path])
        let sessao = try fonte.ler(arquivo)
        #expect(sessao.pasta == "/codigo/app")
        #expect(sessao.turnos.map(\.resposta) == [longa])
    }

    @Test func viraDocumentoSoOQueEnsinaETitulaComOAssunto() {
        let data = Date(timeIntervalSince1970: 0)
        let documentos = Conversas.documentos(
            [
                Turno(pedido: "como faço o deploy deste site na Cloudflare?", resposta: longa, data: data),
                Turno(pedido: "sim", resposta: longa + " Publicado.", data: data),
                Turno(pedido: "obrigado", resposta: "De nada.", data: data),
            ],
            escopo: "dono/site", pasta: "/codigo/site", etiquetas: ["site", "claude"]
        )

        #expect(documentos.map(\.titulo) == Array(repeating: "como faço o deploy deste site na Cloudflare?", count: 2))
        #expect(documentos.allSatisfy { $0.tipo == .conversa && $0.pasta == "/codigo/site" })
        #expect(documentos[1].texto.hasPrefix("Pedido: sim\n\nResposta: "))
        #expect(Conversas.cortar(String(repeating: "a", count: 100), 10) == "aaaaaaa […] aaa")
    }

    @Test func pedidoDeMaquinaNaoEPedidoESkillViraNome() {
        #expect(Conversas.pedido("[RUNTIME] KiroCrew dashboard") == nil)
        #expect(Conversas.pedido("<task-notification>x</task-notification>") == nil)
        #expect(Conversas.pedido("[$impeccable](/Users/x/.agents/skills/impeccable/SKILL.md) melhore a tela") == "impeccable melhore a tela")

        let curto = Conversas.documentos(
            [Turno(pedido: "ok", resposta: "Publiquei o site.\n" + longa, data: .distantPast)],
            escopo: Escopo.global, pasta: nil, etiquetas: []
        )
        #expect(curto.map(\.titulo) == ["Publiquei o site."])
    }

    @Test func repositorioEntregaREADMEDocsECommitsComCorpo() async throws {
        let repo = casa.appendingPathComponent("codigo/site")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try Data("# Site".utf8).write(to: repo.appendingPathComponent("README.md"))
        try Data("deploy".utf8).write(to: repo.appendingPathComponent("docs/deploy.md"))
        try Data("fora".utf8).write(to: repo.appendingPathComponent("notas.md"))
        let corpo = "O relógio do CI adiantava e o token parecia vencido. Passamos a tolerar um minuto de diferença."
        for comando in [
            ["init", "-q"], ["config", "user.email", "eu@exemplo.com"], ["config", "user.name", "Eu"],
            ["config", "commit.gpgsign", "false"], ["add", "."],
            ["commit", "-q", "-m", "corrige o relógio", "-m", corpo], ["commit", "-q", "--allow-empty", "-m", "sem corpo"],
            ["commit", "-q", "--allow-empty", "-m", "de outra pessoa", "-m", corpo, "--author", "Ela <ela@exemplo.com>"],
        ] {
            _ = try await Comando.rodar("/usr/bin/git", ["-C", repo.path] + comando, ambiente: ["HOME": casa.path])
        }
        let fonte = FonteDeRepositorio(projetos: projetos) { [repo.path, repo.path, "/nao/existe"] }

        var documentos: [Documento] = []
        for origem in try await fonte.origens() { documentos += try await fonte.documentos(de: origem) }

        #expect(documentos.map(\.titulo) == ["README.md (site)", "deploy.md (site)", "corrige o relógio"])
        #expect(documentos.last?.tipo == .solucao)
        #expect(documentos.last?.texto == corpo)
    }

    @Test func doAgenteSoEntraOQueVeioDeAutorConfiavel() async throws {
        let memoria = MemoriaEmArquivo(arquivo: casa.appendingPathComponent("estado.json"))
        func registro(_ titulo: String, confiavel: Bool, _ situacao: Situacao) throws -> Registro {
            let evento = Evento(
                id: titulo, assunto: titulo, repositorio: try #require(Repositorio("Dono/Site")), tipo: .issue,
                titulo: titulo, detalhe: "detalhe", url: "https://exemplo", autorConfiavel: confiavel
            )
            return Registro(quando: .now, evento: evento, situacao: situacao, detalhe: "troquei a versão")
        }
        var estado = Estado()
        estado.historico = [
            try registro("publicado", confiavel: true, .publicado), try registro("desfeito", confiavel: true, .desfeito),
            try registro("de fora", confiavel: false, .publicado), try registro("falhou", confiavel: true, .falhou),
        ]
        try memoria.salvar(estado)
        let fonte = FonteDoAgente(memoria: memoria)

        var documentos: [Documento] = []
        for origem in try await fonte.origens() { documentos += try await fonte.documentos(de: origem) }

        #expect(documentos.map(\.titulo) == ["publicado", "desfeito"])
        #expect(documentos.allSatisfy { $0.escopo == "dono/site" })
        #expect(documentos[1].texto.contains("Você desfez"))
        #expect(!documentos[1].texto.contains("troquei a versão"))
    }

    @Test func soOArquivoApagadoEGuardado() throws {
        let arquivo = try gravar([["a": 1]], em: "s.jsonl")
        let fonte = FonteClaude(projetos: projetos)
        #expect(!fonte.guarda(arquivo.path))
        try FileManager.default.removeItem(at: arquivo)
        #expect(fonte.guarda(arquivo.path))
    }
}
