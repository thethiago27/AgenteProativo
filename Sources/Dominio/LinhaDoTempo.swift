import Foundation

/// O que a lista da Conversa central mostra, sem SwiftUI.
public struct LinhaDoTempo: Hashable, Sendable {
    public enum Item: Hashable, Sendable {
        /// O botão Mostrar anteriores, com quantas mensagens ficaram de fora.
        case anteriores(Int)
        /// O começo do dia, no fuso.
        case dia(Date)
        case cabecalho(Chat.ID)
        case mensagem(Chat.ID, Mensagem.ID)
    }

    public static let porVez = 150
    public let itens: [Item]

    public init(itens: [Item] = []) {
        self.itens = itens
    }

    private struct Entrada {
        let chatID: Chat.ID
        let criado: Date
        let posicao: Int
        let mensagemID: Mensagem.ID
        let horaEfetiva: Date
    }

    private static func ordenar(_ chats: [Chat]) -> [Entrada] {
        var entradas: [Entrada] = []
        for chat in chats {
            var efetiva: Date?
            for (posicao, mensagem) in chat.mensagens.enumerated() {
                let hora = efetiva.map { max($0, mensagem.quando) } ?? mensagem.quando
                efetiva = hora
                entradas.append(Entrada(
                    chatID: chat.id, criado: chat.criado, posicao: posicao, mensagemID: mensagem.id, horaEfetiva: hora
                ))
            }
        }
        return entradas.sorted {
            ($0.horaEfetiva, $0.criado, $0.chatID.uuidString, $0.posicao)
                < ($1.horaEfetiva, $1.criado, $1.chatID.uuidString, $1.posicao)
        }
    }

    public static func montar(_ chats: [Chat], mostrar: Int, fuso: TimeZone) -> LinhaDoTempo {
        let ordenadas = ordenar(chats)
        let limite = max(0, mostrar)
        let janela = ordenadas.suffix(limite)
        let fora = ordenadas.count - janela.count

        var itens: [Item] = []
        if fora > 0 { itens.append(.anteriores(fora)) }

        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        var ultimoDia: Date?
        var ultimoChat: Chat.ID?

        for entrada in janela {
            let dia = calendario.startOfDay(for: entrada.horaEfetiva)
            if dia != ultimoDia {
                itens.append(.dia(dia))
                ultimoDia = dia
            }
            if entrada.chatID != ultimoChat {
                itens.append(.cabecalho(entrada.chatID))
                ultimoChat = entrada.chatID
            }
            itens.append(.mensagem(entrada.chatID, entrada.mensagemID))
        }
        return LinhaDoTempo(itens: itens)
    }

    /// Quantas mensagens a janela precisa, contando do fim, para incluir `mensagem`. Nulo quando ela não existe.
    public static func quantas(ate mensagem: Mensagem.ID, em chats: [Chat]) -> Int? {
        let ordenadas = ordenar(chats)
        guard let indice = ordenadas.lastIndex(where: { $0.mensagemID == mensagem }) else { return nil }
        return ordenadas.count - indice
    }
}
