import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct TraducaoDaTrilhaTests {
    @Test func traduzCadaTipoDeSessionUpdateDoAdaptador() {
        let texto = MotorACP.novidades(de: [
            "sessionUpdate": "agent_message_chunk",
            "content": ["type": "text", "text": "Olá mundo"],
        ])
        #expect(texto == [.texto("Olá mundo")])

        let pensamento = MotorACP.novidades(de: [
            "sessionUpdate": "agent_thought_chunk",
            "content": ["type": "text", "text": "Pensando passo a passo"],
        ])
        #expect(pensamento == [.pensamento("Pensando passo a passo")])

        let nativa = MotorACP.novidades(de: [
            "sessionUpdate": "tool_call",
            "toolCallId": "call-1",
            "kind": "execute",
            "title": "npm test",
            "status": "in_progress",
            "_meta": ["claudeCode": ["toolName": "Bash"]],
            "rawInput": ["command": "npm test"],
        ])
        #expect(nativa.count == 1)
        if case .ferramentaComecou(let id, let nome, let ehNativa, let tipo, let titulo, let entrada) = nativa[0] {
            #expect(id == "call-1")
            #expect(nome == "Bash")
            #expect(ehNativa == true)
            #expect(tipo == "execute")
            #expect(titulo == "npm test")
            #expect(entrada?.contains("npm test") == true)
        } else {
            Issue.record("Esperava ferramentaComecou")
        }

        let mcpConcluida = MotorACP.novidades(de: [
            "sessionUpdate": "tool_call",
            "toolCallId": "call-2",
            "kind": "other",
            "title": "ler_notas",
            "status": "completed",
            "_meta": ["claudeCode": ["toolName": "mcp__chat__ler_notas"]],
            "rawInput": ["consulta": "reunião"],
            "rawOutput": ["total": 3],
        ])
        #expect(mcpConcluida.count == 2)
        if case .ferramentaComecou(let id, let nome, let ehNativa, _, _, _) = mcpConcluida[0] {
            #expect(id == "call-2")
            #expect(nome == "ler_notas")
            #expect(ehNativa == false)
        } else {
            Issue.record("Esperava ferramentaComecou MCP")
        }
        if case .ferramentaMudou(let id, _, _, let saida, let sit, _) = mcpConcluida[1] {
            #expect(id == "call-2")
            #expect(sit == .concluida)
            #expect(saida?.contains("3") == true)
        } else {
            Issue.record("Esperava ferramentaMudou para status terminal")
        }

        let update = MotorACP.novidades(de: [
            "sessionUpdate": "tool_call_update",
            "toolCallId": "call-1",
            "status": "failed",
            "content": [
                ["type": "content", "content": ["type": "text", "text": "falha no teste"]],
            ],
        ])
        #expect(update.count == 1)
        if case .ferramentaMudou(let id, _, _, let saida, let sit, _) = update[0] {
            #expect(id == "call-1")
            #expect(sit == .falhou)
            #expect(saida == "falha no teste")
        } else {
            Issue.record("Esperava ferramentaMudou")
        }

        let plano = MotorACP.novidades(de: [
            "sessionUpdate": "plan",
            "entries": [
                ["content": "Ler arquivo", "status": "completed"],
                ["content": "Rodar testes", "status": "in_progress"],
            ],
        ])
        #expect(plano == [.plano(["[completed] Ler arquivo", "[in_progress] Rodar testes"])])

        let planoUpdate = MotorACP.novidades(de: [
            "sessionUpdate": "plan_update",
            "entries": [["content": "Publicar PR", "status": "pending"]],
        ])
        #expect(planoUpdate == [.plano(["[pending] Publicar PR"])])

        let uso = MotorACP.novidades(de: [
            "sessionUpdate": "usage_update",
            "used": 12000,
            "size": 200000,
        ])
        #expect(uso == [.uso(usados: 12000, tamanho: 200000)])

        let aviso = MotorACP.novidades(de: [
            "sessionUpdate": "available_commands_update",
            "availableCommands": [],
        ])
        #expect(aviso == [.aviso("available_commands_update")])
    }

    @Test func passoDePermissaoCobreCadaQuemESemOpcao() {
        let rastro = Rastro(origem: .conversa, sessao: "s1", chamada: "c1", motor: "claude")

        for quem in ["app", "sessao", "ninguem"] {
            let passo = MotorACP.passoDePermissao(
                ferramenta: "Bash", acao: .comando("npm test"),
                quemDecidiu: quem, resposta: quem == "ninguem" ? "reject_once" : "allow_once",
                opcoes: nil, duracao: 0.05, rastro: rastro
            )
            #expect(passo.tipo == .permissao)
            #expect(passo.campos["ferramenta"] == "Bash")
            #expect(passo.campos["acao"] == Acao.comando("npm test").descricao)
            #expect(passo.campos["quem"] == quem)
            #expect(passo.campos["opcoes"] == nil)
            #expect(passo.falhou == false)
        }

        let cancelada = MotorACP.passoDePermissao(
            ferramenta: "Bash", acao: .comando("rm -rf /tmp/x"),
            quemDecidiu: "sessao", resposta: "cancelled",
            opcoes: ["allow_always", "reject_always"], duracao: 0.12, rastro: rastro
        )
        #expect(cancelada.falhou == true)
        #expect(cancelada.campos["resposta"] == "cancelled")
        #expect(cancelada.campos["opcoes"] == "allow_always, reject_always")
    }

    @Test func camposDaSessaoAbertaRefleteAsOpcoesMontadas() {
        let opcoes: JSON = [
            "model": "sonnet",
            "effort": "medium",
            "tools": ["Bash", "Read", "Edit"],
            "sandbox": [
                "enabled": true,
                "network": ["allowedDomains": ["registry.npmjs.org", "pypi.org"]],
            ],
            "persistSession": false,
        ]
        let campos = MotorACP.camposDaSessaoAberta(
            opcoes: opcoes, processo: "conversas", nomesDoApp: ["ler_notas", "criar_rotina"]
        )
        #expect(campos["processo"] == "conversas")
        #expect(campos["modelo"] == "sonnet")
        #expect(campos["esforco"] == "medium")
        #expect(campos["nativas"] == "Bash, Read, Edit")
        #expect(campos["doApp"] == "criar_rotina, ler_notas")
        #expect(campos["sandbox"] == "sim")
        #expect(campos["dominios"] == "registry.npmjs.org, pypi.org")
        #expect(campos["persistSession"] == "nao")
    }

    @Test func traduzItensEAprovacoesDoCodex() {
        let cmdInicio = MotorCodex.novidades(metodo: "item/started", parametros: [
            "item": ["id": "i1", "type": "commandExecution", "command": "swift test"],
        ])
        #expect(cmdInicio.count == 1)
        if case .ferramentaComecou(let id, let nome, true, "command", "swift test", "swift test") = cmdInicio[0] {
            #expect(id == "i1")
            #expect(nome == "commandExecution")
        } else {
            Issue.record("Esperava commandExecution iniciado")
        }

        let cmdFim = MotorCodex.novidades(metodo: "item/completed", parametros: [
            "item": [
                "id": "i1", "type": "commandExecution", "command": "swift test",
                "status": "completed", "exitCode": 1, "aggregatedOutput": "1 failure",
            ],
        ])
        if case .ferramentaMudou(let id, _, _, let saida, let sit, let codigo) = cmdFim.first {
            #expect(id == "i1")
            #expect(saida == "1 failure")
            #expect(sit == .falhou)
            #expect(codigo == 1)
        } else {
            Issue.record("Esperava commandExecution concluído com falha")
        }

        let fileInicio = MotorCodex.novidades(metodo: "item/started", parametros: [
            "item": ["id": "i2", "type": "fileChange", "changes": [["path": "a.swift"], ["path": "b.swift"]]],
        ])
        if case .ferramentaComecou(let id, "fileChange", true, "edit", let titulo, _) = fileInicio.first {
            #expect(id == "i2")
            #expect(titulo == "a.swift, b.swift")
        } else {
            Issue.record("Esperava fileChange iniciado")
        }

        let fileFim = MotorCodex.novidades(metodo: "item/completed", parametros: [
            "item": ["id": "i2", "type": "fileChange", "status": "completed", "changes": [["path": "a.swift", "kind": "update"]]],
        ])
        if case .ferramentaMudou("i2", _, _, let saida, .concluida, nil) = fileFim.first {
            #expect(saida?.contains("a.swift") == true)
        } else {
            Issue.record("Esperava fileChange concluído")
        }

        let webInicio = MotorCodex.novidades(metodo: "item/started", parametros: [
            "item": ["id": "i3", "type": "webSearch", "query": "swift 6 mutex"],
        ])
        if case .ferramentaComecou("i3", "webSearch", true, "search", "swift 6 mutex", "swift 6 mutex") = webInicio.first {
            // ok
        } else {
            Issue.record("Esperava webSearch iniciado")
        }

        let webFim = MotorCodex.novidades(metodo: "item/completed", parametros: [
            "item": [
                "id": "i3", "type": "webSearch", "query": "swift 6 mutex", "status": "completed",
                "results": [["title": "Swift Docs", "url": "https://swift.org"]],
            ],
        ])
        if case .ferramentaMudou("i3", _, _, let saida, .concluida, nil) = webFim.first {
            #expect(saida == "Swift Docs (https://swift.org)")
        } else {
            Issue.record("Esperava webSearch concluído")
        }

        let msg = MotorCodex.novidades(metodo: "item/completed", parametros: [
            "item": ["id": "i4", "type": "agentMessage", "text": "Tudo pronto."],
        ])
        #expect(msg == [.texto("Tudo pronto.")])

        let raciocinio = MotorCodex.novidades(metodo: "item/completed", parametros: [
            "item": ["id": "i5", "type": "reasoning", "summary": ["Passo 1", "Passo 2"]],
        ])
        #expect(raciocinio == [.pensamento("Passo 1\nPasso 2")])

        let uso = MotorCodex.novidades(metodo: "turn/completed", parametros: [
            "turn": ["status": "completed", "usage": ["totalTokens": 4321]],
        ])
        #expect(uso == [.uso(usados: 4321, tamanho: nil)])

        let pasta = FileManager.default.temporaryDirectory
        let acoesCmd = MotorCodex.acoes(
            "item/commandExecution/requestApproval",
            ["command": "/bin/zsh -c 'npm test'", "cwd": .texto(pasta.path)],
            edicao: [], pasta: pasta
        )
        #expect(acoesCmd == [.comando("npm test")])

        let acoesEdit = MotorCodex.acoes(
            "item/fileChange/requestApproval",
            [:],
            edicao: [pasta.appendingPathComponent("a.swift").path],
            pasta: pasta
        )
        #expect(acoesEdit == [.edicao(caminho: pasta.appendingPathComponent("a.swift").path)])
    }
}
