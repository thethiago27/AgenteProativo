import Dominio
import Foundation

public protocol FonteDeEventos: Sendable {
    func buscar() async throws -> [Evento]
}

public protocol Triador: Sendable {
    func triar(_ evento: Evento) async throws -> Triagem
}

public struct Tarefa: Sendable {
    public let instrucoes: String
    public let pasta: URL
    /// Nulo usa as ferramentas de código do motor. Vazio não dá nenhuma: só pensar e responder.
    public let ferramentas: [String]?
    /// Nulo usa o modelo configurado no motor.
    public let modelo: String?
    public let esforco: Esforco?
    /// Investiga e revisa, mas não muda nada na pasta.
    public let somenteLeitura: Bool
    /// Quem ele pode despachar. Só o agente principal tem uma.
    public let equipe: Equipe?

    public init(
        instrucoes: String, pasta: URL, ferramentas: [String]? = nil, modelo: String? = nil, esforco: Esforco? = nil,
        somenteLeitura: Bool = false, equipe: Equipe? = nil
    ) {
        self.instrucoes = instrucoes
        self.pasta = pasta
        self.ferramentas = ferramentas
        self.modelo = modelo
        self.esforco = esforco
        self.somenteLeitura = somenteLeitura
        self.equipe = equipe
    }
}

/// Quem pensa e mexe no código: o Claude via ACP ou o GPT via Codex. Trocar por API é escrever outro adaptador.
public protocol MotorDeAgente: Sendable {
    /// Devolve o resumo escrito pelo agente. `autorizar` é consultado a cada ferramenta que pede permissão.
    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String
}

/// Um motor que roda o modelo que a tarefa pedir.
public protocol MotorDeSubagentes: MotorDeAgente {
    /// Dos modelos pedidos, os que dá para usar agora. Vazio sem login ou com o plano no teto.
    func livres(_ modelos: [String]) async -> [String]
}

/// O que chega enquanto o Claude responde numa conversa.
public enum Novidade: Hashable, Sendable {
    case texto(String)
    /// Começou a usar uma ferramenta, pelo nome curto.
    case ferramenta(String)
}

/// A sessão não existe mais: o processo caiu ou foi encerrado. Abra outra e conte de novo o que foi dito.
public struct SessaoPerdida: Error, Hashable, CustomStringConvertible {
    public let description = "O Claude caiu. Mande de novo."
    public init() {}
}

/// Uma conversa de várias mensagens. O modelo só alcança as ferramentas entregues ao abrir.
public protocol MotorDeConversa: Sendable {
    /// Devolve o id da sessão, que vale até `fechar` ou `encerrar`.
    func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat) async throws -> String
    /// Volta quando a resposta termina. Cancelar a tarefa interrompe a resposta, e a sessão continua valendo.
    func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws
    func fechar(_ sessao: String) async
    /// Solta o processo. Todas as sessões se perdem.
    func encerrar() async
}

/// O que o Claude pode fazer numa conversa. O texto devolvido é o que ele lê; um erro também.
public protocol FerramentasDoChat: Sendable {
    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String
    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String
    func verAgente() async throws -> String
    func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String
}

public struct Parecer: Hashable, Sendable {
    public let modelo: String
    /// De 0 a 1.
    public let confianca: Double
    /// De 1 a 4, na mesma escala de `ModeloDeSubagente.faixa`.
    public let dificuldade: Int

    public init(modelo: String, confianca: Double, dificuldade: Int) {
        self.modelo = modelo
        self.confianca = confianca
        self.dificuldade = dificuldade
    }
}

/// Opina sobre o melhor modelo para uma subtarefa. Só pode receber o papel e o resumo dela.
public protocol DecisorDeModelo: Sendable {
    func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer
}

public enum ErroDoMotor: Error, Equatable, CustomStringConvertible {
    /// O plano chegou no teto. Tentar de novo depois da data.
    case limiteDoPlano(ate: Date?)
    /// Só uma pessoa resolve: login, configuração. Pausa o agente.
    case precisaDeVoce(String)
    case falhou(String)

    public var description: String {
        switch self {
        case .limiteDoPlano: "O plano chegou no teto configurado."
        case .precisaDeVoce(let motivo), .falhou(let motivo): motivo
        }
    }
}

/// Cópia descartável do repositório onde uma tarefa acontece.
public struct Bancada: Hashable, Sendable {
    public let raiz: URL
    public let pasta: URL
    public let base: String
    public let branch: String

    public init(raiz: URL, pasta: URL, base: String, branch: String) {
        self.raiz = raiz
        self.pasta = pasta
        self.base = base
        self.branch = branch
    }
}

public protocol Oficina: Sendable {
    func preparar(_ evento: Evento) async throws -> Bancada
    func arquivosAlterados(em bancada: Bancada) async throws -> [String]
    func publicar(_ bancada: Bancada, evento: Evento, resumo: String) async throws -> PullRequest
    func descartar(_ bancada: Bancada) async
    func desfazer(_ pullRequest: PullRequest, em repositorio: Repositorio) async throws
}

public struct Pedido: Hashable, Identifiable, Sendable {
    public let id: UUID
    public let repositorio: Repositorio
    public let tarefa: String
    public let acao: String
    public let motivo: String
    /// O subagente que pediu. Nulo quando é o agente principal.
    public let quem: String?

    public init(id: UUID = UUID(), repositorio: Repositorio, tarefa: String, acao: String, motivo: String, quem: String? = nil) {
        self.id = id
        self.repositorio = repositorio
        self.tarefa = tarefa
        self.acao = acao
        self.motivo = motivo
        self.quem = quem
    }
}

public enum Resposta: Sendable {
    case aprovado, recusado, semResposta
}

public protocol Aprovador: Sendable {
    /// Sempre volta. Sem resposta no prazo, o agente segue por outro caminho.
    func pedir(_ pedido: Pedido) async -> Resposta
}

public protocol Memoria: Sendable {
    func carregar() throws -> Estado
    func salvar(_ estado: Estado) throws
}
