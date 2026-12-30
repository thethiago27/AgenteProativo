import Dominio
import Foundation

public struct EntradaDeCacheHTTP: Sendable {
    public let etag: String
    public let dados: Data
    public let status: Int
    public let linkProxima: String?

    public init(etag: String, dados: Data, status: Int = 200, linkProxima: String? = nil) {
        self.etag = etag
        self.dados = dados
        self.status = status
        self.linkProxima = linkProxima
    }
}

/// Cache somente em memória para ETags e respostas condicionais das Fontes (Req 4.8–4.11).
public struct CacheDeLeitura: Sendable {
    private var entradas: [String: EntradaDeCacheHTTP] = [:]

    public init() {}

    public func chave(conta: String, url: String, parametros: [String: String], formato: String) -> String {
        let query = parametros.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        return "\(conta.lowercased())|\(formato)|\(url)?\(query)"
    }

    public func obter(conta: String, url: String, parametros: [String: String], formato: String) -> EntradaDeCacheHTTP? {
        entradas[chave(conta: conta, url: url, parametros: parametros, formato: formato)]
    }

    public mutating func guardar(
        _ entrada: EntradaDeCacheHTTP, conta: String, url: String, parametros: [String: String], formato: String
    ) {
        entradas[chave(conta: conta, url: url, parametros: parametros, formato: formato)] = entrada
    }

    public mutating func limpar() { entradas.removeAll() }
}

public struct ResultadoDaFonte: Sendable {
    public let leitura: Acompanhamento.Leitura
    public let pedidos: Int
    public let respostas304: Int

    public init(leitura: Acompanhamento.Leitura, pedidos: Int = 1, respostas304: Int = 0) {
        self.leitura = leitura
        self.pedidos = pedidos
        self.respostas304 = respostas304
    }
}

public enum ErroDeFonteDeAcompanhamento: Error, Hashable, Sendable, CustomStringConvertible {
    case esperarFonte(ate: Date, motivo: String)
    case semInternet(String)
    case semAcesso(String)
    case faltaPermissao(String)
    case erroPassageiro(String)

    public var description: String {
        switch self {
        case let .esperarFonte(_, motivo): motivo
        case let .semInternet(motivo): motivo
        case let .semAcesso(motivo): motivo
        case let .faltaPermissao(motivo): motivo
        case let .erroPassageiro(motivo): motivo
        }
    }
}

public protocol FontesDeAcompanhamento: Sendable {
    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte
    func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte
    func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte
    func lerPagina(url: String, titulo: String) async throws -> ResultadoDaFonte
    func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> ResultadoDaFonte
    func lerEmail(conta: String, conversa: String, desde: Date) async throws -> ResultadoDaFonte
    /// `anterior` é como ela estava na última leitura: ela pode ter mudado de dia.
    func lerReuniao(calendario: String, evento: String, ocorrencia: Date, anterior: FatosDeReuniao?) async throws -> ResultadoDaFonte
    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String
}

extension FontesDeAcompanhamento {
    public func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de release não configurada.")
    }

    public func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte RSS não configurada.")
    }

    public func lerPagina(url: String, titulo: String) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de página não configurada.")
    }

    public func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de preço não configurada.")
    }

    public func lerEmail(conta: String, conversa: String, desde: Date) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de e-mail não configurada.")
    }

    public func lerReuniao(
        calendario: String, evento: String, ocorrencia: Date, anterior: FatosDeReuniao?
    ) async throws -> ResultadoDaFonte {
        throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de reunião não configurada.")
    }

    public func ler(
        _ alvo: AlvoDeAcompanhamento, criterio: Criterio, reuniao: FatosDeReuniao? = nil, cache: inout CacheDeLeitura
    ) async throws -> ResultadoDaFonte {
        switch alvo {
        case let .pr(repo, numero):
            try await lerPR(repo, numero: numero, cache: &cache)
        case let .release(repo):
            try await lerRelease(repo, cache: &cache)
        case let .rss(url):
            try await lerRSS(url: url, cache: &cache)
        case let .pagina(url, titulo):
            try await lerPagina(url: url, titulo: titulo)
        case let .preco(url, produto, variante, moeda, _):
            try await lerPreco(url: url, produto: produto, variante: variante, moeda: moeda)
        case let .email(conta, conversa, _):
            if case let .email(_, desde) = criterio {
                try await lerEmail(conta: conta, conversa: conversa, desde: desde)
            } else {
                try await lerEmail(conta: conta, conversa: conversa, desde: .distantPast)
            }
        case let .reuniao(calendario, evento, ocorrencia):
            try await lerReuniao(calendario: calendario, evento: evento, ocorrencia: ocorrencia, anterior: reuniao)
        }
    }
}

public protocol ArquivosDeAcompanhamento: Sendable {
    func ids() throws -> [Rotina.ID]
    func carregar(_ id: Rotina.ID) throws -> Acompanhamento?
    func salvar(_ acompanhamento: Acompanhamento, id: Rotina.ID) throws
    func apagar(_ id: Rotina.ID) throws
    func nomeDoArquivo(_ id: Rotina.ID) -> String
}

extension ArquivosDeAcompanhamento {
    public func nomeDoArquivo(_ id: Rotina.ID) -> String { "\(id.uuidString).json" }
}

public struct RetratoDoAcompanhamento: Hashable, Sendable {
    public let id: Rotina.ID
    public let alvo: AlvoDeAcompanhamento
    public let criterio: Criterio
    public let conta: String
    public let estado: EstadoDoAcompanhamento
    public let ultimaLeituraCompleta: Date?
    public let ultimaMudanca: Date?
    public let motivoDoSilencio: String?
    public let condicoesAbertas: [Condicao]
    public let pendentes: [String]
    public let contadores: ContadoresDoAcompanhamento
    public let historico: [Execucao]
    public let entregas: [Entrega]
    public let pedeAnalise: Bool
    public let falhaAoGravar: String?
    public let analisesEsgotadas: Bool
    public let esperandoCota: Bool
    public let proximaPermitida: Date?

    public init(id: Rotina.ID, monitor: Acompanhamento, limites: LimitesDoAcompanhamento, falhaAoGravar: String?, proximaPermitida: Date?) {
        self.id = id
        alvo = monitor.alvo
        criterio = monitor.criterio
        conta = monitor.conta
        estado = monitor.estado
        ultimaLeituraCompleta = monitor.referencia?.data
        ultimaMudanca = monitor.ultimaMudanca
        motivoDoSilencio = monitor.motivoDoSilencio
        condicoesAbertas = monitor.condicoesAbertas
        pendentes = monitor.pendentesAtuais
        contadores = monitor.contadores
        historico = monitor.historico
        entregas = monitor.entregas
        pedeAnalise = monitor.pedeAnalise
        self.falhaAoGravar = falhaAoGravar
        analisesEsgotadas = monitor.pedeAnalise && monitor.contadores.analisesIniciadas >= limites.analises
        esperandoCota = monitor.entregas.contains { $0.estado == .aguardandoAnalise && $0.analise == .aguardandoCota }
        self.proximaPermitida = proximaPermitida
    }
}

public struct PreviaDeCriacao: Hashable, Sendable {
    public let alvo: AlvoDeAcompanhamento
    public let criterio: Criterio
    public let conta: String
    public let bloqueios: [Condicao]
    public let pendentes: [String]
    public let desfecho: ResultadoDaComparacao.Desfecho?
    public let leitura: Acompanhamento.Leitura
    public let pedidos: Int
    public let respostas304: Int

    public init(
        alvo: AlvoDeAcompanhamento, criterio: Criterio, conta: String, bloqueios: [Condicao],
        pendentes: [String], desfecho: ResultadoDaComparacao.Desfecho?,
        leitura: Acompanhamento.Leitura, pedidos: Int, respostas304: Int
    ) {
        self.alvo = alvo
        self.criterio = criterio
        self.conta = conta
        self.bloqueios = bloqueios
        self.pendentes = pendentes
        self.desfecho = desfecho
        self.leitura = leitura
        self.pedidos = pedidos
        self.respostas304 = respostas304
    }
}

public struct PreviaDaVerificacao: Hashable, Sendable {
    public let abriu: [Condicao]
    public let resolveu: [ChaveDaCondicao]
    public let pendentes: [String]
    public let desfecho: ResultadoDaComparacao.Desfecho?
    public let motivo: String
    public let completa: Bool

    public init(
        abriu: [Condicao] = [], resolveu: [ChaveDaCondicao] = [], pendentes: [String] = [],
        desfecho: ResultadoDaComparacao.Desfecho? = nil, motivo: String, completa: Bool
    ) {
        self.abriu = abriu
        self.resolveu = resolveu
        self.pendentes = pendentes
        self.desfecho = desfecho
        self.motivo = motivo
        self.completa = completa
    }
}

public enum ErroDoAcompanhador: Error, Hashable, Sendable, CustomStringConvertible {
    case leituraIncompleta(String)
    case faltaPermissao(String)
    case jaEncerrado(ResultadoDaComparacao.Desfecho)
    case naoEncontrado
    case jaConferindo
    case esperaDaFonte(Date, String)
    case parado(String)

    public var description: String {
        switch self {
        case let .leituraIncompleta(m): m
        case let .faltaPermissao(m): m
        case let .jaEncerrado(d): Acompanhamento.descricaoDesfecho(d)
        case .naoEncontrado: "Acompanhamento não encontrado."
        case .jaConferindo: "já está conferindo"
        case let .esperaDaFonte(_, m): m
        case let .parado(m): m
        }
    }
}

public struct ResultadoDaVerificacao: Hashable, Sendable {
    public let entregas: [Entrega]
    public let recusada: String?
    public let descartada: Bool
    public let erroDeGravacao: String?
    public let encerrado: Bool
    /// Quando começa a reunião, se a verificação conseguiu ler uma.
    public let inicioDaReuniao: Date?

    public init(
        entregas: [Entrega] = [], recusada: String? = nil,
        descartada: Bool = false, erroDeGravacao: String? = nil, encerrado: Bool = false,
        inicioDaReuniao: Date? = nil
    ) {
        self.entregas = entregas
        self.recusada = recusada
        self.descartada = descartada
        self.erroDeGravacao = erroDeGravacao
        self.encerrado = encerrado
        self.inicioDaReuniao = inicioDaReuniao
    }
}

/// Faz as Verificações dos Acompanhamentos em código, guarda o estado atômico de cada monitor e coordena Entregas.
public actor Acompanhador {
    public static let versaoAtualDoExtrator = 1

    private let arquivos: any ArquivosDeAcompanhamento
    private let fontes: any FontesDeAcompanhamento
    public let limites: LimitesDoAcompanhamento
    private let notificar: @Sendable (_ titulo: String, _ texto: String) async -> Bool
    private let agora: @Sendable () -> Date
    private let anotador: (any Anotador)?

    private var monitores: [Rotina.ID: Acompanhamento] = [:]
    private var caches: [Rotina.ID: CacheDeLeitura] = [:]
    private var emAndamento: Set<Rotina.ID> = []
    /// Incrementado em pausa, parada, exclusão e recomeço para invalidar leituras em voo (Req 7.4, 7.5).
    private var interrupcoes: [Rotina.ID: Int] = [:]
    private var falhasDeGravacao: [Rotina.ID: String] = [:]
    private var cadastroSuspenso = false

    public init(
        arquivos: any ArquivosDeAcompanhamento,
        fontes: any FontesDeAcompanhamento,
        limites: LimitesDoAcompanhamento = .init(),
        notificar: @escaping @Sendable (_ titulo: String, _ texto: String) async -> Bool = { _, _ in true },
        agora: @escaping @Sendable () -> Date = { .now },
        anotador: (any Anotador)? = nil
    ) {
        self.arquivos = arquivos
        self.fontes = fontes
        self.limites = limites
        self.notificar = notificar
        self.agora = agora
        self.anotador = anotador
    }

    // MARK: Reconciliação e carga

    /// Reconcilia os arquivos de monitor com o cadastro em `rotinas.json` antes dos ciclos (Req 11.3, 11.5).
    /// Se `cadastroLegivel` for falso, suspende os ciclos sem apagar arquivos.
    public func reconciliar(idsValidos: Set<Rotina.ID>, cadastroLegivel: Bool) {
        cadastroSuspenso = !cadastroLegivel
        guard cadastroLegivel else { return }

        // 1. Limpa arquivos órfãos (fora de idsValidos) sem jamais despachá-los.
        if let existentes = try? arquivos.ids() {
            for id in existentes where !idsValidos.contains(id) {
                monitores.removeValue(forKey: id)
                caches.removeValue(forKey: id)
                try? arquivos.apagar(id)
            }
        }

        // 2. Carrega cada monitor válido; arquivo ilegível ou ausente para apenas aquele monitor (Req 11.3).
        for id in idsValidos {
            do {
                if let carregado = try arquivos.carregar(id) {
                    monitores[id] = carregado
                } else {
                    let nome = arquivos.nomeDoArquivo(id)
                    marcarIlegivel(id, nome: nome, motivo: "Arquivo do monitor ausente.")
                }
            } catch {
                let nome = arquivos.nomeDoArquivo(id)
                marcarIlegivel(id, nome: nome, motivo: "\(error)")
            }
        }
    }

    private func marcarIlegivel(_ id: Rotina.ID, nome: String, motivo: String) {
        var placeholder = Acompanhamento(
            conta: "", alvo: .rss(url: ""), criterio: .rss,
            versaoDoExtrator: Self.versaoAtualDoExtrator
        )
        placeholder.estado = .parado(.arquivoIlegivel(arquivo: nome, motivo: motivo))
        placeholder.motivoDoSilencio = "Não foi possível ler \(nome): \(motivo)"
        monitores[id] = placeholder
    }

    public func todosOsRetratos() -> [RetratoDoAcompanhamento] {
        monitores.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { retrato($0) }
    }

    public func todosOsAcompanhamentos() -> [Rotina.ID: Acompanhamento] {
        monitores
    }

    public func retrato(_ id: Rotina.ID) -> RetratoDoAcompanhamento? {
        guard let monitor = obterCarregado(id) else { return nil }
        return RetratoDoAcompanhamento(
            id: id, monitor: monitor, limites: limites,
            falhaAoGravar: falhasDeGravacao[id],
            proximaPermitida: proximaPermitida(de: monitor)
        )
    }

    public func monitor(_ id: Rotina.ID) -> Acompanhamento? {
        obterCarregado(id)
    }

    private func obterCarregado(_ id: Rotina.ID) -> Acompanhamento? {
        if let m = monitores[id] { return m }
        do {
            if let carregado = try arquivos.carregar(id) {
                monitores[id] = carregado
                return carregado
            }
            return nil
        } catch {
            let nome = arquivos.nomeDoArquivo(id)
            marcarIlegivel(id, nome: nome, motivo: "\(error)")
            return monitores[id]
        }
    }

    private func proximaPermitida(de monitor: Acompanhamento) -> Date? {
        switch monitor.estado {
        case let .esperaDaFonte(ate, _): ate
        case let .erroPassageiro(_, proxima): proxima
        default: nil
        }
    }

    // MARK: Prévia e criação (Req 1.4–1.13, 11.7)

    /// Faz uma Verificação antes de o Acompanhamento existir (para prévia do cartão ou criação).
    public func inspecionar(alvo: AlvoDeAcompanhamento, criterio: Criterio) async throws -> PreviaDeCriacao {
        var cache = CacheDeLeitura()
        let resposta = try await fontes.ler(alvo, criterio: criterio, cache: &cache)
        try validarLeituraInicial(resposta.leitura)

        var rascunho = Acompanhamento(
            conta: resposta.leitura.conta, alvo: alvo, criterio: criterio,
            versaoDoExtrator: Self.versaoAtualDoExtrator
        )
        let aplicacao = rascunho.aplicar(
            leitura: resposta.leitura, geracaoAtual: rascunho.geracao, agora: agora(),
            limites: limites, origem: .manual, pedidosAFonte: resposta.pedidos, respostas304: resposta.respostas304
        )
        return PreviaDeCriacao(
            alvo: alvo, criterio: criterio, conta: resposta.leitura.conta,
            bloqueios: rascunho.condicoesAbertas.filter { $0.tipo == .bloqueio },
            pendentes: rascunho.pendentesAtuais,
            desfecho: aplicacao.comparacao?.desfecho,
            leitura: resposta.leitura,
            pedidos: resposta.pedidos,
            respostas304: resposta.respostas304
        )
    }

    /// Faz uma Verificação nova e grava o arquivo do monitor ANTES de o Agendador cadastrar a Rotina (Req 1.4, 1.10, 1.11, 11.7).
    public func criar(
        _ id: Rotina.ID, alvo: AlvoDeAcompanhamento, criterio: Criterio, pedeAnalise: Bool = false
    ) async throws -> PreviaDeCriacao {
        var cache = CacheDeLeitura()
        let resposta = try await fontes.ler(alvo, criterio: criterio, cache: &cache)
        try validarLeituraInicial(resposta.leitura)

        var monitor = Acompanhamento(
            conta: resposta.leitura.conta, alvo: alvo, criterio: criterio,
            versaoDoExtrator: Self.versaoAtualDoExtrator, pedeAnalise: pedeAnalise
        )
        let aplicacao = monitor.aplicar(
            leitura: resposta.leitura, geracaoAtual: monitor.geracao, agora: agora(),
            limites: limites, origem: .manual, pedidosAFonte: resposta.pedidos, respostas304: resposta.respostas304
        )
        if let desfecho = aplicacao.comparacao?.desfecho {
            throw ErroDoAcompanhador.jaEncerrado(desfecho)
        }

        // Gravação atômica do monitor antes do cadastro em rotinas.json.
        try arquivos.salvar(monitor, id: id)
        monitores[id] = monitor
        caches[id] = cache
        falhasDeGravacao.removeValue(forKey: id)
        return PreviaDeCriacao(
            alvo: alvo, criterio: criterio, conta: resposta.leitura.conta,
            bloqueios: monitor.condicoesAbertas.filter { $0.tipo == .bloqueio },
            pendentes: monitor.pendentesAtuais,
            desfecho: nil,
            leitura: resposta.leitura,
            pedidos: resposta.pedidos,
            respostas304: resposta.respostas304
        )
    }

    private func validarLeituraInicial(_ leitura: Acompanhamento.Leitura) throws {
        guard !leitura.completa else { return }
        for (faceta, estado) in leitura.facetas {
            if case let .incompleta(motivo) = estado, motivo.localizedCaseInsensitiveContains("permissão") {
                throw ErroDoAcompanhador.faltaPermissao("Não foi possível ler \(faceta.rawValue): \(motivo)")
            }
        }
        let detalhes = leitura.facetas.compactMap { faceta, estado -> String? in
            if case let .incompleta(motivo) = estado { return "\(faceta.rawValue): \(motivo)" }
            return nil
        }.sorted().joined(separator: "; ")
        throw ErroDoAcompanhador.leituraIncompleta(detalhes.isEmpty ? "Leitura inicial incompleta." : "Leitura inicial incompleta: \(detalhes)")
    }

    // MARK: Verificação (Req 2, 3, 6, 7, 8)

    public func verificar(
        _ id: Rotina.ID, origem: OrigemDaExecucao, previsto: Date? = nil, intervaloBase: TimeInterval = 1800
    ) async -> ResultadoDaVerificacao {
        guard !cadastroSuspenso else {
            return ResultadoDaVerificacao(recusada: "Cadastro de rotinas indisponível.")
        }
        guard !emAndamento.contains(id) else {
            return ResultadoDaVerificacao(recusada: ErroDoAcompanhador.jaConferindo.description)
        }
        guard let inicial = obterCarregado(id) else {
            return ResultadoDaVerificacao(recusada: ErroDoAcompanhador.naoEncontrado.description)
        }
        if inicial.estado.paradoOuPausado {
            return ResultadoDaVerificacao(recusada: "Acompanhamento pausado ou encerrado.")
        }
        let inicioExec = agora()
        // Respeita Espera da Fonte (inclusive em Executar agora — Req 7.10).
        if case let .esperaDaFonte(ate, motivo) = inicial.estado, ate > inicioExec {
            return ResultadoDaVerificacao(recusada: motivo)
        }
        if origem == .automatica, case let .erroPassageiro(_, proxima) = inicial.estado, proxima > inicioExec {
            return ResultadoDaVerificacao(recusada: "Aguardando espera progressiva.")
        }

        emAndamento.insert(id)
        defer { emAndamento.remove(id) }

        let geracaoInicial = inicial.geracao
        let interrupcaoInicial = interrupcoes[id] ?? 0
        var cacheLocal = caches[id] ?? CacheDeLeitura()

        let resultadoFonte: Result<ResultadoDaFonte, any Error>
        do {
            resultadoFonte = .success(try await fontes.ler(
                inicial.alvo, criterio: inicial.criterio, reuniao: inicial.reuniao, cache: &cacheLocal
            ))
        } catch {
            resultadoFonte = .failure(error)
        }

        // Após espera assíncrona: reconfere existência, estado ativo, interrupções e geração (Req 7.4, 7.5).
        guard let atual = monitores[id],
              (interrupcoes[id] ?? 0) == interrupcaoInicial,
              !atual.estado.paradoOuPausado
        else {
            return ResultadoDaVerificacao(descartada: true)
        }

        let fimExec = agora()
        var copia = atual

        // Se a geração mudou no meio, aplica o descarte registrado (Req 2.7).
        if atual.geracao != geracaoInicial {
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioExec, fim: fimExec,
                resultado: .descartada, motivo: "Geração mudou durante a verificação."
            )
            copia.registrarExecucao(exec)
            if (try? arquivos.salvar(copia, id: id)) != nil { monitores[id] = copia }
            return ResultadoDaVerificacao(descartada: true)
        }

        switch resultadoFonte {
        case .success(let res):
            caches[id] = cacheLocal
            let aplicacao = copia.aplicar(
                leitura: res.leitura, geracaoAtual: geracaoInicial, agora: fimExec,
                limites: limites, origem: origem, previsto: previsto, inicio: inicioExec,
                pedidosAFonte: res.pedidos, respostas304: res.respostas304
            )
            let duracao = max(0, fimExec.timeIntervalSince(inicioExec))
            var rastro = ContextoDaTrilha.atual(ou: .acompanhamento)
            if rastro.rotina == nil { rastro.rotina = id }
            let pediuAnalise = aplicacao.entrega?.estado == .aguardandoAnalise
            var camposVerif: [String: String] = [
                "acompanhamento": id.uuidString,
                "fonte": inicial.alvo.descricao,
                "resultado": aplicacao.execucao.resultado.rawValue,
                "cache": res.respostas304 > 0 ? "sim" : "nao",
                "pedeAnalise": pediuAnalise ? "sim" : "nao",
            ]
            if !aplicacao.execucao.motivo.isEmpty { camposVerif["motivo"] = aplicacao.execucao.motivo }
            do {
                try arquivos.salvar(copia, id: id)
                monitores[id] = copia
                falhasDeGravacao.removeValue(forKey: id)
                anotador?.anotar(
                    .trabalhoFim,
                    "Acompanhamento (\(inicial.alvo.descricao)): \(aplicacao.execucao.resultado.rawValue)",
                    campos: camposVerif,
                    duracao: duracao,
                    falhou: false,
                    rastro: rastro
                )
                let entregasNovas = aplicacao.entrega.map { [$0] } ?? []
                return ResultadoDaVerificacao(
                    entregas: entregasNovas, encerrado: copia.estado.encerrado, inicioDaReuniao: res.leitura.inicioDaReuniao
                )
            } catch {
                // Req 6.3: falha de gravação preserva estado anterior na memória e não despacha nada.
                let msg = "Não consegui gravar o arquivo do acompanhamento: \(error)"
                falhasDeGravacao[id] = msg
                camposVerif["erro"] = msg
                anotador?.anotar(
                    .trabalhoFim,
                    "Acompanhamento (\(inicial.alvo.descricao)): erro de gravação",
                    campos: camposVerif,
                    duracao: duracao,
                    falhou: true,
                    rastro: rastro
                )
                return ResultadoDaVerificacao(erroDeGravacao: msg)
            }

        case .failure(let erro):
            let res = await tratarErro(erro, copia: &copia, id: id, origem: origem, previsto: previsto,
                                       inicio: inicioExec, fim: fimExec, intervaloBase: intervaloBase)
            var rastro = ContextoDaTrilha.atual(ou: .acompanhamento)
            if rastro.rotina == nil { rastro.rotina = id }
            anotador?.anotar(
                .trabalhoFim,
                "Acompanhamento (\(inicial.alvo.descricao)): erro",
                campos: [
                    "acompanhamento": id.uuidString,
                    "fonte": inicial.alvo.descricao,
                    "resultado": "erro",
                    "cache": "nao",
                    "pedeAnalise": "nao",
                    "motivo": "\(erro)",
                ],
                duracao: max(0, fimExec.timeIntervalSince(inicioExec)),
                falhou: true,
                rastro: rastro
            )
            return res
        }
    }

    private func tratarErro(
        _ erro: any Error, copia: inout Acompanhamento, id: Rotina.ID, origem: OrigemDaExecucao,
        previsto: Date?, inicio: Date, fim: Date, intervaloBase: TimeInterval
    ) async -> ResultadoDaVerificacao {
        var notificarParada: (String, String)?
        let exec: Execucao

        if let erroFonte = erro as? ErroDeFonteDeAcompanhamento {
            switch erroFonte {
            case let .esperarFonte(ate, motivo):
                // Req 8.3: respeita Espera da Fonte sem contar erro.
                copia.estado = .esperaDaFonte(ate: ate, motivo: motivo)
                copia.motivoDoSilencio = motivo
                exec = Execucao(origem: origem, previsto: previsto, inicio: inicio, fim: fim, resultado: .erro, motivo: motivo)

            case let .semInternet(motivo):
                // Req 8.4: sem internet mantém horário sem contar erro.
                copia.motivoDoSilencio = motivo
                exec = Execucao(origem: origem, previsto: previsto, inicio: inicio, fim: fim, resultado: .erro, motivo: motivo)

            case let .semAcesso(motivo), let .faltaPermissao(motivo):
                // Req 8.7: para por sem acesso e notifica uma vez.
                copia.estado = .parado(.semAcesso(motivo))
                copia.motivoDoSilencio = "Sem acesso: \(motivo)"
                exec = Execucao(origem: origem, previsto: previsto, inicio: inicio, fim: fim, resultado: .semAcesso, motivo: motivo)
                notificarParada = ("Acompanhamento parado: sem acesso", "\(copia.alvo.descricao) — \(motivo)")

            case let .erroPassageiro(motivo):
                exec = registrarErroPassageiro(motivo, copia: &copia, origem: origem, previsto: previsto,
                                               inicio: inicio, fim: fim, intervaloBase: intervaloBase,
                                               notificarParada: &notificarParada)
            }
        } else {
            exec = registrarErroPassageiro("\(erro)", copia: &copia, origem: origem, previsto: previsto,
                                           inicio: inicio, fim: fim, intervaloBase: intervaloBase,
                                           notificarParada: &notificarParada)
        }

        copia.registrarExecucao(exec)
        do {
            try arquivos.salvar(copia, id: id)
            monitores[id] = copia
            falhasDeGravacao.removeValue(forKey: id)
            if let (titulo, texto) = notificarParada {
                _ = await notificar(titulo, texto)
            }
            return ResultadoDaVerificacao(encerrado: copia.estado.encerrado)
        } catch {
            let msg = "Não consegui gravar o arquivo do acompanhamento: \(error)"
            falhasDeGravacao[id] = msg
            return ResultadoDaVerificacao(erroDeGravacao: msg)
        }
    }

    private func registrarErroPassageiro(
        _ motivo: String, copia: inout Acompanhamento, origem: OrigemDaExecucao,
        previsto: Date?, inicio: Date, fim: Date, intervaloBase: TimeInterval,
        notificarParada: inout (String, String)?
    ) -> Execucao {
        copia.errosSeguidos += 1
        if copia.errosSeguidos >= limites.errosSeguidos {
            copia.estado = .parado(.errosNoMaximo(motivo))
            copia.motivoDoSilencio = "Parado após \(copia.errosSeguidos) erros seguidos: \(motivo)"
            notificarParada = ("Acompanhamento parado por erros", "\(copia.alvo.descricao) — \(motivo)")
        } else {
            let proxima = EsperaDoAcompanhamento.proxima(
                errosSeguidos: copia.errosSeguidos, base: intervaloBase, esperaDaFonte: nil, agora: fim
            )
            copia.estado = .erroPassageiro(motivo: motivo, proxima: proxima)
            copia.motivoDoSilencio = "Erro passageiro (\(copia.errosSeguidos)/\(limites.errosSeguidos)): \(motivo)"
        }
        return Execucao(origem: origem, previsto: previsto, inicio: inicio, fim: fim, resultado: .erro, motivo: motivo)
    }

    // MARK: Testar (Req 7.8, 7.9)

    /// Simula a verificação numa cópia, registra somente a Execução de teste no Histórico sem alterar Referência, Condições nem Entregas.
    public func testar(_ id: Rotina.ID) async -> PreviaDaVerificacao {
        guard let atual = obterCarregado(id) else {
            return PreviaDaVerificacao(motivo: ErroDoAcompanhador.naoEncontrado.description, completa: false)
        }
        let inicioExec = agora()
        var cacheCopia = caches[id] ?? CacheDeLeitura()
        do {
            let res = try await fontes.ler(atual.alvo, criterio: atual.criterio, reuniao: atual.reuniao, cache: &cacheCopia)
            let fimExec = agora()
            var simulado = atual
            let aplicacao = simulado.aplicar(
                leitura: res.leitura, geracaoAtual: atual.geracao, agora: fimExec,
                limites: limites, origem: .teste, inicio: inicioExec,
                pedidosAFonte: res.pedidos, respostas304: res.respostas304
            )
            // Persiste SOMENTE a Execução de teste no Histórico do monitor real.
            if var real = monitores[id] {
                real.registrarExecucao(aplicacao.execucao)
                if (try? arquivos.salvar(real, id: id)) != nil { monitores[id] = real }
            }
            return PreviaDaVerificacao(
                abriu: aplicacao.comparacao?.abriu ?? [],
                resolveu: aplicacao.comparacao?.resolveu ?? [],
                pendentes: aplicacao.comparacao?.pendentes ?? [],
                desfecho: aplicacao.comparacao?.desfecho,
                motivo: aplicacao.execucao.motivo,
                completa: res.leitura.completa
            )
        } catch {
            let fimExec = agora()
            let motivo = "\(error)"
            if var real = monitores[id] {
                real.registrarExecucao(Execucao(
                    origem: .teste, inicio: inicioExec, fim: fimExec, resultado: .erro, motivo: motivo
                ))
                if (try? arquivos.salvar(real, id: id)) != nil { monitores[id] = real }
            }
            return PreviaDaVerificacao(motivo: motivo, completa: false)
        }
    }

    // MARK: Ciclo de vida e entregas (Req 2.9, 6.6–6.10, 8.9–8.13, 9)

    /// Entregas gravadas ainda não concluídas e prontas para despacho (ou com assunto salvo aguardando notificação).
    public func pendentesParaDespachar() -> [(Rotina.ID, Entrega)] {
        guard !cadastroSuspenso else { return [] }
        var resultado: [(Rotina.ID, Entrega)] = []
        for id in monitores.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let monitor = monitores[id] else { continue }
            // Ao trocar de conta, pendências da geração anterior ficam suspensas até Recomeçar.
            if case .parado(.contaMudou) = monitor.estado { continue }
            for entrega in monitor.entregas where entrega.geracao == monitor.geracao {
                if entrega.estado == .pronta || (entrega.estado == .mensagemSalva && entrega.notificacao == .pendente) {
                    resultado.append((id, entrega))
                }
            }
        }
        return resultado
    }

    /// Entregas gravadas aguardando Análise (ou em curso para reconciliação pós-reinício).
    public func pendentesDeAnalise() -> [(Rotina.ID, Entrega)] {
        guard !cadastroSuspenso else { return [] }
        var resultado: [(Rotina.ID, Entrega)] = []
        for id in monitores.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let monitor = monitores[id] else { continue }
            if case .parado(.contaMudou) = monitor.estado { continue }
            for entrega in monitor.entregas where entrega.geracao == monitor.geracao && entrega.estado == .aguardandoAnalise {
                resultado.append((id, entrega))
            }
        }
        return resultado
    }

    /// Na abertura do app, reconcilia notificações que ficaram em `.iniciada` para `.desconhecida` (Req 6.13).
    public func reconciliarNotificacoesIncertas() {
        for (id, var monitor) in monitores {
            var mudou = false
            for idx in monitor.entregas.indices {
                if monitor.entregas[idx].estado == .mensagemSalva && monitor.entregas[idx].notificacao == .iniciada {
                    monitor.entregas[idx].notificacao = .desconhecida
                    monitor.entregas[idx].estado = .concluida
                    mudou = true
                }
            }
            if mudou {
                monitor.podarEntregas()
                if (try? arquivos.salvar(monitor, id: id)) != nil { monitores[id] = monitor }
            }
        }
    }

    public func registrarAssunto(_ id: Rotina.ID, entrega entregaID: Entrega.ID, assunto: Chat.ID) throws {
        try alterarEntrega(id, entregaID: entregaID) { entrega in
            entrega.assunto = assunto
            entrega.tentativas += 1
            if entrega.estado == .pronta { entrega.estado = .mensagemSalva }
        }
    }

    public func registrarNotificacao(_ id: Rotina.ID, entrega entregaID: Entrega.ID, estado: EstadoDaNotificacao) throws {
        try alterarEntrega(id, entregaID: entregaID) { entrega in
            entrega.notificacao = estado
            switch estado {
            case .aceita, .falhou, .desconhecida:
                if entrega.assunto != nil { entrega.estado = .concluida }
            case .pendente, .iniciada:
                break
            }
        }
    }

    public func atualizarEntrega(_ id: Rotina.ID, entrega entregaID: Entrega.ID, _ mudanca: @Sendable (inout Acompanhamento, inout Entrega) -> Void) throws {
        guard var monitor = obterCarregado(id),
              let idx = monitor.entregas.firstIndex(where: { $0.id == entregaID })
        else { throw ErroDoAcompanhador.naoEncontrado }
        var entrega = monitor.entregas[idx]
        mudanca(&monitor, &entrega)
        monitor.entregas[idx] = entrega
        monitor.podarEntregas()
        try arquivos.salvar(monitor, id: id)
        monitores[id] = monitor
    }

    private func alterarEntrega(_ id: Rotina.ID, entregaID: Entrega.ID, _ mudanca: @Sendable (inout Entrega) -> Void) throws {
        try atualizarEntrega(id, entrega: entregaID) { _, entrega in mudanca(&entrega) }
    }

    /// Recomeça uma nova Geração (Req 2.9, 10.12), usando a conta atual da fonte se não for informada.
    public func recomecar(_ id: Rotina.ID, novaConta: String? = nil) async throws {
        guard var monitor = obterCarregado(id) else { throw ErroDoAcompanhador.naoEncontrado }
        let contaAtual: String
        if let novaConta {
            contaAtual = novaConta
        } else {
            contaAtual = try await fontes.conta(de: monitor.alvo)
        }
        interrupcoes[id, default: 0] += 1
        monitor.iniciarNovaGeracao(conta: contaAtual)
        try arquivos.salvar(monitor, id: id)
        monitores[id] = monitor
        caches.removeValue(forKey: id)
        falhasDeGravacao.removeValue(forKey: id)
    }

    /// Zera erros seguidos e reativa mantendo Referência e Geração (Req 8.9).
    public func tentarDeNovo(_ id: Rotina.ID) throws {
        guard var monitor = obterCarregado(id) else { throw ErroDoAcompanhador.naoEncontrado }
        monitor.errosSeguidos = 0
        monitor.estado = .ativo
        monitor.motivoDoSilencio = nil
        try arquivos.salvar(monitor, id: id)
        monitores[id] = monitor
        falhasDeGravacao.removeValue(forKey: id)
    }

    public func pausar(_ id: Rotina.ID) {
        interrupcoes[id, default: 0] += 1
        guard var monitor = obterCarregado(id), !monitor.estado.encerrado else { return }
        monitor.estado = .pausado
        if (try? arquivos.salvar(monitor, id: id)) != nil { monitores[id] = monitor }
    }

    public func retomar(_ id: Rotina.ID) {
        guard var monitor = obterCarregado(id), monitor.estado == .pausado else { return }
        monitor.estado = .ativo
        if (try? arquivos.salvar(monitor, id: id)) != nil { monitores[id] = monitor }
    }

    public func expirar(_ id: Rotina.ID) {
        interrupcoes[id, default: 0] += 1
        guard var monitor = obterCarregado(id), !monitor.estado.encerrado else { return }
        monitor.estado = .expirado
        if (try? arquivos.salvar(monitor, id: id)) != nil { monitores[id] = monitor }
    }

    /// Edição de Análise não incrementa interrupções e mantém Referência e Geração (Req 7.6, 8.12).
    public func atualizarAnalise(_ id: Rotina.ID, pedeAnalise: Bool) throws {
        guard var monitor = obterCarregado(id) else { throw ErroDoAcompanhador.naoEncontrado }
        monitor.pedeAnalise = pedeAnalise
        try arquivos.salvar(monitor, id: id)
        monitores[id] = monitor
    }

    /// Cancela entregas pendentes, descarta verificação em voo e apaga o arquivo do monitor (Req 8.11).
    public func apagar(_ id: Rotina.ID) {
        interrupcoes[id, default: 0] += 1
        monitores.removeValue(forKey: id)
        caches.removeValue(forKey: id)
        falhasDeGravacao.removeValue(forKey: id)
        try? arquivos.apagar(id)
    }
}
