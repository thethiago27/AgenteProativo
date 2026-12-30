import Foundation

public enum NivelDaTrilha: String, Codable, CaseIterable, Sendable {
    case desligada, resumo, completa
}

public enum OrigemNaTrilha: String, Codable, CaseIterable, Sendable {
    case conversa, tarefa, subagente, rotina, acompanhamento, iniciativa, feed, delegacao, plano
    case consolidador, lapidador, vigia, indice, tela, espaco, avulso, app
}

public enum CategoriaDoPasso: String, Codable, CaseIterable, Sendable {
    case modelo, ferramenta, decisao, trabalho, pessoa, externo, app
}

public enum TipoDePasso: String, Codable, CaseIterable, Sendable {
    case sessaoAberta = "sessao.aberta"
    case sessaoFechada = "sessao.fechada"
    case sessaoPerdida = "sessao.perdida"
    case pedido = "modelo.pedido"
    case texto = "modelo.texto"
    case pensamento = "modelo.pensamento"
    case plano = "modelo.plano"
    case fimDoTurno = "modelo.fim"
    case falhaDoModelo = "modelo.falha"
    case chamada = "modelo.chamada"
    case avisoDoAdaptador = "adaptador.aviso"
    case ferramentaInicio = "ferramenta.inicio"
    case ferramentaFim = "ferramenta.fim"
    case permissao = "ferramenta.permissao"
    case decisao = "decisao"
    case trabalhoInicio = "trabalho.inicio"
    case trabalhoFim = "trabalho.fim"
    case mensagem = "pessoa.mensagem"
    case pedidoDePermissao = "pessoa.pedido"
    case resposta = "pessoa.resposta"
    case acao = "pessoa.acao"
    case notificacao = "pessoa.notificacao"
    case pagina = "externo.pagina"
    case github = "externo.github"
    case git = "externo.git"
    case gmail = "externo.gmail"
    case abriu = "app.abriu"
    case montagem = "app.montagem"
    case fechou = "app.fechou"
    case processo = "app.processo"
    case falhaDoApp = "app.falha"
    case perdas = "trilha.perdas"
    case cheia = "trilha.cheia"
    case apagada = "trilha.apagada"
    case protocolo = "protocolo"

    public var categoria: CategoriaDoPasso {
        switch self {
        case .sessaoAberta, .sessaoFechada, .sessaoPerdida,
             .pedido, .texto, .pensamento, .plano, .fimDoTurno, .falhaDoModelo, .chamada, .avisoDoAdaptador:
            .modelo
        case .ferramentaInicio, .ferramentaFim, .permissao:
            .ferramenta
        case .decisao:
            .decisao
        case .trabalhoInicio, .trabalhoFim:
            .trabalho
        case .mensagem, .pedidoDePermissao, .resposta, .acao, .notificacao:
            .pessoa
        case .pagina, .github, .git, .gmail:
            .externo
        case .abriu, .montagem, .fechou, .processo, .falhaDoApp,
             .perdas, .cheia, .apagada, .protocolo:
            .app
        }
    }
}

public enum PontoDeDecisao: String, Codable, CaseIterable, Sendable {
    case triagem, fila, autonomia, publicacao, controle
    case porteiro, rotinaPedida, chrome
    case roteador, equipe
    case assunto, contexto, teto, reabertura, marca
    case iniciativa, rotina, feed, etapa, entrega
    case navegador, inspecao, guarda, cota
}

public struct Rastro: Codable, Hashable, Sendable {
    public var origem: OrigemNaTrilha
    public var conversa: UUID?
    public var tarefa: String?
    public var plano: UUID?
    public var rotina: UUID?
    public var sessao: String?
    public var turno: UUID?
    public var chamada: String?
    /// "claude", "codex", "gemini" ou "apple".
    public var motor: String?
    /// O rótulo do Subagente, o papel na Delegação ou o processo.
    public var quem: String?

    public static let app = Rastro(origem: .app)

    public init(
        origem: OrigemNaTrilha,
        conversa: UUID? = nil,
        tarefa: String? = nil,
        plano: UUID? = nil,
        rotina: UUID? = nil,
        sessao: String? = nil,
        turno: UUID? = nil,
        chamada: String? = nil,
        motor: String? = nil,
        quem: String? = nil
    ) {
        self.origem = origem
        self.conversa = conversa
        self.tarefa = tarefa
        self.plano = plano
        self.rotina = rotina
        self.sessao = sessao
        self.turno = turno
        self.chamada = chamada
        self.motor = motor
        self.quem = quem
    }
}

public struct PassoDaTrilha: Codable, Hashable, Identifiable, Sendable {
    public static let maximoDaDescricao = 300
    public static let maximoDoCampo = 2_000
    public static let maximoDoTexto = 100_000
    public static let maximoDoProtocolo = 1_000_000

    public let id: UUID
    /// Milissegundos: a linha guarda e devolve exatamente isto.
    public let quando: Date
    /// Posta pela Trilha. Zero até lá.
    public var ordem: Int
    public let tipo: TipoDePasso
    public var rastro: Rastro
    public var descricao: String
    public var campos: [String: String]
    /// Segundos.
    public var duracao: Double?
    public var falhou: Bool
    public var conteudo: [String: String]
    /// Campo ou texto do Conteúdo → caracteres que ficaram de fora.
    public var cortados: [String: Int]

    public var categoria: CategoriaDoPasso { tipo.categoria }

    public init(
        id: UUID = UUID(),
        quando: Date = Date(),
        ordem: Int = 0,
        tipo: TipoDePasso,
        rastro: Rastro = .app,
        descricao: String,
        campos: [String: String] = [:],
        duracao: Double? = nil,
        falhou: Bool = false,
        conteudo: [String: String] = [:],
        cortados: [String: Int] = [:]
    ) {
        self.id = id
        self.quando = Self.arredondarMilissegundos(quando)
        self.ordem = ordem
        self.tipo = tipo
        self.rastro = rastro
        self.descricao = descricao
        self.campos = campos
        self.duracao = duracao
        self.falhou = falhou
        self.conteudo = conteudo
        self.cortados = cortados
    }

    public static func arredondarMilissegundos(_ data: Date) -> Date {
        let ms = Int64((data.timeIntervalSince1970 * 1_000.0).rounded())
        return Date(timeIntervalSince1970: Double(ms) / 1_000.0)
    }
}
