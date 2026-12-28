import Foundation

/// O que o Atendente entregou ao Claude numa conversa: e-mails, agenda, páginas, resultados de busca e trechos do índice.
public struct Leitura: Hashable, Identifiable, Sendable {
    public let id: UUID
    /// De onde veio, para dizer "Isso veio de …" no tópico que ela originar: "e-mail", "agenda", "página exemplo.com".
    public let fonte: String
    public let texto: String
    public let quando: Date

    public init(id: UUID = UUID(), fonte: String, texto: String, quando: Date) {
        self.id = id
        self.fonte = fonte
        self.texto = texto
        self.quando = quando
    }
}

/// As Leituras de uma conversa, só na memória, até 30.000 caracteres. As mais antigas saem primeiro.
public struct BufferDeLeituras: Hashable, Sendable {
    public static let maximo = 30_000

    public private(set) var itens: [Leitura] = []

    public init() {}

    public var totalDeCaracteres: Int { itens.reduce(0) { $0 + $1.texto.count } }

    public var estaVazio: Bool { itens.isEmpty }

    /// Uma Leitura maior que o teto entra só com o começo dela.
    public mutating func adicionar(_ leitura: Leitura, limite: Int = Self.maximo) {
        let cabe = leitura.texto.count <= limite ? leitura : Leitura(id: leitura.id, fonte: leitura.fonte, texto: String(leitura.texto.prefix(limite)), quando: leitura.quando)
        itens.append(cabe)
        while totalDeCaracteres > limite, !itens.isEmpty { itens.removeFirst() }
    }

    /// Só as que a Passada usou. As que chegaram durante ela ficam.
    public mutating func descartar(_ usadas: [Leitura]) {
        let ids = Set(usadas.map(\.id))
        itens.removeAll { ids.contains($0.id) }
    }
}
