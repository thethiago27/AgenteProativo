import Foundation

public struct PullRequest: Codable, Hashable, Sendable {
    public let numero: Int
    public let url: String
    public let branch: String

    public init(numero: Int, url: String, branch: String) {
        self.numero = numero
        self.url = url
        self.branch = branch
    }
}

public enum Situacao: String, Codable, Sendable {
    case ignorado, avisado, semMudanca, publicado, falhou, desfeito
}

/// Uma linha do feed: o que o agente viu e o que fez.
public struct Registro: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let quando: Date
    public let evento: Evento
    public var situacao: Situacao
    public let detalhe: String
    public let pullRequest: PullRequest?
    /// Quem ajudou. Nulo nos registros sem subagentes e nos de versões antigas.
    public let subagentes: [Subagente]?
    /// Quando a tarefa começou. Nulo nos registros sem tarefa e nos de versões antigas.
    public var iniciado: Date?

    public init(
        id: UUID = UUID(), quando: Date, evento: Evento, situacao: Situacao, detalhe: String,
        pullRequest: PullRequest? = nil, subagentes: [Subagente]? = nil, iniciado: Date? = nil
    ) {
        self.id = id
        self.quando = quando
        self.evento = evento
        self.situacao = situacao
        self.detalhe = detalhe
        self.pullRequest = pullRequest
        self.subagentes = subagentes
        self.iniciado = iniciado
    }
}

public struct Tentativas: Codable, Hashable, Sendable {
    public var quantas: Int
    public var ultima: Date

    public init(quantas: Int, ultima: Date) {
        self.quantas = quantas
        self.ultima = ultima
    }
}

/// Tudo que precisa sobreviver a um reinício.
public struct Estado: Codable, Hashable, Sendable {
    public var vistos: [String: Date] = [:]
    public var fila: [Evento] = []
    public var emAndamento: Evento?
    /// Os subagentes da tarefa em andamento. Opcional para abrir o arquivo de versões antigas.
    public var equipe: [Subagente]?
    public var tentativas: [String: Tentativas] = [:]
    /// Aprovações seguidas por ação. Uma recusa zera a contagem.
    public var confianca: [String: Int] = [:]
    /// Início de cada tarefa das últimas 24 horas.
    public var inicios: [Date] = []
    public var historico: [Registro] = []
    /// Motivo da pausa. Nulo quando o agente está livre para trabalhar.
    public var pausa: String?
    /// Não iniciar tarefas antes desta data (limite do plano).
    public var adiadoAte: Date?

    public init() {}

    /// Quantos Registros o histórico guarda.
    public static let maximoDoHistorico = 200

    /// Descarta o que não influencia mais nenhuma decisão.
    public mutating func podar(agora: Date) {
        let dia: TimeInterval = 86_400
        vistos = vistos.filter { agora.timeIntervalSince($0.value) < 90 * dia }
        tentativas = tentativas.filter { agora.timeIntervalSince($0.value.ultima) < 7 * dia }
        inicios.removeAll { agora.timeIntervalSince($0) >= dia }
        if historico.count > Self.maximoDoHistorico { historico.removeLast(historico.count - Self.maximoDoHistorico) }
    }
}
