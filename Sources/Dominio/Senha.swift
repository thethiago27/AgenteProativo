import Foundation

/// Carrega uma senha sem deixá-la escapar por interpolação, `print`, erro ou `Mirror`.
public struct Senha: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let valor: String

    public init(_ texto: String) { self.valor = texto }

    public var description: String { "••••" }
    public var debugDescription: String { "••••" }
    public var customMirror: Mirror { Mirror(self, children: []) }

    /// O único jeito de ler o texto. Quem chama é o adaptador do Chrome, no momento de escrever no campo.
    public func usar<T>(_ corpo: (String) throws -> T) rethrows -> T {
        try corpo(valor)
    }
}
