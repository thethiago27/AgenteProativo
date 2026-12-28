import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// A busca do chat, com o Codex real na `BancadaDoCodex`. Rode com `scripts/testar-adaptador.sh`.
@Suite(.enabled(if: BancadaDoCodex.ligada, "Defina AGENTE_CODEX"))
struct BuscaCodexTests {
    private static func pesquisar(_ consulta: String) -> String { "text(await tools.web__run({search_query: [{q: \(BancadaDoCodex.aspas(consulta))}]}))" }
    private static let lista = AchadosNaWeb.lista([ResultadoDaBusca(titulo: "Swift 7", endereco: "https://swift.org/x", trecho: "novidades")])

    private func buscar(_ consulta: String, _ bancada: BancadaDoCodex) async throws -> AchadosNaWeb {
        let busca = BuscaCodex(motor: bancada.motor, pasta: bancada.casa.appendingPathComponent("tmp/busca"))
        return try await comPrazo(.seconds(40)) { try await busca.buscar(consulta) }
    }

    /// Aqui o modelo nunca responde depois da busca: se o app esperasse o resumo, o prazo estouraria.
    @Test func aListaChegaSemEsperarOResumoESoAConsultaSai() async throws {
        try await BancadaDoCodex.usar([Self.pesquisar("swift 7 preso")]) { (bancada) async throws in
            #expect(try await buscar("novidades do swift 7", bancada) == Self.lista)
            let diario = try bancada.diario()
            let pedido = try #require(diario.first?["tudo"].comoTexto)
            #expect(pedido.contains("novidades do swift 7") && pedido.contains("web__run"))
            #expect(diario.filter { $0["busca"] != .nulo }.count == 1)
            // Nem a pasta, nem o usuário, nem o fuso.
            for linha in diario {
                let saiu = (linha["tudo"].comoTexto ?? "") + (linha["busca"].comoTexto ?? "")
                for dado in [bancada.casa.lastPathComponent, NSHomeDirectory(), NSUserName(), TimeZone.current.identifier] { #expect(!saiu.contains(dado), "saiu \(dado)") }
            }
        }
    }

    @Test func semAListaValeOTextoDoGPT() async throws {
        try await BancadaDoCodex.usar([Self.pesquisar("sem lista")]) { (bancada) async throws in
            #expect(try await buscar("x", bancada) == .resumo("Resumo final."))
        }
    }

    @Test func respostaDeMemoriaNaoPassaPorBusca() async throws {
        try await BancadaDoCodex.usar([]) { (bancada) async throws in
            await #expect(throws: ErroDoMotor.self) { try await buscar("x", bancada) }
        }
    }

    @Test func aSessaoNaoTemTerminalNemGrava() async throws {
        try await BancadaDoCodex.usar([
            "text('terminal: ' + typeof tools.exec_command)", BancadaDoCodex.criar("@CASA/tmp/busca/a.txt"), BancadaDoCodex.criar("@CASA/b.txt"), Self.pesquisar("swift 7"),
        ]) { (bancada) async throws in
            #expect(try await buscar("x", bancada) == Self.lista)
            #expect(try bancada.diario().contains { $0["devolvidos"].comoTexto?.contains("terminal: undefined") == true })
            for arquivo in ["tmp/busca/a.txt", "b.txt"] { #expect(!FileManager.default.fileExists(atPath: bancada.casa.appendingPathComponent(arquivo).path)) }
        }
    }

    @Test func semLoginDizComoEntrar() async throws {
        try await BancadaDoCodex.usar([], exigirAssinatura: true) { (bancada) async throws in
            await #expect(throws: ErroDoMotor.precisaDeVoce(MotorCodex.semLogin)) { try await buscar("x", bancada) }
        }
    }
}
