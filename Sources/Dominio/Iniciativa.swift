import Foundation

/// Quando o assistente pode pensar sozinho, e quantas vezes pode te chamar.
public struct AjustesDaIniciativa: Hashable, Sendable {
    public struct Invalido: Error, Hashable, CustomStringConvertible {
        public let description: String
    }

    public let intervalo: TimeInterval
    /// Em minutos desde a meia-noite.
    public let de: Int
    public let ate: Int
    public let chamadasPorDia: Int

    /// Os horários vêm como "08:00". Com `ate` antes de `de`, vale a noite.
    public init(intervaloEmMinutos: Int = 30, de: String = "08:00", ate: String = "20:00", chamadasPorDia: Int = 3) throws(Invalido) {
        intervalo = TimeInterval(max(10, intervaloEmMinutos) * 60)
        self.de = try Self.minutos(de)
        self.ate = try Self.minutos(ate)
        self.chamadasPorDia = max(1, chamadasPorDia)
        guard self.de != self.ate else { throw Invalido(description: "O horário da iniciativa começa e termina em \(de).") }
    }

    private static func minutos(_ texto: String) throws(Invalido) -> Int {
        let partes = texto.split(separator: ":", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard partes.count == 2, let hora = partes[0], let minuto = partes[1], (0..<60).contains(minuto), (0...1_440).contains(hora * 60 + minuto) else {
            throw Invalido(description: "O horário \"\(texto)\" da iniciativa não existe. Escreva como \"08:00\".")
        }
        return hora * 60 + minuto
    }

    public func dentro(_ data: Date, fuso: TimeZone = .current) -> Bool {
        let partes = Self.calendario(fuso).dateComponents([.hour, .minute], from: data)
        let agora = (partes.hour ?? 0) * 60 + (partes.minute ?? 0)
        return de < ate ? (de..<ate).contains(agora) : agora >= de || agora < ate
    }

    /// "das 8h às 20h"
    public var horario: String { "das \(ExpressaoCron.hora(de)) às \(ExpressaoCron.hora(ate))" }

    static func calendario(_ fuso: TimeZone) -> Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario
    }
}

/// Uma vez em que o assistente te chamou por conta própria.
public struct Chamada: Codable, Hashable, Identifiable, Sendable {
    public let conversa: Chat.ID
    public let titulo: String
    /// Para não repetir a mesma coisa.
    public let resumo: String
    public let quando: Date
    /// Você respondeu "Agora não".
    public var dispensada = false

    public var id: Chat.ID { conversa }

    public init(conversa: Chat.ID, titulo: String, resumo: String, quando: Date) {
        self.conversa = conversa
        self.titulo = titulo
        self.resumo = resumo
        self.quando = quando
    }
}

/// O que a iniciativa lembra de uma vez para outra.
public struct MemoriaDaIniciativa: Codable, Hashable, Sendable {
    public static let maximoDeChamadas = 50

    /// Nasce desligada: ela lê e-mails e agenda e usa o seu plano sem você pedir na hora.
    public var ligada = false
    public var ultima: Date?
    /// O que o último panorama tinha. Só o que não está aqui é novidade.
    public var conhecidas: Set<String> = []
    /// Da mais antiga para a mais nova.
    public private(set) var chamadas: [Chamada] = []
    /// Por que ela ficou quieta da última vez.
    public var motivo: String?
    public var falha: String?

    public init() {}

    public mutating func chamou(_ chamada: Chamada) { chamadas = (chamadas + [chamada]).suffix(Self.maximoDeChamadas) }

    /// Falso quando ela não é mais lembrada.
    @discardableResult
    public mutating func dispensar(_ conversa: Chat.ID) -> Bool {
        guard let posicao = chamadas.firstIndex(where: { $0.conversa == conversa }) else { return false }
        chamadas[posicao].dispensada = true
        return true
    }

    public func chamadas(noDiaDe data: Date, fuso: TimeZone = .current) -> Int {
        let calendario = AjustesDaIniciativa.calendario(fuso)
        return chamadas.count { calendario.isDate($0.quando, inSameDayAs: data) }
    }
}
