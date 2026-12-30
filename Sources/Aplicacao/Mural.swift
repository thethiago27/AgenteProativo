import Dominio
import Foundation

/// Onde o Mural guarda o Feed (`conhecimento/feed.json`, 0600).
public protocol ArquivoDoFeed: Sendable {
    /// Vazio e desligado quando não existe; lança quando o arquivo está estragado.
    func carregar() throws -> Feed
    func salvar(_ feed: Feed) throws
}

/// Guarda os Itens, as Reações e o estado do Feed, um pedido de cada vez. Poda a cada gravação e recusa gravar por cima de um
/// arquivo estragado.
public actor Mural {
    private let arquivo: any ArquivoDoFeed
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?
    private var cache: Feed?

    public nonisolated let mudancas: AsyncStream<Feed>
    private let avisar: AsyncStream<Feed>.Continuation

    public init(
        arquivo: any ArquivoDoFeed, agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        anotador: (any Anotador)? = nil
    ) {
        self.arquivo = arquivo
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    @discardableResult
    public func ler() throws -> Feed {
        if let cache { return cache }
        let lido = try arquivo.carregar()
        cache = lido
        avisar.yield(lido)
        return lido
    }

    // MARK: Para a pessoa

    /// Desligado, os Itens e as Reações ficam. Ligado sem nenhum Item, ele pede uma Curadoria já.
    public func ligar(_ sim: Bool) throws { try mudar { $0.ligar(sim, agora: $1) } }

    public func avisarItens(_ sim: Bool) throws { try mudar { feed, _ in feed.avisar = sim } }

    /// Atualizar agora. Com o Feed desligado, nada roda.
    public func pedirAgora() throws { try mudar { feed, _ in feed.pedirAgora = feed.ligado } }

    /// Tocar na Reação que o Item já tem tira-a.
    public func reagir(_ reacao: Reacao, em id: ItemDoFeed.ID) throws {
        try mudar { $0.reagir(reacao, em: id, agora: $1) }
        anotador?.anotar(.acao, "Feed: reagir (\(reacao.rawValue))", campos: ["reacao": reacao.rawValue, "item": id.uuidString], rastro: Rastro(origem: .feed))
    }

    public func tirarReacao(de id: ItemDoFeed.ID) throws {
        try mudar { feed, _ in feed.tirarReacao(de: id) }
        anotador?.anotar(.acao, "Feed: tirar reação", campos: ["reacao": "tirarReacao", "item": id.uuidString], rastro: Rastro(origem: .feed))
    }

    public func verVistos(_ ids: [ItemDoFeed.ID]) throws { try mudar { $0.verVistos(ids, agora: $1) } }

    public func abriu(_ id: ItemDoFeed.ID) throws {
        try mudar { $0.abriu(id, agora: $1) }
        anotador?.anotar(.acao, "Feed: abriu item", campos: ["reacao": "abriu", "item": id.uuidString], rastro: Rastro(origem: .feed))
    }

    public func ligarConversa(_ id: ItemDoFeed.ID, a conversa: Chat.ID) throws {
        try mudar { $0.ligarConversa(id, conversa: conversa, agora: $1) }
        anotador?.anotar(.acao, "Feed: conversar sobre item", campos: ["reacao": "conversar", "item": id.uuidString], rastro: Rastro(origem: .feed, conversa: conversa))
    }

    public func esquecerAprendizado() throws { try mudar { $0.esquecer(em: $1) } }

    /// O que as Reações ensinaram até agora. Calculado a cada vez: nada disto é gravado.
    public func interesses() throws -> InteressesDoFeed {
        let feed = try ler()
        return InteressesDoFeed.calcular(feed.itens, desde: feed.aprendizadoDesde, agora: agora(), fuso: fuso())
    }

    // MARK: Para o Curador

    /// Os Itens de uma Curadoria entram de uma vez, como Novos, junto com o horário que ela atendeu: se o app cair, não fica um
    /// sem o outro. `falha` é a de uma sessão que caiu depois de aceitá-los.
    public func guardarCuradoria(_ itens: [ItemDoFeed], suspeito: Bool, ocorrencia: Date? = nil, falha: String? = nil) throws {
        try mudar { feed, agora in
            // A hora de chegar é uma só, para eles ficarem juntos e na ordem.
            feed.guardar(itens, agora: agora)
            feed.registrar(ultima: agora, trouxe: itens.count, falha: falha, suspeito: suspeito)
            feed.encerrar(ocorrencia)
            feed.pedirAgora = false
        }
    }

    /// O que não trouxe Itens. Vale na memória mesmo sem conseguir gravar: senão, com o disco cheio, a Curadoria rodaria de novo a
    /// cada minuto.
    func registrar(_ mudanca: @Sendable (inout Feed, Date) -> Void) {
        guard var novo = try? ler() else { return }
        mudanca(&novo, agora())
        novo.podar(em: agora())
        do { try arquivo.salvar(novo) } catch { novo.falha = "Não consegui gravar feed.json: \(error)" }
        cache = novo
        avisar.yield(novo)
    }

    private func mudar(_ mudanca: (inout Feed, Date) -> Void) throws {
        let antes = try ler()
        var novo = antes
        mudanca(&novo, agora())
        guard novo != antes else { return }
        novo.podar(em: agora())
        try arquivo.salvar(novo)
        cache = novo
        avisar.yield(novo)
    }
}
