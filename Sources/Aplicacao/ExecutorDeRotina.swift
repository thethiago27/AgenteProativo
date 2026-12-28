import Dominio
import Foundation
import Synchronization

/// Roda um alerta ou uma pesquisa: abre uma sessão do Claude que só prepara e devolve o que ela achou. Uma por vez.
public struct ExecutorDeRotina: Sendable {
    private let motor: any MotorDeConversa
    private let consultas: Consultas
    private let navegador: Navegador?
    private let porteiro: Porteiro
    private let caderno: Caderno?
    private let pasta: URL
    private let prazo: Duration
    private let agora: @Sendable () -> Date

    /// `motor` é só dele, com o teto do plano: quem pede é o relógio, e não você. `pasta` é uma pasta vazia.
    public init(
        motor: any MotorDeConversa, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, caderno: Caderno? = nil, pasta: URL,
        prazo: Duration = .seconds(600), agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.motor = motor
        self.consultas = consultas
        self.navegador = navegador
        self.porteiro = porteiro
        self.caderno = caderno
        self.pasta = pasta
        self.prazo = prazo
        self.agora = agora
    }

    /// Lança `ErroDoMotor.limiteDoPlano` ou `PesquisaSemCota` quando é melhor tentar depois.
    public func rodar(_ rotina: Rotina) async throws -> Desfecho {
        var vestigios = Vestigios()
        if let perfil = try? await caderno?.atual() { vestigios.guardar(perfil) }
        // O texto dela e o último aviso vão para o Claude desde o começo.
        if rotina.leuPessoal == true { for texto in [rotina.titulo, rotina.objetivo, rotina.ultimoAviso ?? ""] { vestigios.guardar(texto) } }
        let preparo = Preparo(
            Preparo.Ajustes(
                titulo: rotina.titulo, intencao: [rotina.pedido], ultimoAviso: rotina.umaVez ? nil : rotina.ultimoAviso, temQueAvisar: rotina.umaVez,
                leuPessoal: rotina.leuPessoal == true, vestigios: vestigios
            ),
            consultas: consultas, navegador: navegador, porteiro: porteiro, pasta: pasta
        )
        let instrucoes = Instrucoes.daRotina(perfil: await caderno?.texto(para: .assistente), pesquisa: navegador?.pesquisa)
        var falha: (any Error)?
        do { try await conversar(Instrucoes.pedido(da: rotina, em: agora()), instrucoes, preparo) } catch { falha = error }
        // Entre uma execução e outra podem passar dias: o processo não fica aberto.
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

    /// Passou do prazo ou o app está fechando: o processo é só desta execução, então cai na hora, em vez de segurar as outras.
    private func noPrazo<T: Sendable>(_ operacao: @escaping @Sendable () async throws -> T) async throws -> T {
        try await comPrazo(prazo) { [motor] in
            let queda = Mutex<Task<Void, Never>?>(nil)
            let resultado: Result<T, any Error> = await withTaskCancellationHandler {
                do { return .success(try await operacao()) } catch { return .failure(error) }
            } onCancel: {
                queda.withLock { $0 = Task { await motor.encerrar() } }
            }
            // Atrasada, ela derrubaria o processo da próxima rotina.
            await queda.withLock { $0 }?.value
            return try resultado.get()
        }
    }
}
