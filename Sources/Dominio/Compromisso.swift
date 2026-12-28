import Foundation

/// Um compromisso, já sem o que não interessa guardar (e-mails dos convidados, links).
public struct Compromisso: Hashable, Sendable {
    public var titulo: String
    public var inicio: Date
    public var fim: Date
    public var diaInteiro: Bool
    public var local: String
    public var notas: String
    public var participantes: [String]
    public var calendario: String
    /// Marcado para se repetir no Calendário.
    public var repete: Bool

    public init(
        titulo: String, inicio: Date, fim: Date, diaInteiro: Bool = false, local: String = "", notas: String = "",
        participantes: [String] = [], calendario: String = "", repete: Bool = false
    ) {
        self.titulo = titulo
        self.inicio = inicio
        self.fim = fim
        self.diaInteiro = diaInteiro
        self.local = local
        self.notas = notas
        self.participantes = participantes
        self.calendario = calendario
        self.repete = repete
    }
}
