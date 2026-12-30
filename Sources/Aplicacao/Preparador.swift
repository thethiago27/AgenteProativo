import Dominio
import Foundation
import Synchronization

/// Abre uma sessão do Claude que só prepara e devolve o que ela achou. Serve às rotinas, à iniciativa e ao Feed, uma por vez.
public struct Preparador: Sendable {
    private let motor: any MotorDeConversa
    private let consultas: Consultas
    private let navegador: Navegador?
    private let porteiro: Porteiro
    private let caderno: Caderno?
    private let personalidade: Personalidade?
    private let pasta: URL
    private let prazo: Duration
    /// Dá as Ferramentas de investigação às sessões que rodam sozinhas. A Curadoria e a análise ficam sem elas.
    private let investigador: Investigador?

    /// `motor` é só dele, com o teto do plano: quem pede é o relógio, e não você. `pasta` é uma pasta vazia.
    public init(
        motor: any MotorDeConversa, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, caderno: Caderno? = nil,
        personalidade: Personalidade? = nil, pasta: URL, prazo: Duration = .seconds(600), investigador: Investigador? = nil
    ) {
        self.investigador = investigador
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
        if let investigador {
            ajustes.investigar = { pedido, alcance in try await investigador.responder(pedido, alcance: alcance) }
        }
        let preparo = Preparo(ajustes, consultas: consultas, navegador: navegador, porteiro: porteiro, pasta: pasta)
        var instrucoes = instrucoes(await caderno?.texto(para: .assistente), await personalidade?.texto(), navegador?.pesquisa)
        if investigador != nil { instrucoes += Instrucoes.blocoDaInvestigacao }
        var falha = await conversar(pedido, instrucoes, preparo)

        let desfecho: Desfecho?
        do { desfecho = try await preparo.fechar() } catch { desfecho = nil; falha = falha ?? error }
        // O app está fechando: ela roda de novo quando ele voltar.
        if Task.isCancelled || falha is CancellationError { throw CancellationError() }
        // Um aviso pronto vale, mesmo que a sessão tenha caído depois dele.
        if case .aviso = desfecho { return desfecho! }
        if let falha { throw Self.legivel(falha) }
        guard let desfecho else { throw ErroDoMotor.falhou("O Claude terminou sem dizer se há algo novo.") }
        return desfecho
    }

    /// Dá para pesquisar na internet? Sem isto, o Feed não roda.
    var pesquisa: Bool { navegador?.pesquisa == true }

    /// Uma Curadoria do Feed. O que ela aceitou vale mesmo que a sessão tenha caído depois: a falha vai junto, para quem chama
    /// decidir. Só lança `CancellationError`, quando o app está fechando: aí nada do que ela achou vale.
    func curar(
        _ contexto: TriagemDoFeed.Contexto, _ pedido: String, agora: @escaping @Sendable () -> Date,
        anotador: (any Anotador)? = nil,
        instrucoes: @Sendable (_ perfil: String?, _ alma: String?, _ pesquisa: Bool?) -> String
    ) async throws -> Curadoria.Colheita {
        var vestigios = Vestigios()
        if let memoria = try? await caderno?.atual() { vestigios.guardar(memoria) }
        let curadoria = Curadoria(
            contexto, consultas: consultas, navegador: navegador, porteiro: porteiro, pasta: pasta,
            vestigios: vestigios, agora: agora, anotador: anotador
        )
        let instrucoes = instrucoes(await caderno?.texto(para: .assistente), await personalidade?.texto(), navegador?.pesquisa)
        let falha = await conversar(pedido, instrucoes, curadoria)
        var colheita = await curadoria.fechar()
        if Task.isCancelled || falha is CancellationError { throw CancellationError() }
        // A cota da pesquisa explica melhor do que a sessão que caiu por causa dela.
        colheita.falha = colheita.falha ?? falha.map(Self.legivel)
        if colheita.itens.isEmpty, colheita.motivo == nil, colheita.falha == nil {
            colheita.falha = ErroDoMotor.falhou("O Claude terminou sem entregar itens nem dizer por quê.")
        }
        return colheita
    }

    /// Uma Visita ao Espaço. O que ela fez vale mesmo que a sessão tenha caído depois. Só lança `CancellationError`, quando o app está
    /// fechando: aí o Mundo fica como estava.
    func visitar(
        _ mundo: Mundo, sinais: [String: SinalDaCasa], _ pedido: String, agora: @escaping @Sendable () -> Date, anotador: (any Anotador)? = nil
    ) async throws -> Visita.Colheita {
        let visita = Visita(mundo, sinais: sinais, consultas: consultas, agora: agora, anotador: anotador)
        let instrucoes = Instrucoes.daVisita(perfil: await caderno?.texto(para: .assistente), alma: await personalidade?.texto())
        let falha = await conversar(pedido, instrucoes, visita)
        var colheita = await visita.fechar()
        if Task.isCancelled || falha is CancellationError { throw CancellationError() }
        colheita.falha = falha.map(Self.legivel)
        return colheita
    }

    /// Sessão somente de leitura, sem ferramentas de escrita, devolvendo o texto gerado e o uso de contexto informado pelo Motor.
    /// `prazo` vale para a sessão inteira. Nulo usa o de sempre.
    public func analisar(
        instrucoes: String, pedido: String, ferramentas: any FerramentasDoChat = FerramentasSomenteLeitura(),
        prazo: Duration? = nil
    ) async throws -> (texto: String, consumo: Int?) {
        let fim = prazo.map { ContinuousClock.now + $0 }
        func restante() -> Duration? { fim.map { max(.zero, ContinuousClock.now.duration(to: $0)) } }
        let buffer = Mutex<String>("")
        var consumo: Int?
        var falha: (any Error)?
        do {
            let sessao = try await noPrazo(restante()) { [motor, pasta] in
                try await motor.abrir(instrucoes: instrucoes, pasta: pasta, ferramentas: ferramentas, alcance: nil)
            }
            try Task.checkCancellation()
            try await noPrazo(restante()) { [motor] in
                try await motor.dizer(pedido, em: sessao) { novidade in
                    if case let .texto(pedaco) = novidade {
                        buffer.withLock { $0 += pedaco }
                    }
                }
            }
            consumo = await motor.contexto(sessao)?.usados
        } catch {
            falha = error
        }
        await motor.encerrar()
        if Task.isCancelled || falha is CancellationError { throw CancellationError() }
        if let falha { throw Self.legivel(falha) }
        let texto = buffer.withLock { $0 }.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty else { throw ErroDoMotor.falhou("O Claude terminou a análise sem texto.") }
        return (texto, consumo)
    }

    public struct FerramentasSomenteLeitura: FerramentasDoChat {
        public let capacidades: Set<CapacidadeDoChat> = []
        public init() {}
        public func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
            throw FerramentaIndisponivel()
        }
        public func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String {
            throw FerramentaIndisponivel()
        }
        public func verAgente() async throws -> String {
            throw FerramentaIndisponivel()
        }
    }

    private static func legivel(_ falha: any Error) -> any Error {
        switch falha {
        case is PrazoEsgotado: ErroDoMotor.falhou("Demorou demais, e eu parei.")
        case is SessaoPerdida: ErroDoMotor.falhou("O Claude caiu no meio.")
        default: falha
        }
    }

    /// Devolve por que a sessão não terminou bem.
    private func conversar(_ mensagem: String, _ instrucoes: String, _ ferramentas: any FerramentasDoChat) async -> (any Error)? {
        var falha: (any Error)?
        do {
            // Sem alcance: nem arquivos nem Terminal. O que pedir permissão é recusado.
            let sessao = try await noPrazo { [motor, pasta] in
                try await motor.abrir(instrucoes: instrucoes, pasta: pasta, ferramentas: ferramentas, alcance: nil)
            }
            try Task.checkCancellation()
            try await noPrazo { [motor] in try await motor.dizer(mensagem, em: sessao) { _ in } }
        } catch { falha = error }
        // Entre uma sessão e outra podem passar dias: o processo não fica aberto.
        await motor.encerrar()
        return falha
    }

    /// Passou do prazo ou o app está fechando: o processo é só desta sessão, então cai na hora, em vez de segurar as outras.
    private func noPrazo<T: Sendable>(_ limite: Duration? = nil, _ operacao: @escaping @Sendable () async throws -> T) async throws -> T {
        try await comPrazo(limite ?? prazo) { [motor] in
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
