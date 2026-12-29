import Foundation
import Testing
@testable import Dominio

@Suite struct LinhaDoTempoTests {
    private struct RefEntrada: Equatable {
        let chatID: Chat.ID
        let criado: Date
        let posicao: Int
        let mensagemID: Mensagem.ID
        let horaEfetiva: Date
    }

    private func referencia(_ chats: [Chat]) -> [RefEntrada] {
        var todas: [RefEntrada] = []
        for chat in chats {
            var maior: Date?
            for (pos, msg) in chat.mensagens.enumerated() {
                let efetiva = maior.map { max($0, msg.quando) } ?? msg.quando
                maior = efetiva
                todas.append(RefEntrada(chatID: chat.id, criado: chat.criado, posicao: pos, mensagemID: msg.id, horaEfetiva: efetiva))
            }
        }
        return todas.sorted { a, b in
            if a.horaEfetiva != b.horaEfetiva { return a.horaEfetiva < b.horaEfetiva }
            if a.criado != b.criado { return a.criado < b.criado }
            if a.chatID.uuidString != b.chatID.uuidString { return a.chatID.uuidString < b.chatID.uuidString }
            return a.posicao < b.posicao
        }
    }

    /// Property 1: A lista é cronológica, completa e termina na mensagem mais nova (Req 1.2, 1.3, 1.7, 1.8).
    @Test func aListaECronologicaCompletaETerminaNaMensagemMaisNova() {
        verificarPropriedade("Property 1: lista cronológica, completa e janela", iteracoes: 120) { g in
            let chats = g.assuntos(quantidade: 0...12, mensagensPorAssunto: 0...30)
            let fuso = g.fusoVariado()
            let ref = referencia(chats)
            let total = ref.count
            let mostrar = g.inteiro(em: 0...(total + 40))

            let linha = LinhaDoTempo.montar(chats, mostrar: mostrar, fuso: fuso)
            let mensagens = linha.itens.compactMap { item -> (Chat.ID, Mensagem.ID)? in
                if case .mensagem(let c, let m) = item { return (c, m) }
                return nil
            }

            let esperadas = Array(ref.suffix(min(total, mostrar)))
            #expect(mensagens.count == esperadas.count, "semente \(g.semente)")
            #expect(mensagens.map(\.0) == esperadas.map(\.chatID), "semente \(g.semente)")
            #expect(mensagens.map(\.1) == esperadas.map(\.mensagemID), "semente \(g.semente)")

            // Cada mensagem aparece no máximo uma vez.
            #expect(Set(mensagens.map(\.1)).count == mensagens.count, "semente \(g.semente)")

            // Posições de um mesmo Assunto crescem ao longo da lista, e a hora efetiva nunca diminui.
            let mapaRef = Dictionary(uniqueKeysWithValues: ref.map { ($0.mensagemID, $0) })
            var ultimaPosicao: [Chat.ID: Int] = [:]
            var ultimaHora: Date?
            for (chatID, msgID) in mensagens {
                let info = mapaRef[msgID]!
                if let anterior = ultimaPosicao[chatID] {
                    #expect(info.posicao > anterior, "semente \(g.semente): posição não cresceu")
                }
                ultimaPosicao[chatID] = info.posicao
                if let anteriorHora = ultimaHora {
                    #expect(info.horaEfetiva >= anteriorHora, "semente \(g.semente): hora efetiva diminuiu")
                }
                ultimaHora = info.horaEfetiva
            }

            // `.anteriores` aparece no início se e só se há mensagens de fora.
            let fora = total - mensagens.count
            if fora > 0 {
                #expect(linha.itens.first == .anteriores(fora), "semente \(g.semente)")
                let contagemAnteriores = linha.itens.count {
                    if case .anteriores = $0 { return true }
                    return false
                }
                #expect(contagemAnteriores == 1, "semente \(g.semente)")
            } else {
                #expect(!linha.itens.contains { if case .anteriores = $0 { true } else { false } }, "semente \(g.semente)")
            }

            // `mostrar + 150` acrescenta no começo exatamente as até 150 mensagens anteriores.
            let estendida = LinhaDoTempo.montar(chats, mostrar: mostrar + LinhaDoTempo.porVez, fuso: fuso)
            let mensagensEstendidas = estendida.itens.compactMap { item -> Mensagem.ID? in
                if case .mensagem(_, let m) = item { return m }
                return nil
            }
            let esperadasEstendidas = Array(ref.suffix(min(total, mostrar + LinhaDoTempo.porVez))).map(\.mensagemID)
            #expect(mensagensEstendidas == esperadasEstendidas, "semente \(g.semente)")
            #expect(Array(mensagensEstendidas.suffix(mensagens.count)) == mensagens.map(\.1), "semente \(g.semente)")
            let acrescentadas = mensagensEstendidas.count - mensagens.count
            #expect(acrescentadas == min(fora, LinhaDoTempo.porVez), "semente \(g.semente)")
        }
    }
}
