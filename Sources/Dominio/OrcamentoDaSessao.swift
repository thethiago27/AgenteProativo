import Foundation

public struct OrcamentoDaSessao: Hashable, Sendable {
    public let teto: Int

    public init(teto: Int) {
        self.teto = teto
    }

    /// Um token a cada 3 caracteres, para cima. Nunca negativo.
    public static func estimar(caracteres: Int) -> Int {
        guard caracteres > 0 else { return 0 }
        return (caracteres - 1) / 3 + 1
    }

    /// Req 7.4 a 7.6: só depois de uma resposta, no Teto e com crescimento de ao menos um quarto dele.
    public func trocar(respostas: Int, atual: Int, inicial: Int) -> Bool {
        respostas > 0 && atual >= teto && atual - inicial >= teto / 4
    }
}
