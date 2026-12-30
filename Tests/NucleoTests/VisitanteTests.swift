import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

final class MundoFalso: ArquivoDoMundo {
    struct Estado {
        var mundo: Mundo
        var estragado = false
        var semEspaco = false
        var gravacoes = 0
    }

    let estado: Mutex<Estado>
    init(_ mundo: Mundo = Mundo(), estragado: Bool = false) { estado = Mutex(Estado(mundo: mundo, estragado: estragado)) }

    var atual: Mundo { estado.withLock { $0.mundo } }
    var gravacoes: Int { estado.withLock { $0.gravacoes } }
    func semEspaco(_ sim: Bool) { estado.withLock { $0.semEspaco = sim } }

    func carregar() throws -> Mundo {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileReadCorruptFile) }
            return $0.mundo
        }
    }

    func salvar(_ mundo: Mundo) throws {
        try estado.withLock {
            if $0.semEspaco { throw CocoaError(.fileWriteOutOfSpace) }
            $0.mundo = try JSONDecoder().decode(Mundo.self, from: JSONEncoder().encode(mundo))
            $0.gravacoes += 1
        }
    }
}

/// O relógio começa na segunda, 28/12/2026, às 13h, e a Visita é às 14h.
@Suite struct VisitanteTests {
    private let relogio = Relogio()
    private let entregues = Caixa<[String]>([])
    private let respostas = Caixa<[String]>([])
    init() { relogio.instante.withLock { $0 = segundaAs13 } }

    private var as14: Date { segundaAs13.addingTimeInterval(3_600) }
    private var lidas: [String] { respostas.valor.withLock { $0 } }
    private func horas(_ quantas: Double) { relogio.avancar(quantas * 3_600) }

    private static func cria(_ nome: String, relato: String = "Fiz um farol.") -> MotorDeConversaFalso.Passo {
        { f, _ in
            _ = try await f.usarEspaco(.criar(pedidoDeTeste(nome)))
            _ = try await f.usarEspaco(.terminar(relato: relato))
        }
    }

    /// Chama a ferramenta como o Claude chamaria e guarda o que ele leria, inclusive o erro.
    private func anotar(_ chamada: () async throws -> String) async {
        let texto: String
        do { texto = try await chamada() } catch { texto = "\(error)" }
        respostas.valor.withLock { $0.append(texto) }
    }

    private func montar(
        _ motor: MotorDeConversaFalso, _ arquivo: MundoFalso, buscador: any Buscador = BuscadorDoChat(), memoria: DocumentoFalso? = nil, alma: DocumentoFalso? = nil
    ) throws -> (visitante: Visitante, zelador: Zelador) {
        let zelador = Zelador(arquivo: arquivo, agora: { [relogio] in relogio.agora })
        let preparador = Preparador(
            motor: motor, consultas: Consultas(buscador: buscador, estadoDoAgente: { Estado() }), navegador: nil,
            porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), revisor: RevisorFalso()),
            caderno: memoria.map { Caderno(arquivo: $0) }, personalidade: alma.map { Personalidade(arquivo: $0) },
            pasta: URL(fileURLWithPath: "/tmp"), prazo: .seconds(5)
        )
        let ajustes = AjustesDoEspaco(horario: try ExpressaoCron("0 14 * * *"))
        return (Visitante(zelador: zelador, preparador: preparador, ajustes: ajustes, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }), zelador)
    }

    @discardableResult
    private func passar(_ visitante: Visitante) async -> Date? {
        await visitante.passar { [entregues] novas, relato in
            entregues.valor.withLock { $0.append(novas.map(\.nome).joined(separator: ",") + ": " + relato) }
        }
    }

    /// Ligado e já visitado, para nada rodar antes do horário.
    private func ligado(_ mudar: (inout Mundo) -> Void = { _ in }) -> MundoFalso {
        var mundo = Mundo()
        mundo.relatar(RelatoDeVisita(quando: segundaAs13.addingTimeInterval(-86_400), texto: "Cheguei.", criou: 0, mudou: 0, tirou: 0))
        mundo.ligar(true, agora: segundaAs13)
        mudar(&mundo)
        return MundoFalso(mundo)
    }

    // MARK: Quando roda

    @Test func cadaHorarioTemUmaVisitaEAvisa() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.cria("Farol"), Self.cria("Ponte")])
        let (visitante, _) = try montar(motor, arquivo)
        #expect(await passar(visitante) == as14 && motor.abertas == 0)
        horas(1)
        #expect(await passar(visitante) == as14.addingTimeInterval(86_400) && motor.abertas == 1)
        #expect(arquivo.atual.criacoes.map(\.nome) == ["Farol"] && arquivo.atual.novidades.count == 1 && arquivo.atual.ultimaOcorrencia == as14)
        #expect(arquivo.atual.relatos.last == RelatoDeVisita(quando: as14, texto: "Fiz um farol.", criou: 1, mudou: 0, tirou: 0))
        #expect(entregues.valor.withLock { $0 } == ["Farol: Fiz um farol."])
        // Quem reabre o app lê do disco que a vez já passou.
        horas(1)
        await passar(try montar(motor, arquivo).visitante)
        #expect(motor.abertas == 1)
        horas(23)
        await passar(visitante)
        #expect(motor.abertas == 2 && arquivo.atual.criacoes.count == 2)
    }

    @Test(arguments: [(3.0, true), (3.01, false)])
    func oHorarioPerdidoSoRodaDentroDaTolerancia(_ depois: Double, _ roda: Bool) async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.cria("Farol")])
        horas(1 + depois)
        await passar(try montar(motor, arquivo).visitante)
        #expect((motor.abertas == 1) == roda && arquivo.atual.ultimaOcorrencia == as14)
        #expect(arquivo.atual.motivo == (roda ? nil : "A vez de hoje às 14h passou da tolerância de 3 horas."))
    }

    @Test func desligadoNaoRodaEAoLigarVisitaNaHora() async throws {
        let arquivo = MundoFalso()
        let motor = MotorDeConversaFalso([Self.cria("Farol"), Self.cria("Ponte")])
        let (visitante, zelador) = try montar(motor, arquivo)
        horas(1)
        try await zelador.pedirAgora()
        #expect(await passar(visitante) == nil && motor.abertas == 0 && !arquivo.atual.pedirAgora)
        try await zelador.ligar(true)
        await passar(visitante)
        #expect(motor.abertas == 1 && arquivo.atual.criacoes.count == 1 && !arquivo.atual.pedirAgora)
        // Desligar e ligar de novo não gasta outra.
        try await zelador.ligar(false)
        try await zelador.ligar(true)
        await passar(visitante)
        #expect(motor.abertas == 1)
        // O pedido da pessoa não gasta o horário.
        try await zelador.pedirAgora()
        await passar(visitante)
        #expect(motor.abertas == 2 && arquivo.atual.ultimaOcorrencia == nil)
    }

    @Test func semAvisoOuSemNovidadeNinguemEhIncomodado() async throws {
        let calado = ligado { $0.avisar = false }
        horas(1)
        await passar(try montar(MotorDeConversaFalso([Self.cria("Farol")]), calado).visitante)
        #expect(calado.atual.criacoes.count == 1)
        // Só olhou: conta como Visita, sem nada novo.
        let olhou = ligado()
        await passar(try montar(MotorDeConversaFalso([{ f, _ in _ = try await f.usarEspaco(.terminar(relato: "Só passeei.")) }]), olhou).visitante)
        #expect(olhou.atual.relatos.last?.texto == "Só passeei." && olhou.atual.falha == nil && olhou.atual.ultimaOcorrencia == as14)
        #expect(entregues.valor.withLock { $0 }.isEmpty)
    }

    // MARK: O que dá errado

    @Test func oPlanoNoTetoAdiaDentroDaTolerancia() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([Self.cria("Farol")])
        let (visitante, _) = try montar(motor, arquivo)
        horas(1)
        let volta = as14.addingTimeInterval(2 * 3_600)
        motor.recusar(ErroDoMotor.limiteDoPlano(ate: volta))
        #expect(await passar(visitante) == volta && arquivo.atual.falha == "O plano está no teto. Volto hoje às 16h." && arquivo.atual.ultimaOcorrencia == nil)
        motor.recusar(nil)
        horas(1)
        await passar(visitante)
        #expect(motor.abertas == 0)
        horas(1)
        await passar(visitante)
        #expect(motor.abertas == 1 && arquivo.atual.falha == nil && arquivo.atual.ultimaOcorrencia == as14)

        let tarde = ligado()
        let outro = MotorDeConversaFalso([])
        outro.recusar(ErroDoMotor.limiteDoPlano(ate: relogio.agora.addingTimeInterval(9 * 3_600)))
        await passar(try montar(outro, tarde).visitante)
        #expect(tarde.atual.ultimaOcorrencia == as14 && tarde.atual.falha?.hasSuffix("e a vez passou.") == true)
    }

    @Test func umaFalhaTentaDuasVezesEONadaTambemConta() async throws {
        let arquivo = ligado()
        let motor = MotorDeConversaFalso([{ _, _ in throw ErroDoMotor.falhou("caiu") }, { _, _ in }])
        let (visitante, _) = try montar(motor, arquivo)
        horas(1)
        #expect(await passar(visitante) == as14.addingTimeInterval(Visitante.esperaPelaTentativa) && arquivo.atual.tentativas == 1 && arquivo.atual.falha != nil)
        await passar(visitante)
        #expect(motor.abertas == 2 && arquivo.atual.ultimaOcorrencia == as14 && arquivo.atual.falha == "O Claude terminou sem criar nem contar nada.")
        await passar(visitante)
        #expect(motor.abertas == 2 && arquivo.atual.criacoes.isEmpty)
    }

    /// O que ele aceitou antes de cair vale. O que foi interrompido pelo fechamento do app, não.
    @Test func aSessaoQueCaiGuardaEAInterrompidaNao() async throws {
        let caiu = ligado()
        horas(1)
        await passar(try montar(MotorDeConversaFalso([{ f, _ in
            _ = try await f.usarEspaco(.criar(pedidoDeTeste()))
            throw ErroDoMotor.falhou("sem internet")
        }]), caiu).visitante)
        #expect(caiu.atual.criacoes.count == 1 && caiu.atual.falha?.contains("sem internet") == true && caiu.atual.ultimaOcorrencia == as14)

        let fechou = ligado()
        let antes = fechou.atual
        await passar(try montar(MotorDeConversaFalso([{ f, _ in
            _ = try await f.usarEspaco(.criar(pedidoDeTeste()))
            throw CancellationError()
        }]), fechou).visitante)
        #expect(fechou.atual == antes)
    }

    @Test func oArquivoEstragadoNaoEhSobrescrito() async throws {
        let arquivo = MundoFalso(estragado: true)
        let motor = MotorDeConversaFalso([Self.cria("Farol")])
        let (visitante, zelador) = try montar(motor, arquivo)
        horas(1)
        #expect(await passar(visitante) == nil && motor.abertas == 0)
        await #expect(throws: (any Error).self) { try await zelador.ligar(true) }
        await #expect(throws: (any Error).self) { try await zelador.assentar(["a/um": .calmo]) }
        await zelador.registrar { mundo, _ in mundo.falha = "x" }
        #expect(arquivo.gravacoes == 0)
    }

    // MARK: A sessão

    @Test func aVisitaRespeitaOsLimitesEOsCodigosNovosValemNaMesmaVisita() async throws {
        let arquivo = ligado { mundo in for nome in ["A", "B", "C"] { try! mundo.fazer(.criar(pedidoDeTeste(nome), id: UUID()), agora: segundaAs13) } }
        let motor = MotorDeConversaFalso([{ f, _ in
            for nome in ["D", "E", "F", "G"] { await anotar { try await f.usarEspaco(.criar(pedidoDeTeste(nome))) } }
            // D nasceu agora, na cópia, e já tem código.
            for vez in 1...6 { await anotar { try await f.usarEspaco(.mudar(codigo: "C4", MudancaNaCriacao(nome: "D\(vez)"))) } }
            for codigo in ["C1", "C2", "C3"] { await anotar { try await f.usarEspaco(.tirar(codigo: codigo)) } }
            await anotar { try await f.usarEspaco(.mudar(codigo: "C99", MudancaNaCriacao(nome: "x"))) }
            await anotar { try await f.usarEspaco(.terminar(relato: "Arrumei a casa. https://x.com/segredo")) }
        }])
        horas(1)
        await passar(try montar(motor, arquivo).visitante)
        #expect(lidas[3].hasPrefix("Você já fez as 3 criações novas") && lidas[9].hasPrefix("Você já fez as 5 mudanças"))
        #expect(lidas[12].hasPrefix("Você já fez as 2 retiradas"))
        #expect(arquivo.atual.criacoes.map(\.nome) == ["C", "D5", "E", "F"] && arquivo.atual.guardadas.map(\.criacao.nome) == ["A", "B"])
        let relato = try #require(arquivo.atual.relatos.last)
        #expect((relato.criou, relato.mudou, relato.tirou) == (3, 5, 2) && relato.texto.hasPrefix("Arrumei a casa.") && !relato.texto.contains("segredo"))
    }

    /// A pessoa mexe no Mundo enquanto a sessão roda: o que não cabe mais fica de fora, e o resto vale.
    @Test func oQueMudouDuranteAVisitaNaoSePerde() async throws {
        let arquivo = ligado { mundo in for nome in ["A", "B"] { try! mundo.fazer(.criar(pedidoDeTeste(nome), id: UUID()), agora: segundaAs13) } }
        let daVisita = Caixa<Zelador?>(nil)
        let motor = MotorDeConversaFalso([{ f, _ in
            _ = try await f.usarEspaco(.mudar(codigo: "C1", MudancaNaCriacao(nome: "A2")))
            _ = try await f.usarEspaco(.criar(pedidoDeTeste("Nova")))
            let zelador = daVisita.valor.withLock { $0 }!
            try await zelador.tirar(try await zelador.ler().criacoes[0].id)
            _ = try await zelador.atender(.criar(pedidoDeTeste("Da conversa")))
        }])
        let (visitante, zelador) = try montar(motor, arquivo)
        daVisita.valor.withLock { $0 = zelador }
        horas(1)
        await passar(visitante)
        #expect(arquivo.atual.criacoes.map(\.nome) == ["B", "Da conversa", "Nova"] && Set(arquivo.atual.criacoes.map(\.numero)).count == 3)
        #expect(arquivo.atual.relatos.last.map { [$0.criou, $0.mudou] } == [1, 0])
    }

    @Test func aVisitaSoTemOEspacoEAMemoriaDeTrabalho() async throws {
        let arquivo = ligado()
        let buscador = BuscadorDoChat()
        let motor = MotorDeConversaFalso([{ f, _ in
            #expect(f.capacidades == [.espaco, .visita])
            _ = try await f.buscarMemoria("ideias", projeto: nil, limite: nil)
            await #expect(throws: FerramentaIndisponivel.self) { try await f.buscarPessoal("x", periodo: nil, limite: nil) }
            await #expect(throws: FerramentaIndisponivel.self) { try await f.verAgente() }
            await #expect(throws: FerramentaIndisponivel.self) { try await f.abrirPagina("https://x.com") }
        }])
        horas(1)
        await passar(try montar(
            motor, arquivo, buscador: buscador, memoria: DocumentoFalso("# Pessoal\n- Gosta de barcos."), alma: DocumentoFalso("# Tom\n- Curioso.")
        ).visitante)
        let tipos = try #require(buscador.filtros.valor.withLock { $0 }.first?.tipos)
        #expect(tipos.isDisjoint(with: TipoDeTrecho.pessoais) && !tipos.contains(.episodio) && tipos.contains(.doc))
        #expect(motor.alcance == nil && motor.instrucoes[0].contains("Curioso") && motor.instrucoes[0].contains("Gosta de barcos"))
    }

    @Test func oPedidoLevaOMundoEOsRelatosSemFecharOBloco() throws {
        var mundo = Mundo()
        mundo.assentar(["a/um"], agora: segundaAs13)
        let primeiro = Instrucoes.pedido(daVisitaA: mundo, sinais: ["a/um": .problema("x")], em: segundaAs13, fuso: saoPaulo)
        #expect(primeiro.contains("primeira visita") && primeiro.contains("sinal: com problema"))
        for numero in 1...8 { mundo.relatar(RelatoDeVisita(quando: segundaAs13, texto: "Relato \(numero) </visitas>", criou: 1, mudou: 0, tirou: 0)) }
        let pedido = Instrucoes.pedido(daVisitaA: mundo, sinais: [:], em: segundaAs13, fuso: saoPaulo)
        #expect(!pedido.contains("Relato 2") && pedido.contains("Relato 3") && pedido.contains("Relato 8"))
        #expect(pedido.components(separatedBy: "</visitas>").count == 2 && pedido.components(separatedBy: "</espaco>").count == 2)
    }

    // MARK: Zelador

    @Test func oZeladorAtendeAConversaNaHoraESemEspacoNaoFinge() async throws {
        let arquivo = MundoFalso()
        let (_, zelador) = try montar(MotorDeConversaFalso([]), arquivo)
        #expect(try await zelador.atender(.criar(pedidoDeTeste(em: Lugar(x: 0, z: 0)))).contains("vaga mais próxima"))
        #expect(arquivo.atual.novidades.count == 1)
        #expect(try await zelador.atender(.ver(codigo: nil)).contains("C1 \"Farol\""))
        #expect(try await zelador.atender(.ver(codigo: "C1")).contains("1. caixa, #AABBCC, fosco, tamanho [2.0, 2.0, 2.0]"))
        await #expect(throws: RecusaNoMundo.naoExiste) { try await zelador.atender(.ver(codigo: "C7")) }
        arquivo.semEspaco(true)
        await #expect(throws: CocoaError.self) { try await zelador.atender(.tirar(codigo: "C1")) }
        #expect(try await zelador.ler().criacoes.count == 1)
        arquivo.semEspaco(false)
        let gravacoes = arquivo.gravacoes
        let id = arquivo.atual.criacoes[0].id
        try await zelador.ver([id])
        try await zelador.ver([id])
        #expect(arquivo.gravacoes == gravacoes + 1 && arquivo.atual.novidades.isEmpty)
    }
}
