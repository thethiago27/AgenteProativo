import Dominio
import Foundation
import Testing

@Suite("Motivo do Assunto")
struct MotivoDoAssuntoTests {
    @Test("Property 12: o motivo do Assunto segue a regra")
    func motivoDoAssuntoSegueARegra() {
        verificarPropriedade("o motivo do Assunto segue a regra", iteracoes: 150) { g in
            let agora = Date(timeIntervalSince1970: 1_767_100_000)
            let tempoParaNovo = TimeInterval(g.inteiro(em: 600...86_400))

            var chats: [Chat] = []
            for _ in 0..<g.inteiro(em: 0...5) {
                let criado = agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 100...200_000)))
                var chat = Chat(id: g.uuidDaSemente(), criado: criado)
                if g.logico(chance: 0.8) {
                    let quandoMsg = agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 0...100_000)))
                    chat.mensagens.append(Mensagem(id: g.uuidDaSemente(), autor: .voce, texto: g.frase(), quando: quandoMsg))
                }
                chats.append(chat)
            }

            let escolha: Destino
            switch g.inteiro(em: 0...3) {
            case 0:
                escolha = .automatico
            case 1:
                escolha = .novo
            case 2 where !chats.isEmpty:
                escolha = .assunto(g.escolher(chats).id)
            default:
                escolha = .assunto(g.uuidDaSemente())
            }

            let destinoId = Assuntos.destino(escolha, em: chats, agora: agora, tempoParaNovo: tempoParaNovo)
            let motivo = Assuntos.motivo(escolha, em: chats, agora: agora, tempoParaNovo: tempoParaNovo)

            switch escolha {
            case .assunto(let id):
                #expect(motivo == .escolhido)
                #expect(destinoId == (chats.contains { $0.id == id } ? id : nil))
            case .novo:
                #expect(motivo == .novoAssunto)
                #expect(destinoId == nil)
            case .automatico:
                if let atual = Assuntos.atual(chats), agora.timeIntervalSince(atual.atualizado) < tempoParaNovo {
                    #expect(motivo == .atual)
                    #expect(destinoId == atual.id)
                } else {
                    #expect(motivo == .novoPeloTempo)
                    #expect(destinoId == nil)
                }
            }
        }
    }
}
