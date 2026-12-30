import Foundation

/// Quanta certeza o app tem do que sabe.
public enum Confianca: String, Codable, Comparable, Sendable {
    case baixa, media, alta

    private var nivel: Int {
        switch self {
        case .baixa: 0
        case .media: 1
        case .alta: 2
        }
    }

    public static func < (um: Self, outro: Self) -> Bool { um.nivel < outro.nivel }

    public var rotulo: String {
        switch self {
        case .baixa: "baixa"
        case .media: "média"
        case .alta: "alta"
        }
    }
}

/// De onde veio um Tópico.
public enum OrigemDaInformacao: Codable, Hashable, Sendable {
    /// Você escreveu, confirmou, corrigiu, aceitou ou restaurou com Desfazer.
    case voce
    /// O Aprendiz ou o Consolidador, a partir das mensagens da pessoa. Guarda as conversas.
    case conversa([UUID])
    /// E-mail, agenda, página ou busca. `deOnde` é como a Leitura foi chamada: "um e-mail de Ana".
    case leitura(deOnde: String)
    /// O trabalho do Agente: o Registro da tarefa.
    case agente(tarefa: UUID)
    case vigia(chave: String)
    /// O Episódio do dia.
    case momento(Momento)
    /// Anterior à Procedência.
    case semRegistro

    /// A Confiança de quem entra por esta origem, pela tabela do design. A MemoriaOperacional sobe a do Agente para alta
    /// quando o PR é aceito, e Confirmar sobe a de qualquer origem.
    public var confiancaPadrao: Confianca {
        switch self {
        case .voce: .alta
        case .conversa, .agente, .vigia, .momento, .semRegistro: .media
        case .leitura: .baixa
        }
    }

    public var rotulo: String {
        switch self {
        case .voce: "você"
        case .conversa: "conversa"
        case .leitura(let deOnde): "leitura (\(deOnde))"
        case .agente: "agente"
        case .vigia: "Vigia"
        case .momento(let momento): momento.rotulo
        case .semRegistro: "sem registro"
        }
    }
}

/// De onde veio um Tópico, quando entrou, quando mudou, quando foi confirmado, com quanta certeza e quando rever.
public struct Procedencia: Codable, Hashable, Sendable {
    public var origem: OrigemDaInformacao
    /// Quando o Tópico entrou.
    public var registrado: Date
    /// Quando o texto mudou pela última vez. Nulo enquanto ninguém mexeu.
    public var mudado: Date?
    /// Quando a pessoa confirmou. Nulo enquanto ela não confirmou.
    public var confirmado: Date?
    public var confianca: Confianca
    /// O dia a partir do qual o Tópico pede para ser revisto. Nulo quando ele nunca vence.
    public var reverEm: Date?

    /// Sem `confianca`, vale a da origem.
    public init(
        origem: OrigemDaInformacao, registrado: Date, mudado: Date? = nil, confirmado: Date? = nil,
        confianca: Confianca? = nil, reverEm: Date? = nil
    ) {
        self.origem = origem
        self.registrado = registrado
        self.mudado = mudado
        self.confirmado = confirmado
        self.confianca = confianca ?? origem.confiancaPadrao
        self.reverEm = reverEm
    }
}

/// Quando um Tópico pede para ser revisto, pela Confiança e pela seção.
public enum PoliticaDeRevisao {
    public static let diasNaBaixa = 30
    public static let diasNaMedia = 120
    public static let diasNaAlta = 180

    /// Na Confiança alta, só estas seções vencem. O que a pessoa escreveu sobre fatos e gostos não envelhece por si.
    public static let secoesQueVencemNaAlta = ["Compromissos", "Rotina", "Objetivos"]

    /// As Seções operacionais de uma Memória de projeto. Elas se mantêm sozinhas, pelo teto de 20 Tópicos.
    private static let secoesOperacionais = ["Funcionou", "Falhou", "Precisou de você"]

    /// 30 dias depois de `desde` na Confiança baixa, 120 na média e 180 na alta, esta só em Compromissos, Rotina e Objetivos.
    /// Nas Seções operacionais, nunca. `desde` é o registro, ou a mudança ou a confirmação, o que for mais novo.
    public static func data(confianca: Confianca, secao: String, desde: Date) -> Date? {
        guard !contem(secoesOperacionais, secao) else { return nil }
        let dias: Int
        switch confianca {
        case .baixa: dias = diasNaBaixa
        case .media: dias = diasNaMedia
        case .alta:
            guard contem(secoesQueVencemNaAlta, secao) else { return nil }
            dias = diasNaAlta
        }
        return desde.addingTimeInterval(TimeInterval(dias) * 86_400)
    }

    private static func contem(_ secoes: [String], _ titulo: String) -> Bool {
        secoes.contains { DocumentoMarkdown.iguais($0, titulo) }
    }
}

/// Uma mudança de Tópico com a Procedência de quem a pediu.
public struct MudancaComProcedencia: Hashable, Sendable {
    public let mudanca: DocumentoMarkdown.Mudanca
    public let procedencia: Procedencia

    public init(mudanca: DocumentoMarkdown.Mudanca, procedencia: Procedencia) {
        self.mudanca = mudanca
        self.procedencia = procedencia
    }
}
