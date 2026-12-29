import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

/// Um motor em que cada tarefa só termina quando o teste manda.
actor MotorManual: MotorDeSubagentes {
    private(set) var iniciadas: [Tarefa] = []
    private var abertas: [String: CheckedContinuation<Result<String, any Error>, Never>] = [:]
    private var bloqueados: Set<String> = []
    private var autorizacoes: [String: @Sendable (Acao) async -> Bool] = [:]

    func bloquear(_ modelos: [String]) { bloqueados.formUnion(modelos) }
    func livres(_ modelos: [String]) async -> [String] { modelos.filter { !bloqueados.contains($0) } }

    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
        let chave = Self.chave(tarefa)
        iniciadas.append(tarefa)
        autorizacoes[chave] = autorizar
        return try await withTaskCancellationHandler {
            await withCheckedContinuation { abertas[chave] = $0 }
        } onCancel: {
            Task { await self.terminar(chave, .failure(CancellationError())) }
        }.get()
    }

    /// As instruções dos testes são uma palavra só, na linha depois de "Pedido:".
    private static func chave(_ tarefa: Tarefa) -> String {
        tarefa.instrucoes.components(separatedBy: "Pedido:\n").last!.components(separatedBy: "\n").first!
    }

    var emCurso: [String] { abertas.keys.sorted() }
    func terminar(_ chave: String, _ resultado: Result<String, any Error>) { abertas.removeValue(forKey: chave)?.resume(returning: resultado) }
    func pedir(_ acao: Acao, em chave: String) async -> Bool { await autorizacoes[chave]?(acao) ?? false }
    func tarefa(_ chave: String) -> Tarefa? { iniciadas.first { Self.chave($0) == chave } }
}

struct DecisorFixo: DecisorDeModelo {
    var parecer: Parecer?
    func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer {
        guard let parecer else { throw Equipe.Recusa(description: "sem chave") }
        return parecer
    }
}

/// Espera uma condição sem depender de um tempo fixo.
func ate(_ condicao: () async -> Bool, _ local: SourceLocation = #_sourceLocation) async {
    for _ in 0..<400 {
        if await condicao() { return }
        try? await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("a condição não aconteceu", sourceLocation: local)
}

func subtarefa(_ nome: String, _ papel: Papel = .investigar, refazerDe: String? = nil) -> Subtarefa {
    Subtarefa(papel: papel, resumo: "resumo de \(nome)", instrucoes: nome, refazerDe: refazerDe)
}

@Suite struct EquipeTests {
    let motor = MotorManual()

    private func equipe(
        _ limites: LimitesDaEquipe = .init(), modelo: String = "claude-haiku-5-5",
        autorizar: @escaping @Sendable (Acao, Subagente) async -> Bool = { _, _ in true }
    ) -> Equipe {
        let roteador = Roteador(
            reserva: "sonnet", decisor: DecisorFixo(parecer: Parecer(modelo: modelo, confianca: 0.9, dificuldade: 1)),
            motores: [.claude: motor, .gpt: motor]
        )
        return Equipe(
            Subagentes(roteador: roteador, limites: limites), pasta: URL(fileURLWithPath: "/tmp"), repositorio: Repositorio("dono/app"), autorizar: autorizar
        )
    }

    @Test func leitoresEmParaleloAteOLimite() async throws {
        let equipe = equipe(.init(aoMesmoTempo: 2, porTarefa: 6))
        #expect(try await equipe.despachar([subtarefa("a"), subtarefa("b"), subtarefa("c")]) == ["s1", "s2", "s3"])
        await ate { await motor.emCurso == ["a", "b"] }
        #expect(await equipe.retratos.map(\.etapa) == [.trabalhando, .trabalhando, .naFila])

        await motor.terminar("a", .success("achei"))
        await ate { await motor.emCurso == ["b", "c"] }
        await equipe.encerrar()
    }

    @Test func umEditorPorVezSemSegurarQuemLe() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("e1", .editar), subtarefa("e2", .editar), subtarefa("l", .revisar)])
        await ate { await motor.emCurso == ["e1", "l"] }
        #expect(await motor.tarefa("e1")?.somenteLeitura == false)
        #expect(await motor.tarefa("l")?.somenteLeitura == true)

        await motor.terminar("e1", .success("feito"))
        await ate { await motor.emCurso == ["e2", "l"] }
        await equipe.encerrar()
    }

    @Test func subagenteNaoRecebeEquipe() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("a")])
        await ate { await motor.emCurso == ["a"] }
        #expect(await motor.tarefa("a")?.equipe == nil)
        #expect(await motor.tarefa("a")?.modelo == "claude-haiku-5-5")
        // As Lições do projeto valem também para o que ele fizer.
        #expect(await motor.tarefa("a")?.repositorio == Repositorio("dono/app"))
        await equipe.encerrar()
    }

    @Test func cadaRelatoChegaUmaVez() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("a"), subtarefa("b")])
        await ate { await motor.emCurso == ["a", "b"] }
        await motor.terminar("a", .success("achei"))

        let primeira = await equipe.esperar(ate: .seconds(5))
        #expect(primeira.novos.map(\.texto) == ["achei"])
        #expect(primeira.rodando.map(\.id) == ["s2"])

        await motor.terminar("b", .failure(ErroDoMotor.falhou("quebrou")))
        let segunda = await equipe.esperar(ate: .seconds(5))
        #expect(segunda.novos.map(\.texto) == ["quebrou"])
        #expect(segunda.novos.first?.quem.etapa == .falhou)
        // Sem ninguém trabalhando, volta na hora.
        #expect(await equipe.esperar(ate: .seconds(60)) == .init(novos: [], rodando: []))
        await equipe.encerrar()
    }

    @Test func esperarVoltaNoPrazoComQuemAindaRoda() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("a")])
        let situacao = await equipe.esperar(ate: .milliseconds(50))
        #expect(situacao.novos.isEmpty)
        #expect(situacao.rodando.map(\.id) == ["s1"])
        await equipe.encerrar()
    }

    @Test func quemSoLeNaoEditaNemComAPoliticaLiberando() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("l", .investigar), subtarefa("e", .editar)])
        await ate { await motor.emCurso == ["e", "l"] }
        #expect(await !motor.pedir(.edicao(caminho: "a.ts"), em: "l"))
        #expect(await motor.pedir(.leitura(caminho: "a.ts"), em: "l"))
        #expect(await motor.pedir(.edicao(caminho: "a.ts"), em: "e"))
        await equipe.encerrar()
        // Um pedido atrasado, depois do fim, é negado.
        #expect(await !motor.pedir(.leitura(caminho: "a.ts"), em: "e"))
    }

    @Test func aEdicaoDoPrincipalEsperaOEditor() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("e", .editar)])
        await ate { await motor.emCurso == ["e"] }
        let passou = Mutex(false)
        let principal = Task { await equipe.esperarEditor(); passou.withLock { $0 = true } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(!passou.withLock { $0 })

        await motor.terminar("e", .success("feito"))
        await principal.value
        await equipe.encerrar()
    }

    @Test func encerrarParaTodosEAcusaEdicaoSemConferir() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("l"), subtarefa("e", .editar), subtarefa("e2", .editar)])
        await ate { await motor.emCurso == ["e", "l"] }
        #expect(await equipe.encerrar()?.contains("s2") == true)
        #expect(await motor.emCurso.isEmpty)
        #expect(await equipe.retratos.map(\.etapa) == [.cancelado, .cancelado, .cancelado])
        await #expect(throws: Equipe.Recusa.self) { try await equipe.despachar([subtarefa("x")]) }
    }

    @Test func edicaoLidaNaoEPendencia() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("e", .editar)])
        await ate { await motor.emCurso == ["e"] }
        await motor.terminar("e", .success("feito"))
        _ = await equipe.esperar(ate: .seconds(5))
        #expect(await equipe.encerrar() == nil)
    }

    @Test func recusaPedidoForaDoLimiteSemComecarNada() async throws {
        let equipe = equipe(.init(aoMesmoTempo: 3, porTarefa: 2))
        await #expect(throws: Equipe.Recusa.self) { try await equipe.despachar([subtarefa("a"), subtarefa("b"), subtarefa("c")]) }
        await #expect(throws: Equipe.Recusa.self) { try await equipe.despachar([]) }
        await #expect(throws: Equipe.Recusa.self) {
            try await equipe.despachar([Subtarefa(papel: .editar, resumo: String(repeating: "x", count: 301), instrucoes: "y")])
        }
        await #expect(throws: Equipe.Recusa.self) { try await equipe.despachar([subtarefa("a", refazerDe: "s9")]) }
        #expect(await equipe.retratos.isEmpty)
        await equipe.encerrar()
    }

    @Test func refazerSobeDeFaixa() async throws {
        let equipe = equipe()
        _ = try await equipe.despachar([subtarefa("a")])
        await ate { await motor.emCurso == ["a"] }
        // Ainda trabalhando: não há o que refazer.
        await #expect(throws: Equipe.Recusa.self) { try await equipe.despachar([subtarefa("b", refazerDe: "s1")]) }
        await motor.terminar("a", .failure(ErroDoMotor.falhou("não deu")))
        _ = await equipe.esperar(ate: .seconds(5))

        // O decisor insiste no Haiku, que está fora: vale o mais leve acima da faixa 1.
        _ = try await equipe.despachar([subtarefa("b", refazerDe: "s1")])
        await ate { await motor.emCurso == ["b"] }
        #expect(await motor.tarefa("b")?.modelo == "claude-sonnet-5-6")
        await equipe.encerrar()
    }
}

@Suite struct RoteadorTests {
    let claude = MotorManual()
    let gpt = MotorManual()

    private func escolher(_ parecer: Parecer?, acimaDe faixa: Int = 0, reserva: String = "sonnet") async throws -> Escolha {
        try await Roteador(reserva: reserva, decisor: DecisorFixo(parecer: parecer), motores: [.claude: claude, .gpt: gpt])
            .escolher(subtarefa("a"), acimaDe: faixa)
    }

    @Test func segueOGeminiQuandoEleTemCerteza() async throws {
        let escolha = try await escolher(Parecer(modelo: "gpt-6.3-astra", confianca: 0.8, dificuldade: 3))
        #expect(escolha.modelo.id == "gpt-6.3-astra")
        #expect(escolha.esforco == .high)
        #expect(escolha.motivo.contains("80%"))
    }

    @Test(arguments: [(1, 1), (2, 2), (3, 3), (4, 4)])
    func naDuvidaUsaOMaisLeveDaDificuldade(_ dificuldade: Int, _ faixa: Int) async throws {
        let escolha = try await escolher(Parecer(modelo: "claude-fable-5-2", confianca: 0.3, dificuldade: dificuldade))
        #expect(escolha.modelo.faixa == faixa)
    }

    /// Entre dois modelos da mesma faixa, a confiança se divide. A preferência dele ainda vale.
    @Test(arguments: ["gpt-6.2-sol", "claude-sonnet-5-6"])
    func naDuvidaMantemAEscolhaQueJaEDaFaixa(_ modelo: String) async throws {
        #expect(try await escolher(Parecer(modelo: modelo, confianca: 0.4, dificuldade: 2)).modelo.id == modelo)
    }

    @Test func semGeminiUsaOModeloDoPrincipal() async throws {
        #expect(try await escolher(nil).modelo.id == "claude-sonnet-5-6")
        #expect(try await escolher(nil, reserva: "claude-opus-5-6").modelo.id == "claude-opus-5-6")
        // Modelo desconhecido no `config.json`: um intermediário.
        #expect(try await escolher(nil, reserva: "outro").modelo.faixa == 2)
    }

    @Test func provedorNoTetoSaiDaDisputa() async throws {
        await gpt.bloquear(ModeloDeSubagente.catalogo.map(\.id))
        let escolha = try await escolher(Parecer(modelo: "gpt-6-luna", confianca: 0.99, dificuldade: 1))
        #expect(escolha.modelo.id == "claude-haiku-5-5")

        await claude.bloquear(ModeloDeSubagente.catalogo.map(\.id))
        await #expect(throws: Roteador.SemModelo.self) { try await escolher(nil) }
    }

    @Test func umCandidatoNaoPrecisaDeOpiniao() async throws {
        let escolha = try await escolher(nil, acimaDe: 3)
        #expect(escolha.modelo.id == "claude-fable-5-2")
        #expect(escolha.motivo == "único modelo livre")
        await #expect(throws: Roteador.SemModelo.self) { try await escolher(nil, acimaDe: 4) }
    }
}
