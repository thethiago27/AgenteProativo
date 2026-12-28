import Foundation

/// De quem é a assinatura que paga pelo subagente.
public enum Provedor: String, Codable, Hashable, Sendable, CaseIterable {
    case claude, gpt
}

public enum Esforco: String, Codable, Hashable, Sendable {
    case low, medium, high

    /// Dificuldade de 1 a 4.
    public init(dificuldade: Int) {
        self = dificuldade <= 1 ? .low : dificuldade == 2 ? .medium : .high
    }
}

public struct ModeloDeSubagente: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let nome: String
    public let provedor: Provedor
    /// De 1 (leve) a 4 (o mais forte). O roteador prefere a menor que resolve.
    public let faixa: Int
    /// O que o modelo de decisão lê para escolher. Em inglês, a língua em que ele foi mais treinado.
    public let descricao: String

    public init(id: String, nome: String, provedor: Provedor, faixa: Int, descricao: String) {
        self.id = id
        self.nome = nome
        self.provedor = provedor
        self.faixa = faixa
        self.descricao = descricao
    }

    /// Do mais leve ao mais forte.
    public static let catalogo: [ModeloDeSubagente] = [
        .init(
            id: "claude-haiku-5-5", nome: "Haiku 5.5", provedor: .claude, faixa: 1,
            descricao: "Light. Best for locating code, reading files, listing usages and summarizing. No deep reasoning."
        ),
        .init(
            id: "gpt-6-luna", nome: "GPT-6 Luna", provedor: .gpt, faixa: 1,
            descricao: "Light. Best for small mechanical edits with exact instructions: rename, typo, version bump, config value."
        ),
        .init(
            id: "claude-sonnet-5-6", nome: "Sonnet 5.6", provedor: .claude, faixa: 2,
            descricao: "Medium. Best for everyday changes that need reading context first: ordinary bugs, routine reviews, tests that follow existing patterns."
        ),
        .init(
            id: "gpt-6.2-sol", nome: "GPT-6.2 Sol", provedor: .gpt, faixa: 2,
            descricao: "Medium. Best for well-specified implementation work: a function, an endpoint, a failing test with a clear message, build errors."
        ),
        .init(
            id: "claude-opus-5-6", nome: "Opus 5.6", provedor: .claude, faixa: 3,
            descricao: "Strong. Best for hard changes across many files, refactors, security-sensitive reviews and bugs whose cause is unknown."
        ),
        .init(
            id: "gpt-6.3-astra", nome: "GPT-6.3 Astra", provedor: .gpt, faixa: 3,
            descricao: "Strong. Best for hard algorithmic problems, performance, concurrency and difficult debugging in a contained area."
        ),
        .init(
            id: "claude-fable-5-2", nome: "Fable 5.2", provedor: .claude, faixa: 4,
            descricao: "Strongest and most expensive. Only for problems where strong models are likely to fail: architecture-wide or very ambiguous."
        ),
    ]
}

public enum Papel: String, Codable, Hashable, Sendable, CaseIterable {
    case investigar, editar, revisar

    public var edita: Bool { self == .editar }
}

/// O que o agente principal pediu a um subagente.
public struct Subtarefa: Hashable, Sendable {
    /// Teto do `resumo`, a única parte que sai para o modelo de decisão.
    public static let maximoDoResumo = 300

    public let papel: Papel
    /// Descrição curta, sem código nem nomes. Vai para o Gemini.
    public let resumo: String
    /// O pedido completo. Só o subagente escolhido vê.
    public let instrucoes: String
    /// Subagente que não resolveu. O novo usa um modelo de faixa mais alta.
    public let refazerDe: String?

    public init(papel: Papel, resumo: String, instrucoes: String, refazerDe: String? = nil) {
        self.papel = papel
        self.resumo = resumo
        self.instrucoes = instrucoes
        self.refazerDe = refazerDe
    }
}

/// O modelo que vai fazer a subtarefa, e por quê.
public struct Escolha: Hashable, Sendable {
    public let modelo: ModeloDeSubagente
    public let esforco: Esforco
    public let motivo: String

    public init(modelo: ModeloDeSubagente, esforco: Esforco, motivo: String) {
        self.modelo = modelo
        self.esforco = esforco
        self.motivo = motivo
    }
}

/// O retrato de um subagente, para a tela e para o histórico.
public struct Subagente: Codable, Hashable, Identifiable, Sendable {
    public enum Etapa: String, Codable, Sendable {
        case naFila, escolhendo, trabalhando, concluido, falhou, cancelado

        public var acabou: Bool { [.concluido, .falhou, .cancelado].contains(self) }
    }

    public let id: String
    public let papel: Papel
    public let resumo: String
    public var etapa: Etapa
    /// Nome do modelo. Nulo até a escolha.
    public var modelo: String?
    public var esforco: Esforco?
    /// Por que este modelo.
    public var motivo: String?

    public init(id: String, papel: Papel, resumo: String, etapa: Etapa = .naFila, modelo: String? = nil, esforco: Esforco? = nil, motivo: String? = nil) {
        self.id = id
        self.papel = papel
        self.resumo = resumo
        self.etapa = etapa
        self.modelo = modelo
        self.esforco = esforco
        self.motivo = motivo
    }

    /// Como ele aparece num pedido de aprovação.
    public var rotulo: String { [id, modelo].compactMap(\.self).joined(separator: ", ") }
}
