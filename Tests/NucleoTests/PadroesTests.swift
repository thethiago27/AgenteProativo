import Foundation
import Testing
@testable import Dominio

@Suite struct PadroesTests {
    private static let agora = segundaAs13

    /// Task 4.11 — Property 14: padrões respeitam o mínimo, a agenda e as rotinas (Req 10.1, 10.2, 10.3, 10.4).
    @Test func padroesRespeitamOMinimoAAgendaEAsRotinas() throws {
        try verificarPropriedade("Property 14: detector de padrões") { g in
            let plantados = g.pedidosComPadroes(agora: Self.agora, fuso: saoPaulo)
            let detectados = DetectorDePadroes.detectar(plantados.pedidos, rotinas: [], jaSugeridos: [], agora: Self.agora, fuso: saoPaulo)
            let embaralhados = DetectorDePadroes.detectar(
                plantados.pedidos.shuffled(using: &g.rng), rotinas: [], jaSugeridos: [], agora: Self.agora, fuso: saoPaulo
            )
            #expect(detectados == embaralhados, "semente \(g.semente): embaralhar mudou os padrões")

            // Exatamente os padrões plantados, nenhum distrator.
            let chavesEsperadas = Set(plantados.padroes.map(\.chave))
            let chavesObtidas = Set(detectados.map(\.chave))
            #expect(chavesObtidas == chavesEsperadas, "semente \(g.semente): esperado \(chavesEsperadas), obtido \(chavesObtidas)")

            for esperado in plantados.padroes {
                let achado = try #require(detectados.first { $0.chave == esperado.chave }, "semente \(g.semente)")
                #expect(achado.vezes >= 3 && achado.dias >= 3, "semente \(g.semente)")
                #expect(achado.vezes == esperado.vezes && achado.dias == esperado.dias, "semente \(g.semente)")
                #expect(achado.cron.texto == esperado.cron, "semente \(g.semente): cron \(achado.cron.texto) != \(esperado.cron)")
            }

            // Um padrão já sugerido ou parecido com rotina ativa fica de fora.
            if let primeiro = plantados.padroes.first {
                let semSugerido = DetectorDePadroes.detectar(
                    plantados.pedidos, rotinas: [], jaSugeridos: [primeiro.chave], agora: Self.agora, fuso: saoPaulo
                )
                #expect(!semSugerido.contains { $0.chave == primeiro.chave }, "semente \(g.semente): voltou já sugerido")

                let rotinaAtiva = try Rotina(
                    tipo: .pesquisa, titulo: primeiro.exemplo, objetivo: "Rodar automático",
                    cron: ExpressaoCron("0 9 * * 1-5"), umaVez: false, pedido: primeiro.exemplo,
                    origem: .pedido, criada: Self.agora
                )
                let semRotina = DetectorDePadroes.detectar(
                    plantados.pedidos, rotinas: [rotinaAtiva], jaSugeridos: [], agora: Self.agora, fuso: saoPaulo
                )
                #expect(!semRotina.contains { $0.chave == primeiro.chave }, "semente \(g.semente): não excluiu rotina ativa")
            }
        }
    }
}
