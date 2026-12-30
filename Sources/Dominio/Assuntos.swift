import Foundation

public enum OrigemDoAssunto: String, Hashable, Sendable {
    case pessoa, chamada, rotina, item

    /// "Você", "Chamada", "Rotina", "Feed".
    public var rotulo: String {
        switch self {
        case .pessoa: "Você"
        case .chamada: "Chamada"
        case .rotina: "Rotina"
        case .item: "Feed"
        }
    }
}

public enum Destino: Hashable, Sendable {
    case automatico, novo
    case assunto(Chat.ID)
}

public enum MotivoDoAssunto: String, Codable, Hashable, Sendable {
    case escolhido
    case novoAssunto
    case atual
    case novoPeloTempo
}

public enum Assuntos {
    /// O Assunto com a mensagem mais nova. Empate: o maior `id.uuidString`. Assuntos sem mensagem não contam.
    public static func atual(_ chats: [Chat]) -> Chat? {
        chats.filter { !$0.mensagens.isEmpty }.max {
            ($0.atualizado, $0.id.uuidString) < ($1.atualizado, $1.id.uuidString)
        }
    }

    /// Nulo é começar um Assunto. `.assunto` de um id que não existe também é nulo (Req 2.7).
    public static func destino(_ escolha: Destino, em chats: [Chat], agora: Date, tempoParaNovo: TimeInterval) -> Chat.ID? {
        switch escolha {
        case .novo:
            return nil
        case .assunto(let id):
            return chats.contains { $0.id == id } ? id : nil
        case .automatico:
            return atualDentroDoTempo(em: chats, agora: agora, tempoParaNovo: tempoParaNovo)?.id
        }
    }

    public static func motivo(_ escolha: Destino, em chats: [Chat], agora: Date, tempoParaNovo: TimeInterval) -> MotivoDoAssunto {
        switch escolha {
        case .novo:
            return .novoAssunto
        case .assunto:
            return .escolhido
        case .automatico:
            return atualDentroDoTempo(em: chats, agora: agora, tempoParaNovo: tempoParaNovo) != nil ? .atual : .novoPeloTempo
        }
    }

    private static func atualDentroDoTempo(em chats: [Chat], agora: Date, tempoParaNovo: TimeInterval) -> Chat? {
        guard let atual = atual(chats), agora.timeIntervalSince(atual.atualizado) < tempoParaNovo else { return nil }
        return atual
    }

    public static func naoVistos(_ chats: [Chat]) -> Int {
        chats.reduce(0) { total, chat in
            total + chat.mensagens.count { $0.naoVista == true }
        }
    }
}

/// Os ajustes já limitados (Req 11).
public struct AjustesDaConversa: Hashable, Sendable {
    public static let padrao = AjustesDaConversa()

    public static let minimoEmMinutos = 10
    public static let maximoEmMinutos = 1_440
    public static let padraoEmMinutos = 60

    public static let minimoDaRetomada = 2_000
    public static let maximoDaRetomada = 24_000
    public static let padraoDaRetomada = 12_000

    public static let minimoDoTeto = 20_000
    public static let maximoDoTeto = 150_000
    public static let padraoDoTeto = 60_000

    /// 10 a 1.440 minutos, padrão 60.
    public let tempoParaNovoAssunto: TimeInterval
    /// 2.000 a 24.000, padrão 12.000.
    public let limiteDaRetomada: Int
    /// 20.000 a 150.000, padrão 60.000.
    public let tetoDaSessao: Int

    public init(novoAssuntoEmMinutos: Int? = nil, caracteresAoRetomar: Int? = nil, tokensPorSessao: Int? = nil) {
        let minutos = min(max(novoAssuntoEmMinutos ?? Self.padraoEmMinutos, Self.minimoEmMinutos), Self.maximoEmMinutos)
        tempoParaNovoAssunto = TimeInterval(minutos * 60)
        limiteDaRetomada = min(max(caracteresAoRetomar ?? Self.padraoDaRetomada, Self.minimoDaRetomada), Self.maximoDaRetomada)
        tetoDaSessao = min(max(tokensPorSessao ?? Self.padraoDoTeto, Self.minimoDoTeto), Self.maximoDoTeto)
    }

    public var orcamento: OrcamentoDaSessao { OrcamentoDaSessao(teto: tetoDaSessao) }
}
