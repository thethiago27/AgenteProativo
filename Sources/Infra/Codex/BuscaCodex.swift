import Aplicacao
import Dominio
import Foundation

/// Pesquisa na internet com a sua assinatura do ChatGPT. Só a consulta sai do Mac.
public struct BuscaCodex: BuscaNaWeb {
    private let motor: MotorCodex
    private let pasta: URL

    /// `pasta` fica vazia: a sessão pede uma, mas não lê nem grava nela.
    public init(motor: MotorCodex, pasta: URL) {
        self.motor = motor
        self.pasta = pasta
    }

    public func buscar(_ consulta: String) async throws -> AchadosNaWeb {
        // O macOS limpa a pasta temporária de tempos em tempos.
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        do {
            return try await motor.pesquisar(consulta, pasta: pasta)
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            throw FalhaNaWeb("O limite do ChatGPT acabou" + (ate.map { " e renova \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") + ". Dá para abrir uma página pelo endereço.")
        }
    }
}
