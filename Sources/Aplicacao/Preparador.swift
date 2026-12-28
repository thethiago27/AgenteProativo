import Dominio
import Foundation
import Synchronization

/// Abre uma sessão do Claude que só prepara e devolve o que ela achou. Serve às rotinas e à iniciativa, uma por vez.
public struct Preparador: Sendable {
    private let motor: any MotorDeConversa
    private let consultas: Consultas
    private let navegador: Navegador?
    private let porteiro: Porteiro
    private let caderno: Caderno?
    private let personalidade: Personalidade?
    private let pasta: URL
    private let prazo: Duration

    /// `motor` é só dele, com o teto do plano: quem pede é o relógio, e não você. `pasta` é uma pasta vazia.
    public init(
        motor: any MotorDeConversa, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, caderno: Caderno? = nil,
        personalidade: Personalidade? = nil, pasta: URL, prazo: Duration = .seconds(600)
    ) {
        self.motor = motor
        self.consultas = consultas
        self.navegador = navegador
        self.porteiro = porteiro
        self.caderno = caderno
        self.personalidade = personalidade
        self.pasta = pasta
        self.prazo = prazo
    }

    /// `instrucoes` recebe a memória, a alma e se dá para pesquisar, como em `Instrucoes.daRotina`.
    ///
    /// Lança `ErroDoMotor.limiteDoPlano` ou `PesquisaSemCota` quando é melhor tentar depois.
    func rodar(
        _ ajustes: Preparo.Ajustes, _ pedido: String, instrucoes: @Sendable (_ perfil: String?, _ alma: String?, _ pesquisa: Bool?) -> String
    ) async throws -> Desfecho {
        var ajustes = ajustes
        if let memoria = try? await caderno?.atual() { ajustes.vestigios.guardar(memoria) }
        let preparo = Preparo(ajustes, consultas: consultas, navegador: navegador, porteiro: porteiro, pasta: pasta)
        let instrucoes = instrucoes(await caderno?.texto(para: .assistente), await personalidade?.texto(), navegador?.pesquisa)
        var falha: (any Error)?
        do { try await conversar(pedido, instrucoes, preparo) } catch { falha = error }
        // Entre uma sessão e outra podem passar dias: o processo não fica aberto.
        await motor.encerrar()

        let desfecho: Desfecho?
        do { desfecho = try await preparo.fechar() } catch { desfecho = nil; falha = falha ?? error }
        // O app está fechando: ela roda de novo quando ele voltar.
        if Task.isCancelled || falha is CancellationError { throw CancellationError() }
        // Um aviso pronto vale, mesmo que a sessão tenha caído depois dele.
        if case .aviso = desfecho { return desfecho! }
        if falha is PrazoEsgotado { throw ErroDoMotor.falhou("Demorou demais, e eu parei.") }
        if falha is SessaoPerdida { throw ErroDoMotor.falhou("O Claude caiu no meio.") }
        if let falha { throw falha }
        guard let desfecho else { throw ErroDoMotor.falhou("O Claude terminou sem dizer se há algo novo.") }
        return desfecho
    }

    private func conversar(_ mensagem: String, _ instrucoes: String, _ preparo: Preparo) async throws {
        // Sem alcance: nem arquivos nem Terminal. O que pedir permissão é recusado.
        let sessao = try await noPrazo { [motor, pasta] in
            try await motor.abrir(instrucoes: instrucoes, pasta: pasta, ferramentas: preparo, alcance: nil)
        }
        try Task.checkCancellation()
        try await noPrazo { [motor] in try await motor.dizer(mensagem, em: sessao) { _ in } }
    }

    /// Passou do prazo ou o app está fechando: o processo é só desta sessão, então cai na hora, em vez de segurar as outras.
    private func noPrazo<T: Sendable>(_ operacao: @escaping @Sendable () async throws -> T) async throws -> T {
        try await comPrazo(prazo) { [motor] in
            let queda = Mutex<Task<Void, Never>?>(nil)
            let resultado: Result<T, any Error> = await withTaskCancellationHandler {
                do { return .success(try await operacao()) } catch { return .failure(error) }
            } onCancel: {
                queda.withLock { $0 = Task { await motor.encerrar() } }
            }
            // Atrasada, ela derrubaria o processo da próxima sessão.
            await queda.withLock { $0 }?.value
            return try resultado.get()
        }
    }
}
