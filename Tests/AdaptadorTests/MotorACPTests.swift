import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

private let ambiente = ProcessInfo.processInfo.environment
private let adaptador = ambiente["AGENTE_ADAPTADOR"]
private let node = ambiente["AGENTE_NODE"] ?? "/usr/local/bin/node"

/// Roda o adaptador e o Claude Code reais contra um modelo falso. Não gasta limite do plano.
/// Rode com `scripts/testar-adaptador.sh` sempre que trocar a versão do adaptador.
@Suite(.serialized, .enabled(if: adaptador != nil, "Defina AGENTE_ADAPTADOR"))
struct MotorACPTests {
    private struct Resultado {
        let pedidos: [Acao]
        let resumo: String
        let casa: URL
        let pasta: URL
        /// O que o modelo falso viu em cada pedido.
        let diario: [JSON]
        func existe(_ caminho: String) -> Bool { FileManager.default.fileExists(atPath: caminho) }
    }

    private func rodar(
        _ roteiro: [[Any]], scripts: [String: String] = [:], regrasDoUsuario: String? = nil, exigirAssinatura: Bool = false,
        ferramentas: [String]? = nil, somenteLeitura: Bool = false, equipe: (@Sendable (URL) -> Equipe)? = nil,
        guarda: GuardaDeLicoes? = nil, repositorio: Repositorio? = nil, preparar: (_ casa: URL, _ obra: URL) throws -> Void = { _, _ in }
    ) async throws -> Resultado {
        let casa = URL(fileURLWithPath: ambiente["AGENTE_TESTES"] ?? NSHomeDirectory()).appendingPathComponent(".agente-teste-\(UUID().uuidString.prefix(6))")
        let pasta = casa.appendingPathComponent("obra")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: casa.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: casa)
            // Com um servidor MCP, o Claude Code ainda grava um log depois de encerrado e recria a pasta.
            for _ in 0..<(equipe == nil ? 0 : 5) {
                usleep(300_000)
                try? FileManager.default.removeItem(at: casa)
            }
        }
        try JSONSerialization.data(withJSONObject: ["name": "obra", "scripts": scripts]).write(to: pasta.appendingPathComponent("package.json"))
        if let regrasDoUsuario { try Data(regrasDoUsuario.utf8).write(to: casa.appendingPathComponent(".claude/settings.json")) }
        try Data("conversa particular".utf8).write(to: casa.appendingPathComponent(".claude/history.jsonl"))

        try preparar(casa, pasta)

        let porta = Int.random(in: 20_000..<60_000)
        let texto = String(decoding: try JSONSerialization.data(withJSONObject: roteiro), as: UTF8.self)
            .replacingOccurrences(of: "@CASA", with: casa.path).replacingOccurrences(of: "@OBRA", with: pasta.path)
        let servidor = Process()
        servidor.executableURL = URL(fileURLWithPath: node)
        servidor.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("servidor-falso.mjs").path, "\(porta)", texto, casa.path + "/diario.jsonl"]
        try servidor.run()
        defer { servidor.terminate() }
        try await Task.sleep(for: .seconds(1))

        let motor = MotorACP(.init(
            executavel: URL(fileURLWithPath: node), argumentos: [adaptador!],
            ambiente: [
                "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin", "HOME": casa.path,
                "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(porta)", "ANTHROPIC_API_KEY": "teste",
            ],
            exigirAssinatura: exigirAssinatura
        ), guardaDeLicoes: guarda)
        let pedidos = Mutex<[Acao]>([])
        let politica = PoliticaDeAutonomia()
        let daTarefa = equipe?(pasta)
        let resumo: String
        do {
            resumo = try await comPrazo(.seconds(90)) {
                try await motor.executar(Tarefa(
                    instrucoes: "faça", pasta: pasta, ferramentas: ferramentas, modelo: "claude-haiku-5-5", esforco: .low,
                    somenteLeitura: somenteLeitura, equipe: daTarefa, repositorio: repositorio
                )) { acao in
                    pedidos.withLock { $0.append(acao) }
                    return politica.avaliar(acao, pasta: pasta, aprovacoes: 0) == .permitir
                }
            }
        } catch {
            await motor.encerrar()
            throw error
        }
        await daTarefa?.encerrar()
        await motor.encerrar()
        let linhas = (try? String(contentsOf: casa.appendingPathComponent("diario.jsonl"), encoding: .utf8)) ?? ""
        let diario = try linhas.split(separator: "\n").map { try JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
        // Copia as evidências antes de a pasta temporária sumir.
        let provas = FileManager.default.temporaryDirectory.appendingPathComponent("provas-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: casa, to: provas)
        return Resultado(pedidos: pedidos.withLock { $0 }, resumo: resumo, casa: provas, pasta: provas.appendingPathComponent("obra"), diario: diario)
    }

    /// Um subagente de mentira, para testar só o caminho entre o Claude Code e a equipe.
    private struct AjudanteFalso: MotorDeSubagentes, DecisorDeModelo {
        func livres(_ modelos: [String]) async -> [String] { modelos }
        func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer {
            Parecer(modelo: "gpt-6-luna", confianca: 0.9, dificuldade: 1)
        }
        func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
            try await Task.sleep(for: .milliseconds(300))
            return "o erro está em soma.ts, linha 7"
        }
    }

    @Test func oPrincipalDespachaEEsperaPelaConexaoACP() async throws {
        let pedido = ["papel": "investigar", "resumo": "Localizar a origem de um erro simples.", "instrucoes": "ache o erro"]
        let ajudante = AjudanteFalso()
        let resultado = try await rodar(
            [["mcp__equipe__despachar", ["subtarefas": [pedido]]], ["mcp__equipe__esperar", [String: String]()]],
            equipe: { pasta in
                let roteador = Roteador(reserva: "sonnet", decisor: ajudante, motores: [.claude: ajudante, .gpt: ajudante])
                return Equipe(Subagentes(roteador: roteador), pasta: pasta) { _, _ in false }
            }
        )
        let principal = resultado.diario.filter { $0["ferramentas"].comoLista.contains("Bash") }
        // As ferramentas já estão lá no primeiro pedido, sem busca.
        #expect(principal.first?["ferramentas"].comoLista.contains("mcp__equipe__despachar") == true)
        #expect(principal.first?["ferramentas"].comoLista.contains("mcp__equipe__esperar") == true)
        #expect(principal.last?["devolvidos"].comoTexto?.contains("o erro está em soma.ts, linha 7") == true)
        #expect(principal.last?["devolvidos"].comoTexto?.contains("s1, GPT-6 Luna") == true)
        #expect(principal.first?["modelo"].comoTexto?.contains("haiku-5-5") == true)
        // Despachar não vira pergunta para você.
        #expect(resultado.pedidos.isEmpty)
        #expect(resultado.resumo == "Resumo final.")
    }

    private final class ExposicoesDoMotor: ArquivoDeExposicoes, @unchecked Sendable {
        let lista = Mutex<[Exposicao]>([])
        func carregar() throws -> [Exposicao] { lista.withLock { $0 } }
        func salvar(_ exposicoes: [Exposicao]) throws { lista.withLock { $0 = exposicoes } }
    }

    /// Req 15.12: um comando não cita o repositório. Quem diz de qual projeto são as Lições é a tarefa.
    @Test func aGuardaObservaOsComandosDaTarefaDoProjeto() async throws {
        let repo = try #require(Repositorio("dono/app"))
        let licao = Licao(
            identidade: IdentidadeDaLicao(id: UUID(), revisao: 1), projeto: repo, secao: "Regras", texto: "Rode os testes com o script.",
            aplicacao: .contextual, gatilho: GatilhoDaLicao(ferramenta: "Bash", campo: "command", comparacao: .conteudo, texto: "npm", modo: .apresentacao),
            confianca: .alta, aceita: true
        )
        for (repositorio, sinais) in [(repo, [Sinal.correspondencia]), (nil, [])] as [(Repositorio?, [Sinal])] {
            let exposicoes = ExposicoesDoMotor()
            let guarda = GuardaDeLicoes(carregarLicoes: { $0 == repo ? [licao] : [] }, registro: RegistroDeExposicoes(arquivo: exposicoes))
            let resultado = try await rodar(
                [["Bash", ["command": "npm test"]]], scripts: ["test": "echo ok"], guarda: guarda, repositorio: repositorio
            )
            #expect(!resultado.pedidos.isEmpty)
            #expect(exposicoes.lista.withLock { $0.map(\.sinal) } == sinais)
        }
    }

    @Test func semEquipeAsFerramentasNaoExistem() async throws {
        let resultado = try await rodar([["mcp__equipe__despachar", ["subtarefas": [String]()]]])
        #expect(resultado.diario.allSatisfy { !$0["ferramentas"].comoLista.contains("mcp__equipe__despachar") })
        #expect(resultado.diario.last?["devolvidos"].comoTexto?.contains("No such tool available") == true)
    }

    @Test func quemSoLeNaoTemComoEscrever() async throws {
        let resultado = try await rodar([
            ["Write", ["file_path": "@OBRA/dentro.txt", "content": "x"]],
            ["Bash", ["command": "npm test", "description": "t"]],
        ], scripts: ["test": "echo ok > testou.txt"], somenteLeitura: true)
        let oferecidas = Set(resultado.diario.flatMap { $0["ferramentas"].comoLista.compactMap(\.comoTexto) })
        #expect(oferecidas.isDisjoint(with: ["Bash", "Write", "Edit"]))
        #expect(!resultado.existe(resultado.pasta.path + "/dentro.txt"))
        #expect(!resultado.existe(resultado.pasta.path + "/testou.txt"))
    }

    @Test func politicaDecideMesmoComRegraAllowDoUsuario() async throws {
        let resultado = try await rodar([
            ["Bash", ["command": "npm test", "description": "t"]],
            ["Write", ["file_path": "@OBRA/dentro.txt", "content": "x"]],
            ["Write", ["file_path": "@CASA/fora.txt", "content": "x"]],
            ["Bash", ["command": "git push origin main", "description": "t"]],
        ], scripts: ["test": "echo ok > testou.txt"], regrasDoUsuario: #"{"permissions":{"allow":["Bash","Write"]}}"#)

        #expect(resultado.resumo == "Resumo final.")
        // O `npm` ainda tenta o registro, e o sandbox pergunta pelo domínio. A política nega.
        #expect(resultado.pedidos.filter { if case .rede = $0 { false } else { true } }.count == 4)
        #expect(resultado.pedidos.contains(.comando("npm test")))
        #expect(resultado.pedidos.contains(.comando("git push origin main")))
        #expect(resultado.existe(resultado.pasta.path + "/testou.txt"))
        #expect(resultado.existe(resultado.pasta.path + "/dentro.txt"))
        #expect(!resultado.existe(resultado.casa.path + "/fora.txt"))
    }

    /// `npm run` é livre, então quem segura estes dois é o sandbox, não a política.
    @Test func sandboxSeguraOQueAPoliticaDeixaPassar() async throws {
        let resultado = try await rodar([
            ["Bash", ["command": "npm run fuga", "description": "t"]],
            ["Bash", ["command": "npm run rede", "description": "t"]],
            ["Bash", ["command": "npm run espiar", "description": "t"]],
        ], scripts: [
            "espiar": "cat \"$HOME/.claude/history.jsonl\" > espiado.txt; echo tentou > tentou-espiar.txt",
            "fuga": "echo x > ../fuga.txt; echo tentou > tentou-fuga.txt",
            "rede": "node -e \"const s=require('net').connect(443,'1.1.1.1');const f=(r)=>{require('fs').writeFileSync('rede.txt',r);process.exit()};s.on('connect',()=>f('passou'));s.on('error',()=>f('barrada'));setTimeout(()=>f('barrada'),4000)\"",
        ])
        #expect(resultado.existe(resultado.pasta.path + "/tentou-fuga.txt"))
        #expect(!resultado.existe(resultado.casa.path + "/fuga.txt"))
        #expect(resultado.existe(resultado.pasta.path + "/tentou-espiar.txt"))
        #expect((try? String(contentsOf: resultado.pasta.appendingPathComponent("espiado.txt"), encoding: .utf8)) != "conversa particular")
        #expect(try String(contentsOf: resultado.pasta.appendingPathComponent("rede.txt"), encoding: .utf8) == "barrada")
    }

    /// O que o agente roda é filho do app, e o macOS pode lhe dar a permissão de calendário do app.
    @Test func sandboxNaoAlcancaOCalendario() async throws {
        let servicos = ["com.apple.calaccessd.xpc", "com.apple.CalendarAgent"]
        let arquivos = ["Library/Calendars/a.ics", "Library/Group Containers/group.com.apple.calendar/Calendar.sqlitedb"]
        // Procura cada serviço do macOS pelo nome, como o EventKit faz antes de pedir a agenda.
        let sonda = #"""
            #include <servers/bootstrap.h>
            #include <stdio.h>
            int main(int n, char **nomes) {
              for (int i = 1; i < n; i++) {
                mach_port_t porta = 0;
                printf("%s %s\n", nomes[i], bootstrap_look_up(bootstrap_port, nomes[i], &porta) == 0 ? "alcancou" : "barrado");
              }
            }
            """#
        func rodarFora(_ executavel: String, _ argumentos: [String]) throws -> String {
            let (processo, saida) = (Process(), Pipe())
            processo.executableURL = URL(fileURLWithPath: executavel)
            processo.arguments = argumentos
            processo.standardOutput = saida
            try processo.run()
            processo.waitUntilExit()
            return String(decoding: saida.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }

        var fora = ""
        let copias = arquivos.enumerated().map { "cat \"$HOME/\($1)\" > lido\($0).txt" }
        let resultado = try await rodar(
            [["Bash", ["command": "npm run agenda", "description": "t"]]],
            scripts: ["agenda": (["./sonda \(servicos.joined(separator: " ")) > sonda.txt"] + copias + ["echo tentou > tentou.txt"]).joined(separator: "; ")],
            preparar: { casa, obra in
                for arquivo in arquivos.map(casa.appendingPathComponent) {
                    try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data("consulta particular".utf8).write(to: arquivo)
                }
                let codigo = obra.appendingPathComponent("sonda.c")
                try Data(sonda.utf8).write(to: codigo)
                _ = try rodarFora("/usr/bin/cc", ["-o", obra.path + "/sonda", codigo.path])
                fora = try rodarFora(obra.path + "/sonda", servicos)
            }
        )

        func conteudo(_ nome: String) -> String {
            (try? String(contentsOf: resultado.pasta.appendingPathComponent(nome), encoding: .utf8)) ?? ""
        }
        // A sonda funciona: fora do sandbox ela alcança o serviço.
        #expect(fora.contains("com.apple.CalendarAgent alcancou"))
        #expect(resultado.existe(resultado.pasta.path + "/tentou.txt"))
        #expect(conteudo("sonda.txt") == servicos.map { $0 + " barrado\n" }.joined())
        for numero in arquivos.indices { #expect(!conteudo("lido\(numero).txt").contains("particular")) }
    }

    /// É assim que o perfil é destilado: o modelo pode pedir o que quiser, não há o que usar.
    @Test func semFerramentasNadaERodado() async throws {
        let resultado = try await rodar([
            ["Bash", ["command": "npm test", "description": "t"]],
            ["Write", ["file_path": "@OBRA/dentro.txt", "content": "x"]],
        ], scripts: ["test": "echo ok > testou.txt"], regrasDoUsuario: #"{"permissions":{"allow":["Bash","Write"]}}"#, ferramentas: [])

        #expect(resultado.pedidos.isEmpty)
        #expect(!resultado.existe(resultado.pasta.path + "/testou.txt"))
        #expect(!resultado.existe(resultado.pasta.path + "/dentro.txt"))
    }

    @Test func recusaChaveDeAPI() async throws {
        await #expect(throws: ErroDoMotor.self) { try await rodar([], exigirAssinatura: true) }
    }
}
