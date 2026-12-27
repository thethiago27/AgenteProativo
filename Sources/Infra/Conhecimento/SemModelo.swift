import Aplicacao

/// Enquanto o modelo não está instalado, o índice guarda só o texto e a busca é por palavras.
public struct SemModelo: Codificador {
    public let nome = "sem-modelo"
    public init() {}
    public func codificar(_ texto: String) async throws -> [Float] { [] }
}
