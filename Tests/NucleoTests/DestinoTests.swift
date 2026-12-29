import Foundation
import Testing
@testable import Dominio

@Suite struct DestinoTests {
    /// Property 3: O Destino segue a escolha e o Tempo para novo assunto (Req 2.5, 2.6, 2.7, 2.8, 2.9, 2.10).
    @Test func oDestinoSegueAEscolhaEOTempoParaNovoAssunto() {
        verificarPropriedade("Property 3: Destino segue escolha e tempo", iteracoes: 120) { g in
            let base = Date(timeIntervalSince1970: 1_800_000_000)
            let chats = g.assuntos(agora: base, quantidade: 0...12, mensagensPorAssunto: 0...15)
            let tempoParaNovo = TimeInterval(g.inteiro(em: 10...1_440) * 60)
            let ids = Set(chats.map(\.id))

            // 1) `.novo` é sempre nulo.
            let agora = base.addingTimeInterval(TimeInterval(g.inteiro(em: -3_600...100_000)))
            #expect(Assuntos.destino(.novo, em: chats, agora: agora, tempoParaNovo: tempoParaNovo) == nil, "semente \(g.semente)")

            // 2) `.assunto(id)` devolve o id presente e nulo para um ausente.
            if let escolhido = chats.first {
                let res = Assuntos.destino(.assunto(escolhido.id), em: chats, agora: agora, tempoParaNovo: tempoParaNovo)
                #expect(res == escolhido.id, "semente \(g.semente)")
                #expect(res.map { ids.contains($0) } == true, "semente \(g.semente)")
            }
            let ausente = g.uuidDaSemente()
            #expect(Assuntos.destino(.assunto(ausente), em: chats, agora: agora, tempoParaNovo: tempoParaNovo) == nil, "semente \(g.semente)")

            // 3) `.automatico`: devolve o Assunto atual só quando `agora - atualizado < tempoParaNovo`.
            let atual = Assuntos.atual(chats)
            let comMensagens = chats.filter { !$0.mensagens.isEmpty }
            if comMensagens.isEmpty {
                #expect(atual == nil, "semente \(g.semente)")
                #expect(Assuntos.destino(.automatico, em: chats, agora: agora, tempoParaNovo: tempoParaNovo) == nil, "semente \(g.semente)")
            } else {
                let esperadoAtual = comMensagens.max { ($0.atualizado, $0.id.uuidString) < ($1.atualizado, $1.id.uuidString) }!
                #expect(atual?.id == esperadoAtual.id, "semente \(g.semente)")

                // Testa momentos perto da fronteira (antes, no limite exato e depois) e o `agora` sorteado.
                let momentos = [
                    agora,
                    esperadoAtual.atualizado.addingTimeInterval(tempoParaNovo - 1),
                    esperadoAtual.atualizado.addingTimeInterval(tempoParaNovo),
                    esperadoAtual.atualizado.addingTimeInterval(tempoParaNovo + 1),
                ]
                for instante in momentos {
                    let res = Assuntos.destino(.automatico, em: chats, agora: instante, tempoParaNovo: tempoParaNovo)
                    let dentro = instante.timeIntervalSince(esperadoAtual.atualizado) < tempoParaNovo
                    #expect(res == (dentro ? esperadoAtual.id : nil), "semente \(g.semente)")
                    if let res {
                        #expect(ids.contains(res), "semente \(g.semente)")
                    }
                }
            }
        }
    }
}
