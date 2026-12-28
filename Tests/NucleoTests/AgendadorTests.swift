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

    // MARK: Alertas e pesquisas

    /// O papel do executor e da entrega: anota o que rodou e o que saiu.
    private final class Trabalho: Sendable {
        let rodadas = Mutex<[String]>([])
        let entregues = Mutex<[String]>([])
        let resposta: Mutex<@Sendable (Rotina) async throws -> Desfecho>
        let notifica = Mutex(true)
        init(_ resposta: @escaping @Sendable (Rotina) async throws -> Desfecho = { _ in .aviso(Aviso(titulo: "Saiu", mensagem: "Veja [1].")) }) {
            self.resposta = Mutex(resposta)
        }
        func responder(_ nova: @escaping @Sendable (Rotina) async throws -> Desfecho) { resposta.withLock { $0 = nova } }
        var total: Int { rodadas.withLock { $0.count } }
        var saiu: [String] { entregues.withLock { $0 } }

        @discardableResult func fazer(_ agendador: Agendador) async -> Date {
            await agendador.trabalhar { rotina in
                self.rodadas.withLock { $0.append(rotina.titulo) }
                return try await self.resposta.withLock { $0 }(rotina)
            } entregar: { aviso, rotina in
                self.entregues.withLock { $0.append("\(rotina.titulo): \(aviso.titulo)") }
                return self.notifica.withLock { $0 }
            }
        }
    }

    @Test func cadaCicloSoRodaOQueEDele() async throws {
        let agendador = agendador()
        try await agendador.criar(rotina())
        try await agendador.criar(alerta())
        let trabalho = Trabalho()
        // Faltam 5 horas para o alerta, então ele volta na próxima conferida.
        #expect(await trabalho.fazer(agendador) == segundaAs13.addingTimeInterval(60))
        horas(20)
        await agendador.rodar()
        #expect(recebidos.count == 1 && trabalho.total == 0)
        await trabalho.fazer(agendador)
        await trabalho.fazer(agendador)
        #expect(recebidos.count == 1 && trabalho.saiu == ["Swift 7: Saiu"] && trabalho.total == 1)
        let depois = try #require(arquivo.rotinas.last)
        // O número da fonte muda de uma vez para outra, então não fica no que se compara.
        #expect(depois.ultimoAviso == "Saiu\nVeja ." && depois.falha == nil && depois.ultimaExecucao == relogio.agora && depois.ativa)
        horas(9)
        await trabalho.fazer(agendador)
        #expect(trabalho.total == 2)
    }

    @Test func nadaNovoNaoAvisaEGuardaOMotivo() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta())
        let trabalho = Trabalho { _ in .nada(motivo: "Ainda na beta.") }
        horas(6)
        await trabalho.fazer(agendador)
        #expect(trabalho.total == 1 && trabalho.saiu.isEmpty && recebidos.isEmpty)
        #expect(arquivo.rotinas[0].ultimoMotivo == "Ainda na beta." && arquivo.rotinas[0].ultimoAviso == nil && arquivo.rotinas[0].falha == nil)
    }

    @Test func oTetoDoDiaValeParaTodasEContinuaAoReabrir() async throws {
        let limites = LimitesDasRotinas(execucoesPorDia: 2)
        for titulo in ["a", "b", "c"] { try await agendador(limites).criar(alerta(titulo: titulo)) }
        horas(5)
        let trabalho = Trabalho { _ in .nada(motivo: "nada") }
        let agendador = agendador(limites)
        await trabalho.fazer(agendador)
        #expect(trabalho.rodadas.withLock { $0 } == ["a", "b"])
        #expect(arquivo.rotinas[2].falha == "As rotinas já rodaram 2 vezes em 24 horas, que é o máximo. Ela roda amanhã às 18h.")

        // Quem reabre lê do disco quantas já foram, e apagar uma não abre vaga nesta.
        try await agendador.apagar(arquivo.rotinas[0].id)
        horas(23)
        await trabalho.fazer(agendador)
        #expect(trabalho.total == 2)
        horas(1)
        await trabalho.fazer(self.agendador(limites))
        #expect(trabalho.rodadas.withLock { $0 } == ["a", "b", "b", "c"])
        #expect(arquivo.rotinas.allSatisfy { $0.falha == nil })
    }

    @Test func oPlanoNoTetoAdiaSemContarComoExecucao() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta("0 14 28 12 *", umaVez: true))
        horas(1)
        let volta = segundaAs13.addingTimeInterval(4 * 3_600)
        let trabalho = Trabalho { _ in throw ErroDoMotor.limiteDoPlano(ate: volta) }
        await trabalho.fazer(agendador)
        await trabalho.fazer(agendador)
        let adiada = try #require(arquivo.rotinas.first)
        #expect(trabalho.total == 1 && adiada.ativa && adiada.ultimaExecucao == nil && (adiada.execucoes ?? []).isEmpty)
        #expect(adiada.falha == "O plano está no teto. Ela roda hoje às 17h." && recebidos.isEmpty)

        horas(3)
        trabalho.responder { _ in .aviso(Aviso(titulo: "Saiu", mensagem: "m")) }
        await trabalho.fazer(agendador)
        // A de uma vez só cumpriu o papel e some.
        #expect(trabalho.saiu == ["Swift 7: Saiu"] && arquivo.rotinas.isEmpty)
    }

    /// A sessão rodou e só a pesquisa parou: ela tenta de novo, mas o Claude foi usado.
    @Test func semCotaNaPesquisaElaEsperaEContaNoTeto() async throws {
        let agendador = agendador(LimitesDasRotinas(execucoesPorDia: 2))
        try await agendador.criar(alerta())
        horas(5)
        let trabalho = Trabalho { _ in throw PesquisaSemCota(ate: nil) }
        for _ in 1...4 { await trabalho.fazer(agendador); horas(1) }
        #expect(trabalho.total == 2 && arquivo.rotinas[0].execucoes?.count == 2 && arquivo.rotinas[0].ultimaExecucao == nil)
        #expect(arquivo.rotinas[0].falha == "As rotinas já rodaram 2 vezes em 24 horas, que é o máximo. Ela roda amanhã às 18h.")
    }

    @Test func semSaberQuandoOPlanoRenovaEsperaUmaHora() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta())
        horas(5)
        let trabalho = Trabalho { _ in throw ErroDoMotor.limiteDoPlano(ate: nil) }
        for _ in 1...3 { await trabalho.fazer(agendador); horas(0.4) }
        #expect(trabalho.total == 1)
        await trabalho.fazer(agendador)
        #expect(trabalho.total == 2)
    }

    @Test func umaFalhaFicaNaListaESoAvisaQuandoVocePrecisaSaber() async throws {
        let agendador = agendador()
        for titulo in ["a", "b"] { try await agendador.criar(alerta(titulo: titulo)) }
        let trabalho = Trabalho { _ in throw ErroDoMotor.falhou("sem rede") }
        horas(5)
        await trabalho.fazer(agendador)
        #expect(recebidos.isEmpty && arquivo.rotinas.allSatisfy { $0.falha?.contains("sem rede") == true && $0.ativa && $0.execucoes?.count == 1 })

        // Só você resolve: avisa uma vez, e não por rotina nem por execução.
        trabalho.responder { _ in throw ErroDoMotor.precisaDeVoce("Entre no Claude") }
        for _ in 1...2 { horas(24); await trabalho.fazer(agendador) }
        #expect(trabalho.total == 6 && recebidos.count == 1 && recebidos.first?.contains("Entre no Claude") == true)

        // A de uma vez só não tem outra chance.
        trabalho.responder { _ in throw ErroDoMotor.falhou("sem rede") }
        try await agendador.criar(alerta("0 9 31 12 *", umaVez: true, titulo: "única"))
        horas(24)
        await trabalho.fazer(agendador)
        #expect(recebidos.count == 2 && recebidos.last?.hasPrefix("Não consegui rodar \"única\": ") == true)
        #expect(arquivo.rotinas.last?.encerrada == true && arquivo.rotinas.last?.falha?.contains("sem rede") == true)
    }

    @Test func semNotificacaoOAvisoFicaNaConversaEAListaDiz() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta())
        horas(5)
        let trabalho = Trabalho()
        trabalho.notifica.withLock { $0 = false }
        await trabalho.fazer(agendador)
        #expect(arquivo.rotinas[0].ultimoAviso != nil && arquivo.rotinas[0].falha?.hasPrefix("O aviso está na conversa") == true)
    }

    @Test func interrompidaElaVoltaAEstarNaHora() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta("0 14 28 12 *", umaVez: true))
        horas(1)
        let trabalho = Trabalho { [arquivo] _ in
            // Se o app cair aqui, a lista diz o que houve.
            #expect(arquivo.rotinas[0].falha == "O app fechou no meio da última execução." && arquivo.rotinas[0].encerrada)
            throw CancellationError()
        }
        await trabalho.fazer(agendador)
        #expect(arquivo.rotinas[0].ativa && arquivo.rotinas[0].falha == nil && recebidos.isEmpty)
        trabalho.responder { _ in .aviso(Aviso(titulo: "Saiu", mensagem: "m")) }
        await trabalho.fazer(self.agendador())
        #expect(trabalho.saiu.count == 1)
    }

    @Test func apagadaOuMudadaNoMeio() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta("0 14 28 12 *", umaVez: true, titulo: "apagada"))
        try await agendador.criar(alerta("0 14 28 12 *", umaVez: true, titulo: "mudada"))
        horas(1)
        let trabalho = Trabalho { rotina in
            if rotina.titulo == "apagada" { try await agendador.apagar(rotina.id) } else {
                try await agendador.editar(rotina.id, titulo: "nova", objetivo: "outra coisa", cron: ExpressaoCron("0 9 30 12 *"), fim: nil)
            }
            return .aviso(Aviso(titulo: "Saiu", mensagem: "m"))
        }
        await trabalho.fazer(agendador)
        // A apagada não avisa. A outra avisa com o nome de agora e continua marcada para a data nova.
        #expect(trabalho.saiu == ["nova: Saiu"])
        #expect(arquivo.rotinas.map(\.titulo) == ["nova"] && arquivo.rotinas[0].ativa && arquivo.rotinas[0].objetivo == "outra coisa")
    }

    @Test func umAvisoQueLeuEmailMarcaARotinaParaSempre() async throws {
        let agendador = agendador()
        try await agendador.criar(alerta())
        horas(5)
        let trabalho = Trabalho { _ in .aviso(Aviso(titulo: "Saiu", mensagem: "m", leuPessoal: true)) }
        await trabalho.fazer(agendador)
        trabalho.responder { _ in .aviso(Aviso(titulo: "Saiu outra", mensagem: "m")) }
        horas(24)
        await trabalho.fazer(agendador)
        #expect(trabalho.total == 2 && arquivo.rotinas[0].leuPessoal == true)
    }
}
