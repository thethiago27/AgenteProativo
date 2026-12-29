import Foundation

public enum AlvoDeAcompanhamento: Hashable, Sendable, Codable {
    case pr(Repositorio, numero: Int)
    case release(Repositorio)
    case rss(url: String)
    case pagina(url: String, titulo: String)
    case preco(url: String, produto: String, variante: String?, moeda: String, limiteEmCentavos: Int)
    case email(conta: String, conversa: String, participante: String)
    case reuniao(calendario: String, evento: String, ocorrencia: Date)

    public init?(pr texto: String) {
        let prefixo = "https://github.com/"
        let url = texto.hasPrefix(prefixo)
        let partes = String(texto.dropFirst(url ? prefixo.count : 0)).components(separatedBy: url ? "/pull/" : "#")
        guard partes.count == 2, let repo = Repositorio(partes[0]),
              partes[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let numero = Int(partes[1]), numero > 0 else { return nil }
        self = .pr(repo, numero: numero)
    }

    public var pessoal: Bool {
        switch self {
        case .email, .reuniao: true
        default: false
        }
    }

    public var descricao: String {
        switch self {
        case let .pr(repo, numero): "\(repo)#\(numero)"
        case let .release(repo): "Release de \(repo)"
        case let .rss(url): url
        case let .pagina(_, titulo): titulo
        case let .preco(_, produto, _, moeda, limite): "\(produto) abaixo de \(limite) centavos (\(moeda))"
        case .email: "Resposta por e-mail"
        case .reuniao: "Reunião"
        }
    }
}

public enum Criterio: Hashable, Sendable, Codable {
    case prontoParaRevisao, release, rss, pagina(titulo: String), preco(limiteEmCentavos: Int)
    case email(participante: String, desde: Date), reuniao
}

public enum Faceta: String, Codable, Sendable, CaseIterable { case pr, checks, revisoes, comentarios, principal }
public enum EstadoDaFaceta: Hashable, Codable, Sendable { case completa, incompleta(motivo: String) }

public typealias Geracao = UUID

public enum OrigemDaExecucao: String, Codable, Sendable {
    case automatica, manual, teste, analise
}

public enum ResultadoDaExecucao: String, Codable, Sendable {
    case referenciaInicial, silencio, mudanca, concluido, incompleta, erro, semAcesso, contaMudou, descartada, limiteDeChaves
}

public struct Execucao: Hashable, Identifiable, Codable, Sendable {
    public let id: UUID
    public let origem: OrigemDaExecucao
    public let previsto: Date?
    public let inicio: Date
    public let fim: Date
    public let resultado: ResultadoDaExecucao
    public let motivo: String
    public let abertas: [ChaveDaCondicao]
    public let resolvidas: [ChaveDaCondicao]
    public let pedidosAFonte: Int
    public let respostas304: Int
    public let sessoesDoClaude: Int
    public let consumo: Int?
    public let consumoDesconhecido: Bool

    public init(
        id: UUID = UUID(), origem: OrigemDaExecucao, previsto: Date? = nil, inicio: Date, fim: Date,
        resultado: ResultadoDaExecucao, motivo: String, abertas: [ChaveDaCondicao] = [],
        resolvidas: [ChaveDaCondicao] = [], pedidosAFonte: Int = 0, respostas304: Int = 0,
        sessoesDoClaude: Int = 0, consumo: Int? = nil, consumoDesconhecido: Bool = false
    ) {
        self.id = id
        self.origem = origem
        self.previsto = previsto
        self.inicio = inicio
        self.fim = fim
        self.resultado = resultado
        self.motivo = motivo
        self.abertas = abertas
        self.resolvidas = resolvidas
        self.pedidosAFonte = pedidosAFonte
        self.respostas304 = respostas304
        self.sessoesDoClaude = sessoesDoClaude
        self.consumo = consumo
        self.consumoDesconhecido = consumoDesconhecido
    }
}

public enum EstadoDaEntrega: String, Codable, Sendable {
    case aguardandoAnalise, pronta, mensagemSalva, concluida, cancelada

    public var finalizada: Bool { self == .concluida || self == .cancelada }
}

public enum EstadoDaAnalise: String, Codable, Sendable {
    case dispensada, aguardandoCota, reservada, iniciada, concluida, interrompida
}

public enum EstadoDaNotificacao: String, Codable, Sendable {
    case pendente, iniciada, aceita, falhou, desconhecida
}

public struct Entrega: Hashable, Identifiable, Codable, Sendable {
    public let id: UUID
    public let geracao: Geracao
    public let criadaEm: Date
    public var estado: EstadoDaEntrega
    public var analise: EstadoDaAnalise
    public var notificacao: EstadoDaNotificacao
    public var ocorrencias: [String]
    public var desfecho: ResultadoDaComparacao.Desfecho?
    public var textoEmCodigo: String
    public var textoFinal: String?
    public var motivoDaAnalise: String?
    public var inicioDaEsperaDeCota: Date?
    public var idDaReserva: UUID?
    public var tentativas: Int
    public var assunto: Chat.ID?
    public var consumo: Int?
    public var consumoDesconhecido: Bool
    public var pessoal: Bool

    public init(
        id: UUID = UUID(), geracao: Geracao, criadaEm: Date, estado: EstadoDaEntrega,
        analise: EstadoDaAnalise, notificacao: EstadoDaNotificacao = .pendente,
        ocorrencias: [String], desfecho: ResultadoDaComparacao.Desfecho? = nil,
        textoEmCodigo: String, textoFinal: String? = nil, motivoDaAnalise: String? = nil,
        inicioDaEsperaDeCota: Date? = nil, idDaReserva: UUID? = nil, tentativas: Int = 0,
        assunto: Chat.ID? = nil, consumo: Int? = nil, consumoDesconhecido: Bool = false,
        pessoal: Bool = false
    ) {
        self.id = id
        self.geracao = geracao
        self.criadaEm = criadaEm
        self.estado = estado
        self.analise = analise
        self.notificacao = notificacao
        self.ocorrencias = ocorrencias
        self.desfecho = desfecho
        self.textoEmCodigo = textoEmCodigo
        self.textoFinal = textoFinal
        self.motivoDaAnalise = motivoDaAnalise
        self.inicioDaEsperaDeCota = inicioDaEsperaDeCota
        self.idDaReserva = idDaReserva
        self.tentativas = tentativas
        self.assunto = assunto
        self.consumo = consumo
        self.consumoDesconhecido = consumoDesconhecido
        self.pessoal = pessoal
    }

    public var textoParaDespacho: String { textoFinal ?? textoEmCodigo }
}

public struct EsperaDeChecks: Hashable, Codable, Sendable {
    public let commit: String
    public let observadoDesde: Date

    public init(commit: String, observadoDesde: Date) {
        self.commit = commit
        self.observadoDesde = observadoDesde
    }
}

public struct ContadoresDoAcompanhamento: Hashable, Codable, Sendable {
    public var verificacoes: Int
    public var respostas304: Int
    public var mudancas: Int
    public var entregas: Int
    public var analisesIniciadas: Int
    public var analisesConcluidas: Int

    public init(
        verificacoes: Int = 0, respostas304: Int = 0, mudancas: Int = 0,
        entregas: Int = 0, analisesIniciadas: Int = 0, analisesConcluidas: Int = 0
    ) {
        self.verificacoes = verificacoes
        self.respostas304 = respostas304
        self.mudancas = mudancas
        self.entregas = entregas
        self.analisesIniciadas = analisesIniciadas
        self.analisesConcluidas = analisesConcluidas
    }
}

public enum MotivoDeParada: Hashable, Codable, Sendable {
    case contaMudou
    case semAcesso(String)
    case errosNoMaximo(String)
    case limiteDeChaves
    case arquivoIlegivel(arquivo: String, motivo: String)
}

public enum EstadoDoAcompanhamento: Hashable, Codable, Sendable {
    case ativo
    case pausado
    case esperaDaFonte(ate: Date, motivo: String)
    case erroPassageiro(motivo: String, proxima: Date)
    case parado(MotivoDeParada)
    case expirado
    case concluido(ResultadoDaComparacao.Desfecho)

    public var encerrado: Bool {
        switch self {
        case .expirado, .concluido: true
        default: false
        }
    }

    public var paradoOuPausado: Bool {
        switch self {
        case .pausado, .parado, .expirado, .concluido: true
        case .ativo, .esperaDaFonte, .erroPassageiro: false
        }
    }
}

public struct ResultadoDaAplicacao: Hashable, Sendable {
    public let execucao: Execucao
    public let entrega: Entrega?
    public let comparacao: ResultadoDaComparacao?

    public init(execucao: Execucao, entrega: Entrega? = nil, comparacao: ResultadoDaComparacao? = nil) {
        self.execucao = execucao
        self.entrega = entrega
        self.comparacao = comparacao
    }
}

public struct Acompanhamento: Hashable, Codable, Sendable {
    public static let maximoDeHistorico = 200
    public static let maximoDeEntregasFinalizadas = 200
    public static let maximoDeChavesPorGeracao = 10_000

    public struct Leitura: Hashable, Sendable {
        public let conta: String
        public let facetas: [Faceta: EstadoDaFaceta]
        public let campos: FatosDaLeitura

        public init(conta: String, facetas: [Faceta: EstadoDaFaceta], campos: FatosDaLeitura) {
            self.conta = conta
            self.facetas = facetas
            self.campos = campos
        }

        public var obrigatorias: Set<Faceta> {
            if case .pr = campos { return [.pr, .checks, .revisoes, .comentarios] }
            return [.principal]
        }

        public var completa: Bool {
            Set(facetas.keys) == obrigatorias && facetas.values.allSatisfy { $0 == .completa }
        }

        /// Quando começa a reunião lida. Nulo nos outros alvos e na que foi cancelada.
        public var inicioDaReuniao: Date? {
            if completa, case let .reuniao(reuniao) = campos, !reuniao.cancelada { reuniao.inicio } else { nil }
        }
    }

    public var conta: String
    public var alvo: AlvoDeAcompanhamento
    public var criterio: Criterio
    public var versaoDoExtrator: Int
    public var geracao: Geracao
    public var pedeAnalise: Bool
    public var referencia: Referencia?
    public var condicoes: [Condicao]
    /// Última ocorrência de bloqueios resolvidos na Geração atual (compactados).
    public var resolvidasCompactadas: [String: Int]
    /// Chaves de novidades já vistas na Geração atual.
    public var novidadesVistas: Set<String>
    public var entregas: [Entrega]
    public var esperaChecks: EsperaDeChecks?
    /// Como a reunião estava da última vez. Continua ao recomeçar, porque ela ainda é a mesma.
    public private(set) var reuniao: FatosDeReuniao?
    public var contadores: ContadoresDoAcompanhamento
    public var errosSeguidos: Int
    public var estado: EstadoDoAcompanhamento
    public var ultimaMudanca: Date?
    public var motivoDoSilencio: String?
    public var pendentesAtuais: [String]
    public var historico: [Execucao]

    public init(
        conta: String, alvo: AlvoDeAcompanhamento, criterio: Criterio,
        versaoDoExtrator: Int = 1, geracao: Geracao = UUID(), pedeAnalise: Bool = false
    ) {
        self.conta = conta
        self.alvo = alvo
        self.criterio = criterio
        self.versaoDoExtrator = versaoDoExtrator
        self.geracao = geracao
        self.pedeAnalise = pedeAnalise
        self.referencia = nil
        self.condicoes = []
        self.resolvidasCompactadas = [:]
        self.novidadesVistas = []
        self.entregas = []
        self.esperaChecks = nil
        self.contadores = ContadoresDoAcompanhamento()
        self.errosSeguidos = 0
        self.estado = .ativo
        self.ultimaMudanca = nil
        self.motivoDoSilencio = nil
        self.pendentesAtuais = []
        self.historico = []
    }

    public var chavesDistintasNaGeracao: Int {
        Set(condicoes.map(\.chave.valor)).union(resolvidasCompactadas.keys).union(novidadesVistas).count
    }

    public var condicoesAbertas: [Condicao] {
        condicoes.filter { $0.estado == .aberta }
    }

    public func compativel(com campos: FatosDaLeitura) -> Bool {
        switch (alvo, campos) {
        case let (.pr(repo, numero), .pr(p)): p.repo == repo && p.numero == numero
        case let (.release(repo), .release(r)): r.repo == repo
        case (.rss, .rss): true
        case let (.pagina(url, titulo), .pagina(p)): p.url == url && p.titulo == titulo
        case let (.preco(_, produto, variante, moeda, _), .preco(p)):
            p.produto == produto && p.variante == variante && p.moeda == moeda
        case let (.email(_, conversa, _), .email(e)): e.conversa == conversa
        case let (.reuniao(calendario, evento, ocorrencia), .reuniao(r)):
            r.calendario == calendario && r.evento == evento && r.ocorrencia == ocorrencia
        default: false
        }
    }

    public mutating func iniciarNovaGeracao(
        conta: String? = nil, alvo: AlvoDeAcompanhamento? = nil,
        criterio: Criterio? = nil, versaoDoExtrator: Int? = nil
    ) {
        if let conta { self.conta = conta }
        if let alvo { self.alvo = alvo }
        if let criterio { self.criterio = criterio }
        if let versaoDoExtrator { self.versaoDoExtrator = versaoDoExtrator }
        geracao = UUID()
        referencia = nil
        condicoes = []
        resolvidasCompactadas = [:]
        novidadesVistas = []
        esperaChecks = nil
        errosSeguidos = 0
        estado = .ativo
        pendentesAtuais = []
        motivoDoSilencio = nil
        // Descarta entregas pendentes da geração anterior.
        for indice in entregas.indices where !entregas[indice].estado.finalizada {
            entregas[indice].estado = .cancelada
        }
        podarEntregas()
    }

    public mutating func registrarExecucao(_ execucao: Execucao) {
        historico.append(execucao)
        if historico.count > Self.maximoDeHistorico {
            historico.removeFirst(historico.count - Self.maximoDeHistorico)
        }
    }

    public mutating func podarEntregas() {
        var pendentes: [Entrega] = []
        var finalizadas: [Entrega] = []
        for item in entregas {
            if item.estado.finalizada { finalizadas.append(item) } else { pendentes.append(item) }
        }
        if finalizadas.count > Self.maximoDeEntregasFinalizadas {
            finalizadas.removeFirst(finalizadas.count - Self.maximoDeEntregasFinalizadas)
        }
        entregas = finalizadas + pendentes
    }

    @discardableResult
    public mutating func aplicar(
        leitura: Leitura, geracaoAtual: Geracao, agora: Date,
        limites: LimitesDoAcompanhamento = .init(),
        origem: OrigemDaExecucao = .automatica,
        previsto: Date? = nil, inicio: Date? = nil,
        pedidosAFonte: Int = 0, respostas304: Int = 0
    ) -> ResultadoDaAplicacao {
        let inicioReal = inicio ?? agora

        // 1. Geração diferente: descarta sem mexer em referência, condições ou entregas.
        guard geracaoAtual == geracao else {
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .descartada, motivo: "Resultado de geração anterior descartado.",
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec)
        }

        contadores.verificacoes += 1
        contadores.respostas304 += respostas304

        // 2. Conta mudou: para o monitor sem comparar.
        if leitura.conta.lowercased() != conta.lowercased() {
            estado = .parado(.contaMudou)
            motivoDoSilencio = "A conta mudou"
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .contaMudou, motivo: "A conta mudou (\(conta) → \(leitura.conta)).",
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec)
        }

        // 3. Leitura incompleta ou incompatível com o Alvo: preserva Referência e Condições.
        guard leitura.completa else {
            let motivos = leitura.facetas.compactMap { faceta, estado -> String? in
                if case let .incompleta(motivo) = estado { return "\(faceta.rawValue): \(motivo)" }
                return nil
            }.sorted()
            let motivo = motivos.isEmpty ? "Leitura incompleta" : "Leitura incompleta (\(motivos.joined(separator: "; ")))"
            motivoDoSilencio = motivo
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .incompleta, motivo: motivo,
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec)
        }

        guard compativel(com: leitura.campos) else {
            let motivo = "Fonte incompatível com o alvo do acompanhamento."
            motivoDoSilencio = motivo
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .incompleta, motivo: motivo,
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec)
        }

        // Leitura completa e compatível: erros seguidos zeram e sai de erro passageiro/espera da fonte.
        errosSeguidos = 0
        if case .erroPassageiro = estado { estado = .ativo }
        if case .esperaDaFonte = estado { estado = .ativo }

        let novaImpressao = Impressao.de(leitura.campos, versao: versaoDoExtrator)
        let inicial = referencia == nil

        // Atualiza a espera pelos checks por commit (em cópia até validar limite de chaves).
        var proximaEspera = esperaChecks
        if case let .pr(p) = leitura.campos {
            if p.situacao != .aberto {
                proximaEspera = nil
            } else if p.checks.isEmpty && p.workflowAtivo {
                if proximaEspera?.commit != p.commit {
                    proximaEspera = EsperaDeChecks(commit: p.commit, observadoDesde: agora)
                }
            } else {
                proximaEspera = nil
            }
        }

        // Reconstroi o conjunto de condições anteriores para o Comparador (abertas + resolvidas compactadas + novidades).
        var anteriores = condicoes
        let existentes = Set(anteriores.map(\.chave.valor))
        for (chaveValor, ocorrencia) in resolvidasCompactadas where !existentes.contains(chaveValor) {
            anteriores.append(Condicao(
                chave: ChaveDaCondicao(bruto: chaveValor), tipo: .bloqueio,
                estado: .resolvida, ocorrencia: ocorrencia, revisaoObservada: nil
            ))
        }
        for chaveValor in novidadesVistas where !existentes.contains(chaveValor) && resolvidasCompactadas[chaveValor] == nil {
            anteriores.append(Condicao(
                chave: ChaveDaCondicao(bruto: chaveValor), tipo: .novidade,
                estado: .resolvida, ocorrencia: 1, revisaoObservada: nil
            ))
        }

        let comparacao = Comparador.comparar(
            criterio: criterio,
            referencia: referencia,
            anteriores: anteriores,
            leitura: leitura,
            geracaoNova: inicial,
            inicioDaEspera: proximaEspera?.observadoDesde,
            esperaPelosChecks: TimeInterval(limites.esperaPelosChecksEmMinutos * 60),
            agora: agora
        )

        // Compacta condições resolvidas e novidades, verificando limite de 10.000 chaves antes de avançar.
        var novasAbertas: [Condicao] = []
        var novasCompactadas = resolvidasCompactadas
        var novasNovidades = novidadesVistas
        for condicao in comparacao.condicoes {
            if condicao.tipo == .novidade {
                novasNovidades.insert(condicao.chave.valor)
            } else if condicao.estado == .aberta {
                novasAbertas.append(condicao)
                novasCompactadas[condicao.chave.valor] = condicao.ocorrencia
            } else {
                novasCompactadas[condicao.chave.valor] = max(novasCompactadas[condicao.chave.valor] ?? 0, condicao.ocorrencia)
            }
        }

        let totalDeChaves = Set(novasAbertas.map(\.chave.valor)).union(novasCompactadas.keys).union(novasNovidades).count
        if totalDeChaves > Self.maximoDeChavesPorGeracao {
            estado = .parado(.limiteDeChaves)
            let motivo = "Limite de \(Self.maximoDeChavesPorGeracao) chaves distintas atingido nesta geração. Use Recomeçar para iniciar uma nova geração."
            motivoDoSilencio = motivo
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .limiteDeChaves, motivo: motivo,
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec, comparacao: comparacao)
        }

        // Avança o estado atomicamente.
        let impressaoMudou = referencia?.impressao != novaImpressao
        referencia = Referencia(impressao: novaImpressao, data: agora, campos: leitura.campos)
        if case let .reuniao(lida) = leitura.campos { reuniao = lida }
        condicoes = novasAbertas.sorted { $0.chave.valor < $1.chave.valor }
        resolvidasCompactadas = novasCompactadas
        novidadesVistas = novasNovidades
        esperaChecks = proximaEspera
        pendentesAtuais = comparacao.pendentes

        if inicial {
            motivoDoSilencio = "Referência inicial registrada"
            let exec = Execucao(
                origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
                resultado: .referenciaInicial, motivo: "Referência inicial registrada.",
                abertas: comparacao.condicoes.filter { $0.estado == .aberta }.map(\.chave),
                pedidosAFonte: pedidosAFonte, respostas304: respostas304
            )
            registrarExecucao(exec)
            return ResultadoDaAplicacao(execucao: exec, comparacao: comparacao)
        }

        let mudou = impressaoMudou || !comparacao.abriu.isEmpty || !comparacao.resolveu.isEmpty || comparacao.desfecho != nil
        if mudou && (impressaoMudou || !comparacao.abriu.isEmpty || !comparacao.resolveu.isEmpty) {
            contadores.mudancas += 1
            ultimaMudanca = agora
        }

        let geraEntregaPorDesfecho: Bool
        if let desfecho = comparacao.desfecho {
            estado = .concluido(desfecho)
            geraEntregaPorDesfecho = desfecho != .iniciada
        } else {
            geraEntregaPorDesfecho = false
        }

        var entregaCriada: Entrega?
        if !comparacao.abriu.isEmpty || geraEntregaPorDesfecho {
            let ocorrencias = comparacao.abriu.map { "\($0.chave.valor)#\($0.ocorrencia)" }
            let texto = Self.textoEmCodigo(
                alvo: alvo, abertas: comparacao.abriu, desfecho: comparacao.desfecho, detalhes: comparacao.detalhes
            )
            let usaAnalise = pedeAnalise
            let entrega = Entrega(
                geracao: geracao,
                criadaEm: agora,
                estado: usaAnalise ? .aguardandoAnalise : .pronta,
                analise: usaAnalise ? .aguardandoCota : .dispensada,
                ocorrencias: ocorrencias,
                desfecho: comparacao.desfecho,
                textoEmCodigo: texto,
                textoFinal: usaAnalise ? nil : texto,
                inicioDaEsperaDeCota: usaAnalise ? agora : nil,
                pessoal: alvo.pessoal
            )
            entregas.append(entrega)
            podarEntregas()
            contadores.entregas += 1
            entregaCriada = entrega
            motivoDoSilencio = nil
        } else {
            motivoDoSilencio = Self.motivoSilencio(
                impressaoMudou: impressaoMudou, comparacao: comparacao, condicoesAbertas: condicoes
            )
        }

        let resultadoExec: ResultadoDaExecucao
        let motivoExec: String
        if let desfecho = comparacao.desfecho {
            resultadoExec = .concluido
            motivoExec = Self.descricaoDesfecho(desfecho)
        } else if entregaCriada != nil {
            resultadoExec = .mudanca
            motivoExec = "Novas ocorrências abertas (\(comparacao.abriu.count))."
        } else {
            resultadoExec = .silencio
            motivoExec = motivoDoSilencio ?? "Sem mudanças."
        }

        let exec = Execucao(
            origem: origem, previsto: previsto, inicio: inicioReal, fim: agora,
            resultado: resultadoExec, motivo: motivoExec,
            abertas: comparacao.abriu.map(\.chave),
            resolvidas: comparacao.resolveu,
            pedidosAFonte: pedidosAFonte, respostas304: respostas304
        )
        registrarExecucao(exec)
        return ResultadoDaAplicacao(execucao: exec, entrega: entregaCriada, comparacao: comparacao)
    }

    public static func descricaoDesfecho(_ desfecho: ResultadoDaComparacao.Desfecho) -> String {
        switch desfecho {
        case .prontoParaRevisao(let rascunho):
            rascunho ? "PR pronto para revisão (continua em rascunho)." : "PR pronto para revisão."
        case .integrado: "PR integrado."
        case .fechado: "PR fechado."
        case .respondido: "Resposta recebida por e-mail."
        case .cancelado: "Reunião cancelada."
        case .iniciada: "Reunião iniciada."
        }
    }

    public static func textoEmCodigo(
        alvo: AlvoDeAcompanhamento, abertas: [Condicao],
        desfecho: ResultadoDaComparacao.Desfecho?, detalhes: [String]
    ) -> String {
        var linhas = ["Acompanhamento: \(alvo.descricao)"]
        if let desfecho {
            linhas.append(descricaoDesfecho(desfecho))
        }
        if !abertas.isEmpty {
            linhas.append("Novidades e bloqueios (\(abertas.count)):")
            for item in abertas {
                let rotulo = item.tipo == .bloqueio ? "Bloqueio" : "Novidade"
                linhas.append("- \(rotulo) #\(item.ocorrencia): \(item.chave.valor)")
            }
        }
        for detalhe in detalhes where !detalhe.isEmpty {
            linhas.append(detalhe)
        }
        return linhas.joined(separator: "\n")
    }

    private static func motivoSilencio(
        impressaoMudou: Bool, comparacao: ResultadoDaComparacao, condicoesAbertas: [Condicao]
    ) -> String {
        if !comparacao.resolveu.isEmpty {
            return "Condições resolvidas (\(comparacao.resolveu.count)), sem novas aberturas."
        }
        if !comparacao.pendentes.isEmpty {
            return "Aguardando: \(comparacao.pendentes.joined(separator: ", "))."
        }
        if !condicoesAbertas.isEmpty {
            return "Mesmas condições abertas (\(condicoesAbertas.count))."
        }
        return impressaoMudou ? "Mudança sem nova condição." : "Sem mudanças."
    }
}

public enum FatosDaLeitura: Hashable, Codable, Sendable {
    case pr(FatosDoPR), release(FatosDeRelease), rss(FatosDeRSS), pagina(FatosDaPagina)
    case preco(FatosDePreco), email(FatosDeEmail), reuniao(FatosDeReuniao)
}

public struct Trabalho: Hashable, Sendable, Codable {
    public let arquivo: String
    public let evento: String
    public let nome: String

    public init(arquivo: String, evento: String, nome: String) {
        self.arquivo = arquivo
        self.evento = evento
        self.nome = nome
    }
}

public enum EstadoDoCheck: String, Codable, Sendable {
    case sucesso, neutro, pulado, falha, cancelado, tempoEsgotado, exigeAprovacao, fila, emAndamento
}

public struct CheckDoPR: Hashable, Sendable, Codable {
    public let trabalho: Trabalho
    public let estado: EstadoDoCheck

    public init(trabalho: Trabalho, estado: EstadoDoCheck) {
        self.trabalho = trabalho
        self.estado = estado
    }
}

public struct TentativaDoPR: Hashable, Sendable, Codable {
    public let commit: String
    public let execucao: Int
    public let tentativa: Int
    public let check: CheckDoPR

    public init(commit: String, execucao: Int, tentativa: Int, check: CheckDoPR) {
        self.commit = commit
        self.execucao = execucao
        self.tentativa = tentativa
        self.check = check
    }
}

public enum DecisaoDaRevisao: String, Codable, Sendable { case aprovada, mudancas, dispensada, comentario }
public struct InteracaoDoPR: Hashable, Sendable, Codable {
    public let id: Int
    public let autor: String
    public let robo: Bool
    public let data: Date
    public let decisao: DecisaoDaRevisao?
    public let possuiTexto: Bool

    public init(id: Int, autor: String, robo: Bool, data: Date, decisao: DecisaoDaRevisao?, possuiTexto: Bool) {
        self.id = id
        self.autor = autor
        self.robo = robo
        self.data = data
        self.decisao = decisao
        self.possuiTexto = possuiTexto
    }
}

public enum SituacaoDoPR: String, Codable, Sendable { case aberto, fechado, integrado }

public struct FatosDoPR: Hashable, Codable, Sendable {
    public let repo: Repositorio
    public let numero: Int
    public let commit: String
    public let autor: String
    public let situacao: SituacaoDoPR
    public let rascunho: Bool
    public let conflito: Bool?
    public let atrasado: Bool
    public let workflowAtivo: Bool
    public let checks: [CheckDoPR]
    public let interacoes: [InteracaoDoPR]

    public init(repo: Repositorio, numero: Int, commit: String, autor: String, situacao: SituacaoDoPR,
                rascunho: Bool, conflito: Bool?, atrasado: Bool, workflowAtivo: Bool,
                tentativas: [TentativaDoPR], interacoes: [InteracaoDoPR]) {
        self.repo = repo
        self.numero = numero
        self.commit = commit
        self.autor = autor
        self.situacao = situacao
        self.rascunho = rascunho
        self.conflito = conflito
        self.atrasado = atrasado
        self.workflowAtivo = workflowAtivo
        var ultimas = [Trabalho: TentativaDoPR]()
        for item in tentativas where item.commit == commit {
            if let anterior = ultimas[item.check.trabalho],
               (anterior.execucao, anterior.tentativa, anterior.check.estado.rawValue) >=
               (item.execucao, item.tentativa, item.check.estado.rawValue) { continue }
            ultimas[item.check.trabalho] = item
        }
        checks = ultimas.values.map(\.check).sorted {
            let a = $0.trabalho, b = $1.trabalho
            return (a.arquivo, a.evento, a.nome) < (b.arquivo, b.evento, b.nome)
        }
        self.interacoes = Set(interacoes).sorted {
            ($0.data, $0.id, $0.decisao?.rawValue ?? "") < ($1.data, $1.id, $1.decisao?.rawValue ?? "")
        }
    }
}

public struct FatosDeRelease: Hashable, Sendable, Codable {
    public let repo: Repositorio
    public let tag: String

    public init(repo: Repositorio, tag: String) {
        self.repo = repo
        self.tag = tag
    }
}

public struct FatosDeRSS: Hashable, Sendable, Codable {
    public let itens: [String]

    public init(itens: [String]) {
        self.itens = Set(itens).sorted()
    }
}

public struct FatosDaPagina: Hashable, Sendable, Codable {
    public let url: String
    public let titulo: String
    public let hashesDasLinhas: [String]

    public init(url: String, titulo: String, hashesDasLinhas: [String]) {
        self.url = url
        self.titulo = titulo
        self.hashesDasLinhas = hashesDasLinhas
    }
}

public struct FatosDePreco: Hashable, Sendable, Codable {
    public let produto: String
    public let variante: String?
    public let moeda: String
    public let centavos: Int

    public init(produto: String, variante: String?, moeda: String, centavos: Int) {
        self.produto = produto
        self.variante = variante
        self.moeda = moeda
        self.centavos = centavos
    }
}

public struct MensagemDeEmail: Hashable, Sendable, Codable {
    public let id: String
    public let autor: String
    /// Não existia nas primeiras versões.
    public let endereco: String?
    public let data: Date

    public init(id: String, autor: String, endereco: String? = nil, data: Date) {
        self.id = id
        self.autor = autor
        self.endereco = endereco
        self.data = data
    }

    /// `participante` é um endereço, um nome ou os dois. Com o endereço, o nome não conta: duas pessoas podem ter o mesmo.
    public func veio(de participante: String) -> Bool {
        if let procurado = ConversaDeEmail.enderecoDeEmail(participante) {
            return procurado == (endereco ?? ConversaDeEmail.enderecoDeEmail(autor))
        }
        return DocumentoMarkdown.iguais(autor, participante)
    }
}

public struct FatosDeEmail: Hashable, Sendable, Codable {
    public let conversa: String
    public let mensagens: [MensagemDeEmail]

    public init(conversa: String, mensagens: [MensagemDeEmail]) {
        self.conversa = conversa
        self.mensagens = Set(mensagens).sorted { ($0.data, $0.id, $0.autor) < ($1.data, $1.id, $1.autor) }
    }
}

public struct FatosDeReuniao: Hashable, Sendable, Codable {
    public let calendario: String
    public let evento: String
    public let ocorrencia: Date
    public let inicio: Date
    public let cancelada: Bool
    /// A `identidade` do compromisso encontrado, para achar o mesmo na próxima leitura. Não existia nas primeiras versões.
    public let identidade: String?

    public init(calendario: String, evento: String, ocorrencia: Date, inicio: Date, cancelada: Bool, identidade: String? = nil) {
        self.calendario = calendario
        self.evento = evento
        self.ocorrencia = ocorrencia
        self.inicio = inicio
        self.cancelada = cancelada
        self.identidade = identidade
    }
}

public struct LimitesDoAcompanhamento: Hashable, Sendable {
    public let errosSeguidos: Int
    public let analises: Int
    public let esperaPelosChecksEmMinutos: Int

    public init(errosSeguidos: Int = 3, analises: Int = 10, esperaPelosChecksEmMinutos: Int = 15) {
        self.errosSeguidos = min(10, max(1, errosSeguidos))
        self.analises = min(50, max(0, analises))
        self.esperaPelosChecksEmMinutos = min(60, max(5, esperaPelosChecksEmMinutos))
    }
}

public enum EsperaDoAcompanhamento {
    public static func proxima(errosSeguidos: Int, base: TimeInterval, esperaDaFonte: Date?, agora: Date) -> Date {
        let fator = Double(1 << min(15, max(0, errosSeguidos)))
        let intervalo = min(6 * 3600, max(1, base) * fator)
        return max(agora.addingTimeInterval(intervalo), esperaDaFonte ?? .distantPast)
    }
}
