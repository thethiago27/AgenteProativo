import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing

private final class PlanosEmMemoria: ArquivoDePlanos, @unchecked Sendable {
    private let mapa = Mutex<[UUID: Plano]>([:])
    func listar() throws -> [Plano] { mapa.withLock { Array($0.values) } }
    func carregar(_ id: UUID) throws -> Plano? { mapa.withLock { $0[id] } }
    func salvar(_ plano: Plano) throws { mapa.withLock { $0[plano.id] = plano } }
    func apagar(_ id: UUID) throws { mapa.withLock { $0[id] = nil } }
}

private final class ExecutorFalso: ExecutorDeEtapa, @unchecked Sendable {
    let pedidos = Mutex<[Evento]>([])
    let estado = Mutex<Estado>(Estado())
    let retirados = Mutex<[Set<Evento.ID>]>([])

    func retirar(_ ids: Set<Evento.ID>) async throws { retirados.withLock { $0.append(ids) } }

    func pedir(_ evento: Evento) async throws {
        pedidos.withLock { $0.append(evento) }
    }

    func estadoDoAgente() async -> Estado {
        estado.withLock { $0 }
    }
}

private final class EvidenciasFalsas: LeitorDeEvidencias, @unchecked Sendable {
    let prPorMarca = Mutex<[String: EstadoDoPRVerificado]>([:])
    let prPorNumero = Mutex<[Int: EstadoDoPRVerificado]>([:])
    let ciPorNumero = Mutex<[Int: ResultadoDeCIVerificado]>([:])
    let testesPorNumero = Mutex<[Int: EvidenciaDeTestes]>([:])
    let erroNoCI = Mutex<ErroDeEvidencia?>(nil)
    let erroNaMarca = Mutex<ErroDeEvidencia?>(nil)
    /// Roda uma vez, no meio da leitura do CI: é quando a pessoa mexe no plano.
    let noMeioDoCI = Mutex<(@Sendable () async throws -> Void)?>(nil)

    func buscarPRPorMarca(em repositorio: Repositorio, marca: String) async throws -> EstadoDoPRVerificado? {
        if let erro = erroNaMarca.withLock({ $0 }) { throw erro }
        return prPorMarca.withLock { $0[marca] }
    }

    func estadoDoPR(em repositorio: Repositorio, numero: Int) async throws -> EstadoDoPRVerificado {
        if let pr = prPorNumero.withLock({ $0[numero] }) { return pr }
        throw ErroDeEvidencia.erroPassageiro("PR #\(numero) ausente no falso")
    }

    func ciDoPR(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> ResultadoDeCIVerificado {
        let interrupcao = noMeioDoCI.withLock { atual in
            defer { atual = nil }
            return atual
        }
        try await interrupcao?()
        if let erro = erroNoCI.withLock({ $0 }) { throw erro }
        return ciPorNumero.withLock { $0[numero] } ?? .semEvidencia(motivo: "Sem CI")
    }

    func evidenciasDeTestes(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> EvidenciaDeTestes {
        testesPorNumero.withLock { $0[numero] } ?? .semEvidencia(motivo: "Sem evidência de testes")
    }
}

@Suite("CondutorTests")
struct CondutorTests {
    private let repo = Repositorio("dono/app")!

    @Test func executorQueDeclaraSucessoSemEvidenciaNaoConcluiPlano() async throws {
        let arquivos = PlanosEmMemoria()
        let executor = ExecutorFalso()
        let evidencias = EvidenciasFalsas()
        let avisos = Mutex<[String]>([])

        let condutor = Condutor(
            arquivo: arquivos, executor: executor, evidencias: evidencias,
            avisar: { titulo, _, _ in
                avisos.withLock { $0.append(titulo) }
                return UUID()
            }
        )

        let etapa = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "Corrigir parser",
            criterios: [.prEmRascunho, .ciAprovado], dependeDe: [], orcamentoDeTentativas: 1
        )
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Melhorar parser", etapas: [etapa])

        // Confirmação dupla cria um único plano (Req 19.10).
        _ = try await condutor.criar(plano)
        _ = try await condutor.criar(plano)
        #expect(try await condutor.listar().count == 1)

        let pedido = try #require(executor.pedidos.withLock { $0.first })
        #expect(pedido.exigirRascunho == true)
        #expect(pedido.marcaDaEtapa == Plano.marca(plano: plano.id, etapa: etapa.id, tentativa: 1))

        // Executor alega sucesso ("Tudo pronto e aprovado!"), mas não há PR nem CI na fonte.
        try await condutor.aoTerminarTarefa(
            eventoId: pedido.id, situacao: .semMudanca,
            detalhe: "Tudo pronto e aprovado!", pr: nil
        )

        let atualizado = try #require(try await condutor.plano(plano.id))
        #expect(atualizado.situacao == .ativo)
        #expect(atualizado.etapas[0].estado == .bloqueada)
        #expect(atualizado.etapas[0].veredito == .semEvidencia)
        #expect(!avisos.withLock { $0 }.contains { $0.contains("concluído") })
    }

    @Test func reinicioDepoisDeCriarPRAchaPelaMarcaSemDuplicarEntrega() async throws {
        let arquivos = PlanosEmMemoria()
        let executor = ExecutorFalso()
        let evidencias = EvidenciasFalsas()

        let etapa = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "Adicionar validação",
            criterios: [.prEmRascunho, .ciAprovado], dependeDe: [], orcamentoDeTentativas: 2
        )
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Validação", etapas: [etapa])

        let condutor1 = Condutor(arquivo: arquivos, executor: executor, evidencias: evidencias)
        _ = try await condutor1.criar(plano)
        #expect(executor.pedidos.withLock { $0.count } == 1)
        let marca = Plano.marca(plano: plano.id, etapa: etapa.id, tentativa: 1)

        // Simula queda: fila do Agente vazia, mas PR já foi criado no GitHub com a Marca e CI pendente.
        let prVerificado = EstadoDoPRVerificado(
            repositorio: repo, numero: 77, url: "https://github.com/dono/app/pull/77",
            branch: "agente/adicionar-validacao-1234", sha: "sha-inicial", aberto: true, rascunho: true, autor: "bot"
        )
        evidencias.prPorMarca.withLock { $0[marca] = prVerificado }
        evidencias.prPorNumero.withLock { $0[77] = prVerificado }
        evidencias.ciPorNumero.withLock { $0[77] = .pendente(motivo: "CI rodando", proximoEvento: "conclusão do CI") }

        let condutor2 = Condutor(arquivo: arquivos, executor: executor, evidencias: evidencias)
        try await condutor2.reconciliar()

        // Não reentregou ao Agente; recuperou PR #77 e colocou em aguardandoVerificacao!
        #expect(executor.pedidos.withLock { $0.count } == 1)
        let recuperado = try #require(try await condutor2.plano(plano.id))
        #expect(recuperado.etapas[0].pr?.numero == 77)
        #expect(recuperado.etapas[0].estado == .aguardandoVerificacao)
        #expect(recuperado.etapas[0].veredito == .pendente)
    }

    @Test func commitNovoAposCIVerdeVoltaEtapaEAprovacaoObsoletaNaoConta() async throws {
        let arquivos = PlanosEmMemoria()
        let executor = ExecutorFalso()
        let evidencias = EvidenciasFalsas()
        let agoraRef = Mutex(Date(timeIntervalSince1970: 1_800_000_000))

        let etapa1 = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "Etapa 1",
            criterios: [.prEmRascunho, .ciAprovado], dependeDe: [], orcamentoDeTentativas: 2
        )
        let etapa2 = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "Etapa 2 com decisão humana",
            criterios: [.decisaoHumana], dependeDe: [etapa1.id], orcamentoDeTentativas: 2
        )
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Plano com 2 etapas", etapas: [etapa1, etapa2])

        let condutor = Condutor(
            arquivo: arquivos, executor: executor, evidencias: evidencias,
            agora: { agoraRef.withLock { $0 } }
        )
        _ = try await condutor.criar(plano)
        let pedido1 = try #require(executor.pedidos.withLock { $0.first })

        // Etapa 1 passa em rascunho + CI no sha-1.
        let pr1 = PullRequest(numero: 10, url: "https://github.com/dono/app/pull/10", branch: "agente/e1")
        evidencias.prPorNumero.withLock {
            $0[10] = EstadoDoPRVerificado(
                repositorio: repo, numero: 10, url: pr1.url, branch: pr1.branch,
                sha: "sha-1", aberto: true, rascunho: true, autor: "bot"
            )
        }
        evidencias.ciPorNumero.withLock { $0[10] = .aprovado(motivo: "CI verde") }
        try await condutor.aoTerminarTarefa(eventoId: pedido1.id, situacao: .publicado, detalhe: "ok", pr: pr1)

        var estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[0].estado == .aprovada)
        #expect(estado.etapas[1].estado == .emExecucao)

        // Commit novo no PR da Etapa 1 antes de o Plano terminar (sha-2 com CI pendente).
        evidencias.prPorNumero.withLock {
            $0[10] = EstadoDoPRVerificado(
                repositorio: repo, numero: 10, url: pr1.url, branch: pr1.branch,
                sha: "sha-2", aberto: true, rascunho: true, autor: "bot"
            )
        }
        evidencias.ciPorNumero.withLock { $0[10] = .pendente(motivo: "Rodando no sha-2", proximoEvento: "CI") }
        try await condutor.verificar(planoId: plano.id, forcar: true)

        estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[0].estado == .aguardandoVerificacao)
        #expect(estado.etapas[0].commitObservado == "sha-2")
        #expect(estado.situacao == .ativo)

        // Etapa 1 volta a passar no sha-2; Etapa 2 termina e aguarda decisão humana.
        evidencias.ciPorNumero.withLock { $0[10] = .aprovado(motivo: "CI verde sha-2") }
        let pedido2 = try #require(executor.pedidos.withLock { $0.last })
        try await condutor.aoTerminarTarefa(eventoId: pedido2.id, situacao: .semMudanca, detalhe: "pronto", pr: nil)

        estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[0].estado == .aprovada)
        #expect(estado.etapas[1].estado == .aguardandoVerificacao)
        #expect(estado.etapas[1].veredito == .pendente)

        // Aprovação humana com alvo diferente (obsoleta) NÃO aprova!
        var comAprovacaoAntiga = estado
        comAprovacaoAntiga.aprovacoes.append(DecisaoHumanaAprovada(
            planoId: plano.id, versaoDoPlano: plano.versao, etapaId: etapa2.id,
            alvo: "dono/app@sha-obsoleto", aprovadaEm: agoraRef.withLock { $0 }
        ))
        try arquivos.salvar(comAprovacaoAntiga)
        let condutorNovo = Condutor(
            arquivo: arquivos, executor: executor, evidencias: evidencias,
            agora: { agoraRef.withLock { $0 } }
        )
        try await condutorNovo.verificar(planoId: plano.id, forcar: true)
        estado = try #require(try await condutorNovo.plano(plano.id))
        #expect(estado.etapas[1].veredito == .pendente)
        #expect(estado.etapas[1].motivo?.contains("obsoleta") == true)

        // Aprovação humana do alvo e versão atuais conclui o Plano!
        try await condutorNovo.aprovarDecisaoHumana(planoId: plano.id, etapaId: etapa2.id)
        estado = try #require(try await condutorNovo.plano(plano.id))
        #expect(estado.situacao == .concluido)
        #expect(estado.etapas.allSatisfy { $0.estado == .aprovada && $0.veredito == .aprovado })

        // Poda após 90 dias remove plano terminal, mantendo ativos.
        agoraRef.withLock { $0 = $0.addingTimeInterval(91 * 86_400) }
        try await condutorNovo.reconciliar()
        #expect(try await condutorNovo.plano(plano.id) == nil)
    }

    @Test func etapaBloqueadaPorPublicacaoNaoTravaIndependenteERetomarSomaTentativa() async throws {
        let arquivos = PlanosEmMemoria()
        let executor = ExecutorFalso()
        let evidencias = EvidenciasFalsas()
        let condutor = Condutor(arquivo: arquivos, executor: executor, evidencias: evidencias)

        let e1 = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "Etapa A", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 3)
        let e2 = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "Etapa B", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Paralelo", etapas: [e1, e2])

        _ = try await condutor.criar(plano)
        let pedidos = executor.pedidos.withLock { $0 }
        #expect(pedidos.count == 2)

        // Etapa A sofre bloqueio de rascunho HTTP 422 -> bloqueada SEM retentativa automática!
        try await condutor.aoTerminarTarefa(
            eventoId: pedidos[0].id, situacao: .falhou,
            detalhe: ErroDePublicacaoDeEtapa.rascunhoRecusado("HTTP 422").description, pr: nil
        )
        var estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[0].estado == .bloqueada)
        #expect(estado.etapas[0].tentativas == 1)
        #expect(executor.pedidos.withLock { $0.count } == 2)

        // Etapa B independente segue e aprova normalmente.
        let prB = PullRequest(numero: 20, url: "https://github.com/dono/app/pull/20", branch: "agente/b")
        evidencias.prPorNumero.withLock {
            $0[20] = EstadoDoPRVerificado(
                repositorio: repo, numero: 20, url: prB.url, branch: prB.branch,
                sha: "sha-b", aberto: true, rascunho: true, autor: "bot"
            )
        }
        try await condutor.aoTerminarTarefa(eventoId: pedidos[1].id, situacao: .publicado, detalhe: "ok", pr: prB)
        estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[1].estado == .aprovada)

        // Retomar Etapa A soma 1 ao orçamento e reentrega.
        try await condutor.retomarEtapa(planoId: plano.id, etapaId: e1.id)
        estado = try #require(try await condutor.plano(plano.id))
        #expect(estado.etapas[0].orcamentoDeTentativas == 4)
        #expect(estado.etapas[0].estado == .emExecucao)
        #expect(executor.pedidos.withLock { $0.count } == 3)
    }

    // MARK: Mudanças no meio de uma verificação

    /// Um plano de uma etapa, com o PR já publicado e o CI ainda rodando.
    private func planoComCI(
        criterios: [CriterioDeAceite] = [.ciAprovado], orcamento: Int = 2, _ executor: ExecutorFalso, _ evidencias: EvidenciasFalsas,
        avisar: @escaping @Sendable (String, String, UUID?) async -> UUID? = { _, _, _ in nil }
    ) async throws -> (condutor: Condutor, plano: Plano) {
        let etapa = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "Etapa única", criterios: criterios, dependeDe: [], orcamentoDeTentativas: orcamento
        )
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Plano", etapas: [etapa])
        let condutor = Condutor(arquivo: PlanosEmMemoria(), executor: executor, evidencias: evidencias, avisar: avisar)
        _ = try await condutor.criar(plano)
        evidencias.prPorNumero.withLock {
            $0[7] = EstadoDoPRVerificado(
                repositorio: repo, numero: 7, url: "u", branch: "agente/e", sha: "sha-7", aberto: true, rascunho: true, autor: "bot"
            )
        }
        evidencias.ciPorNumero.withLock { $0[7] = .pendente(motivo: "rodando", proximoEvento: "CI") }
        let pedido = try #require(executor.pedidos.withLock { $0.first })
        try await condutor.aoTerminarTarefa(
            eventoId: pedido.id, situacao: .publicado, detalhe: "ok", pr: PullRequest(numero: 7, url: "u", branch: "agente/e")
        )
        return (condutor, plano)
    }

    @Test func cancelarNoMeioDaVerificacaoNaoSeDesfaz() async throws {
        let (executor, evidencias) = (ExecutorFalso(), EvidenciasFalsas())
        let avisos = Mutex<[String]>([])
        let (condutor, plano) = try await planoComCI(executor, evidencias) { titulo, _, _ in
            avisos.withLock { $0.append(titulo) }
            return UUID()
        }
        evidencias.ciPorNumero.withLock { $0[7] = .reprovado(motivo: "quebrou") }
        evidencias.noMeioDoCI.withLock { $0 = { try await condutor.cancelar(planoId: plano.id) } }
        try await condutor.verificar(planoId: plano.id, forcar: true)

        let depois = try #require(try await condutor.plano(plano.id))
        #expect(depois.situacao == .cancelado)
        #expect(depois.encerradoEm != nil)
        // Nada novo para o agente, nem aviso de um plano que a pessoa encerrou.
        #expect(executor.pedidos.withLock { $0.count } == 1)
        #expect(avisos.withLock { $0 }.isEmpty)
    }

    @Test func pausarNoMeioDaVerificacaoSeguraAEtapaSeguinte() async throws {
        let (executor, evidencias) = (ExecutorFalso(), EvidenciasFalsas())
        let (condutor, plano) = try await planoComCI(executor, evidencias)
        evidencias.ciPorNumero.withLock { $0[7] = .reprovado(motivo: "quebrou") }
        evidencias.noMeioDoCI.withLock { $0 = { try await condutor.pausar(planoId: plano.id) } }
        try await condutor.verificar(planoId: plano.id, forcar: true)
        #expect(try await condutor.plano(plano.id)?.situacao == .pausado)
        #expect(executor.pedidos.withLock { $0.count } == 1)

        // Ao retomar, a verificação descartada é refeita.
        try await condutor.retomarPlano(planoId: plano.id)
        #expect(try await condutor.plano(plano.id)?.etapas[0].tentativas == 2)
        #expect(executor.pedidos.withLock { $0.count } == 2)
    }

    @Test func aprovacaoDadaNoMeioDaVerificacaoNaoSePerde() async throws {
        let (executor, evidencias) = (ExecutorFalso(), EvidenciasFalsas())
        let (condutor, plano) = try await planoComCI(criterios: [.ciAprovado, .decisaoHumana], executor, evidencias)
        evidencias.ciPorNumero.withLock { $0[7] = .aprovado(motivo: "verde") }
        evidencias.noMeioDoCI.withLock { $0 = { try await condutor.aprovarDecisaoHumana(planoId: plano.id, etapaId: plano.etapas[0].id) } }
        try await condutor.verificar(planoId: plano.id, forcar: true)

        let depois = try #require(try await condutor.plano(plano.id))
        #expect(depois.aprovacoes.count == 1)
        #expect(depois.situacao == .concluido)
    }

    @Test func verificacoesSobrepostasEntregamAEtapaUmaVez() async throws {
        let (executor, evidencias) = (ExecutorFalso(), EvidenciasFalsas())
        let avisos = Mutex(0)
        let (condutor, plano) = try await planoComCI(executor, evidencias) { _, _, _ in
            avisos.withLock { $0 += 1 }
            return UUID()
        }
        evidencias.ciPorNumero.withLock { $0[7] = .reprovado(motivo: "quebrou") }
        evidencias.noMeioDoCI.withLock { $0 = { try await condutor.verificar(planoId: plano.id, forcar: true) } }
        try await condutor.verificar(planoId: plano.id, forcar: true)

        #expect(try await condutor.plano(plano.id)?.etapas[0].tentativas == 2)
        #expect(executor.pedidos.withLock { $0.map(\.id) }.count == 2)
        #expect(avisos.withLock { $0 } == 0)
    }

    // MARK: Fila do Agente

    @Test func pararOPlanoTiraDaFilaOQueNaoComecou() async throws {
        for cancelar in [true, false] {
            let executor = ExecutorFalso()
            let condutor = Condutor(arquivo: PlanosEmMemoria(), executor: executor, evidencias: EvidenciasFalsas())
            let etapas = ["A", "B"].map {
                Etapa(id: UUID(), repositorio: repo, resultadoEsperado: $0, criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)
            }
            let plano = Plano(id: UUID(), versao: 1, objetivo: "Paralelo", etapas: etapas)
            _ = try await condutor.criar(plano)
            let pedidos = executor.pedidos.withLock { $0.map(\.id) }
            if cancelar { try await condutor.cancelar(planoId: plano.id) } else { try await condutor.pausar(planoId: plano.id) }
            #expect(executor.retirados.withLock { $0 } == [Set(pedidos)])

            // Ao retomar, os mesmos pedidos voltam, sem gastar tentativa. Cancelado não volta.
            try await condutor.retomarPlano(planoId: plano.id)
            #expect(executor.pedidos.withLock { $0.map(\.id) }.sorted() == (cancelar ? pedidos : pedidos + pedidos).sorted())
            #expect(try await condutor.plano(plano.id)?.etapas.map(\.tentativas) == [1, 1])
        }
    }

    @Test func aoReabrirSoVoltaAFilaOQueEDePlanoAtivo() async throws {
        let (arquivos, executor) = (PlanosEmMemoria(), ExecutorFalso())
        let antes = Condutor(arquivo: arquivos, executor: executor, evidencias: EvidenciasFalsas())
        let etapa = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "A", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)
        let plano = Plano(id: UUID(), versao: 1, objetivo: "P", etapas: [etapa])
        _ = try await antes.criar(plano)
        // O app fechou logo depois de gravar o cancelamento, com a tarefa ainda na fila.
        var cancelado = try #require(try arquivos.carregar(plano.id))
        cancelado.situacao = .cancelado
        cancelado.encerradoEm = .now
        try arquivos.salvar(cancelado)

        try await Condutor(arquivo: arquivos, executor: executor, evidencias: EvidenciasFalsas()).reconciliar()
        #expect(executor.retirados.withLock { $0 } == [Set(executor.pedidos.withLock { $0.map(\.id) })])
        #expect(executor.pedidos.withLock { $0.count } == 1)
    }

    /// Sem internet ao abrir o app, a etapa não pode ficar presa em execução até o app reabrir.
    @Test func procuraDoPRQueFalhouERefeitaDepois() async throws {
        let (arquivos, executor) = (PlanosEmMemoria(), ExecutorFalso())
        let evidencias = EvidenciasFalsas()
        let relogio = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        func condutor() -> Condutor {
            Condutor(arquivo: arquivos, executor: executor, evidencias: evidencias, agora: { relogio.withLock { $0 } })
        }
        let etapa = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "A", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)
        let plano = Plano(id: UUID(), versao: 1, objetivo: "P", etapas: [etapa])
        _ = try await condutor().criar(plano)

        evidencias.erroNaMarca.withLock { $0 = .erroPassageiro("sem rede") }
        let reaberto = condutor()
        try await reaberto.reconciliar()
        #expect(executor.pedidos.withLock { $0.count } == 1)
        evidencias.erroNaMarca.withLock { $0 = nil }
        try await reaberto.verificar()
        #expect(executor.pedidos.withLock { $0.count } == 1)
        relogio.withLock { $0 += 3_600 }
        try await reaberto.verificar()
        #expect(executor.pedidos.withLock { $0.map(\.id) }.count == 2)
        #expect(try await reaberto.plano(plano.id)?.etapas[0].tentativas == 1)
    }

    // MARK: Começo do CI

    @Test func ciQueAindaNaoComecouEsperaAntesDeReprovar() async throws {
        let (executor, evidencias) = (ExecutorFalso(), EvidenciasFalsas())
        let relogio = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        let etapa = Etapa(
            id: UUID(), repositorio: repo, resultadoEsperado: "A", criterios: [.ciAprovado, .testesPassaram], dependeDe: [], orcamentoDeTentativas: 2
        )
        let plano = Plano(id: UUID(), versao: 1, objetivo: "P", etapas: [etapa])
        let condutor = Condutor(
            arquivo: PlanosEmMemoria(), executor: executor, evidencias: evidencias,
            limites: LimitesDoAcompanhamento(esperaPelosChecksEmMinutos: 15), agora: { relogio.withLock { $0 } }
        )
        func publicar(_ sha: String) {
            evidencias.prPorNumero.withLock {
                $0[7] = EstadoDoPRVerificado(
                    repositorio: repo, numero: 7, url: "u", branch: "agente/e", sha: sha, aberto: true, rascunho: true, autor: "bot"
                )
            }
        }
        _ = try await condutor.criar(plano)
        publicar("sha-1")
        evidencias.ciPorNumero.withLock { $0[7] = .semTrabalhos(motivo: "Sem trabalhos.") }
        evidencias.testesPorNumero.withLock { $0[7] = .semExecucoes(motivo: "Sem execuções.") }
        try await condutor.aoTerminarTarefa(
            eventoId: try #require(executor.pedidos.withLock { $0.first?.id }), situacao: .publicado, detalhe: "ok",
            pr: PullRequest(numero: 7, url: "u", branch: "agente/e")
        )
        func veredito() async throws -> VereditoDaEtapa? { try await condutor.plano(plano.id)?.etapas[0].veredito }
        #expect(try await veredito() == .pendente)
        relogio.withLock { $0 += 14 * 60 }
        try await condutor.verificar()
        #expect(try await veredito() == .pendente)

        // Um commit novo conta de novo desde o começo.
        publicar("sha-2")
        try await condutor.verificar(forcar: true)
        relogio.withLock { $0 += 14 * 60 }
        try await condutor.verificar(forcar: true)
        #expect(try await veredito() == .pendente)
        #expect(executor.pedidos.withLock { $0.count } == 1)

        // Passou da espera e nada começou: aí falta a evidência, e a etapa ganha outra tentativa.
        relogio.withLock { $0 += 2 * 60 }
        try await condutor.verificar(forcar: true)
        #expect(try await veredito() == .semEvidencia)
        #expect(executor.pedidos.withLock { $0.count } == 2)
    }

    // MARK: Dependências

    @Test func etapaDependenteComecaDoTrabalhoDasAnteriores() async throws {
        let outro = try #require(Repositorio("dono/outro"))
        func etapa(_ nome: String, _ repositorio: Repositorio? = nil, dependeDe: [UUID] = [], branch: String? = nil) -> Etapa {
            var etapa = Etapa(
                id: UUID(), repositorio: repositorio ?? repo, resultadoEsperado: nome, criterios: [.prEmRascunho], dependeDe: dependeDe,
                orcamentoDeTentativas: 2
            )
            if let branch {
                etapa.pr = PullRequest(numero: 1, url: "u", branch: branch)
                (etapa.estado, etapa.veredito) = (.aprovada, .aprovado)
            }
            return etapa
        }
        let a = etapa("A", branch: "agente/a")
        let b = etapa("B", dependeDe: [a.id]) // Sem PR: só uma decisão no meio do caminho.
        let c = etapa("C", outro, dependeDe: [a.id], branch: "agente/c")
        let d = etapa("D", dependeDe: [a.id], branch: "agente/d")
        let e = etapa("E", dependeDe: [d.id, c.id, b.id])
        let solta = etapa("Solta", branch: "agente/solta")
        let plano = Plano(id: UUID(), versao: 1, objetivo: "P", etapas: [e, d, c, b, a, solta])
        #expect(plano.branchesDeOrigem(de: e) == ["agente/a", "agente/d"])
        #expect(plano.branchesDeOrigem(de: a).isEmpty)

        let (arquivos, executor) = (PlanosEmMemoria(), ExecutorFalso())
        let base = etapa("Base", branch: "agente/base")
        let seguinte = etapa("Seguinte", dependeDe: [base.id])
        try arquivos.salvar(Plano(id: UUID(), versao: 1, objetivo: "P", etapas: [base, seguinte]))
        try await Condutor(arquivo: arquivos, executor: executor, evidencias: EvidenciasFalsas()).verificar()
        #expect(executor.pedidos.withLock { $0.map(\.branchesDeOrigem) } == [["agente/base"]])
    }
}
