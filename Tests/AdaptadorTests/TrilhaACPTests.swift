@testable import Aplicacao
@testable import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

private let ambiente = ProcessInfo.processInfo.environment
private let adaptador = ambiente["AGENTE_ADAPTADOR"]
private let node = ambiente["AGENTE_NODE"] ?? "/usr/local/bin/node"

private final class AnotadorACP: Anotador, Sendable {
    private let lista = Mutex<[PassoDaTrilha]>([])
    let querConteudo: Bool
    let querProtocolo: Bool

    init(querConteudo: Bool = true, querProtocolo: Bool = false) {
        self.querConteudo = querConteudo
        self.querProtocolo = querProtocolo
    }

    func anotar(_ passo: PassoDaTrilha) {
        lista.withLock { $0.append(passo) }
    }

    var passos: [PassoDaTrilha] { lista.withLock { $0 } }
}

@Suite(.serialized, .enabled(if: adaptador != nil, "Defina AGENTE_ADAPTADOR"))
struct TrilhaACPTests {
    private func iniciarServidorFalso(roteiro: [[Any]], casa: URL, pasta: URL) async throws -> (Process, Int) {
        let porta = Int.random(in: 20_000..<60_000)
        let texto = String(decoding: try JSONSerialization.data(withJSONObject: roteiro), as: UTF8.self)
            .replacingOccurrences(of: "@CASA", with: casa.path).replacingOccurrences(of: "@OBRA", with: pasta.path)
        let servidor = Process()
        servidor.executableURL = URL(fileURLWithPath: node)
        servidor.arguments = [
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("servidor-falso.mjs").path,
            "\(porta)", texto, casa.path + "/diario.jsonl",
        ]
        try servidor.run()
        try await Task.sleep(for: .seconds(1))
        return (servidor, porta)
    }

    private func prepararCasa() throws -> (casa: URL, pasta: URL) {
        let casa = URL(fileURLWithPath: ambiente["AGENTE_TESTES"] ?? NSHomeDirectory())
            .appendingPathComponent(".agente-trilha-acp-\(UUID().uuidString.prefix(6))")
        let pasta = casa.appendingPathComponent("obra")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: casa.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["name": "obra", "scripts": ["test": "echo ok"]])
            .write(to: pasta.appendingPathComponent("package.json"))
        return (casa, pasta)
    }

    @Test func turnoComFerramentaDeixaPassosNoMesmoTurnoPropagaRastroEEscutaProtocolo() async throws {
        let (casa, pasta) = try prepararCasa()
        defer { try? FileManager.default.removeItem(at: casa) }
        let (servidor, porta) = try await iniciarServidorFalso(
            roteiro: [["Bash", ["command": "npm test", "description": "testar"]]],
            casa: casa, pasta: pasta
        )
        defer { servidor.terminate() }

        let anotador = AnotadorACP(querConteudo: true, querProtocolo: true)
        let motor = MotorACP(.init(
            executavel: URL(fileURLWithPath: node), argumentos: [adaptador!],
            ambiente: [
                "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin", "HOME": casa.path,
                "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(porta)", "ANTHROPIC_API_KEY": "teste",
            ],
            exigirAssinatura: false,
            rotulo: "tarefas",
            anotador: anotador
        ))

        let rastrosNoAutorizar = Mutex<[Rastro?]>([])
        let resumo = try await comPrazo(.seconds(90)) {
            try await ContextoDaTrilha.$rastro.withValue(Rastro(origem: .tarefa, tarefa: "ev-trilha")) {
                try await motor.executar(Tarefa(
                    instrucoes: "rode os testes", pasta: pasta, modelo: "claude-haiku-5-5", esforco: .low
                )) { _ in
                    rastrosNoAutorizar.withLock { $0.append(ContextoDaTrilha.rastro) }
                    return true
                }
            }
        }
        await motor.encerrar()
        try await Task.sleep(for: .milliseconds(200))

        #expect(resumo == "Resumo final.")

        let passos = anotador.passos
        let tipos = Set(passos.map(\.tipo))
        #expect(tipos.contains(.sessaoAberta))
        #expect(tipos.contains(.pedido))
        #expect(tipos.contains(.ferramentaInicio))
        #expect(tipos.contains(.permissao))
        #expect(tipos.contains(.ferramentaFim))
        #expect(tipos.contains(.texto))
        #expect(tipos.contains(.fimDoTurno))

        let pedido = try #require(passos.first { $0.tipo == .pedido })
        let turno = try #require(pedido.rastro.turno)
        let sessao = try #require(pedido.rastro.sessao)

        for tipo in [TipoDePasso.ferramentaInicio, .permissao, .ferramentaFim, .texto, .fimDoTurno] {
            let p = try #require(passos.first { $0.tipo == tipo }, "Faltou passo \(tipo.rawValue)")
            #expect(p.rastro.turno == turno)
            #expect(p.rastro.sessao == sessao)
        }

        // autorizar viu a Sessão e o Turno via ContextoDaTrilha.rastro
        let vistos = rastrosNoAutorizar.withLock { $0 }.compactMap(\.self)
        #expect(!vistos.isEmpty)
        #expect(vistos.allSatisfy { $0.sessao == sessao && $0.turno == turno })

        // protocolo com Sessão
        let protocoloComSessao = passos.filter { $0.tipo == .protocolo && $0.rastro.sessao == sessao }
        #expect(!protocoloComSessao.isEmpty)
    }

    @Test func encerrarProcessoComSessaoAbertaDeixaAppProcessoESessaoPerdida() async throws {
        let (casa, pasta) = try prepararCasa()
        defer { try? FileManager.default.removeItem(at: casa) }
        let (servidor, porta) = try await iniciarServidorFalso(roteiro: [], casa: casa, pasta: pasta)
        defer { servidor.terminate() }

        let anotador = AnotadorACP(querConteudo: false, querProtocolo: false)
        let motor = MotorACP(.init(
            executavel: URL(fileURLWithPath: node), argumentos: [adaptador!],
            ambiente: [
                "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin", "HOME": casa.path,
                "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(porta)", "ANTHROPIC_API_KEY": "teste",
            ],
            exigirAssinatura: false,
            rotulo: "conversas",
            anotador: anotador
        ))

        struct FerramentasSimples: FerramentasDoChat {
            func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "nada" }
            func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "nada" }
            func verAgente() async throws -> String { "ok" }
        }
        _ = try await comPrazo(.seconds(60)) {
            try await motor.abrir(instrucoes: "oi", pasta: pasta, ferramentas: FerramentasSimples(), alcance: nil)
        }
        let pidTexto = try #require(anotador.passos.first { $0.tipo == .processo && $0.campos["pid"] != nil }?.campos["pid"])
        let pid = try #require(Int32(pidTexto))

        // Mata o processo filho com sessão ainda aberta
        kill(pid, SIGTERM)
        for _ in 0..<40 {
            if anotador.passos.contains(where: { $0.tipo == .sessaoPerdida }) &&
               anotador.passos.filter({ $0.tipo == .processo }).count >= 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        await motor.encerrar()

        let processos = anotador.passos.filter { $0.tipo == .processo }
        #expect(processos.count >= 2)
        #expect(anotador.passos.contains { $0.tipo == .sessaoPerdida })
    }
}
