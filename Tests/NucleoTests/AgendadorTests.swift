import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct AgendadorTests {
    private let relogio = Relogio()
    private let arquivo = RotinasFalsas()
    private let avisos = Caixa<[String]>([])
    private let podeAvisar = Caixa(true)

    init() { relogio.instante.withLock { $0 = segundaAs13 } }

    private func agendador(_ limites: LimitesDasRotinas = LimitesDasRotinas()) -> Agendador {
        Agendador(arquivo: arquivo, limites: limites, notificar: { [avisos, podeAvisar] titulo, texto in
            guard podeAvisar.valor.withLock({ $0 }) else { return false }
            avisos.valor.withLock { $0.append("\(titulo): \(texto)") }
            return true
        }, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
    }

    private var recebidos: [String] { avisos.valor.withLock { $0 } }
    private func horas(_ quantas: Double) { relogio.avancar(quantas * 3_600) }

    @Test func oLembreteAvisaNaHoraUmaVezESome() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina("0 9 29 12 *", umaVez: true))
        #expect(await agendador.rodar() == segundaAs13.addingTimeInterval(60))
        horas(20)
        relogio.avancar(-30)
        // Faltam 30 segundos: volta na hora certa, e não na próxima conferida.
        #expect(await agendador.rodar() == segundaAs13.addingTimeInterval(20 * 3_600))
        #expect(recebidos.isEmpty)
        relogio.avancar(30)
        await agendador.rodar()
        await agendador.rodar()
        #expect(recebidos == ["Pagar o boleto: O da luz"])
        #expect(arquivo.rotinas.isEmpty)
    }

    @Test func variasPerdidasViramUmaSoComAHoraEmQueEra() async throws {
        try await agendador().criar(rotina())
        horas(3 * 24)
        // Quem abre depois lê do disco.
        let depois = agendador()
        await depois.rodar()
        await depois.rodar()
        #expect(recebidos == ["Pagar o boleto: O da luz\nEra para terça-feira, 29 de dezembro às 9h."])
        #expect(arquivo.rotinas.first?.ultimaExecucao == relogio.agora && arquivo.rotinas.first?.ultimoAviso == recebidos.first?.replacing("Pagar o boleto: ", with: ""))
        // A seguinte é a do próximo dia, no horário.
        horas(20)
        await depois.rodar()
        #expect(recebidos.last == "Pagar o boleto: O da luz")
    }

    @Test func semNotificacaoOLembreteFicaNaListaComOMotivo() async throws {
        podeAvisar.valor.withLock { $0 = false }
        let agendador = agendador()
        try await agendador.criar(rotina("0 9 29 12 *", umaVez: true))
        horas(21)
        await agendador.rodar()
        let parada = try #require(arquivo.rotinas.first)
        #expect(parada.encerrada && parada.falha?.contains("notificações do app estão desligadas") == true)
        // Uma data nova faz valer de novo.
        podeAvisar.valor.withLock { $0 = true }
        try await agendador.editar(parada.id, titulo: "Boleto", objetivo: "", cron: ExpressaoCron("0 9 30 12 *"), fim: nil)
        horas(24)
        await agendador.rodar()
        #expect(recebidos.count == 1 && arquivo.rotinas.isEmpty)
    }

    @Test func expiraAvisaUmaVezERenovarFazVoltar() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        try await agendador.criar(rotina(titulo: "Com fim", fim: segundaAs13.addingTimeInterval(2 * 86_400)))
        try await agendador.criar(rotina(titulo: "Pausada"))
        try await agendador.pausar(arquivo.rotinas[2].id)
        horas(40 * 24)
        await agendador.rodar()
        await agendador.rodar()
        // A última perdida ainda roda. Só a que acabaria sem você saber avisa que expirou.
        #expect(recebidos.map { $0.prefix(17) } == ["Pagar o boleto: O", "A rotina \"Pagar o", "Com fim: O da luz"])
        #expect(arquivo.rotinas.allSatisfy { $0.encerrada })

        try await agendador.renovar(arquivo.rotinas[0].id)
        horas(20)
        await agendador.rodar()
        #expect(recebidos.last == "Pagar o boleto: O da luz" && recebidos.count == 4)
    }

    @Test func pausadaNaoRodaERetomadaSegueDoProximoHorario() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        let id = arquivo.rotinas[0].id
        try await agendador.pausar(id)
        horas(48)
        await agendador.rodar()
        try await agendador.retomar(id)
        await agendador.rodar()
        #expect(recebidos.isEmpty)
        horas(20)
        await agendador.rodar()
        #expect(recebidos.count == 1)
    }

    @Test func oMaximoDeAtivasValeAoCriarEAoRetomar() async throws {
        let agendador = agendador(LimitesDasRotinas(ativas: 2))
        for titulo in ["a", "b"] { try await agendador.criar(rotina(titulo: titulo)) }
        await #expect(throws: Rotina.Invalida.self) { try await agendador.criar(rotina(titulo: "c")) }
        try await agendador.pausar(arquivo.rotinas[0].id)
        try await agendador.criar(rotina(titulo: "c"))
        await #expect(throws: Rotina.Invalida.self) { try await agendador.retomar(arquivo.rotinas[0].id) }
        #expect(arquivo.rotinas.map(\.pausada) == [true, false, false])
        // Mexer numa que já está ativa continua valendo.
        try await agendador.editar(arquivo.rotinas[1].id, titulo: "b2", objetivo: "", cron: ExpressaoCron("0 10 * * *"), fim: nil)
        #expect(arquivo.rotinas[1].titulo == "b2")
    }

    @Test func umaEdicaoInvalidaNaoMudaNada() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        let antes = arquivo.rotinas
        await #expect(throws: Rotina.Invalida.self) { try await agendador.editar(antes[0].id, titulo: "x", objetivo: "", cron: ExpressaoCron("* * * * *"), fim: nil) }
        #expect(arquivo.rotinas == antes)
        #expect(try await agendador.ler() == antes)
    }

    @Test func semLerOArquivoNadaEGravadoPorCima() async throws {
        try await agendador().criar(rotina())
        let guardadas = arquivo.rotinas
        arquivo.quebrado.withLock { $0 = true }
        let outro = agendador()
        await outro.rodar()
        await #expect(throws: (any Error).self) { try await outro.criar(rotina(titulo: "nova")) }
        arquivo.quebrado.withLock { $0 = false }
        #expect(arquivo.rotinas == guardadas)
        // Voltou a dar para ler: segue sem reabrir o app.
        try await outro.criar(rotina(titulo: "nova"))
        #expect(arquivo.rotinas.count == 2)
    }

    @Test func comODiscoCheioOLembreteAvisaUmaVezSo() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        arquivo.quebrado.withLock { $0 = true }
        horas(20)
        await agendador.rodar()
        await agendador.rodar()
        #expect(recebidos.count == 1)
    }

    @Test func apagarNoMeioNaoRessuscita() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        let id = arquivo.rotinas[0].id
        #expect(try await agendador.apagar(id))
        #expect(try await !agendador.apagar(id))
        horas(24)
        await agendador.rodar()
        #expect(recebidos.isEmpty && arquivo.rotinas.isEmpty)
    }
}
