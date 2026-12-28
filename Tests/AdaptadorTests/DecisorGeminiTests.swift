import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

@Suite struct DecisorGeminiTests {
    private static let certa = """
        {"answers":{"modelo":{"type":"choice","choice":"gpt-6-luna","probabilities":{"gpt-6-luna":0.8,"claude-haiku-5-5":0.2},"confidence":0.8},
        "dificuldade":{"type":"score","score":0.4,"probabilities":{"0":0.7,"1":0.2,"2":0.1,"3":0},"confidence":0.7}},
        "usage":{"total_input_tokens":300,"total_output_tokens":0,"total_tokens":300}}
        """

    private func opinar(
        _ resposta: String = certa, status: Int = 200, resumo: String = "Trocar o valor de uma constante.",
        chave: @escaping @Sendable () throws -> String = { "chave-de-teste" }, recebeu: @escaping @Sendable (URLRequest) -> Void = { _ in }
    ) async throws -> Parecer {
        let decisor = DecisorGemini(chave: chave) { pedido in
            recebeu(pedido)
            return (Data(resposta.utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let subtarefa = Subtarefa(papel: .editar, resumo: resumo, instrucoes: "INSTRUCOES-COMPLETAS em src/cliente-acme.ts")
        return try await decisor.opinar(subtarefa, entre: ModeloDeSubagente.catalogo)
    }

    @Test func leAEscolhaEADificuldade() async throws {
        #expect(try await opinar() == Parecer(modelo: "gpt-6-luna", confianca: 0.8, dificuldade: 1))
        #expect(try await opinar(Self.certa.replacingOccurrences(of: #""score":0.4"#, with: #""score":1.6"#)).dificuldade == 3)
        #expect(try await opinar(Self.certa.replacingOccurrences(of: #""score":0.4"#, with: #""score":3"#)).dificuldade == 4)
    }

    @Test func soOPapelEOResumoSaem() async throws {
        let enviado = Mutex<URLRequest?>(nil)
        _ = try await opinar(resumo: "Corrigir login com token=ghp_abcdefghijklmnopqrstuvwxyz123456", recebeu: { pedido in enviado.withLock { $0 = pedido } })
        let pedido = try #require(enviado.withLock { $0 })
        let corpo = String(decoding: try #require(pedido.httpBody), as: UTF8.self)

        #expect(corpo.contains("Corrigir login"))
        #expect(corpo.contains("edit code"))
        #expect(!corpo.contains("INSTRUCOES-COMPLETAS") && !corpo.contains("acme"))
        #expect(!corpo.contains("ghp_"))
        #expect(corpo.contains(#""model":"gemini-decision-1""#))
        // A chave vai no cabeçalho, nunca no endereço, que costuma parar em registros.
        #expect(pedido.value(forHTTPHeaderField: "x-goog-api-key") == "chave-de-teste")
        #expect(pedido.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/decisions")
    }

    @Test(arguments: [
        (#"{"error":{"code":429,"message":"quota"}}"#, 429, "HTTP 429: quota"),
        ("<html>", 502, "HTTP 502: sem detalhe"),
        (#"{"answers":{},"prompt_feedback":{"block_reason":"safety"}}"#, 200, "bloqueado (safety)"),
        (#"{"answers":{}}"#, 200, "resposta fora do formato"),
        (certa.replacingOccurrences(of: #""choice":"gpt-6-luna""#, with: #""choice":"outro""#), 200, "resposta fora do formato"),
    ])
    func falhasTemMotivo(_ resposta: String, _ status: Int, _ motivo: String) async throws {
        await #expect(throws: ErroGemini(description: motivo)) { try await opinar(resposta, status: status) }
    }

    @Test func semChaveNadaEEnviado() async throws {
        await #expect(throws: TokenAusente.self) {
            try await opinar(chave: { throw TokenAusente(description: "chave do Gemini não encontrada") }, recebeu: { _ in Issue.record("enviou") })
        }
    }
}
