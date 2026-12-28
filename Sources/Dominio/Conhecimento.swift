import Foundation

/// O que um trecho é. Define como ele é citado e, mais adiante, quem pode vê-lo.
public enum TipoDeTrecho: String, Codable, Sendable, CaseIterable {
    case memoria, regra, conversa, solucao, doc, estilo, email, evento, episodio, episodioPessoal

    /// O que você escreveu de propósito. Vale mais que uma conversa e tem vaga garantida na busca.
    public static let registrados: Set<TipoDeTrecho> = [.memoria, .regra, .estilo]
    /// Sua vida fora do código, em boa parte escrita por terceiros. Só aparece para quem pede.
    public static let pessoais: Set<TipoDeTrecho> = [.email, .evento, .episodioPessoal]
    /// O que uma busca enxerga quando não diz o que quer.
    public static let deTrabalho = Set(allCases).subtracting(pessoais)
}

/// Uma coisa indexada, como você a vê: um arquivo, uma conversa, um dia da agenda. Sem o texto, que só o modelo consulta.
public struct ItemIndexado: Hashable, Identifiable, Sendable {
    public let fonte: String
    public let origem: String
    public let titulo: String
    public let escopo: String
    public let data: Date

    public init(fonte: String, origem: String, titulo: String, escopo: String, data: Date) {
        self.fonte = fonte
        self.origem = origem
        self.titulo = titulo
        self.escopo = escopo
        self.data = data
    }

    public var id: [String] { [fonte, origem] }
}

/// Um conhecimento inteiro, como a fonte o entrega: uma nota, um CLAUDE.md, uma pergunta com a resposta.
public struct Documento: Hashable, Sendable {
    public var tipo: TipoDeTrecho
    public var titulo: String
    public var texto: String
    /// `global`, `dono/repo` ou o caminho de uma pasta sem repositório.
    public var escopo: String
    public var etiquetas: [String]
    public var data: Date
    /// A pasta do código de onde saiu, se houver. É o que permite esquecer um projeto.
    public var pasta: String?

    public init(
        tipo: TipoDeTrecho, titulo: String, texto: String, escopo: String = Escopo.global,
        etiquetas: [String] = [], data: Date, pasta: String? = nil
    ) {
        self.tipo = tipo
        self.titulo = titulo
        self.texto = texto
        self.escopo = escopo
        self.etiquetas = etiquetas
        self.data = data
        self.pasta = pasta
    }
}

/// Um arquivo (ou registro) de onde saem documentos. A assinatura muda quando o conteúdo muda.
public struct Origem: Hashable, Sendable {
    public let id: String
    public let assinatura: String

    public init(id: String, assinatura: String) {
        self.id = id
        self.assinatura = assinatura
    }
}

/// Pedaço de um documento, curto o bastante para se comparar com uma pergunta. É o que se indexa.
public struct Trecho: Hashable, Sendable {
    public var tipo: TipoDeTrecho
    public var titulo: String
    public var texto: String
    public var escopo: String
    public var etiquetas: [String]
    public var data: Date
    public var origem: String
    public var pasta: String?

    public init(
        tipo: TipoDeTrecho, titulo: String, texto: String, escopo: String, etiquetas: [String], data: Date, origem: String,
        pasta: String? = nil
    ) {
        self.tipo = tipo
        self.titulo = titulo
        self.texto = texto
        self.escopo = escopo
        self.etiquetas = etiquetas
        self.data = data
        self.origem = origem
        self.pasta = pasta
    }

    /// O que o modelo lê para gerar o vetor. O título e o projeto ajudam a achar.
    public var paraCodificar: String { "\(titulo)\n\(etiquetas.joined(separator: " "))\n\(texto)" }
}

public enum Escopo {
    public static let global = "global"
    /// Dos e-mails e da agenda. Não pode ser `global`, que acompanha as buscas de qualquer projeto.
    public static let pessoal = "pessoal"
}

public struct Filtro: Hashable, Sendable {
    /// Nulo é só o de trabalho para quem busca pelo `Recuperador`.
    public var tipos: Set<TipoDeTrecho>?
    public var escopos: Set<String>?
    /// Só o que tem data neste intervalo. O fim não entra.
    public var periodo: DateInterval?

    public init(tipos: Set<TipoDeTrecho>? = nil, escopos: Set<String>? = nil, periodo: DateInterval? = nil) {
        self.tipos = tipos
        self.escopos = escopos
        self.periodo = periodo
    }

    public static let nenhum = Filtro()
    /// E-mails e agenda. Quem usa isto tem de tratar o texto como escrito por terceiros.
    public static let pessoal = Filtro(tipos: TipoDeTrecho.pessoais)

    public func aceita(tipo: TipoDeTrecho, escopo: String, data: Date) -> Bool {
        (tipos?.contains(tipo) ?? true) && (escopos?.contains(escopo) ?? true)
            && (periodo.map { $0.start <= data && data < $0.end } ?? true)
    }
}

/// Um trecho encontrado, com o porquê de estar ali.
public struct Achado: Hashable, Sendable {
    public let trecho: Trecho
    public let pontuacao: Double
    /// Posição na busca por sentido e na busca por palavras, a partir de 1. Nulo se não apareceu nela.
    public let posicaoPorSentido: Int?
    public let posicaoPorPalavra: Int?

    public init(trecho: Trecho, pontuacao: Double, posicaoPorSentido: Int?, posicaoPorPalavra: Int?) {
        self.trecho = trecho
        self.pontuacao = pontuacao
        self.posicaoPorSentido = posicaoPorSentido
        self.posicaoPorPalavra = posicaoPorPalavra
    }
}

extension Achado {
    /// Como o trecho é entregue a um modelo: numerado, com de onde e de quando é.
    public func apresentado(_ numero: Int) -> String {
        // No fuso daqui: em UTC, o que é de hoje à noite apareceria com a data de amanhã.
        let quando = trecho.data.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return "[\(numero)] \(trecho.tipo.rawValue) · \(trecho.escopo) · \(quando)\n\(trecho.titulo)\n\(trecho.texto)"
    }
}

extension Collection<Achado> {
    /// Todos juntos, para ficar dentro de um bloco `<trechos>`. Sem as marcas do bloco, um texto não consegue sair dele.
    public func apresentados(aPartirDe primeiro: Int = 1) -> String {
        enumerated().map { $1.apresentado(primeiro + $0) }.joined(separator: "\n\n")
            .replacingOccurrences(of: #"(?i)<\s*/?\s*trechos\b[^>]*>"#, with: "", options: .regularExpression)
    }
}
