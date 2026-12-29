import Foundation

/// Repositório no formato `dono/nome`.
public struct Repositorio: Hashable, Sendable, CustomStringConvertible {
    public let dono: String
    public let nome: String

    public init?(_ texto: String) {
        let partes = texto.split(separator: "/", omittingEmptySubsequences: false)
        guard partes.count == 2, partes.allSatisfy(Self.valido) else { return nil }
        dono = String(partes[0])
        nome = String(partes[1])
    }

    public var description: String { "\(dono)/\(nome)" }

    private static func valido(_ parte: Substring) -> Bool {
        !parte.isEmpty && parte != "." && parte != ".." && parte.allSatisfy {
            $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0))
        }
    }
}

extension Repositorio: Codable {
    public init(from decoder: any Decoder) throws {
        let caixa = try decoder.singleValueContainer()
        let texto = try caixa.decode(String.self)
        guard let repositorio = Repositorio(texto) else {
            throw DecodingError.dataCorruptedError(in: caixa, debugDescription: "Use dono/nome, recebi \(texto)")
        }
        self = repositorio
    }

    public func encode(to encoder: any Encoder) throws {
        var caixa = encoder.singleValueContainer()
        try caixa.encode(description)
    }
}

public enum TipoDeEvento: String, Codable, Sendable {
    case ciFalhou, issue, dependenciaVulneravel
    /// Algo que você pediu no app.
    case pedido
}

/// Algo que aconteceu no mundo e pode merecer uma ação do agente.
public struct Evento: Codable, Hashable, Identifiable, Sendable {
    /// Prefixo dos branches que o agente cria.
    public static let prefixoDeBranch = "agente/"

    /// Identifica esta ocorrência. Um evento já visto nunca é processado de novo.
    public let id: String
    /// Agrupa ocorrências do mesmo problema, para limitar tentativas.
    public let assunto: String
    public let repositorio: Repositorio
    public let tipo: TipoDeEvento
    public let titulo: String
    public let detalhe: String
    /// Vazio num pedido seu.
    public let url: String
    /// Preenchido quando o problema está num branch do próprio agente.
    public let branchDoAgente: String?
    /// Falso quando o texto veio de alguém sem acesso ao repositório.
    public let autorConfiavel: Bool
    /// Quando verdadeiro (Etapas de Plano), o PR só pode ser aberto em rascunho — sem fallback publicado (Req 20.14, 20.15).
    public let exigirRascunho: Bool?
    /// Marca da Etapa gravada no corpo do PR fora do resumo gerado (Req 20.5, 20.6, 20.16).
    public let marcaDaEtapa: String?
    /// Commit base/origem registrado para a Etapa (Req 19.9).
    public let commitDeOrigem: String?
    /// Branches das etapas de que esta depende, ainda fora do branch principal. A tarefa começa com o trabalho delas.
    public let branchesDeOrigem: [String]?

    public init(
        id: String, assunto: String, repositorio: Repositorio, tipo: TipoDeEvento, titulo: String,
        detalhe: String, url: String, branchDoAgente: String? = nil, autorConfiavel: Bool,
        exigirRascunho: Bool? = nil, marcaDaEtapa: String? = nil, commitDeOrigem: String? = nil,
        branchesDeOrigem: [String]? = nil
    ) {
        self.id = id
        self.assunto = assunto
        self.repositorio = repositorio
        self.tipo = tipo
        self.titulo = titulo
        self.detalhe = detalhe
        self.url = url
        self.branchDoAgente = branchDoAgente
        self.autorConfiavel = autorConfiavel
        self.exigirRascunho = exigirRascunho
        self.marcaDaEtapa = marcaDaEtapa
        self.commitDeOrigem = commitDeOrigem
        self.branchesDeOrigem = branchesDeOrigem
    }
}

public enum Decisao: String, Codable, Sendable {
    case ignorar, avisar, agir
}

public struct Triagem: Hashable, Sendable {
    public let motivo: String
    public let decisao: Decisao

    public init(motivo: String, decisao: Decisao) {
        self.motivo = motivo
        self.decisao = decisao
    }
}
