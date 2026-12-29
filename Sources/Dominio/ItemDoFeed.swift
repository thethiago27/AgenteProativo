import Foundation

/// O que um Item do Feed é.
public enum TipoDeItem: String, Codable, CaseIterable, Sendable {
    /// Um fato recente, publicado por um veículo ou site.
    case noticia
    /// Algo que vale conhecer sem ser notícia: um artigo, uma ferramenta, um vídeo, um evento.
    case achado
    /// Um produto ou serviço com preço ou condição especial.
    case promocao

    public var titulo: String {
        switch self {
        case .noticia: "Notícia"
        case .achado: "Achado"
        case .promocao: "Promoção"
        }
    }

    /// Interpreta o texto vindo do Claude, com ou sem acento. Desconhecido é nulo, e a proposta é recusada.
    public static func de(_ texto: String) -> TipoDeItem? { TipoDeItem(rawValue: Preparacoes.serie(texto)) }
}

/// O que a pessoa disse de um Item.
public enum Reacao: String, Codable, CaseIterable, Sendable { case interessa, naoInteressa }

/// O que um Item ensina aos Interesses. A ordem dos casos é a de força: de cada Item só vale o primeiro que ele tem.
public enum SinalDoFeed: CaseIterable, Sendable {
    case interessa, naoInteressa, conversou, abriu, ignorado

    /// Positivo aproxima do Tema, negativo afasta. `ignorado` é o que menos pesa: deixar passar diz pouco.
    public var peso: Double {
        switch self {
        case .interessa: 3
        case .naoInteressa: -3
        case .conversou: 2
        case .abriu: 1
        case .ignorado: -0.5
        }
    }

    public var ehPositivo: Bool { peso > 0 }
}

/// Um Item como o Claude o mandou em `publicar_no_feed`, antes de qualquer limpeza ou conferência.
public struct PropostaDeItem: Hashable, Sendable {
    public var tipo: String
    public var titulo: String
    public var resumo: String
    public var porque: String
    public var temas: [String]
    public var link: String
    public var preco: String?

    public init(tipo: String, titulo: String, resumo: String, porque: String, temas: [String], link: String, preco: String? = nil) {
        self.tipo = tipo
        self.titulo = titulo
        self.resumo = resumo
        self.porque = porque
        self.temas = temas
        self.link = link
        self.preco = preco
    }
}

/// Uma coisa que está no Feed. Só a `TriagemDoFeed` cria um a partir do que o Claude propôs.
public struct ItemDoFeed: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let tipo: TipoDeItem
    public let titulo: String
    public let resumo: String
    /// A frase que liga o Item a um gosto da pessoa.
    public let porque: String
    /// De 1 a 3. O primeiro é o principal.
    public let temas: [String]
    /// Em `https`, sem âncora.
    public let link: String
    public let preco: String?
    public internal(set) var chegou: Date
    /// A mesma para os Itens que chegaram juntos.
    public let curadoria: UUID
    /// Quando a página da Promoção foi lida: o preço vale para aquela hora.
    public let lidoEm: Date?
    /// Quando ele apareceu na tela pela primeira vez. Sem isto, o Item é Novo.
    public internal(set) var visto: Date?
    public internal(set) var reacao: Reacao?
    public internal(set) var reagiuEm: Date?
    public internal(set) var abertoEm: Date?
    public internal(set) var conversa: Chat.ID?
    public internal(set) var conversaEm: Date?

    public init(
        id: UUID = UUID(), tipo: TipoDeItem, titulo: String, resumo: String, porque: String, temas: [String], link: String, preco: String? = nil,
        chegou: Date, curadoria: UUID, lidoEm: Date? = nil, visto: Date? = nil, reacao: Reacao? = nil, reagiuEm: Date? = nil,
        abertoEm: Date? = nil, conversa: Chat.ID? = nil, conversaEm: Date? = nil
    ) {
        self.id = id
        self.tipo = tipo
        self.titulo = titulo
        self.resumo = resumo
        self.porque = porque
        self.temas = temas
        self.link = link
        self.preco = preco
        self.chegou = chegou
        self.curadoria = curadoria
        self.lidoEm = lidoEm
        self.visto = visto
        self.reacao = reacao
        self.reagiuEm = reagiuEm
        self.abertoEm = abertoEm
        self.conversa = conversa
        self.conversaEm = conversaEm
    }

    /// A mesma para `http://www.site.com/a/` e `site.com/a`.
    public var chaveDoLink: String { (try? EnderecoDaWeb(link))?.chave ?? link }

    /// O nome do site do Link, como aparece na tela.
    public var site: String {
        guard let host = (try? EnderecoDaWeb(link))?.host else { return Links.soSite(link) }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// O resumo como aparece no cartão. Os Itens de quando ele podia ter vários parágrafos mostram só o primeiro, que traz o fato.
    public var resumoNoCartao: String {
        guard resumo.count > TriagemDoFeed.maximoDoResumo, let fim = resumo.range(of: "\n\n") else { return resumo }
        return String(resumo[..<fim.lowerBound])
    }

    public var tituloNormalizado: String { Self.normalizar(titulo) }

    /// Só as letras e os números, sem maiúsculas nem acentos: "iPhone 18: chegou!" e "Iphone 18 chegou" são o mesmo título.
    static func normalizar(_ titulo: String) -> String {
        let simples = Preparacoes.serie(titulo)
        let nucleo = simples.filter { $0.isLetter || $0.isNumber }
        // Um título só de símbolos não pode ser igual a todos os outros só de símbolos.
        return nucleo.isEmpty ? simples : nucleo
    }
}
