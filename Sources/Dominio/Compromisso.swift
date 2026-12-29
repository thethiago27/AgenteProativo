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
    /// O do Calendário. Numa série, todas as ocorrências têm o mesmo.
    public var identificador: String?
    /// Quando esta ocorrência da série estava marcada. Não muda se ela for adiada sozinha.
    public var ocorrencia: Date?

    /// Reconhece o compromisso depois de adiado, sem confundir com as outras ocorrências da série.
    public var identidade: String? {
        identificador.map { id in ocorrencia.map { "\(id)|\(Int($0.timeIntervalSince1970))" } ?? id }
    }

    public init(
        titulo: String, inicio: Date, fim: Date, diaInteiro: Bool = false, local: String = "", notas: String = "",
        participantes: [String] = [], calendario: String = "", repete: Bool = false, identificador: String? = nil, ocorrencia: Date? = nil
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
        self.identificador = identificador
        self.ocorrencia = ocorrencia
    }
}
