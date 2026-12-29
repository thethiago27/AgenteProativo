import Foundation

/// Quando o Feed é montado e quanto ele traz, do `assistente.feed` do `config.json`.
public struct AjustesDoFeed: Hashable, Sendable {
    /// Todo dia, às 9h.
    public static let horarioPadrao = try! ExpressaoCron("0 9 * * *")
    public static let itensPadrao = 5
    /// Quanto depois do horário uma Curadoria perdida ainda roda, com o app fechado ou o Mac dormindo.
    public static let tolerancia: TimeInterval = 3 * 3_600

    public let horario: ExpressaoCron
    /// Quantos Itens uma Curadoria pode pôr no Feed, de 1 a 10.
    public let itensPorVez: Int

    public init(horario: ExpressaoCron = AjustesDoFeed.horarioPadrao, itensPorVez: Int = AjustesDoFeed.itensPadrao) {
        self.horario = horario
        self.itensPorVez = min(10, max(1, itensPorVez))
    }
}

/// O que a tela do Feed mostra de cada vez.
public enum FiltroDoFeed: String, CaseIterable, Sendable {
    case tudo, noticias, achados, promocoes, interessaram

    public var titulo: String {
        switch self {
        case .tudo: "Tudo"
        case .noticias: "Notícias"
        case .achados: "Achados"
        case .promocoes: "Promoções"
        case .interessaram: "Me interessaram"
        }
    }

    public func inclui(_ item: ItemDoFeed) -> Bool {
        switch self {
        case .tudo: true
        case .noticias: item.tipo == .noticia
        case .achados: item.tipo == .achado
        case .promocoes: item.tipo == .promocao
        case .interessaram: item.reacao == .interessa
        }
    }
}

/// Os Itens que chegaram num dia.
public struct DiaDoFeed: Hashable, Identifiable, Sendable {
    /// O início do dia, no fuso da tela.
    public let dia: Date
    public let itens: [ItemDoFeed]
    public var id: Date { dia }
}

/// O conteúdo do `conhecimento/feed.json`: os Itens, as Reações e o estado do Feed.
public struct Feed: Codable, Hashable, Sendable {
    public static let diasSemInteresse = 90
    public static let diasComInteresse = 365
    public static let maximoDeItens = 1_000
    /// Por quanto tempo o link de um Item apagado ainda impede que ele volte.
    public static let diasDosRemovidos = 180

    public internal(set) var ligado = false
    /// Notificar quando chegarem Itens.
    public var avisar = true
    public internal(set) var itens: [ItemDoFeed] = []
    public var ultimaCuradoria: Date?
    /// Quantos Itens a última Curadoria trouxe.
    public var trouxe: Int?
    /// Por que a última não trouxe nada, ou por que ela espera.
    public var motivo: String?
    public var falha: String?
    /// A última recebeu um texto da internet que parecia dar ordens ao Assistente.
    public var leuSuspeito = false
    /// O macOS não mostrou a notificação da última.
    public var semNotificacao = false
    /// A pessoa pediu uma Curadoria agora: não gasta o próximo horário.
    public var pedirAgora = false
    /// Os horários de antes disto não contam.
    public internal(set) var ligadoEm: Date?
    /// O último horário que já teve a sua vez, tenha rodado ou sido dado por perdido.
    public var ultimaOcorrencia: Date?
    /// Quantas vezes falhou o horário que está na vez.
    public var tentativas = 0
    /// Quando a pessoa tocou em Esquecer o que aprendeu.
    public internal(set) var aprendizadoDesde: Date?
    /// Chave do link de cada Item que saiu, e quando.
    public internal(set) var removidos: [String: Date] = [:]

    public init(ligado: Bool = false, avisar: Bool = true, itens: [ItemDoFeed] = [], ligadoEm: Date? = nil) {
        self.ligado = ligado
        self.avisar = avisar
        self.itens = itens
        self.ligadoEm = ligadoEm
    }

    /// Um arquivo de outra versão abre com o que falta no valor de fábrica.
    public init(from decoder: any Decoder) throws {
        let campos = try decoder.container(keyedBy: CodingKeys.self)
        ligado = try campos.decodeIfPresent(Bool.self, forKey: .ligado) ?? false
        avisar = try campos.decodeIfPresent(Bool.self, forKey: .avisar) ?? true
        itens = try campos.decodeIfPresent([ItemDoFeed].self, forKey: .itens) ?? []
        ultimaCuradoria = try campos.decodeIfPresent(Date.self, forKey: .ultimaCuradoria)
        trouxe = try campos.decodeIfPresent(Int.self, forKey: .trouxe)
        motivo = try campos.decodeIfPresent(String.self, forKey: .motivo)
        falha = try campos.decodeIfPresent(String.self, forKey: .falha)
        leuSuspeito = try campos.decodeIfPresent(Bool.self, forKey: .leuSuspeito) ?? false
        semNotificacao = try campos.decodeIfPresent(Bool.self, forKey: .semNotificacao) ?? false
        pedirAgora = try campos.decodeIfPresent(Bool.self, forKey: .pedirAgora) ?? false
        ligadoEm = try campos.decodeIfPresent(Date.self, forKey: .ligadoEm)
        ultimaOcorrencia = try campos.decodeIfPresent(Date.self, forKey: .ultimaOcorrencia)
        tentativas = try campos.decodeIfPresent(Int.self, forKey: .tentativas) ?? 0
        aprendizadoDesde = try campos.decodeIfPresent(Date.self, forKey: .aprendizadoDesde)
        removidos = try campos.decodeIfPresent([String: Date].self, forKey: .removidos) ?? [:]
    }

    // MARK: O que aparece

    /// Quantos Itens ainda não apareceram na tela.
    public var novos: Int { itens.count { $0.visto == nil } }

    /// Do mais novo para o mais antigo. Os da mesma Curadoria chegam no mesmo instante e ficam na ordem em que ela os aceitou.
    public func visiveis(filtro: FiltroDoFeed = .tudo) -> [ItemDoFeed] {
        itens.enumerated().filter { filtro.inclui($0.element) }
            .sorted { ($1.element.chegou, $0.offset) < ($0.element.chegou, $1.offset) }
            .map(\.element)
    }

    /// Os mesmos, separados pelo dia em que chegaram.
    public func grupos(filtro: FiltroDoFeed = .tudo, fuso: TimeZone = .current) -> [DiaDoFeed] {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        var grupos: [(dia: Date, itens: [ItemDoFeed])] = []
        for item in visiveis(filtro: filtro) {
            let dia = calendario.startOfDay(for: item.chegou)
            if grupos.last?.dia == dia { grupos[grupos.count - 1].itens.append(item) } else { grupos.append((dia, [item])) }
        }
        return grupos.map { DiaDoFeed(dia: $0.dia, itens: $0.itens) }
    }

    // MARK: O que a pessoa faz

    /// Ligado sem nenhum Item, o Feed pede uma Curadoria já: senão a tela ficaria vazia até o dia seguinte.
    public mutating func ligar(_ sim: Bool, agora: Date) {
        guard sim != ligado else { return }
        ligado = sim
        tentativas = 0
        pedirAgora = sim && itens.isEmpty
        if sim { ligadoEm = agora }
    }

    /// Tocar na Reação que o Item já tem tira-a. Tocar na outra troca.
    public mutating func reagir(_ reacao: Reacao, em id: ItemDoFeed.ID, agora: Date) {
        mudar(id) { item in
            let tira = item.reacao == reacao
            item.reacao = tira ? nil : reacao
            item.reagiuEm = tira ? nil : agora
        }
    }

    public mutating func tirarReacao(de id: ItemDoFeed.ID) {
        mudar(id) { item in
            item.reacao = nil
            item.reagiuEm = nil
        }
    }

    /// Só a primeira vez conta.
    public mutating func verVistos(_ ids: some Sequence<ItemDoFeed.ID>, agora: Date) {
        let ids = Set(ids)
        for posicao in itens.indices where itens[posicao].visto == nil && ids.contains(itens[posicao].id) { itens[posicao].visto = agora }
    }

    /// Só a primeira vez conta.
    public mutating func abriu(_ id: ItemDoFeed.ID, agora: Date) {
        mudar(id) { $0.abertoEm = $0.abertoEm ?? agora }
    }

    public mutating func ligarConversa(_ id: ItemDoFeed.ID, conversa: Chat.ID, agora: Date) {
        mudar(id) { item in
            item.conversa = conversa
            item.conversaEm = agora
        }
    }

    private mutating func mudar(_ id: ItemDoFeed.ID, _ mudanca: (inout ItemDoFeed) -> Void) {
        guard let posicao = itens.firstIndex(where: { $0.id == id }) else { return }
        mudanca(&itens[posicao])
    }

    /// O que veio antes disto deixa de ensinar os Interesses. Os Itens e as Reações ficam.
    public mutating func esquecer(em agora: Date) { aprendizadoDesde = agora }

    // MARK: O que entra e o que sai

    /// Os Itens de uma Curadoria, na ordem em que ela os aceitou. Chegam todos na mesma hora.
    public mutating func guardar(_ novos: [ItemDoFeed], agora: Date) {
        itens += novos.map { novo in
            var item = novo
            item.chegou = agora
            return item
        }
    }

    /// Como terminou a última Curadoria. O que não for dito fica vazio.
    public mutating func registrar(ultima: Date, trouxe: Int, motivo: String? = nil, falha: String? = nil, suspeito: Bool = false) {
        ultimaCuradoria = ultima
        self.trouxe = trouxe
        self.motivo = motivo
        self.falha = falha
        leuSuspeito = suspeito
        semNotificacao = false
    }

    /// Este horário teve a sua vez. Nulo quando a Curadoria foi um pedido da pessoa, que não gasta horário.
    public mutating func encerrar(_ ocorrencia: Date?) {
        guard let ocorrencia else { return }
        ultimaOcorrencia = ocorrencia
        tentativas = 0
    }

    /// Apaga o que venceu e o que passa do máximo, e lembra os links do que saiu para eles não voltarem logo.
    public mutating func podar(em agora: Date) {
        func passou(_ data: Date, _ dias: Int) -> Bool { agora.timeIntervalSince(data) > Double(dias) * 86_400 }

        var saem = Set(itens.filter { passou($0.chegou, $0.reacao == .interessa ? Self.diasComInteresse : Self.diasSemInteresse) }.map(\.id))
        let sobram = itens.enumerated().filter { !saem.contains($0.element.id) }
        if sobram.count > Self.maximoDeItens {
            // Primeiro os sem Me interessa, e entre iguais os mais antigos.
            let fila = sobram.sorted { um, outro in
                let (curtido, outroCurtido) = (um.element.reacao == .interessa, outro.element.reacao == .interessa)
                if curtido != outroCurtido { return !curtido }
                return (um.element.chegou, um.offset) < (outro.element.chegou, outro.offset)
            }
            saem.formUnion(fila.prefix(sobram.count - Self.maximoDeItens).map(\.element.id))
        }
        removidos = removidos.filter { !passou($0.value, Self.diasDosRemovidos) }
        guard !saem.isEmpty else { return }
        for item in itens where saem.contains(item.id) { removidos[item.chaveDoLink] = agora }
        itens.removeAll { saem.contains($0.id) }
    }
}

// MARK: Para a tela

extension Feed {
    /// O que a notificação diz: quantos Itens chegaram e o título de até 3 deles.
    public static func aviso(de itens: [ItemDoFeed]) -> (titulo: String, texto: String) {
        (itens.count == 1 ? "1 item novo no feed" : "\(itens.count) itens novos no feed", itens.prefix(3).map(\.titulo).joined(separator: "\n"))
    }

    /// "Última vez: hoje às 9h, com 4 itens. A cota da pesquisa acabou." Nulo antes da primeira. A `falha` fica de fora: ela aparece à
    /// parte, com destaque.
    public func ultimaVez(agora: Date, fuso: TimeZone = .current) -> String? {
        guard let ultimaCuradoria else { return nil }
        let quantos = switch trouxe ?? 0 {
        case 0: "sem itens novos"
        case 1: "com 1 item"
        case let n: "com \(n) itens"
        }
        return "Última vez: \(Rotina.quando(ultimaCuradoria, agora: agora, fuso: fuso)), \(quantos)." + (motivo.map { " \($0)" } ?? "")
    }
}
