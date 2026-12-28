import Aplicacao
import Dominio
import Foundation

/// Pesquisa na internet com a sua assinatura do ChatGPT. Só a consulta sai do Mac.
public struct BuscaCodex: BuscaNaWeb {
    private let motor: MotorCodex
    private let pasta: URL
    private let comTeto: Bool

    /// `pasta` fica vazia: a sessão pede uma, mas não lê nem grava nela. Com `comTeto`, para no `usoMaximoDoPlano`, e quem
    /// chamou recebe `ErroDoMotor.limiteDoPlano`: é para o que o app pesquisa sozinho.
    public init(motor: MotorCodex, pasta: URL, comTeto: Bool = false) {
        self.motor = motor
        self.pasta = pasta
        self.comTeto = comTeto
    }

    public func buscar(_ consulta: String) async throws -> AchadosNaWeb {
        // O macOS limpa a pasta temporária de tempos em tempos.
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        do {
            return try await motor.pesquisar(consulta, pasta: pasta, comTeto: comTeto)
        } catch ErroDoMotor.limiteDoPlano(let ate) where !comTeto {
            throw FalhaNaWeb("O limite do ChatGPT acabou" + (ate.map { " e renova \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "") + ". Dá para abrir uma página pelo endereço.")
        }
    }
}
