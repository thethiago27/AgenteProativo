import Foundation

/// Um evento do Calendário deste Mac, como o assistente o vê para mudar ou apagar.
public struct EventoNaAgenda: Hashable, Sendable {
    /// O do Calendário. Num evento que se repete, é o mesmo em todas as vezes: quem diz qual delas é `compromisso.inicio`.
    public let id: String
    public var compromisso: Compromisso
    /// Há convidados além de você: mudar ou apagar pode mandar aviso para eles.
    public let comOutros: Bool
    /// Dá para mudar por aqui. Não dá num calendário só de leitura nem num convite que outra pessoa organizou.
    public let editavel: Bool

    public init(id: String, compromisso: Compromisso, comOutros: Bool = false, editavel: Bool = true) {
        self.id = id
        self.compromisso = compromisso
        self.comOutros = comOutros
        self.editavel = editavel
    }
}

/// O que criar num evento, ou o que mudar nele. Nulo fica como está; ao criar, nulo é o padrão.
public struct DadosDoEvento: Hashable, Sendable {
    public static let maximoDoTitulo = 200
    public static let maximoDoLocal = 300
    public static let maximoDasNotas = 2_000

    public var titulo: String?
    public var inicio: Date?
    public var fim: Date?
    public var diaInteiro: Bool?
    public var local: String?
    public var notas: String?
    /// O nome de um dos seus calendários. Ao criar, nulo usa o padrão do Mac.
    public var calendario: String?

    public init(
        titulo: String? = nil, inicio: Date? = nil, fim: Date? = nil, diaInteiro: Bool? = nil, local: String? = nil,
        notas: String? = nil, calendario: String? = nil
    ) {
        self.titulo = titulo
        self.inicio = inicio
        self.fim = fim
        self.diaInteiro = diaInteiro
        self.local = local
        self.notas = notas
        self.calendario = calendario
    }

    public var vazio: Bool { self == DadosDoEvento() }
}

/// Uma mudança na agenda, já descrita, para o porteiro decidir.
public struct MudancaNaAgenda: Hashable, Sendable {
    public enum Tipo: String, Hashable, Sendable { case criar, mudar, apagar }

    public let tipo: Tipo
    /// Em português, para o cartão: "Criar “Dentista” na ter., 5 de jan., das 14:00 às 15:00".
    public let resumo: String
    /// Em inglês, para o revisor. Só o que muda e o horário: o título e o local podem ter sido escritos por quem convidou,
    /// e o revisor não recebe nada da agenda.
    public let paraORevisor: String
    /// Mudar ou apagar manda aviso para outros convidados.
    public let comOutros: Bool

    public init(tipo: Tipo, resumo: String, paraORevisor: String, comOutros: Bool = false) {
        self.tipo = tipo
        self.resumo = resumo
        self.paraORevisor = paraORevisor
        self.comOutros = comOutros
    }
}
