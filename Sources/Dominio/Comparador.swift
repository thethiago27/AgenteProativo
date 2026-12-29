import Foundation

public struct ChaveDaCondicao: Hashable, Sendable, Codable {
    public let valor: String

    public init(bruto valor: String) {
        self.valor = valor
    }

    init(_ partes: [String]) {
        valor = partes.map {
            $0.replacingOccurrences(of: "%", with: "%25").replacingOccurrences(of: "|", with: "%7C")
        }.joined(separator: "|")
    }
}

public enum TipoDaCondicao: String, Hashable, Sendable, Codable { case bloqueio, novidade }

public struct Condicao: Hashable, Sendable, Codable {
    public enum Estado: String, Codable, Sendable { case aberta, resolvida }
    public let chave: ChaveDaCondicao
    public let tipo: TipoDaCondicao
    public var estado: Estado
    public var ocorrencia: Int
    public var revisaoObservada: String?
}

public struct Referencia: Hashable, Sendable, Codable {
    public let impressao: String
    public let data: Date
    public let campos: FatosDaLeitura

    public init(impressao: String, data: Date, campos: FatosDaLeitura) {
        self.impressao = impressao
        self.data = data
        self.campos = campos
    }
}

public struct ResultadoDaComparacao: Hashable, Sendable {
    public var condicoes: [Condicao]
    public var abriu: [Condicao] = []
    public var resolveu: [ChaveDaCondicao] = []
    public var pendentes: [String] = []
    public var desfecho: Desfecho?
    public var detalhes: [String] = []
    public enum Desfecho: Hashable, Sendable, Codable {
        case prontoParaRevisao(rascunho: Bool), integrado, fechado, respondido, cancelado, iniciada
    }
}

public enum Comparador {
    struct Avaliacao {
        var ativas = [ChaveDaCondicao: TipoDaCondicao]()
        var revisao: String?
        var pendentes = [String]()
        var detalhes = [String]()
        var desfecho: ResultadoDaComparacao.Desfecho?
        // Mudanças pontuais (trecho e horário) resolvem na própria leitura.
        var pontuais = Set<ChaveDaCondicao>()

        mutating func incluir(_ chave: ChaveDaCondicao, _ tipo: TipoDaCondicao, pontual: Bool = false) {
            ativas[chave] = tipo
            if pontual { pontuais.insert(chave) }
        }
    }

    static func reconciliar(_ fatos: Avaliacao, anteriores: [Condicao], inicial: Bool) -> ResultadoDaComparacao {
        var resultado = ResultadoDaComparacao(condicoes: [], pendentes: fatos.pendentes,
                                              desfecho: fatos.desfecho, detalhes: fatos.detalhes)
        var mapa = Dictionary(anteriores.map { ($0.chave, $0) }, uniquingKeysWith: { a, _ in a })
        for var antiga in anteriores where antiga.estado == .aberta && fatos.ativas[antiga.chave] == nil {
            antiga.estado = .resolvida
            mapa[antiga.chave] = antiga
            resultado.resolveu.append(antiga.chave)
        }
        for chave in fatos.ativas.keys.sorted(by: { $0.valor < $1.valor }) {
            guard let tipo = fatos.ativas[chave] else { continue }
            if let antiga = mapa[chave], antiga.estado == .aberta || tipo == .novidade {
                mapa[chave]?.revisaoObservada = fatos.revisao
                continue
            }
            let nova = Condicao(chave: chave, tipo: tipo, estado: .aberta,
                               ocorrencia: (mapa[chave]?.ocorrencia ?? 0) + 1, revisaoObservada: fatos.revisao)
            mapa[chave] = nova
            if !inicial { resultado.abriu.append(nova) }
            if fatos.pontuais.contains(chave) { mapa[chave]?.estado = .resolvida }
        }
        resultado.condicoes = mapa.values.sorted { $0.chave.valor < $1.chave.valor }
        return resultado
    }
}
