import Foundation
import Testing
@testable import Dominio

@Suite struct JanelaDeMensagensTests {
    /// Property 4: Estender a janela alcança a mensagem pedida (Req 3.12).
    @Test func estenderAJanelaAlcancaAMensagemPedida() {
        verificarPropriedade("Property 4: estender janela alcança mensagem", iteracoes: 120) { g in
            let chats = g.assuntos(quantidade: 0...12, mensagensPorAssunto: 0...25)
            let fuso = g.fusoVariado()
            let todasMensagens = chats.flatMap(\.mensagens).map(\.id)

            // Id inexistente devolve nulo.
            #expect(LinhaDoTempo.quantas(ate: g.uuidDaSemente(), em: chats) == nil, "semente \(g.semente)")

            guard !todasMensagens.isEmpty else { return }

            // Testa uma amostra (incluindo primeira, última e sorteadas) de mensagens existentes.
            var amostra = [todasMensagens.first!, todasMensagens.last!]
            for _ in 0..<min(5, todasMensagens.count) { amostra.append(g.escolher(todasMensagens)) }

            for alvo in amostra {
                let q = LinhaDoTempo.quantas(ate: alvo, em: chats)
                #expect(q != nil && q! >= 1, "semente \(g.semente)")
                guard let q else { continue }

                let comQ = LinhaDoTempo.montar(chats, mostrar: q, fuso: fuso).itens.compactMap { item -> Mensagem.ID? in
                    if case .mensagem(_, let m) = item { return m }
                    return nil
                }
                let comMenos = LinhaDoTempo.montar(chats, mostrar: q - 1, fuso: fuso).itens.compactMap { item -> Mensagem.ID? in
                    if case .mensagem(_, let m) = item { return m }
                    return nil
                }
                #expect(comQ.contains(alvo), "semente \(g.semente): janela de \(q) não incluiu alvo")
                #expect(!comMenos.contains(alvo), "semente \(g.semente): janela de \(q - 1) já incluía alvo")
            }
        }
    }
}
