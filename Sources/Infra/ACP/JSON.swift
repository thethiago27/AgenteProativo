import Foundation

/// JSON sem esquema. O ACP evolui rápido, então só lemos os campos de que precisamos.
public enum JSON: Hashable, Sendable {
    case nulo
    case logico(Bool)
    case numero(Double)
    case texto(String)
    case lista([JSON])
    case objeto([String: JSON])

    subscript(chave: String) -> JSON {
        if case .objeto(let campos) = self { campos[chave] ?? .nulo } else { .nulo }
    }

    var comoTexto: String? { if case .texto(let valor) = self { valor } else { nil } }
    var comoNumero: Double? { if case .numero(let valor) = self { valor } else { nil } }
    /// O número mais perto dentro da faixa. O modelo pode mandar qualquer um, e converter um absurdo encerraria o app.
    func comoInteiro(em faixa: ClosedRange<Int>) -> Int? {
        guard let numero = comoNumero, !numero.isNaN else { return nil }
        if numero <= Double(faixa.lowerBound) { return faixa.lowerBound }
        return numero >= Double(faixa.upperBound) ? faixa.upperBound : Int(numero)
    }
    var comoLogico: Bool? { if case .logico(let valor) = self { valor } else { nil } }
    var comoLista: [JSON] { if case .lista(let valor) = self { valor } else { [] } }
}

extension JSON: Codable {
    public init(from decoder: any Decoder) throws {
        let caixa = try decoder.singleValueContainer()
        if caixa.decodeNil() {
            self = .nulo
        } else if let valor = try? caixa.decode(Bool.self) {
            self = .logico(valor)
        } else if let valor = try? caixa.decode(Double.self) {
            self = .numero(valor)
        } else if let valor = try? caixa.decode(String.self) {
            self = .texto(valor)
        } else if let valor = try? caixa.decode([JSON].self) {
            self = .lista(valor)
        } else {
            self = .objeto(try caixa.decode([String: JSON].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var caixa = encoder.singleValueContainer()
        switch self {
        case .nulo: try caixa.encodeNil()
        case .logico(let valor): try caixa.encode(valor)
        case .numero(let valor):
            if let inteiro = Int(exactly: valor) { try caixa.encode(inteiro) } else { try caixa.encode(valor) }
        case .texto(let valor): try caixa.encode(valor)
        case .lista(let valor): try caixa.encode(valor)
        case .objeto(let valor): try caixa.encode(valor)
        }
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral valor: String) { self = .texto(valor) }
    public init(booleanLiteral valor: Bool) { self = .logico(valor) }
    public init(integerLiteral valor: Int) { self = .numero(Double(valor)) }
    public init(arrayLiteral itens: JSON...) { self = .lista(itens) }
    public init(dictionaryLiteral campos: (String, JSON)...) {
        self = .objeto(Dictionary(campos, uniquingKeysWith: { $1 }))
    }
}
