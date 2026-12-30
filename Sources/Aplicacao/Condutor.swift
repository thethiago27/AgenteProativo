import Dominio
import Foundation

// MARK: Portas de Planos e Evidências

public protocol ArquivoDePlanos: Sendable {
    func listar() throws -> [Plano]
    func carregar(_ id: UUID) throws -> Plano?
    func salvar(_ plano: Plano) throws
    func apagar(_ id: UUID) throws
}

public protocol ExecutorDeEtapa: Sendable {
    /// Repetir um pedido que o executor já conhece não faz nada.
    func pedir(_ evento: Evento) async throws
    /// O que ainda não começou sai da fila. O que já começou termina, mas não volta para ela.
    func retirar(_ ids: Set<Evento.ID>) async throws
    func estadoDoAgente() async -> Estado
}

extension Agente: ExecutorDeEtapa {
    public func estadoDoAgente() async -> Estado { estado }
}

public struct EstadoDoPRVerificado: Hashable, Sendable {
    public let repositorio: Repositorio
    public let numero: Int
    public let url: String
    public let branch: String
    public let sha: String
    public let aberto: Bool
    public let rascunho: Bool
    public let autor: String

    public init(
        repositorio: Repositorio, numero: Int, url: String, branch: String,
        sha: String, aberto: Bool, rascunho: Bool, autor: String
    ) {
        self.repositorio = repositorio
        self.numero = numero
        self.url = url
        self.branch = branch
        self.sha = sha
        self.aberto = aberto
        self.rascunho = rascunho
        self.autor = autor
    }
}

public enum ResultadoDeCIVerificado: Hashable, Sendable {
    case aprovado(motivo: String)
    case reprovado(motivo: String)
    case pendente(motivo: String, proximoEvento: String)
    case semEvidencia(motivo: String)
    /// Nenhum trabalho apareceu para o commit. Logo depois do push, ele ainda pode aparecer.
    case semTrabalhos(motivo: String)
    case shaDivergente(esperado: String, observado: String)
}

public enum EvidenciaDeTestes: Hashable, Sendable {
    case aprovado(executados: Int, resumo: String)
    case reprovado(motivo: String)
    case pendente(motivo: String, proximoEvento: String)
    case semEvidencia(motivo: String)
    /// Nenhuma execução apareceu para o commit. Logo depois do push, ela ainda pode aparecer.
    case semExecucoes(motivo: String)
}

public enum ErroDeEvidencia: Error, Hashable, CustomStringConvertible, Sendable {
    case semAcesso(String)
    case esperaDaFonte(Date, motivo: String)
    case recuperacaoBloqueada(String)
    case erroPassageiro(String)

    public var description: String {
        switch self {
        case .semAcesso(let m): m
        case .esperaDaFonte(_, let m): m
        case .recuperacaoBloqueada(let m): m
        case .erroPassageiro(let m): m
        }
    }
}

public protocol LeitorDeEvidencias: Sendable {
    func buscarPRPorMarca(em repositorio: Repositorio, marca: String) async throws -> EstadoDoPRVerificado?
    func estadoDoPR(em repositorio: Repositorio, numero: Int) async throws -> EstadoDoPRVerificado
    func ciDoPR(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> ResultadoDeCIVerificado
    func evidenciasDeTestes(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> EvidenciaDeTestes
}

// MARK: Verificador

public struct ResultadoDaVerificacaoDeEtapa: Hashable, Sendable {
    public let veredito: VereditoDaEtapa
    public let motivo: String
    public let proximoEvento: String?
    public let evidencias: [EvidenciaDaEtapa]
    public let shaObservado: String?
    public let prAtualizado: PullRequest?
}

/// Busca Evidências independentes do Relato do executor e combina os Critérios de aceite via `Vereditos.combinar` (Req 21).
public struct Verificador: Sendable {
    private let leitor: any LeitorDeEvidencias
    private let esperaPeloCI: TimeInterval
    private let agora: @Sendable () -> Date

    /// `esperaPeloCI` é quanto o CI de um commit novo pode demorar para aparecer.
    public init(
        leitor: any LeitorDeEvidencias, esperaPeloCI: TimeInterval = Double(LimitesDoAcompanhamento().esperaPelosChecksEmMinutos * 60),
        agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.leitor = leitor
        self.esperaPeloCI = esperaPeloCI
        self.agora = agora
    }

    public static func alvoDaDecisao(etapa: Etapa, pr: PullRequest?, sha: String?) -> String {
        if let pr {
            return "\(etapa.repositorio)#\(pr.numero)@\(sha ?? "")"
        }
        return "\(etapa.repositorio)@\(sha ?? etapa.commitDeOrigem ?? "")"
    }

    public func verificar(etapa: Etapa, plano: Plano) async throws -> ResultadoDaVerificacaoDeEtapa {
        let agoraAtual = agora()
        var estadoPR: EstadoDoPRVerificado?
        if let pr = etapa.pr {
            estadoPR = try await leitor.estadoDoPR(em: etapa.repositorio, numero: pr.numero)
        }
        let shaAtual = estadoPR?.sha ?? etapa.commitObservado
        let prAtual = estadoPR.map { PullRequest(numero: $0.numero, url: $0.url, branch: $0.branch) } ?? etapa.pr

        var evidencias: [EvidenciaDaEtapa] = []
        for criterio in etapa.criterios {
            let ev = try await avaliar(
                criterio: criterio, etapa: etapa, plano: plano,
                estadoPR: estadoPR, prAtual: prAtual, shaAtual: shaAtual, em: agoraAtual
            )
            evidencias.append(ev)
        }

        let vereditoFinal = Vereditos.combinar(evidencias.map(\.veredito))
        let motivoFinal = Self.resumirMotivo(vereditoFinal, evidencias: evidencias)
        let proximoEvento = evidencias.first { $0.veredito == .pendente }?.proximoEvento
            ?? evidencias.compactMap(\.proximoEvento).first

        return ResultadoDaVerificacaoDeEtapa(
            veredito: vereditoFinal,
            motivo: motivoFinal,
            proximoEvento: proximoEvento,
            evidencias: evidencias,
            shaObservado: shaAtual,
            prAtualizado: prAtual
        )
    }

    private func avaliar(
        criterio: CriterioDeAceite, etapa: Etapa, plano: Plano,
        estadoPR: EstadoDoPRVerificado?, prAtual: PullRequest?, shaAtual: String?, em agoraAtual: Date
    ) async throws -> EvidenciaDaEtapa {
        switch criterio {
        case .prEmRascunho:
            guard let estadoPR else {
                return EvidenciaDaEtapa(
                    criterio: .prEmRascunho, veredito: .semEvidencia,
                    motivo: "Nenhum PR associado à etapa para confirmar rascunho.",
                    proximoEvento: "abertura de PR em rascunho", verificadaEm: agoraAtual
                )
            }
            if estadoPR.repositorio != etapa.repositorio {
                return EvidenciaDaEtapa(
                    criterio: .prEmRascunho, veredito: .reprovado,
                    motivo: "PR #\(estadoPR.numero) pertence a \(estadoPR.repositorio), diferente de \(etapa.repositorio).",
                    verificadaEm: agoraAtual
                )
            }
            if !estadoPR.aberto {
                return EvidenciaDaEtapa(
                    criterio: .prEmRascunho, veredito: .reprovado,
                    motivo: "PR #\(estadoPR.numero) não está aberto.",
                    verificadaEm: agoraAtual
                )
            }
            if !estadoPR.rascunho {
                return EvidenciaDaEtapa(
                    criterio: .prEmRascunho, veredito: .reprovado,
                    motivo: "PR #\(estadoPR.numero) está publicado em vez de rascunho.",
                    verificadaEm: agoraAtual
                )
            }
            if estadoPR.sha.isEmpty {
                return EvidenciaDaEtapa(
                    criterio: .prEmRascunho, veredito: .semEvidencia,
                    motivo: "PR #\(estadoPR.numero) sem commit identificado no GitHub.",
                    verificadaEm: agoraAtual
                )
            }
            return EvidenciaDaEtapa(
                criterio: .prEmRascunho, veredito: .aprovado,
                motivo: "PR #\(estadoPR.numero) aberto em rascunho no commit \(estadoPR.sha.prefix(8)).",
                verificadaEm: agoraAtual
            )

        case .ciAprovado:
            guard let prAtual, let shaAtual, !shaAtual.isEmpty else {
                return EvidenciaDaEtapa(
                    criterio: .ciAprovado, veredito: .semEvidencia,
                    motivo: "Sem PR ou commit atual para verificar o CI.",
                    proximoEvento: "execução do CI", verificadaEm: agoraAtual
                )
            }
            let ci = try await leitor.ciDoPR(em: etapa.repositorio, numero: prAtual.numero, shaEsperado: shaAtual)
            switch ci {
            case .aprovado(let m):
                return EvidenciaDaEtapa(criterio: .ciAprovado, veredito: .aprovado, motivo: m, verificadaEm: agoraAtual)
            case .reprovado(let m):
                return EvidenciaDaEtapa(criterio: .ciAprovado, veredito: .reprovado, motivo: m, verificadaEm: agoraAtual)
            case .pendente(let m, let proximo):
                return EvidenciaDaEtapa(
                    criterio: .ciAprovado, veredito: .pendente, motivo: m,
                    proximoEvento: proximo, verificadaEm: agoraAtual
                )
            case .semEvidencia(let m):
                return EvidenciaDaEtapa(criterio: .ciAprovado, veredito: .semEvidencia, motivo: m, verificadaEm: agoraAtual)
            case .semTrabalhos(let m):
                return aindaSemCI(.ciAprovado, etapa: etapa, sha: shaAtual, motivo: m, em: agoraAtual)
            case .shaDivergente(let esperado, let observado):
                return EvidenciaDaEtapa(
                    criterio: .ciAprovado, veredito: .reprovado,
                    motivo: "CI leu commit \(observado.prefix(8)), diferente do esperado \(esperado.prefix(8)).",
                    verificadaEm: agoraAtual
                )
            }

        case .testesPassaram:
            guard let prAtual, let shaAtual, !shaAtual.isEmpty else {
                return EvidenciaDaEtapa(
                    criterio: .testesPassaram, veredito: .semEvidencia,
                    motivo: "Sem PR ou commit atual para verificar evidência de testes.",
                    proximoEvento: "execução dos testes", verificadaEm: agoraAtual
                )
            }
            let testes = try await leitor.evidenciasDeTestes(em: etapa.repositorio, numero: prAtual.numero, shaEsperado: shaAtual)
            switch testes {
            case .aprovado(let n, let resumo):
                return EvidenciaDaEtapa(
                    criterio: .testesPassaram, veredito: .aprovado,
                    motivo: "\(n) teste(s) passaram (\(resumo)).", verificadaEm: agoraAtual
                )
            case .reprovado(let m):
                return EvidenciaDaEtapa(criterio: .testesPassaram, veredito: .reprovado, motivo: m, verificadaEm: agoraAtual)
            case .pendente(let m, let proximo):
                return EvidenciaDaEtapa(
                    criterio: .testesPassaram, veredito: .pendente, motivo: m,
                    proximoEvento: proximo, verificadaEm: agoraAtual
                )
            case .semEvidencia(let m):
                return EvidenciaDaEtapa(criterio: .testesPassaram, veredito: .semEvidencia, motivo: m, verificadaEm: agoraAtual)
            case .semExecucoes(let m):
                return aindaSemCI(.testesPassaram, etapa: etapa, sha: shaAtual, motivo: m, em: agoraAtual)
            }

        case .decisaoHumana:
            let alvoAtual = Self.alvoDaDecisao(etapa: etapa, pr: prAtual, sha: shaAtual)
            if plano.aprovacoes.contains(where: {
                $0.planoId == plano.id && $0.versaoDoPlano == plano.versao &&
                $0.etapaId == etapa.id && $0.alvo == alvoAtual
            }) {
                return EvidenciaDaEtapa(
                    criterio: .decisaoHumana, veredito: .aprovado,
                    motivo: "Decisão humana aprovada para a versão \(plano.versao) e alvo atual.",
                    verificadaEm: agoraAtual
                )
            }
            let tinhaAnterior = plano.aprovacoes.contains { $0.planoId == plano.id && $0.etapaId == etapa.id }
            let motivo = tinhaAnterior
                ? "Aprovação humana anterior ficou obsoleta após mudança de versão ou alvo."
                : "Aguardando decisão humana para aprovar esta etapa."
            return EvidenciaDaEtapa(
                criterio: .decisaoHumana, veredito: .pendente, motivo: motivo,
                proximoEvento: "decisão humana", verificadaEm: agoraAtual
            )
        }
    }

    /// Depois do push, o GitHub leva um tempo para criar as execuções: só a falta delas depois da espera reprova a etapa.
    private func aindaSemCI(_ criterio: CriterioDeAceite, etapa: Etapa, sha: String, motivo: String, em agora: Date) -> EvidenciaDaEtapa {
        let desde = (etapa.commitObservado == sha ? etapa.commitObservadoEm : nil) ?? agora
        guard agora.timeIntervalSince(desde) < esperaPeloCI else {
            return EvidenciaDaEtapa(criterio: criterio, veredito: .semEvidencia, motivo: motivo, verificadaEm: agora)
        }
        return EvidenciaDaEtapa(
            criterio: criterio, veredito: .pendente, motivo: "\(motivo) Ele ainda pode começar.", proximoEvento: "início do CI", verificadaEm: agora
        )
    }

    private static func resumirMotivo(_ veredito: VereditoDaEtapa, evidencias: [EvidenciaDaEtapa]) -> String {
        switch veredito {
        case .aprovado:
            return evidencias.map(\.motivo).joined(separator: " | ")
        case .reprovado:
            return evidencias.filter { $0.veredito == .reprovado }.map(\.motivo).joined(separator: " | ")
        case .pendente:
            return evidencias.filter { $0.veredito == .pendente }.map(\.motivo).joined(separator: " | ")
        case .semEvidencia:
            let sem = evidencias.filter { $0.veredito == .semEvidencia }.map(\.motivo)
            return sem.isEmpty ? "Sem critérios verificáveis." : sem.joined(separator: " | ")
        }
    }
}

// MARK: Erros do Condutor

public struct ErroDePlano: Error, Hashable, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ description: String) { self.description = description }
}

// MARK: Condutor

/// Orquestra Planos confirmados pela pessoa: persiste tentativa e Marca antes de enfileirar, reconcilia após reinício,
/// verifica por Evidências independentes do Relato e nunca conclui com Etapa não aprovada (Req 19–21).
public actor Condutor {
    /// Retenção de Planos terminais (Req 20.17).
    public static let retencaoTerminalEmSegundos: TimeInterval = 90 * 86_400

    private let arquivo: any ArquivoDePlanos
    private let executor: any ExecutorDeEtapa
    private let leitor: any LeitorDeEvidencias
    private let verificador: Verificador
    private let limites: LimitesDoAcompanhamento
    private let esperaBaseCI: TimeInterval
    private let agora: @Sendable () -> Date
    private let avisar: @Sendable (_ titulo: String, _ mensagem: String, _ assuntoExistente: UUID?) async -> UUID?
    private let anotador: (any Anotador)?

    private var planos: [UUID: Plano] = [:]
    private var carregado = false
    /// Planos com uma verificação em curso, e os que pediram outra enquanto isso. O valor diz se ela ignora a espera.
    private var verificando: Set<UUID> = []
    private var refazer: [UUID: Bool] = [:]

    public init(
        arquivo: any ArquivoDePlanos,
        executor: any ExecutorDeEtapa,
        evidencias: any LeitorDeEvidencias,
        limites: LimitesDoAcompanhamento = LimitesDoAcompanhamento(),
        esperaBaseCI: TimeInterval = 120,
        agora: @escaping @Sendable () -> Date = { .now },
        avisar: @escaping @Sendable (_ titulo: String, _ mensagem: String, _ assuntoExistente: UUID?) async -> UUID? = { _, _, _ in nil },
        anotador: (any Anotador)? = nil
    ) {
        self.arquivo = arquivo
        self.executor = executor
        self.leitor = evidencias
        self.verificador = Verificador(leitor: evidencias, esperaPeloCI: Double(limites.esperaPelosChecksEmMinutos * 60), agora: agora)
        self.limites = limites
        self.esperaBaseCI = esperaBaseCI
        self.agora = agora
        self.avisar = avisar
        self.anotador = anotador
    }

    // MARK: Leitura

    @discardableResult
    public func carregar() throws -> [Plano] {
        if !carregado {
            let lidos = try arquivo.listar()
            planos = Dictionary(uniqueKeysWithValues: lidos.map { ($0.id, $0) })
            carregado = true
        }
        return Array(planos.values).sorted { $0.criadoEm > $1.criadoEm }
    }

    public func listar() throws -> [Plano] { try carregar() }

    public func plano(_ id: UUID) throws -> Plano? {
        _ = try carregar()
        return planos[id]
    }

    // MARK: Criação explícita (idempotente — Req 19.3, 19.4, 19.10)

    @discardableResult
    public func criar(_ plano: Plano, repositoriosMarcados: Set<Repositorio>? = nil) async throws -> Plano {
        _ = try carregar()
        if let existente = planos[plano.id] {
            return existente
        }
        try Self.validar(plano, repositoriosMarcados: repositoriosMarcados)

        var novo = plano
        if novo.criadoEm == .distantPast { novo.criadoEm = agora() }
        novo.situacao = .ativo
        try salvar(novo)
        try await avancar(novo.id)
        return planos[novo.id] ?? novo
    }

    public static func validar(_ plano: Plano, repositoriosMarcados: Set<Repositorio>? = nil) throws {
        guard !plano.objetivo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ErroDePlano("Objetivo vazio.")
        }
        guard !plano.etapas.isEmpty else {
            throw ErroDePlano("O plano precisa ter ao menos uma etapa.")
        }
        guard plano.etapas.count <= 10 else {
            throw ErroDePlano("O plano tem \(plano.etapas.count) etapas, acima do máximo de 10.")
        }
        let ciclo = plano.ciclo()
        if !ciclo.isEmpty {
            let nomes = ciclo.compactMap { id in
                plano.etapas.first { $0.id == id }?.resultadoEsperado
            }
            throw ErroDePlano("As etapas formam um ciclo: \(nomes.joined(separator: " -> ")).")
        }
        let idsValidos = Set(plano.etapas.map(\.id))
        for etapa in plano.etapas {
            if etapa.criterios.isEmpty {
                throw ErroDePlano("A etapa \"\(etapa.resultadoEsperado)\" não tem Critério de aceite.")
            }
            if etapa.orcamentoDeTentativas < 1 {
                throw ErroDePlano("A etapa \"\(etapa.resultadoEsperado)\" precisa de ao menos 1 tentativa.")
            }
            if let marcados = repositoriosMarcados, !marcados.contains(etapa.repositorio) {
                throw ErroDePlano("O repositório \(etapa.repositorio) não está entre os repositórios marcados.")
            }
            for dep in etapa.dependeDe where !idsValidos.contains(dep) {
                throw ErroDePlano("A etapa \"\(etapa.resultadoEsperado)\" depende de uma etapa inexistente.")
            }
        }
    }

    // MARK: Reconciliação após reinício e poda de 90 dias (Req 20.7, 20.8, 20.17)

    public func reconciliar() async throws {
        _ = try carregar()
        podarPlanosTerminais()

        // O app pode ter fechado entre parar o plano e tirar as tarefas dele da fila.
        let parados = Set(planos.values.filter { $0.situacao != .ativo }.flatMap(Self.pedidos))
        if !parados.isEmpty { try await executor.retirar(parados) }
        for id in Array(planos.keys) { try await porEmDia(id) }
    }

    /// Acha o que cada etapa em execução virou e confere o plano. Vale ao abrir o app e ao retomar um plano pausado.
    private func porEmDia(_ id: UUID) async throws {
        guard planos[id]?.situacao == .ativo else { return }
        try await reencontrar((planos[id]?.etapas ?? []).filter { $0.estado == .emExecucao }, em: id)
        try await verificar(planoId: id, forcar: true)
    }

    private func reencontrar(_ etapas: [Etapa], em id: UUID) async throws {
        guard !etapas.isEmpty else { return }
        let agente = await executor.estadoDoAgente()
        let naFila = Set(agente.fila.map(\.id))
        let historico = Dictionary(agente.historico.map { ($0.evento.id, $0) }, uniquingKeysWith: { a, _ in a })

        for etapa in etapas {
            guard let eventoId = etapa.eventoAtualId, let marca = etapa.marcaAtual, !naFila.contains(eventoId) else { continue }
            if agente.emAndamento?.id == eventoId {
                // Se ela tiver de voltar para a fila, volta: o plano pode ter sido pausado e retomado.
                try await pedirDeNovo(etapa, em: id)
            } else if let registro = historico[eventoId] {
                let nova = try mudarEtapa(etapa, em: id) { Self.aplicar(registro.situacao, registro.detalhe, registro.pullRequest, em: &$0) }
                if let nova, nova.estado == .bloqueada { await notificarBloqueio(nova, em: id) }
            } else {
                // Fora do Agente: procurar o PR pela Marca antes de reentregar, sem gastar outra tentativa (Req 20.7, 20.8).
                let achado: EstadoDoPRVerificado?
                do {
                    achado = try await leitor.buscarPRPorMarca(em: etapa.repositorio, marca: marca)
                } catch {
                    try await anotarErro(error, na: etapa, em: id)
                    continue
                }
                guard let achado else {
                    try await pedirDeNovo(etapa, em: id)
                    continue
                }
                try mudarEtapa(etapa, em: id) {
                    $0.pr = PullRequest(numero: achado.numero, url: achado.url, branch: achado.branch)
                    $0.observar(achado.sha, em: agora())
                    $0.estado = .aguardandoVerificacao
                    $0.proximaVerificacao = nil
                }
            }
        }
    }

    // MARK: Retorno do Agente (Req 20.4)

    public func aoTerminarTarefa(
        eventoId: String, situacao: Situacao, detalhe: String, pr: PullRequest?
    ) async throws {
        _ = try carregar()
        for (planoId, var plano) in planos {
            guard let idx = plano.etapas.firstIndex(where: { $0.eventoAtualId == eventoId }) else { continue }
            Self.aplicar(situacao, detalhe, pr, em: &plano.etapas[idx])
            try salvar(plano)
            if plano.etapas[idx].estado == .bloqueada {
                await notificarBloqueio(plano.etapas[idx], em: planoId)
            } else if plano.situacao == .ativo {
                try await verificar(planoId: planoId, forcar: true)
            }
            return
        }
    }

    private static func aplicar(_ situacao: Situacao, _ detalhe: String, _ pr: PullRequest?, em etapa: inout Etapa) {
        if let pr { etapa.pr = pr }
        etapa.proximaVerificacao = nil
        // Bloqueio de publicação (HTTP 422 rascunho, ambiguidade, PR publicado) ou sem acesso NÃO ganha nova tentativa automática (Req 20.9, 20.11, 20.15).
        if situacao == .falhou, ehBloqueioDePublicacaoOuAcesso(detalhe) {
            etapa.estado = .bloqueada
            etapa.bloqueioSemRetentativa = true
            etapa.motivo = detalhe
            return
        }
        // Independentemente do Relato (mesmo se o executor declarou sucesso!), a Etapa vai para aguardandoVerificacao (Req 20.4, 21.1).
        etapa.estado = .aguardandoVerificacao
    }

    private static func ehBloqueioDePublicacaoOuAcesso(_ detalhe: String) -> Bool {
        detalhe.contains(ErroDePublicacaoDeEtapa.marcadorDeBloqueio)
            || detalhe.localizedCaseInsensitiveContains("GitHub 401")
            || detalhe.localizedCaseInsensitiveContains("GitHub 403")
            || detalhe.localizedCaseInsensitiveContains("sem acesso")
    }

    // MARK: Verificação de Evidências (Req 20.9–20.11, 21.1–21.22)

    /// Uma verificação por plano de cada vez. O pedido que chega no meio de uma faz com que ela recomece ao terminar.
    public func verificar(planoId: UUID? = nil, forcar: Bool = false) async throws {
        _ = try carregar()
        for id in planoId.map({ [$0] }) ?? Array(planos.keys) {
            guard verificando.insert(id).inserted else {
                refazer[id] = forcar || refazer[id] == true
                continue
            }
            defer {
                verificando.remove(id)
                refazer[id] = nil
            }
            var proxima: Bool? = forcar
            while let ignorarEspera = proxima {
                refazer[id] = nil
                try await ContextoDaTrilha.$rastro.withValue(Rastro(origem: .plano, plano: id)) {
                    try await conferir(id, forcar: ignorarEspera)
                }
                proxima = refazer[id]
            }
        }
    }

    private func conferir(_ id: UUID, forcar: Bool) async throws {
        guard planos[id]?.situacao == .ativo else { return }
        let agoraAtual = agora()
        func etapas(_ estado: EstadoDaEtapa) -> [Etapa] { (planos[id]?.etapas ?? []).filter { $0.estado == estado } }

        // A procura pelo PR falhou da última vez: só ela marca uma hora numa etapa em execução.
        try await reencontrar(etapas(.emExecucao).filter { ($0.proximaVerificacao ?? .distantFuture) <= agoraAtual }, em: id)

        // Req 21.18: se o commit do PR de uma Etapa já aprovada mudou antes de o Plano terminar, volta para aguardandoVerificacao.
        for etapa in etapas(.aprovada) {
            guard let pr = etapa.pr, let anterior = etapa.commitObservado,
                  let atual = try? await leitor.estadoDoPR(em: etapa.repositorio, numero: pr.numero).sha, !atual.isEmpty, atual != anterior
            else { continue }
            try mudarEtapa(etapa, em: id) {
                $0.observar(atual, em: agoraAtual)
                $0.estado = .aguardandoVerificacao
                $0.veredito = nil
                $0.motivo = "Commit do PR mudou (\(anterior.prefix(8)) -> \(atual.prefix(8))); nova verificação necessária."
                $0.proximaVerificacao = nil
            }
        }
        for etapa in etapas(.aguardandoVerificacao) where forcar || (etapa.proximaVerificacao ?? .distantPast) <= agoraAtual {
            try await conferir(etapa, em: id, agora: agoraAtual)
        }

        // Avança etapas independentes prontas (uma etapa bloqueada nunca trava etapas independentes — Req 20.3).
        try await avancar(id)
        try await concluirSeAprovado(id)
    }

    private func conferir(_ lida: Etapa, em id: UUID, agora agoraAtual: Date) async throws {
        var etapa = lida
        // Tenta recuperar PR pela Marca caso ainda não tenha PR associado.
        if etapa.pr == nil, let marca = etapa.marcaAtual,
           let achado = try? await leitor.buscarPRPorMarca(em: etapa.repositorio, marca: marca) {
            guard let comPR = try mudarEtapa(etapa, em: id, {
                $0.pr = PullRequest(numero: achado.numero, url: achado.url, branch: achado.branch)
                $0.observar(achado.sha, em: agoraAtual)
            }) else { return }
            etapa = comPR
        }
        guard let plano = planos[id] else { return }

        let resultado: ResultadoDaVerificacaoDeEtapa
        do {
            resultado = try await verificador.verificar(etapa: etapa, plano: plano)
        } catch {
            return try await anotarErro(error, na: etapa, em: id)
        }
        let criteriosTexto = resultado.evidencias.map { "\($0.criterio.rawValue)=\($0.veredito.rawValue) (\($0.motivo))" }.joined(separator: "; ")
        anotador?.decidir(
            .etapa,
            "Etapa \(etapa.resultadoEsperado): \(resultado.veredito.rawValue)",
            resultado: resultado.veredito.rawValue,
            motivo: resultado.motivo,
            campos: [
                "plano": id.uuidString,
                "titulo": plano.objetivo,
                "etapa": etapa.resultadoEsperado,
                "criterios": criteriosTexto,
                "veredito": resultado.veredito.rawValue,
            ],
            falhou: [.reprovado, .semEvidencia].contains(resultado.veredito)
        )
        let falhou = [.reprovado, .semEvidencia].contains(resultado.veredito)
        let nova = try mudarEtapa(etapa, em: id) {
            $0.evidencias = resultado.evidencias
            $0.veredito = resultado.veredito
            $0.motivo = resultado.motivo
            $0.proximoEvento = resultado.proximoEvento
            $0.errosDeVerificacao = 0
            $0.proximaVerificacao = nil
            if let sha = resultado.shaObservado { $0.observar(sha, em: agoraAtual) }
            if let pr = resultado.prAtualizado { $0.pr = pr }
            if resultado.veredito == .aprovado { $0.estado = .aprovada }
            if resultado.veredito == .pendente { $0.proximaVerificacao = agoraAtual.addingTimeInterval(esperaBaseCI) }
            if falhou, $0.bloqueioSemRetentativa || $0.tentativas >= $0.orcamentoDeTentativas { $0.estado = .bloqueada }
        }
        guard let nova, falhou else { return }
        if nova.estado == .bloqueada {
            await notificarBloqueio(nova, em: id)
        } else {
            try await entregarEtapa(nova.id, em: id, motivoAnterior: resultado.motivo)
        }
    }

    /// Sem acesso, a etapa para. Nos outros erros, ela espera cada vez mais e tenta de novo, no estado em que está.
    private func anotarErro(_ erro: any Error, na etapa: Etapa, em id: UUID) async throws {
        let agoraAtual = agora()
        let nova = try mudarEtapa(etapa, em: id) {
            $0.motivo = "\(erro)"
            var esperaDaFonte: Date?
            switch erro as? ErroDeEvidencia {
            case .semAcesso, .recuperacaoBloqueada:
                $0.estado = .bloqueada
                $0.bloqueioSemRetentativa = true
                $0.proximaVerificacao = nil
                return
            case .esperaDaFonte(let ate, _): esperaDaFonte = ate
            case .erroPassageiro, nil: $0.errosDeVerificacao += 1
            }
            $0.proximaVerificacao = EsperaDoAcompanhamento.proxima(
                errosSeguidos: $0.errosDeVerificacao, base: esperaBaseCI, esperaDaFonte: esperaDaFonte, agora: agoraAtual
            )
        }
        if let nova, nova.estado == .bloqueada { await notificarBloqueio(nova, em: id) }
    }

    /// Conclusão estrita: todas as etapas aprovadas (Req 21.19, 21.20).
    private func concluirSeAprovado(_ id: UUID) async throws {
        guard var plano = planos[id], plano.situacao == .ativo, !plano.etapas.isEmpty,
              plano.etapas.allSatisfy({ $0.estado == .aprovada && $0.veredito == .aprovado }) else { return }
        plano.situacao = .concluido
        plano.encerradoEm = agora()
        try salvar(plano)
        let resumo = plano.etapas.map { "- \($0.resultadoEsperado): aprovado" }.joined(separator: "\n")
        let assuntoId = await avisar(
            "Plano concluído: \(plano.objetivo)",
            "Todas as \(plano.etapas.count) etapa(s) foram aprovadas por evidências:\n\n\(resumo)",
            plano.assuntoId
        )
        try guardarAssunto(assuntoId, em: id)
    }

    /// Grava a etapa só se o plano segue ativo e ela continua como foi lida. Entre a leitura e a resposta do GitHub, a pessoa
    /// pode ter cancelado, pausado, aprovado ou retomado: nulo quer dizer que o resultado não vale mais.
    @discardableResult
    private func mudarEtapa(_ lida: Etapa, em id: UUID, _ mudanca: (inout Etapa) -> Void) throws -> Etapa? {
        guard var plano = planos[id], plano.situacao == .ativo, let idx = plano.etapas.firstIndex(of: lida) else { return nil }
        mudanca(&plano.etapas[idx])
        if plano.etapas[idx] != lida { try salvar(plano) }
        return plano.etapas[idx]
    }

    // MARK: Controles manuais (Req 20.12, 20.13, 21.10)

    public func aprovarDecisaoHumana(planoId: UUID, etapaId: UUID) async throws {
        _ = try carregar()
        guard var plano = planos[planoId],
              let idx = plano.etapas.firstIndex(where: { $0.id == etapaId }) else {
            throw ErroDePlano("Plano ou etapa não encontrados.")
        }
        let etapa = plano.etapas[idx]
        let alvo = Verificador.alvoDaDecisao(etapa: etapa, pr: etapa.pr, sha: etapa.commitObservado)
        let decisao = DecisaoHumanaAprovada(
            planoId: plano.id, versaoDoPlano: plano.versao,
            etapaId: etapa.id, alvo: alvo, aprovadaEm: agora()
        )
        let versao = plano.versao
        plano.aprovacoes.removeAll { $0.etapaId == etapa.id && $0.alvo == alvo && $0.versaoDoPlano == versao }
        plano.aprovacoes.append(decisao)
        try salvar(plano)
        if plano.situacao == .ativo, plano.etapas[idx].estado == .aguardandoVerificacao {
            try await verificar(planoId: planoId, forcar: true)
        }
    }

    public func retomarEtapa(planoId: UUID, etapaId: UUID) async throws {
        _ = try carregar()
        guard var plano = planos[planoId],
              let idx = plano.etapas.firstIndex(where: { $0.id == etapaId }) else {
            throw ErroDePlano("Plano ou etapa não encontrados.")
        }
        guard plano.etapas[idx].estado == .bloqueada else { return }
        plano.etapas[idx].orcamentoDeTentativas += 1
        plano.etapas[idx].bloqueioSemRetentativa = false
        plano.etapas[idx].estado = .pendente
        plano.etapas[idx].proximaVerificacao = nil
        try salvar(plano)
        if plano.situacao == .ativo {
            try await avancar(planoId)
        }
    }

    /// O que já está rodando termina. O resto sai da fila e volta quando o plano for retomado.
    public func pausar(planoId: UUID) async throws {
        _ = try carregar()
        guard var plano = planos[planoId], plano.situacao == .ativo else { return }
        plano.situacao = .pausado
        try salvar(plano)
        try await executor.retirar(Self.pedidos(plano))
    }

    public func retomarPlano(planoId: UUID) async throws {
        _ = try carregar()
        guard var plano = planos[planoId], plano.situacao == .pausado else { return }
        plano.situacao = .ativo
        try salvar(plano)
        try await porEmDia(planoId)
    }

    public func cancelar(planoId: UUID) async throws {
        _ = try carregar()
        guard var plano = planos[planoId], plano.situacao == .ativo || plano.situacao == .pausado else { return }
        plano.situacao = .cancelado
        plano.encerradoEm = agora()
        try salvar(plano)
        try await executor.retirar(Self.pedidos(plano))
    }

    /// Os pedidos que ainda podem estar com o Agente.
    private static func pedidos(_ plano: Plano) -> Set<Evento.ID> {
        Set(plano.etapas.filter { $0.estado == .emExecucao }.compactMap(\.eventoAtualId))
    }

    // MARK: Entrega de etapas

    private func avancar(_ planoId: UUID) async throws {
        try await ContextoDaTrilha.$rastro.withValue(Rastro(origem: .plano, plano: planoId)) {
            for etapa in planos[planoId]?.prontasParaEntregar() ?? [] {
                // Outra chamada pode ter entregado esta enquanto a anterior ia para o Agente.
                guard planos[planoId]?.prontasParaEntregar().contains(etapa) == true else { continue }
                try await entregarEtapa(etapa.id, em: planoId, motivoAnterior: etapa.motivo)
            }
        }
    }

    private func entregarEtapa(_ etapaId: UUID, em id: UUID, motivoAnterior: String?) async throws {
        guard var plano = planos[id], plano.situacao == .ativo, let idx = plano.etapas.firstIndex(where: { $0.id == etapaId }) else { return }
        // Persistir tentativa e Marca ANTES de enfileirar no Agente (Task 10.1 / Design).
        plano.etapas[idx].tentativas += 1
        let tentativa = plano.etapas[idx].tentativas
        plano.etapas[idx].estado = .emExecucao
        plano.etapas[idx].marcaAtual = Plano.marca(plano: plano.id, etapa: etapaId, tentativa: tentativa)
        plano.etapas[idx].eventoAtualId = "plano-\(plano.id.uuidString)-etapa-\(etapaId.uuidString)-t\(tentativa)"
        plano.etapas[idx].proximaVerificacao = nil
        try salvar(plano)
        let etapa = plano.etapas[idx]
        anotador?.decidir(
            .entrega,
            "Etapa entregue ao Agente: \(etapa.resultadoEsperado)",
            resultado: "entregue",
            campos: [
                "plano": id.uuidString,
                "titulo": plano.objetivo,
                "etapa": etapa.resultadoEsperado,
                "repositorio": etapa.repositorio.description,
            ]
        )
        try await pedir(etapa, do: plano, motivoAnterior: motivoAnterior)
    }

    /// O mesmo pedido, com o id e a Marca já gravados.
    private func pedirDeNovo(_ etapa: Etapa, em id: UUID) async throws {
        guard let plano = planos[id], plano.situacao == .ativo, plano.etapas.contains(etapa) else { return }
        try await pedir(etapa, do: plano, motivoAnterior: etapa.motivo)
    }

    private func pedir(_ etapa: Etapa, do plano: Plano, motivoAnterior: String?) async throws {
        guard let eventoId = etapa.eventoAtualId, let marca = etapa.marcaAtual else { return }
        try await executor.pedir(montarEvento(plano: plano, etapa: etapa, eventoId: eventoId, marca: marca, motivoAnterior: motivoAnterior))
        // O plano pode ter parado enquanto o pedido chegava ao Agente.
        if planos[plano.id]?.situacao != .ativo { try await executor.retirar([eventoId]) }
    }

    private func montarEvento(plano: Plano, etapa: Etapa, eventoId: String, marca: String, motivoAnterior: String?) -> Evento {
        var detalhe = """
        Objetivo do plano: \(plano.objetivo)
        Resultado esperado da etapa: \(etapa.resultadoEsperado)
        Critérios de aceite: \(etapa.criterios.map(\.rawValue).joined(separator: ", "))
        Tentativa: \(etapa.tentativas) de \(etapa.orcamentoDeTentativas)
        """
        if let motivoAnterior, !motivoAnterior.isEmpty {
            detalhe += "\nMotivo do veredito anterior: \(motivoAnterior)"
        }
        let origens = plano.branchesDeOrigem(de: etapa)
        return Evento(
            id: eventoId,
            assunto: "plano-\(plano.id.uuidString)-etapa-\(etapa.id.uuidString)-t\(etapa.tentativas)",
            repositorio: etapa.repositorio,
            tipo: .pedido,
            titulo: etapa.resultadoEsperado,
            detalhe: detalhe,
            url: "",
            branchDoAgente: etapa.pr?.branch,
            autorConfiavel: true,
            exigirRascunho: true,
            marcaDaEtapa: marca,
            commitDeOrigem: etapa.commitDeOrigem,
            // Com PR, o branch da etapa já nasceu com esse trabalho.
            branchesDeOrigem: etapa.pr == nil && !origens.isEmpty ? origens : nil
        )
    }

    private func notificarBloqueio(_ etapa: Etapa, em id: UUID) async {
        guard let plano = planos[id], plano.situacao == .ativo || plano.situacao == .pausado else { return }
        let assuntoId = await avisar(
            "Etapa bloqueada: \(etapa.resultadoEsperado)",
            "Plano: \(plano.objetivo)\nRepositório: \(etapa.repositorio)\nMotivo: \(etapa.motivo ?? "Etapa sem tentativas restantes.")",
            plano.assuntoId
        )
        try? guardarAssunto(assuntoId, em: id)
    }

    /// Só o assunto: o plano pode ter mudado enquanto o aviso saía.
    private func guardarAssunto(_ assuntoId: UUID?, em id: UUID) throws {
        guard let assuntoId, var plano = planos[id], plano.assuntoId == nil else { return }
        plano.assuntoId = assuntoId
        try salvar(plano)
    }

    private func podarPlanosTerminais() {
        let agoraAtual = agora()
        for (id, plano) in planos where plano.situacao == .concluido || plano.situacao == .cancelado {
            let referencia = plano.encerradoEm ?? plano.criadoEm
            if agoraAtual.timeIntervalSince(referencia) >= Self.retencaoTerminalEmSegundos {
                planos[id] = nil
                try? arquivo.apagar(id)
            }
        }
    }

    private func salvar(_ plano: Plano) throws {
        try arquivo.salvar(plano)
        planos[plano.id] = plano
    }
}
