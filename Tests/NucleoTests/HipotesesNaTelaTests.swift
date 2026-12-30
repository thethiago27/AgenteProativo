import Foundation
import Testing
@testable import Dominio

/// O que a camada Hipóteses e o Cartão de hipótese mostram, sem a tela.
struct HipotesesNaTelaTests {
    private let agora = Date(timeIntervalSince1970: 1_800_000_000)

    /// Req 9.2: as abertas primeiro e, em cada grupo, da mais nova para a mais antiga.
    @Test func asAbertasVemPrimeiroEAMaisNovaAntes() throws {
        var hipoteses = Hipoteses()
        // H5 e H6 nascem no mesmo instante: desempata o Número.
        for (numero, dias) in [(1, 9), (2, 5), (3, 7), (4, 1), (5, 3), (6, 3)] {
            _ = try hipoteses.registrar(
                texto: "hipótese \(numero)", comoConfirmar: "", projeto: nil, pessoas: [], pessoal: false,
                procedencia: Procedencia(origem: .voce, registrado: agora), em: agora.addingTimeInterval(Double(-dias) * 86_400)
            )
        }
        for (codigo, como) in [("H4", Hipotese.Situacao.refutada), ("H1", .confirmada), ("H2", .descartada)] {
            _ = try hipoteses.concluir(try #require(hipoteses.pelo(codigo: codigo)).id, como: como, evidencias: [], em: agora)
        }
        #expect(hipoteses.paraMostrar.map(\.codigo) == ["H6", "H5", "H3", "H4", "H2", "H1"])
        #expect(Hipoteses().paraMostrar.isEmpty)
    }

    /// Req 8.1: quantas Evidências vieram de cada fonte.
    @Test(arguments: [
        (["Diário": 3, "Tarefa do agente": 2, "Índice": 1], "3 do Diário · 2 de tarefas · 1 do Índice"),
        (["Pendência": 1, "Memória do projeto": 1, "Memória": 4], "4 da Memória · 1 da Memória do projeto · 1 de pendências"),
        (["Etapa": 2, "Hipótese": 0], "2 de planos"),
        ([:], "Nenhuma evidência encontrada"),
    ] as [([String: Int], String)])
    func aContagemDizDeOndeVieram(_ porFonte: [String: Int], _ esperado: String) {
        let cartao = CartaoDeHipotese(hipotese: UUID(), numero: 7, texto: "x", porFonte: porFonte, evidencias: [])
        #expect(cartao.contagemPorFonte == esperado)
    }
}
