import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

private final class FontePilotoFalsa: FontesDeAcompanhamento, @unchecked Sendable {
    let fila: Mutex<[Result<ResultadoDaFonte, any Error>]>
    let contaValor: Mutex<String>

    init(_ itens: [Result<ResultadoDaFonte, any Error>] = [], conta: String = "octocat") {
        fila = Mutex(itens)
        contaValor = Mutex(conta)
    }

    func enfileirar(_ item: Result<ResultadoDaFonte, any Error>) {
        fila.withLock { $0.append(item) }
    }

    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try fila.withLock { lista in
            guard !lista.isEmpty else { throw ErroDeFonteDeAcompanhamento.erroPassageiro("sem fila") }
            return try lista.removeFirst().get()
        }
    }

    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String { contaValor.withLock { $0 } }
}

private final class RotinasFalhavel: ArquivoDeRotinas, @unchecked Sendable {
    let base: RotinasEmArquivo
    let falharSalvar = Mutex(false)
    let falharCarregar = Mutex(false)

    init(arquivo: URL) { base = RotinasEmArquivo(arquivo: arquivo) }

    func carregar() throws -> [Rotina] {
        if falharCarregar.withLock({ $0 }) {
            throw NSError(domain: "rotinas", code: 1, userInfo: [NSLocalizedDescriptionKey: "cadastro ilegível"])
        }
        return try base.carregar()
    }

    func salvar(_ rotinas: [Rotina]) throws {
        if falharSalvar.withLock({ $0 }) {
            throw NSError(domain: "rotinas", code: 2, userInfo: [NSLocalizedDescriptionKey: "falha ao gravar cadastro"])
        }
        try base.salvar(rotinas)
    }
}

@Suite("PilotoPRPersistenciaTests")
struct PilotoPRPersistenciaTests {
    private let repo = Repositorio("exemplo/app")!

    private func pastaTemp(_ nome: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("piloto-\(nome)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func leituraPR(sha: String = "r1", checks: [(String, EstadoDoCheck)]) -> ResultadoDaFonte {
        let tentativas = checks.map { nome, estado in
            TentativaDoPR(
                commit: sha, execucao: 1, tentativa: 1,
                check: .init(trabalho: .init(arquivo: "ci.yml", evento: "pull_request", nome: nome), estado: estado)
            )
        }
        let fatos = FatosDoPR(
            repo: repo, numero: 42, commit: sha, autor: "autor", situacao: .aberto,
            rascunho: true, conflito: false, atrasado: false, workflowAtivo: true,
            tentativas: tentativas, interacoes: []
        )
        return ResultadoDaFonte(
            leitura: .init(
                conta: "octocat",
                facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
                campos: .pr(fatos)
            ),
            pedidos: 5, respostas304: 0
        )
    }

    @Test func arquivosPrivados0600CriacaoInterrompidaExclusaoOrfaosECadastroIlegivel() async throws {
        let dir = try pastaTemp("arquivos")
        defer { try? FileManager.default.removeItem(at: dir) }

        let pastaMonitores = dir.appendingPathComponent("acompanhamentos")
        let arqRotinas = RotinasFalhavel(arquivo: dir.appendingPathComponent("rotinas.json"))
        let arqMonitores = AcompanhamentosEmArquivo(pasta: pastaMonitores)
        let arqConsumo = ConsumoGlobalEmArquivo(arquivo: dir.appendingPathComponent("consumo-24h.json"))
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)

        let fonte = FontePilotoFalsa()
        let agendador = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, notificar: { _, _ in true }, agora: { t0 })
        let acompanhador = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { t0 })

        // 1. Interrupção na criação (monitor salvo, cadastro falha) -> limpa arquivo e não anuncia sucesso!
        let rotinaFalha = try Rotina(
            tipo: .acompanhamento, titulo: "PR Falha", objetivo: "pronto",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0
        )
        fonte.enfileirar(.success(leituraPR(checks: [("test", .emAndamento)])))
        arqRotinas.falharSalvar.withLock { $0 = true }
        await #expect(throws: Error.self) {
            _ = try await agendador.criarAcompanhamento(rotinaFalha, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, no: acompanhador)
        }
        #expect(try arqMonitores.ids().isEmpty)
        arqRotinas.falharSalvar.withLock { $0 = false }

        // 2. Criação normal -> arquivo de monitor e consumo nascem com permissão 0600!
        let rotinaOk = try Rotina(
            tipo: .acompanhamento, titulo: "PR #42", objetivo: "pronto",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0
        )
        fonte.enfileirar(.success(leituraPR(checks: [("test", .emAndamento)])))
        _ = try await agendador.criarAcompanhamento(rotinaOk, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, no: acompanhador)
        let permsMonitor = try FileManager.default.attributesOfItem(atPath: arqMonitores.arquivo(de: rotinaOk.id).path)[.posixPermissions] as? Int
        let permsConsumo = try FileManager.default.attributesOfItem(atPath: arqConsumo.arquivo.path)[.posixPermissions] as? Int
        #expect((permsMonitor ?? 0) & 0o777 == 0o600)
        #expect((permsConsumo ?? 0) & 0o777 == 0o600)

        // 3. Simula arquivo órfão deixado por exclusão interrompida + cadastro ilegível:
        let idOrfao = UUID()
        try arqMonitores.salvar(Acompanhamento(conta: "octocat", alvo: .pr(repo, numero: 99), criterio: .prontoParaRevisao), id: idOrfao)

        // Com cadastro ilegível, reconciliar suspende ciclos SEM apagar nenhum arquivo!
        arqRotinas.falharCarregar.withLock { $0 = true }
        let agendadorIlegivel = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, notificar: { _, _ in true }, agora: { t0 })
        let acompIlegivel = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { t0 })
        await agendadorIlegivel.reconciliarAcompanhamentos(com: acompIlegivel)
        #expect(Set(try arqMonitores.ids()) == [rotinaOk.id, idOrfao])
        #expect(await acompIlegivel.verificar(rotinaOk.id, origem: .automatica).recusada != nil)

        // 4. Com cadastro legível, reconciliar limpa o órfão e preserva o monitor válido!
        arqRotinas.falharCarregar.withLock { $0 = false }
        let agendadorLimpo = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, notificar: { _, _ in true }, agora: { t0 })
        let acompLimpo = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { t0 })
        await agendadorLimpo.reconciliarAcompanhamentos(com: acompLimpo)
        #expect(try arqMonitores.ids() == [rotinaOk.id])
        #expect(await acompLimpo.monitor(rotinaOk.id) != nil)

        // 5. Arquivo de monitor corrompido para APENAS aquele monitor, informando nome do arquivo!
        let rotinaCorrompida = try Rotina(
            tipo: .acompanhamento, titulo: "PR Corrompido", objetivo: "pronto",
            cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0
        )
        try await agendadorLimpo.criar(rotinaCorrompida)
        try Data("{json quebrado".utf8).write(to: arqMonitores.arquivo(de: rotinaCorrompida.id))
        let acompPosCorrupcao = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { t0 })
        await agendadorLimpo.reconciliarAcompanhamentos(com: acompPosCorrupcao)
        if case let .parado(.arquivoIlegivel(arquivo, _)) = await acompPosCorrupcao.monitor(rotinaCorrompida.id)?.estado {
            #expect(arquivo == "\(rotinaCorrompida.id.uuidString).json")
        } else {
            Issue.record("Esperava monitor corrompido parado com nome do arquivo")
        }
        #expect(await acompPosCorrupcao.monitor(rotinaOk.id)?.estado == .ativo)
    }

    @Test func migracaoUnicaRotinaAntigaSemMonitorRotinaUnicaRemovidaEDisputaPelaUltimaVaga() async throws {
        let dir = try pastaTemp("consumo")
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let arqRotinas = RotinasEmArquivo(arquivo: dir.appendingPathComponent("rotinas.json"))
        let arqConsumo = ConsumoGlobalEmArquivo(arquivo: dir.appendingPathComponent("consumo-24h.json"))
        let arqMonitores = AcompanhamentosEmArquivo(pasta: dir.appendingPathComponent("acompanhamentos"))

        // Rotina legada com 2 execuções recentes (mesmo timestamp duplicado), não vencida agora, e sem arquivo de monitor.
        var legada = try Rotina(
            tipo: .alerta, titulo: "Alerta legado", objetivo: "conferir",
            cron: ExpressaoCron("30 * * * *"), umaVez: false, origem: .pedido, criada: t0.addingTimeInterval(-3600)
        )
        legada.comecar(em: t0.addingTimeInterval(-100))
        legada.comecar(em: t0.addingTimeInterval(-100))
        // Rotina de uma vez que será removida após rodar.
        let unica = try Rotina(
            tipo: .alerta, titulo: "Uma vez", objetivo: "conferir",
            cron: ExpressaoCron("0 * * * *"), umaVez: true, origem: .pedido, criada: t0.addingTimeInterval(-3700)
        )
        try arqRotinas.salvar([legada, unica])

        let limites = LimitesDasRotinas(execucoesPorDia: 4)
        let ag1 = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, limites: limites, notificar: { _, _ in true }, agora: { t0 })
        let lidas = try await ag1.ler()
        #expect(lidas.count == 2)
        // Migrou preservando multiplicidade (2 execuções).
        #expect(await ag1.consumoAtual(em: t0) == 2)

        // Reinicia: migração NÃO se repete!
        let ag2 = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, limites: limites, notificar: { _, _ in true }, agora: { t0 })
        _ = try await ag2.ler()
        #expect(await ag2.consumoAtual(em: t0) == 2)

        // Reconciliar não exige arquivo de monitor para rotinas legadas!
        let acomp = Acompanhador(arquivos: arqMonitores, fontes: FontePilotoFalsa(), agora: { t0 })
        await ag2.reconciliarAcompanhamentos(com: acomp)
        #expect(try arqMonitores.ids().isEmpty)

        // Rotina única roda, consome 1 vaga (total 3/4) e é removida; o débito PERMANECE no consumo global!
        _ = await ag2.trabalhar(
            preparar: { _ in .nada(motivo: "ok") },
            entregar: { _, _ in true }
        )
        #expect(try await ag2.ler().contains { $0.id == unica.id } == false)
        #expect(await ag2.consumoAtual(em: t0) == 3)

        // Duas solicitações concorrentes disputam a ÚLTIMA vaga (4/4): exatamente UMA vence!
        let idA = UUID(), idB = UUID()
        async let rA = ag2.reservarVaga(id: idA, em: t0)
        async let rB = ag2.reservarVaga(id: idB, em: t0)
        let resultados = await [rA, rB]
        #expect(resultados.count { $0 == .reservada } == 1)
        #expect(resultados.count { if case .semVaga = $0 { return true }; return false } == 1)
    }

    @Test func analiseRecuperavelReiniciosAntesEDepoisDe6HorasENenhumaSegundaChamadaIncerta() async throws {
        let dir = try pastaTemp("analise")
        defer { try? FileManager.default.removeItem(at: dir) }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let relogio = Mutex(t0)
        let arqRotinas = RotinasEmArquivo(arquivo: dir.appendingPathComponent("rotinas.json"))
        let arqMonitores = AcompanhamentosEmArquivo(pasta: dir.appendingPathComponent("acompanhamentos"))
        let arqConsumo = ConsumoGlobalEmArquivo(arquivo: dir.appendingPathComponent("consumo-24h.json"))
        let fonte = FontePilotoFalsa()

        // 1. Espera de cota: reiniciar ANTES de 6h continua esperando; reiniciar DEPOIS de 6h cai para texto local!
        let agCheio = Agendador(
            arquivo: arqRotinas, arquivoDeConsumo: arqConsumo,
            limites: LimitesDasRotinas(execucoesPorDia: 1),
            notificar: { _, _ in true }, agora: { relogio.withLock { $0 } }
        )
        let acomp1 = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { relogio.withLock { $0 } })
        let r1 = try Rotina(tipo: .acompanhamento, titulo: "PR Analise", objetivo: "pronto", cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0)
        fonte.enfileirar(.success(leituraPR(checks: [("test", .emAndamento)])))
        _ = try await agCheio.criarAcompanhamento(r1, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, pedeAnalise: true, no: acomp1)

        // Ocupa a única vaga global de 24h.
        let ocupadoID = UUID()
        #expect(await agCheio.reservarVaga(id: ocupadoID, em: t0) == .reservada)
        try await agCheio.confirmarInicio(id: ocupadoID, em: t0)

        // Gera entrega que pede análise.
        fonte.enfileirar(.success(leituraPR(checks: [("test", .falha)])))
        let verif = await acomp1.verificar(r1.id, origem: .manual)
        let ent1 = try #require(verif.entregas.first)
        #expect(ent1.estado == .aguardandoAnalise)

        let chamadasModelo = Mutex(0)
        let exec1 = ExecutorDeAnalise(chamada: { _, _ in
            chamadasModelo.withLock { $0 += 1 }
            return ResultadoDaAnalise(texto: "Explicação do Claude", consumo: 1200)
        }, agora: { relogio.withLock { $0 } })

        // Tenta processar: sem vaga -> fica esperando cota.
        #expect(await exec1.processar(rotinaID: r1.id, entregaID: ent1.id, acompanhador: acomp1, agendador: agCheio) == nil)

        // Reinício 5 horas depois (antes de 6h): continua esperando cota!
        relogio.withLock { $0 = t0.addingTimeInterval(5 * 3600) }
        let agAntes6h = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, limites: LimitesDasRotinas(execucoesPorDia: 1), notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let acompAntes6h = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { relogio.withLock { $0 } })
        await agAntes6h.reconciliarAcompanhamentos(com: acompAntes6h)
        #expect(await exec1.processar(rotinaID: r1.id, entregaID: ent1.id, acompanhador: acompAntes6h, agendador: agAntes6h) == nil)
        #expect(chamadasModelo.withLock { $0 } == 0)

        // Reinício 6h01 depois (após 6h): cai para texto em código sem chamar o modelo!
        relogio.withLock { $0 = t0.addingTimeInterval(6 * 3600 + 60) }
        let agApos6h = Agendador(arquivo: arqRotinas, arquivoDeConsumo: arqConsumo, limites: LimitesDasRotinas(execucoesPorDia: 1), notificar: { _, _ in true }, agora: { relogio.withLock { $0 } })
        let acompApos6h = Acompanhador(arquivos: arqMonitores, fontes: fonte, agora: { relogio.withLock { $0 } })
        await agApos6h.reconciliarAcompanhamentos(com: acompApos6h)
        let fallback6h = await exec1.processar(rotinaID: r1.id, entregaID: ent1.id, acompanhador: acompApos6h, agendador: agApos6h)
        #expect(fallback6h?.estado == .pronta)
        #expect(fallback6h?.motivoDaAnalise?.contains("6 horas") == true)
        #expect(chamadasModelo.withLock { $0 } == 0)

        // 2. Queda após reserva global, após débito global, após início local e após resultado:
        //    Nenhuma segunda chamada se o início ficou incerto!
        struct QuedaSimulada: Error {}
        let casos: [(String, ExecutorDeAnalise.PassoDeAnalise, Int, Bool)] = [
            // (nome, passoDeQueda, chamadasEsperadas, deveChamarDepoisDeReconciliar)
            ("aposReserva", .aposVinculoNoMonitor, 0, true),
            ("aposDebito", .aposDebitoGlobal, 0, false),
            ("aposInicioLocal", .aposInicioLocalAntesDoModelo, 0, false),
            ("aposResultado", .aposResultadoAntesDeSalvar, 1, false),
        ]

        for (nome, passo, esperadasAntes, podeRodarDepois) in casos {
            let sub = try pastaTemp("queda-\(nome)")
            defer { try? FileManager.default.removeItem(at: sub) }
            let subRot = RotinasEmArquivo(arquivo: sub.appendingPathComponent("rotinas.json"))
            let subMon = AcompanhamentosEmArquivo(pasta: sub.appendingPathComponent("acompanhamentos"))
            let subCon = ConsumoGlobalEmArquivo(arquivo: sub.appendingPathComponent("consumo-24h.json"))
            let subFonte = FontePilotoFalsa([
                .success(leituraPR(checks: [("test", .emAndamento)])),
                .success(leituraPR(checks: [("test", .falha)])),
            ])
            let ag = Agendador(arquivo: subRot, arquivoDeConsumo: subCon, limites: LimitesDasRotinas(execucoesPorDia: 5), notificar: { _, _ in true }, agora: { t0 })
            let ac = Acompanhador(arquivos: subMon, fontes: subFonte, agora: { t0 })
            let rot = try Rotina(tipo: .acompanhamento, titulo: nome, objetivo: "pronto", cron: ExpressaoCron("0,30 * * * *"), umaVez: false, origem: .pedido, criada: t0)
            _ = try await ag.criarAcompanhamento(rot, alvo: .pr(repo, numero: 42), criterio: .prontoParaRevisao, pedeAnalise: true, no: ac)
            let ent = try #require(await ac.verificar(rot.id, origem: .manual).entregas.first)

            let contador = Mutex(0)
            let exec = ExecutorDeAnalise(chamada: { _, _ in
                contador.withLock { $0 += 1 }
                return ResultadoDaAnalise(texto: "OK \(nome)", consumo: 500)
            }, agora: { t0 })

            _ = await exec.processar(rotinaID: rot.id, entregaID: ent.id, acompanhador: ac, agendador: ag) { p in
                if p == passo { throw QuedaSimulada() }
            }
            #expect(contador.withLock { $0 } == esperadasAntes)

            // Simula reinício e reconciliação:
            let agPos = Agendador(arquivo: subRot, arquivoDeConsumo: subCon, limites: LimitesDasRotinas(execucoesPorDia: 5), notificar: { _, _ in true }, agora: { t0 })
            let acPos = Acompanhador(arquivos: subMon, fontes: subFonte, agora: { t0 })
            await agPos.reconciliarAcompanhamentos(com: acPos)
            await exec.reconciliar(acompanhador: acPos, agendador: agPos)

            let aposReconciliar = await exec.processar(rotinaID: rot.id, entregaID: ent.id, acompanhador: acPos, agendador: agPos)
            if podeRodarDepois {
                #expect(aposReconciliar?.analise == .concluida)
                #expect(contador.withLock { $0 } == 1)
            } else {
                // Início incerto ou resultado não salvo: reconciliação já resolveu para texto local e NÃO chama o modelo de novo!
                #expect(aposReconciliar == nil)
                let final = try #require(await acPos.monitor(rot.id)?.entregas.first { $0.id == ent.id })
                #expect(final.estado == .pronta)
                #expect(final.consumoDesconhecido == true)
                #expect(contador.withLock { $0 } == esperadasAntes)
            }
        }
    }
}
