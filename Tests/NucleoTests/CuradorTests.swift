import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

/// O relógio começa na segunda, 28/12/2026, às 13h, com o Feed marcado para as 12h, 14h ou 9h, conforme o teste.
@Suite struct CuradorTests {
    private let relogio = Relogio()
    private let entregues = Caixa<[[String]]>([])
    init() { relogio.instante.withLock { $0 = segundaAs13 } }

    private static func proposta(_ titulo: String, _ link: String) -> PropostaDeItem {
        PropostaDeItem(tipo: "noticia", titulo: titulo, resumo: "O que mudou.", porque: "Você gosta.", temas: ["Swift"], link: link)
    }
    /// Pesquisa e entrega um Item com esse número.
    private static func traz(_ numero: Int) -> MotorDeConversaFalso.Passo {
        { f, _ in
            _ = try await f.pesquisar("swift")
            _ = try await f.publicarNoFeed(proposta("Item \(numero)", "https://swift.org/\(numero)"))
        }
    }
    private static let quieto: MotorDeConversaFalso.Passo = { f, _ in _ = try await f.nadaNovo("Nada de bom hoje.") }
    private static let falha: MotorDeConversaFalso.Passo = { _, _ in throw ErroDoMotor.falhou("sem internet") }

    private static func busca() -> BuscaFalsa {
        BuscaFalsa((1...9).map { ResultadoDaBusca(titulo: "Item \($0)", endereco: "https://swift.org/\($0)", trecho: "x") })
    }

    private func montar(
        _ motor: MotorDeConversaFalso, _ arquivo: FeedFalso, cron: String = "0 14 * * *", itensPorVez: Int = 5, busca: BuscaFalsa? = busca(), navega: Bool = true
    ) throws -> (curador: Curador, mural: Mural) {
        let mural = Mural(arquivo: arquivo, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        let revisor = RevisorFalso()
        let preparador = Preparador(
            motor: motor, consultas: Consultas(buscador: BuscadorDoChat(), estadoDoAgente: { Estado() }),
            navegador: navega ? Navegador(busca: busca, leitor: LeitorFalso([:]), revisor: revisor) : nil,
            porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), revisor: revisor), pasta: URL(fileURLWithPath: "/tmp"),
            prazo: .seconds(5)
        )
        let ajustes = AjustesDoFeed(horario: try ExpressaoCron(cron), itensPorVez: itensPorVez)
        return (Curador(mural: mural, preparador: preparador, ajustes: ajustes, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }), mural)
    }

    @discardableResult
    private func passar(_ curador: Curador, mostrou: Bool = true) async -> Date? {
        await curador.passar { [entregues] itens in
            entregues.valor.withLock { $0.append(itens.map(\.titulo)) }
            return mostrou
        }
    }

    /// Ligado, com um Item, para nada rodar antes do horário.
    private func ligado(_ mudar: (inout Feed) -> Void = { _ in }) -> FeedFalso {
        var feed = Feed(ligado: true, itens: [itemDeTeste("Antigo", link: "https://antigo.com/1", chegou: segundaAs13.addingTimeInterval(-86_400))], ligadoEm: segundaAs13)
        mudar(&feed)
        return FeedFalso(feed)
    }
    private func horas(_ quantas: Double) { relogio.avancar(quantas * 3_600) }
    private var as14: Date { segundaAs13.addingTimeInterval(3_600) }

    // MARK: Quando roda

    @Test func cadaHorarioRodaUmaVezNaHora() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.traz(1), Self.traz(2)])
        let (curador, _) = try montar(motor, arquivo)
        #expect(await passar(curador) == as14 && motor.abertas == 0)
        horas(1)
        #expect(await passar(curador) == as14.addingTimeInterval(86_400) && motor.abertas == 1)
        #expect(arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.trouxe == 1 && arquivo.atual.ultimaCuradoria == as14)
        #expect(arquivo.atual.novos == 2 && entregues.valor.withLock { $0 } == [["Item 1"]])
        horas(1)
        await passar(curador)
        #expect(motor.abertas == 1)
        // Quem reabre o app lê do disco que a vez já passou.
        await passar(try montar(motor, arquivo).curador)
        #expect(motor.abertas == 1)
        horas(23)
        await passar(curador)
        #expect(motor.abertas == 2 && arquivo.atual.itens.count == 3)
    }

    @Test(arguments: [(3.0, true), (3.01, false)])
    func oHorarioPerdidoSoRodaDentroDaTolerancia(_ depois: Double, _ roda: Bool) async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.traz(1)])
        horas(1 + depois)
        await passar(try montar(motor, arquivo).curador)
        #expect((motor.abertas == 1) == roda && arquivo.atual.ultimaOcorrencia == as14)
        #expect(arquivo.atual.motivo == (roda ? nil : "A vez de hoje às 14h passou da tolerância de 3 horas."))
    }

    @Test func atualizarAgoraNaoGastaOHorario() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.traz(1), Self.traz(2)])
        let (curador, mural) = try montar(motor, arquivo)
        try await mural.pedirAgora()
        await passar(curador)
        #expect(motor.abertas == 1 && !arquivo.atual.pedirAgora && arquivo.atual.ultimaOcorrencia == nil)
        await passar(curador)
        #expect(motor.abertas == 1)
        horas(1)
        await passar(curador)
        #expect(motor.abertas == 2 && arquivo.atual.ultimaOcorrencia == as14)
    }

    @Test func ligarSemItensJaMontaEDesligadoNaoRoda() async throws {
        let arquivo = FeedFalso()
        let motor = MotorDeConversaFalso([Self.traz(1)])
        let (curador, mural) = try montar(motor, arquivo)
        #expect(await passar(curador) == nil && motor.abertas == 0)
        try await mural.ligar(true)
        await passar(curador)
        #expect(motor.abertas == 1 && arquivo.atual.itens.count == 1)
        try await mural.ligar(false)
        horas(1)
        #expect(await passar(curador) == nil && motor.abertas == 1)
    }

    /// Sem a pesquisa (ChatGPT desligado) ou sem a internet do Assistente, não há o que montar.
    @Test func semPesquisaOuInternetNadaRoda() async throws {
        let motor = MotorDeConversaFalso([Self.traz(1)])
        for navega in [true, false] {
            let arquivo = ligado { $0.pedirAgora = true }
            let (curador, _) = try montar(motor, arquivo, busca: nil, navega: navega)
            horas(1)
            #expect(await passar(curador) == nil && arquivo.gravacoes == 0 && arquivo.atual.pedirAgora)
        }
        #expect(motor.abertas == 0)
    }

    @Test func comOArquivoEstragadoNadaRoda() async throws {
        let arquivo = FeedFalso(Feed(ligado: true), estragado: true)
        let motor = MotorDeConversaFalso([Self.traz(1)])
        #expect(await passar(try montar(motor, arquivo).curador) == nil && motor.abertas == 0 && arquivo.gravacoes == 0)
    }

    // MARK: Teto e cota

    @Test func oTetoDoPlanoAdiaSemGastarAVez() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([])
        let renova = as14.addingTimeInterval(2 * 3_600)
        motor.recusar(ErroDoMotor.limiteDoPlano(ate: renova))
        let (curador, _) = try montar(motor, arquivo)
        horas(1)
        #expect(await passar(curador) == renova)
        #expect(arquivo.atual.falha == "O plano está no teto. Volto hoje às 16h." && arquivo.atual.ultimaOcorrencia == nil && arquivo.atual.tentativas == 0)
        motor.recusar(nil)
        motor.roteiro([Self.traz(1)])
        horas(1)
        await passar(curador)
        #expect(motor.abertas == 0)
        horas(1)
        await passar(curador)
        #expect(motor.abertas == 1 && arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.falha == nil)
    }

    @Test func oTetoQuePassaDaToleranciaEncerraAVez() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([])
        motor.recusar(ErroDoMotor.limiteDoPlano(ate: as14.addingTimeInterval(4 * 3_600)))
        horas(1)
        await passar(try montar(motor, arquivo).curador)
        #expect(arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.falha == "O plano está no teto até hoje às 18h, e a vez passou.")
    }

    @Test func semDizerQuandoRenovaEleVoltaEmUmaHora() async throws {
        let arquivo = ligado { $0.pedirAgora = true }
        let motor = MotorDeConversaFalso([])
        motor.recusar(ErroDoMotor.limiteDoPlano(ate: nil))
        let (curador, _) = try montar(motor, arquivo, cron: "0 9 * * *")
        #expect(await passar(curador) == segundaAs13.addingTimeInterval(3_600) && arquivo.atual.pedirAgora)
        // Um pedido também não espera o plano para sempre.
        for _ in 0..<3 {
            horas(1)
            await passar(curador)
        }
        #expect(!arquivo.atual.pedirAgora && arquivo.atual.falha?.hasSuffix("e a vez passou.") == true)
    }

    @Test func aCotaDaPesquisaEncerraAVezSemItens() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([{ f, _ in
            _ = try? await f.pesquisar("swift")
            _ = try await f.nadaNovo("não deu")
        }])
        horas(1)
        await passar(try montar(motor, arquivo, busca: BuscaFalsa { throw ErroDoMotor.limiteDoPlano(ate: nil) }).curador)
        #expect(arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.motivo == "A cota da pesquisa acabou." && arquivo.atual.falha == nil)
        #expect(arquivo.atual.trouxe == 0 && entregues.valor.withLock { $0.isEmpty })
    }

    // MARK: Falhas

    @Test func umaFalhaTentaDeNovoSoMaisUmaVez() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.falha, Self.falha, Self.traz(1)])
        let (curador, _) = try montar(motor, arquivo)
        horas(1)
        #expect(await passar(curador) == as14.addingTimeInterval(300))
        #expect(arquivo.atual.falha == "sem internet" && arquivo.atual.tentativas == 1 && arquivo.atual.ultimaOcorrencia == nil)
        relogio.avancar(300)
        #expect(await passar(curador) == as14.addingTimeInterval(86_400))
        #expect(motor.abertas == 2 && arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.tentativas == 0 && arquivo.atual.falha == "sem internet")
        await passar(curador)
        #expect(motor.abertas == 2)
    }

    @Test func umPedidoQueFalhouNaoRodaDeNovoSozinho() async throws {
        let arquivo = ligado { $0.pedirAgora = true }
        let motor = MotorDeConversaFalso([Self.falha, Self.traz(1)])
        let (curador, _) = try montar(motor, arquivo)
        await passar(curador)
        await passar(curador)
        #expect(motor.abertas == 1 && !arquivo.atual.pedirAgora && arquivo.atual.tentativas == 0 && arquivo.atual.falha == "sem internet")
    }

    @Test func aSessaoQueCaiuDepoisDeAceitarGuardaOsItens() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([{ f, falar in
            try await Self.traz(1)(f, falar)
            throw SessaoPerdida()
        }])
        horas(1)
        await passar(try montar(motor, arquivo).curador)
        #expect(arquivo.atual.trouxe == 1 && arquivo.atual.falha == "O Claude caiu no meio." && arquivo.atual.ultimaOcorrencia == as14)
        #expect(entregues.valor.withLock { $0 } == [["Item 1"]])
    }

    @Test func nadaDeBomEncerraAVezComOMotivo() async throws {
        let arquivo = ligado()
        horas(1)
        await passar(try montar(MotorDeConversaFalso([Self.quieto]), arquivo).curador)
        #expect(arquivo.atual.motivo == "Nada de bom hoje." && arquivo.atual.trouxe == 0 && arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.falha == nil)
        #expect(entregues.valor.withLock { $0.isEmpty })
    }

    /// O app fechou no meio: nada do que ela achou entra, e a vez fica para quando ele voltar.
    @Test func fecharNoMeioDescartaOsItensEGuardaAVez() async throws {
        let arquivo = ligado()
        let aceitou = Caixa(false)
        let motor = MotorDeConversaFalso([{ f, falar in
            try await Self.traz(1)(f, falar)
            aceitou.valor.withLock { $0 = true }
            try await Task.sleep(for: .seconds(60))
        }])
        let (curador, _) = try montar(motor, arquivo)
        horas(1)
        let volta = Task { await passar(curador) }
        while !aceitou.valor.withLock({ $0 }) { await Task.yield() }
        volta.cancel()
        _ = await volta.value
        #expect(arquivo.atual.itens.map(\.titulo) == ["Antigo"] && arquivo.atual.ultimaOcorrencia == nil && arquivo.atual.tentativas == 0)
        motor.roteiro([Self.traz(2)])
        await passar(curador)
        #expect(arquivo.atual.itens.map(\.titulo) == ["Antigo", "Item 2"])
    }

    /// Com o disco cheio, os Itens se perdem, mas a Curadoria não roda sem parar.
    @Test func semConseguirGravarElaParaNaSegundaVez() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.traz(1), Self.traz(2), Self.traz(3)])
        let (curador, mural) = try montar(motor, arquivo)
        arquivo.semEspaco(true)
        horas(1)
        for _ in 0..<4 { await passar(curador) }
        #expect(motor.abertas == 2)
        #expect(try await mural.ler().falha?.hasPrefix("Não consegui gravar feed.json") == true)
    }

    @Test func umPedidoFeitoNoFimDaPassadaVoltaNaHora() async throws {
        let arquivo = ligado { $0.pedirAgora = true }
        let motor = MotorDeConversaFalso([Self.traz(1), Self.traz(2)])
        let (curador, mural) = try montar(motor, arquivo)
        // Ao notificar, os Itens já foram gravados e o pedido anterior já saiu.
        let proxima = await curador.passar { _ in
            try? await mural.pedirAgora()
            return true
        }
        #expect(proxima == segundaAs13 && arquivo.atual.pedirAgora && motor.abertas == 1)
        #expect(await passar(curador) == as14 && !arquivo.atual.pedirAgora && motor.abertas == 2)
    }

    /// Senão, uma interrupção atrás da outra gastaria o plano sem parar.
    @Test func umPedidoInterrompidoEsperaAProximaVez() async throws {
        let arquivo = ligado { $0.pedirAgora = true }
        let motor = MotorDeConversaFalso([{ _, _ in throw CancellationError() }])
        #expect(await passar(try montar(motor, arquivo).curador) == as14)
        #expect(arquivo.atual.pedirAgora && motor.abertas == 1)
    }

    // MARK: Avisar

    @Test func soNotificaQuandoAPessoaQuerEDizQuandoOMacOSBarrou() async throws {
        let arquivo = ligado { $0.avisar = false }
        let motor = MotorDeConversaFalso([Self.traz(1), Self.traz(2), Self.traz(3)])
        let (curador, mural) = try montar(motor, arquivo)
        try await mural.pedirAgora()
        await passar(curador)
        #expect(entregues.valor.withLock { $0.isEmpty } && !arquivo.atual.semNotificacao)
        try await mural.avisarItens(true)
        try await mural.pedirAgora()
        await passar(curador, mostrou: false)
        #expect(entregues.valor.withLock { $0 } == [["Item 2"]] && arquivo.atual.semNotificacao && arquivo.atual.trouxe == 1)
        try await mural.pedirAgora()
        await passar(curador)
        #expect(!arquivo.atual.semNotificacao)
    }

    @Test func dizQuandoEstaRodando() async throws {
        let arquivo = ligado { $0.pedirAgora = true }
        let visto = Caixa<Bool?>(nil)
        let guardado = Caixa<Curador?>(nil)
        let motor = MotorDeConversaFalso([{ f, _ in
            let curador = guardado.valor.withLock { $0 }
            var andamento = curador!.andamento.makeAsyncIterator()
            let agora = await andamento.next()
            visto.valor.withLock { $0 = agora }
            _ = try await f.nadaNovo("nada")
        }])
        let (curador, _) = try montar(motor, arquivo)
        guardado.valor.withLock { $0 = curador }
        await passar(curador)
        #expect(visto.valor.withLock { $0 } == true)
        var andamento = curador.andamento.makeAsyncIterator()
        #expect(await andamento.next() == false)
    }

    @Test func osItensPorVezChegamAoClaude() async throws {
        let motor = MotorDeConversaFalso([{ f, falar in
            for i in 1...4 { _ = try? await Self.traz(i)(f, falar) }
        }])
        let arquivo = ligado { $0.pedirAgora = true }
        await passar(try montar(motor, arquivo, itensPorVez: 2).curador)
        #expect(arquivo.atual.trouxe == 2 && motor.recebidas.first?.contains("até 2 itens") == true)
        #expect(AjustesDoFeed(itensPorVez: 0).itensPorVez == 1 && AjustesDoFeed(itensPorVez: 99).itensPorVez == 10)
    }
}
