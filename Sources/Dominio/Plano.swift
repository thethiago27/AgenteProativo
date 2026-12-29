import Foundation

public enum CriterioDeAceite: String, Codable, Sendable, CaseIterable {
    case testesPassaram, prEmRascunho, ciAprovado, decisaoHumana
}

public enum VereditoDaEtapa: String, Codable, Sendable, CaseIterable {
    case aprovado, reprovado, pendente, semEvidencia
}

public enum EstadoDaEtapa: String, Codable, Sendable {
    case pendente, emExecucao, aguardandoVerificacao, aprovada, bloqueada
}

public enum SituacaoDoPlano: String, Codable, Sendable {
    case ativo, pausado, concluido, cancelado
}

public struct EvidenciaDaEtapa: Hashable, Sendable, Codable {
    public let criterio: CriterioDeAceite
    public let veredito: VereditoDaEtapa
    public let motivo: String
    public let proximoEvento: String?
    public let verificadaEm: Date

    public init(
        criterio: CriterioDeAceite, veredito: VereditoDaEtapa, motivo: String,
        proximoEvento: String? = nil, verificadaEm: Date
    ) {
        self.criterio = criterio
        self.veredito = veredito
        self.motivo = motivo
        self.proximoEvento = proximoEvento
        self.verificadaEm = verificadaEm
    }
}

public struct DecisaoHumanaAprovada: Hashable, Sendable, Codable {
    public let planoId: UUID
    public let versaoDoPlano: Int
    public let etapaId: UUID
    public let alvo: String
    public let aprovadaEm: Date

    public init(planoId: UUID, versaoDoPlano: Int, etapaId: UUID, alvo: String, aprovadaEm: Date) {
        self.planoId = planoId
        self.versaoDoPlano = versaoDoPlano
        self.etapaId = etapaId
        self.alvo = alvo
        self.aprovadaEm = aprovadaEm
    }
}

public enum Vereditos {
    public static func combinar(_ criterios: [VereditoDaEtapa]) -> VereditoDaEtapa {
        if criterios.contains(.reprovado) { return .reprovado }
        if criterios.contains(.pendente) { return .pendente }
        if criterios.isEmpty || criterios.contains(.semEvidencia) { return .semEvidencia }
        return .aprovado
    }
}

public struct Etapa: Hashable, Sendable, Codable {
    public let id: UUID
    public let repositorio: Repositorio
    public let resultadoEsperado: String
    public let criterios: [CriterioDeAceite]
    public let dependeDe: [UUID]
    public var orcamentoDeTentativas: Int

    public var tentativas = 0
    public var veredito: VereditoDaEtapa?
    public var motivo: String?
    public var proximoEvento: String?
    public var pr: PullRequest?
    public var estado: EstadoDaEtapa = .pendente
    public var responsavel: String = "Agente"
    public var commitDeOrigem: String?
    public var commitObservado: String?
    /// Quando o app viu esse commit pela primeira vez. Conta a espera pelo começo do CI. Não existia nas primeiras versões.
    public var commitObservadoEm: Date?
    public var marcaAtual: String?
    public var eventoAtualId: String?
    public var bloqueioSemRetentativa = false
    public var evidencias: [EvidenciaDaEtapa] = []
    public var proximaVerificacao: Date?
    public var errosDeVerificacao = 0

    public init(
        id: UUID, repositorio: Repositorio, resultadoEsperado: String,
        criterios: [CriterioDeAceite], dependeDe: [UUID], orcamentoDeTentativas: Int,
        commitDeOrigem: String? = nil, responsavel: String = "Agente"
    ) {
        self.id = id
        self.repositorio = repositorio
        self.resultadoEsperado = resultadoEsperado
        self.criterios = criterios
        self.dependeDe = dependeDe
        self.orcamentoDeTentativas = orcamentoDeTentativas
        self.commitDeOrigem = commitDeOrigem
        self.responsavel = responsavel
    }

    public mutating func observar(_ commit: String, em agora: Date) {
        if commitObservado != commit || commitObservadoEm == nil { commitObservadoEm = agora }
        commitObservado = commit
    }
}

public struct Plano: Hashable, Sendable, Codable {
    public let id: UUID
    public let versao: Int
    public let objetivo: String
    public var etapas: [Etapa]
    public var situacao: SituacaoDoPlano = .ativo
    public var criadoEm: Date = .distantPast
    public var encerradoEm: Date?
    public var assuntoId: UUID?
    public var aprovacoes: [DecisaoHumanaAprovada] = []

    public init(
        id: UUID, versao: Int, objetivo: String, etapas: [Etapa],
        situacao: SituacaoDoPlano = .ativo, criadoEm: Date = .distantPast,
        encerradoEm: Date? = nil, assuntoId: UUID? = nil, aprovacoes: [DecisaoHumanaAprovada] = []
    ) {
        self.id = id
        self.versao = versao
        self.objetivo = objetivo
        self.etapas = etapas
        self.situacao = situacao
        self.criadoEm = criadoEm
        self.encerradoEm = encerradoEm
        self.assuntoId = assuntoId
        self.aprovacoes = aprovacoes
    }

    public static func marca(plano: UUID, etapa: UUID, tentativa: Int) -> String {
        "<!-- agente-proativo-etapa: plano=\(plano.uuidString) etapa=\(etapa.uuidString) tentativa=\(tentativa) -->"
    }

    /// O que a Marca tem de igual em todas as tentativas da mesma etapa. Nulo se o texto não é uma Marca.
    public static func etapaNaMarca(_ marca: String) -> String? {
        marca.range(of: " tentativa=").map { String(marca[..<$0.lowerBound]) }
    }

    /// Os branches com o trabalho de que a etapa depende, direta ou indiretamente, no mesmo repositório. As dependências vêm antes.
    public func branchesDeOrigem(de etapa: Etapa) -> [String] {
        let porId = Dictionary(etapas.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var vistas: Set<UUID> = [etapa.id]
        var branches: [String] = []
        func visitar(_ atual: Etapa) {
            for id in atual.dependeDe where vistas.insert(id).inserted {
                guard let requisito = porId[id] else { continue }
                visitar(requisito)
                if requisito.repositorio == etapa.repositorio, let branch = requisito.pr?.branch, !branches.contains(branch) { branches.append(branch) }
            }
        }
        visitar(etapa)
        return branches
    }

    public func prontas() -> [Etapa] {
        let aprovadas = Set(etapas.filter { $0.veredito == .aprovado }.map(\.id))
        return etapas.filter { $0.veredito != .aprovado && aprovadas.isSuperset(of: $0.dependeDe) }
    }

    public func prontasParaEntregar() -> [Etapa] {
        guard situacao == .ativo else { return [] }
        return prontas().filter { $0.estado == .pendente }
    }

    public func ciclo() -> [UUID] {
        let grafo = Dictionary(etapas.map { ($0.id, $0.dependeDe) }, uniquingKeysWith: +)
        var visitadas = Set<UUID>()
        var caminho = [UUID]()
        var posicao = [UUID: Int]()
        func visitar(_ id: UUID) -> [UUID]? {
            if let inicio = posicao[id] { return Array(caminho[inicio...]) }
            guard visitadas.insert(id).inserted else { return nil }
            posicao[id] = caminho.count
            caminho.append(id)
            defer {
                caminho.removeLast()
                posicao[id] = nil
            }
            for requisito in grafo[id] ?? [] {
                if let ciclo = visitar(requisito) { return ciclo }
            }
            return nil
        }
        for etapa in etapas {
            if let ciclo = visitar(etapa.id) { return ciclo }
        }
        return []
    }
}
