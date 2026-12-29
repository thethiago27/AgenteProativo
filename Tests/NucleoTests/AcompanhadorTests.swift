import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing

private final class ArquivosEmMemoria: ArquivosDeAcompanhamento, @unchecked Sendable {
    private let estado = Mutex<(dados: [Rotina.ID: Acompanhamento], falharProximaGravacao: Bool)>(([:], false))

    func falharAoGravar(_ ativo: Bool) {
        estado.withLock { $0.falharProximaGravacao = ativo }
    }

    func ids() throws -> [Rotina.ID] {
        estado.withLock { Array($0.dados.keys) }
    }

    func carregar(_ id: Rotina.ID) throws -> Acompanhamento? {
        estado.withLock { $0.dados[id] }
    }

    func salvar(_ acompanhamento: Acompanhamento, id: Rotina.ID) throws {
        try estado.withLock { st in
            if st.falharProximaGravacao {
                throw NSError(domain: "disco", code: 28, userInfo: [NSLocalizedDescriptionKey: "Disco cheio"])
            }
            st.dados[id] = acompanhamento
        }
    }

    func apagar(_ id: Rotina.ID) throws {
        estado.withLock { _ = $0.dados.removeValue(forKey: id) }
    }
}

private final class FonteFalsaDeAcompanhamento: FontesDeAcompanhamento, @unchecked Sendable {
    private let fila = Mutex<[Result<ResultadoDaFonte, any Error>]>([])
    private let contaValor = Mutex("octocat")
    private let pausaAntesDeResponder = Mutex<Bool>(false)

    func enfileirar(_ item: Result<ResultadoDaFonte, any Error>) {
        fila.withLock { $0.append(item) }
    }

    func definirConta(_ c: String) {
        contaValor.withLock { $0 = c }
    }

    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try proximo()
    }

    func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try proximo()
    }

    func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try proximo()
    }

    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String {
        contaValor.withLock { $0 }
    }

    private func proximo() throws -> ResultadoDaFonte {
        try fila.withLock { lista in
            guard !lista.isEmpty else {
                throw ErroDeFonteDeAcompanhamento.erroPassageiro("Sem resposta configurada")
            }
            return try lista.removeFirst().get()
        }
    }
}

private final class ArquivoDeRotinasEmMemoria: ArquivoDeRotinas, @unchecked Sendable {
    private let lista = Mutex<[Rotina]>([])
    func carregar() throws -> [Rotina] { lista.withLock { $0 } }
    func salvar(_ rotinas: [Rotina]) throws { lista.withLock { $0 = rotinas } }
}

@Suite("AcompanhadorTests")
struct AcompanhadorTests {
    private let repo = Repositorio("exemplo/app")!

    private func leituraPR(
        conta: String = "octocat", sha: String = "r1",
        checks: [(String, EstadoDoCheck)] = [("test", .emAndamento)],
        conflito: Bool = false
    ) -> ResultadoDaFonte {
        let tentativas = checks.map { nome, estado in
            TentativaDoPR(
                commit: sha, execucao: 1, tentativa: 1,
                check: .init(trabalho: .init(arquivo: "ci.yml", evento: "pull_request", nome: nome), estado: estado)
            )
        }
        let fatos = FatosDoPR(
            repo: repo, numero: 42, commit: sha, autor: "autor", situacao: .aberto,
            rascunho: true, conflito: conflito, atrasado: false, workflowAtivo: true,
            tentativas: tentativas, interacoes: []
        )
        return ResultadoDaFonte(
            leitura: .init(
                conta: conta,
                facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
                campos: .pr(fatos)
            ),
            pedidos: 5, respostas304: 0
        )
    }

    @Test func quedaAntesDaGravacaoRepeteLeituraEDepoisGaranteEntregaUnica() async throws {
        let relogio = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let arquivos = ArquivosEmMemoria()
        let fonte = FonteFalsaDeAcompanhamento()
        let acompanhador = Acompanhador(arquivos: arquivos, fontes: fonte, agora: { relogio.withLock { $0 } })
        let id = UUID()

        // Criação com check em andamento.
        fonte.enfileirar(.success(leituraPR(checks: [("test", .emAndamento)])))
        _ = try await acompanhador.criar(id, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao)

        // Falha de gravação na verificação quando o check falhou: estado antigo preservado, ZERO entregas despachadas!
        arquivos.falharAoGravar(true)
        fonte.enfileirar(.success(leituraPR(checks: [("test", .falha)])))
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let resFalhaGrav = await acompanhador.verificar(id, origem: .automatica)
        #expect(resFalhaGrav.erroDeGravacao != nil)
        #expect(resFalhaGrav.entregas.isEmpty)
        #expect(await acompanhador.pendentesParaDespachar().isEmpty)
        #expect(await acompanhador.retrato(id)?.falhaAoGravar != nil)

        // Disco volta: o fato persiste e agora grava e abre 1 entrega!
        arquivos.falharAoGravar(false)
        fonte.enfileirar(.success(leituraPR(checks: [("test", .falha)])))
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let resOk = await acompanhador.verificar(id, origem: .automatica)
        #expect(resOk.erroDeGravacao == nil)
        #expect(resOk.entregas.count == 1)
        let entregaID = try #require(resOk.entregas.first?.id)

        // Simula reinício com novo Acompanhador sobre os mesmos arquivos: recupera exatamente a mesma entrega!
        let reiniciado = Acompanhador(arquivos: arquivos, fontes: fonte, agora: { relogio.withLock { $0 } })
        await reiniciado.reconciliar(idsValidos: [id], cadastroLegivel: true)
        let pendentes = await reiniciado.pendentesParaDespachar()
        #expect(pendentes.count == 1)
        #expect(pendentes.first?.1.id == entregaID)

        // Registrar Assunto + Notificação conclui a entrega e não despacha novamente.
        let chatID = UUID()
        try await reiniciado.registrarAssunto(id, entrega: entregaID, assunto: chatID)
        try await reiniciado.registrarNotificacao(id, entrega: entregaID, estado: .aceita)
        #expect(await reiniciado.pendentesParaDespachar().isEmpty)
    }

    @Test func testarGravaSoHistoricoEExecutarAgoraPreservaProximaAutomatica() async throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let relogio = Mutex(t0)
        let arquivos = ArquivosEmMemoria()
        let fonte = FonteFalsaDeAcompanhamento()
        let rotinasArq = ArquivoDeRotinasEmMemoria()
        let agendador = Agendador(arquivo: rotinasArq, notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let acompanhador = Acompanhador(arquivos: arquivos, fontes: fonte, agora: { relogio.withLock { $0 } })

        let rotina = try Rotina(
            tipo: .acompanhamento, titulo: "PR #42", objetivo: "pronto",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0
        )
        fonte.enfileirar(.success(leituraPR(checks: [("test", .emAndamento)])))
        _ = try await agendador.criarAcompanhamento(rotina, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, no: acompanhador)
        let proximaAntes = try #require(try await agendador.ler().first?.proxima(agendador.limites))

        // Testar simula falha: devolve o que abriria, grava só Histórico (.teste), NÃO altera Referência/Condições/Entregas.
        let refAntes = await acompanhador.monitor(rotina.id)?.referencia
        fonte.enfileirar(.success(leituraPR(checks: [("test", .falha)])))
        relogio.withLock { $0 = $0.addingTimeInterval(300) }
        let previa = await acompanhador.testar(rotina.id)
        #expect(previa.completa)
        #expect(previa.abriu.count == 1)
        let depoisDoTeste = try #require(await acompanhador.monitor(rotina.id))
        #expect(depoisDoTeste.referencia == refAntes)
        #expect(depoisDoTeste.condicoesAbertas.isEmpty)
        #expect(depoisDoTeste.entregas.isEmpty)
        #expect(depoisDoTeste.historico.last?.origem == .teste)
        #expect(try await agendador.ler().first?.proxima(agendador.limites) == proximaAntes)

        // Executar agora (manual): aplica transições e gera Entrega, SEM deslocar a próxima automática no Agendador!
        fonte.enfileirar(.success(leituraPR(checks: [("test", .falha)])))
        relogio.withLock { $0 = $0.addingTimeInterval(60) }
        let manual = await acompanhador.verificar(rotina.id, origem: .manual)
        #expect(manual.entregas.count == 1)
        #expect(await acompanhador.monitor(rotina.id)?.condicoesAbertas.count == 1)
        #expect(try await agendador.ler().first?.proxima(agendador.limites) == proximaAntes)
    }

    @Test func contaTrocadaLimiteDeErrosSemAcessoExpiracaoPausaEPodaSemPerderDeduplicacao() async throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let relogio = Mutex(t0)
        let arquivos = ArquivosEmMemoria()
        let fonte = FonteFalsaDeAcompanhamento()
        let notificacoes = Mutex<[String]>([])
        let limites = LimitesDoAcompanhamento(errosSeguidos: 2, analises: 2, esperaPelosChecksEmMinutos: 15)
        let acompanhador = Acompanhador(
            arquivos: arquivos, fontes: fonte, limites: limites,
            notificar: { titulo, _ in notificacoes.withLock { $0.append(titulo) }; return true },
            agora: { relogio.withLock { $0 } }
        )

        // 1. Conta trocada -> para e só retoma com Recomeçar em nova geração.
        let id1 = UUID()
        fonte.enfileirar(.success(leituraPR(conta: "octocat")))
        _ = try await acompanhador.criar(id1, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao)
        fonte.enfileirar(.success(leituraPR(conta: "outra")))
        _ = await acompanhador.verificar(id1, origem: .automatica)
        #expect(await acompanhador.monitor(id1)?.estado == .parado(.contaMudou))
        let geracaoAntiga = await acompanhador.monitor(id1)?.geracao
        fonte.definirConta("outra")
        try await acompanhador.recomecar(id1)
        #expect(await acompanhador.monitor(id1)?.geracao != geracaoAntiga)
        #expect(await acompanhador.monitor(id1)?.conta == "outra")
        #expect(await acompanhador.monitor(id1)?.estado == .ativo)

        // 2. Limite de erros seguidos (2) -> para e notifica 1 vez; Tentar de novo mantém referência e geração.
        let id2 = UUID()
        fonte.enfileirar(.success(leituraPR()))
        _ = try await acompanhador.criar(id2, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao)
        let ref2 = await acompanhador.monitor(id2)?.referencia
        let ger2 = await acompanhador.monitor(id2)?.geracao
        fonte.enfileirar(.failure(ErroDeFonteDeAcompanhamento.erroPassageiro("500")))
        _ = await acompanhador.verificar(id2, origem: .manual)
        #expect(await acompanhador.monitor(id2)?.errosSeguidos == 1)
        fonte.enfileirar(.failure(ErroDeFonteDeAcompanhamento.erroPassageiro("502")))
        _ = await acompanhador.verificar(id2, origem: .manual)
        if case .parado(.errosNoMaximo) = await acompanhador.monitor(id2)?.estado {} else {
            Issue.record("Esperava parado por erros no máximo")
        }
        #expect(notificacoes.withLock { $0.count } == 1)
        try await acompanhador.tentarDeNovo(id2)
        #expect(await acompanhador.monitor(id2)?.errosSeguidos == 0)
        #expect(await acompanhador.monitor(id2)?.referencia == ref2)
        #expect(await acompanhador.monitor(id2)?.geracao == ger2)

        // 3. Sem acesso -> para imediatamente e notifica uma vez.
        fonte.enfileirar(.failure(ErroDeFonteDeAcompanhamento.semAcesso("401")))
        _ = await acompanhador.verificar(id2, origem: .manual)
        if case .parado(.semAcesso) = await acompanhador.monitor(id2)?.estado {} else {
            Issue.record("Esperava parado por sem acesso")
        }
        #expect(notificacoes.withLock { $0.count } == 2)

        // 4. Pausa seguida de retomada + Expiração no Agendador durante espera.
        let rotinasArq = ArquivoDeRotinasEmMemoria()
        let agendador = Agendador(arquivo: rotinasArq, notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let rotinaExp = try Rotina(
            tipo: .acompanhamento, titulo: "PR Expira", objetivo: "pronto",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido,
            fim: t0.addingTimeInterval(3600), criada: t0
        )
        fonte.enfileirar(.success(leituraPR()))
        _ = try await agendador.criarAcompanhamento(rotinaExp, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, no: acompanhador)
        try await agendador.pausarAcompanhamento(rotinaExp.id, no: acompanhador)
        #expect(await acompanhador.monitor(rotinaExp.id)?.estado == .pausado)
        try await agendador.retomarAcompanhamento(rotinaExp.id, no: acompanhador)
        #expect(await acompanhador.monitor(rotinaExp.id)?.estado == .ativo)

        // Avança o relógio além da validade: Agendador encerra sem chamar `acompanhar`!
        relogio.withLock { $0 = t0.addingTimeInterval(7200) }
        let chamouFonte = Mutex(false)
        _ = await agendador.verificar(
            acompanhar: { _, _ in chamouFonte.withLock { $0 = true }; return ResultadoDaVerificacao() },
            entregar: { _, _ in }
        )
        #expect(!chamouFonte.withLock { $0 })
        #expect(try await agendador.ler().first { $0.id == rotinaExp.id }?.encerrada == true)

        // 5. Poda de 200 execuções e 200 entregas finalizadas sem perder deduplicação de novidades!
        let idPoda = UUID()
        fonte.enfileirar(.success(ResultadoDaFonte(
            leitura: .init(conta: "publico", facetas: [.principal: .completa], campos: .rss(.init(itens: ["item-0"])))
        )))
        _ = try await acompanhador.criar(idPoda, alvo: .rss(url: "https://exemplo.org/rss"), criterio: .rss)
        for i in 1...210 {
            fonte.enfileirar(.success(ResultadoDaFonte(
                leitura: .init(conta: "publico", facetas: [.principal: .completa], campos: .rss(.init(itens: ["item-0", "item-\(i)"])))
            )))
            let res = await acompanhador.verificar(idPoda, origem: .manual)
            if let ent = res.entregas.first {
                try await acompanhador.registrarAssunto(idPoda, entrega: ent.id, assunto: UUID())
                try await acompanhador.registrarNotificacao(idPoda, entrega: ent.id, estado: .aceita)
            }
        }
        let monPodado = try #require(await acompanhador.monitor(idPoda))
        #expect(monPodado.historico.count == Acompanhamento.maximoDeHistorico)
        #expect(monPodado.entregas.count == Acompanhamento.maximoDeEntregasFinalizadas)
        // Reenviar item-1 (cujo histórico e entrega já foram podados) NÃO reabre entrega!
        fonte.enfileirar(.success(ResultadoDaFonte(
            leitura: .init(conta: "publico", facetas: [.principal: .completa], campos: .rss(.init(itens: ["item-0", "item-1"])))
        )))
        let rep = await acompanhador.verificar(idPoda, origem: .manual)
        #expect(rep.entregas.isEmpty)
    }

    // MARK: Reunião

    /// Req 17.19: a rotina acaba quando a reunião começa, e não quando ela ia começar.
    @Test func rotinaDeReuniaoSegueOHorarioNovo() async throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let relogio = Mutex(t0)
        let fonte = FonteDeReuniaoFalsa()
        let avisos = Mutex<[String]>([])
        let acompanhador = Acompanhador(arquivos: ArquivosEmMemoria(), fontes: fonte, agora: { relogio.withLock { $0 } })
        let agendador = Agendador(
            arquivo: ArquivoDeRotinasEmMemoria(), notificar: { titulo, _ in avisos.withLock { $0.append(titulo) }; return true },
            agora: { relogio.withLock { $0 } }
        )
        let hora: TimeInterval = 3_600
        let marcada = t0.addingTimeInterval(3 * hora)
        let alvo = AlvoDeAcompanhamento.reuniao(calendario: "Trabalho", evento: "Daily", ocorrencia: marcada)
        func criar(fim: Date? = nil) async throws -> Rotina.ID {
            fonte.inicio.withLock { $0 = marcada }
            let rotina = try agendador.montagem(fim: fim, criada: relogio.withLock { $0 })
            _ = try await agendador.criarAcompanhamento(rotina, alvo: alvo, criterio: .reuniao, no: acompanhador)
            return rotina.id
        }
        func rotina(_ id: Rotina.ID) async throws -> Rotina { try #require(try await agendador.ler().first { $0.id == id }) }
        func verificar(em data: Date) async {
            relogio.withLock { $0 = data }
            await agendador.verificar(
                acompanhar: { rotina, prevista in await acompanhador.verificar(rotina.id, origem: .automatica, previsto: prevista) },
                entregar: { _, _ in }
            )
        }

        let id = try await criar()
        #expect(try await rotina(id).fim == nil)
        #expect(try await rotina(id).expira(LimitesDasRotinas()) == marcada)

        // Adiada pouco antes da hora: a verificação da hora marcada percebe e a rotina continua.
        let adiada = marcada.addingTimeInterval(2 * hora)
        fonte.inicio.withLock { $0 = adiada }
        await verificar(em: marcada)
        #expect(try await rotina(id).ativa)
        #expect(try await rotina(id).expira(LimitesDasRotinas()) == adiada)
        // Adiada de novo, percebida por "Executar agora".
        let outroDia = marcada.addingTimeInterval(24 * hora)
        fonte.inicio.withLock { $0 = outroDia }
        await agendador.anotar(await acompanhador.verificar(id, origem: .manual), em: id)
        #expect(try await rotina(id).expira(LimitesDasRotinas()) == outroDia)
        // Recomeçar não perde qual é a reunião.
        try await acompanhador.recomecar(id, novaConta: "Trabalho")
        _ = await acompanhador.verificar(id, origem: .manual)
        #expect(fonte.anteriores.withLock { $0.last }??.inicio == outroDia)

        // Na hora, a agenda não responde. Ela tenta por um tempo, em vez de acabar sem saber.
        fonte.falha.withLock { $0 = true }
        await verificar(em: outroDia)
        #expect(try await rotina(id).ativa)
        fonte.falha.withLock { $0 = false }
        await verificar(em: outroDia.addingTimeInterval(2 * hora))
        #expect(try await rotina(id).encerrada)
        #expect(await acompanhador.monitor(id)?.estado == .concluido(.iniciada))
        #expect(avisos.withLock { $0.isEmpty })

        // Sem resposta por mais de uma hora, acaba.
        relogio.withLock { $0 = t0 }
        let muda = try await criar()
        fonte.falha.withLock { $0 = true }
        await verificar(em: marcada.addingTimeInterval(1.5 * hora))
        #expect(try await rotina(muda).encerrada)
        fonte.falha.withLock { $0 = false }

        // Se a pessoa disse até quando, isso vale mesmo que a reunião vá para depois.
        relogio.withLock { $0 = t0 }
        let comFim = try await criar(fim: t0.addingTimeInterval(2 * hora))
        fonte.inicio.withLock { $0 = outroDia }
        await verificar(em: t0.addingTimeInterval(hora))
        #expect(try await rotina(comFim).ativa)
        await verificar(em: t0.addingTimeInterval(2 * hora))
        #expect(try await rotina(comFim).encerrada)
    }
}

private extension Agendador {
    nonisolated func montagem(fim: Date?, criada: Date) throws -> Rotina {
        try Rotina(
            tipo: .acompanhamento, titulo: "Daily", objetivo: "Reunião", cron: ExpressaoCron("0,30 * * * *"), umaVez: false,
            origem: .pedido, fim: fim, criada: criada
        )
    }
}

private final class FonteDeReuniaoFalsa: FontesDeAcompanhamento, @unchecked Sendable {
    let inicio = Mutex(Date.distantPast)
    let falha = Mutex(false)
    let anteriores = Mutex<[FatosDeReuniao?]>([])

    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte { throw CancellationError() }
    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String { "Trabalho" }
    func lerReuniao(calendario: String, evento: String, ocorrencia: Date, anterior: FatosDeReuniao?) async throws -> ResultadoDaFonte {
        anteriores.withLock { $0.append(anterior) }
        if falha.withLock({ $0 }) { throw ErroDeFonteDeAcompanhamento.erroPassageiro("sem resposta") }
        return ResultadoDaFonte(leitura: .init(
            conta: calendario, facetas: [.principal: .completa],
            campos: .reuniao(FatosDeReuniao(
                calendario: calendario, evento: evento, ocorrencia: ocorrencia, inicio: inicio.withLock { $0 }, cancelada: false, identidade: "x"
            ))
        ))
    }
}
