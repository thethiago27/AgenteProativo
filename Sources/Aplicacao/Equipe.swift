import Dominio
import Foundation

public struct LimitesDaEquipe: Hashable, Sendable {
    public var aoMesmoTempo: Int
    public var porTarefa: Int

    public init(aoMesmoTempo: Int = 3, porTarefa: Int = 6) {
        self.aoMesmoTempo = max(1, aoMesmoTempo)
        self.porTarefa = max(1, porTarefa)
    }
}

/// O que o agente precisa para dar uma equipe a cada tarefa.
public struct Subagentes: Sendable {
    let roteador: Roteador
    let limites: LimitesDaEquipe

    public init(roteador: Roteador, limites: LimitesDaEquipe = .init()) {
        self.roteador = roteador
        self.limites = limites
    }
}

/// Os subagentes de uma tarefa. Nasce e morre com ela.
///
/// Quem lê trabalha em paralelo. Quem edita espera a vez, porque todos mexem na mesma pasta.
/// Um subagente nunca recebe a equipe, então não despacha outros.
public actor Equipe {
    public struct Recusa: Error, Hashable, CustomStringConvertible {
        public let description: String
        public init(description: String) { self.description = description }
    }

    /// O que um subagente entregou.
    public struct Relato: Hashable, Sendable {
        public let quem: Subagente
        public let texto: String
    }

    public struct Situacao: Hashable, Sendable {
        /// Cada relato aparece uma vez só.
        public let novos: [Relato]
        public let rodando: [Subagente]
    }

    private struct Vaga {
        let subtarefa: Subtarefa
        /// Só aceita modelos acima desta faixa.
        let acimaDe: Int
        var retrato: Subagente
        var faixa = 0
        var texto = ""
        var lido = false
        var trabalho: Task<Void, Never>?
    }

    /// Um relato maior que isto encheria o contexto do agente principal.
    private static let maximoDoRelato = 8_000

    private let pasta: URL
    private let repositorio: Repositorio?
    private let roteador: Roteador
    private let limites: LimitesDaEquipe
    /// Lições incluídas na tarefa: não podem aparecer em instruções enviadas a subagentes GPT (Req 13.10).
    private let licoesIncluidas: [String]
    private let autorizar: @Sendable (Acao, Subagente) async -> Bool
    private let anotador: (any Anotador)?
    private let tarefaDaEquipe: String?
    private var vagas: [Vaga] = []
    private var aberta = true
    private var esperas: [UUID: CheckedContinuation<Void, Never>] = [:]

    /// O retrato de todos a cada mudança. Termina com a equipe.
    public nonisolated let mudancas: AsyncStream<[Subagente]>
    private let avisar: AsyncStream<[Subagente]>.Continuation

    init(
        _ subagentes: Subagentes, pasta: URL, repositorio: Repositorio? = nil, licoesIncluidas: [String] = [],
        anotador: (any Anotador)? = nil,
        autorizar: @escaping @Sendable (Acao, Subagente) async -> Bool
    ) {
        self.pasta = pasta
        roteador = subagentes.roteador
        limites = subagentes.limites
        self.repositorio = repositorio
        self.licoesIncluidas = licoesIncluidas.map(Self.normalizarTexto).filter { !$0.isEmpty }
        self.anotador = anotador
        self.tarefaDaEquipe = ContextoDaTrilha.rastro?.tarefa
        self.autorizar = autorizar
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    var retratos: [Subagente] { vagas.map(\.retrato) }

    // MARK: Para o agente principal

    /// Volta na hora com os ids. Ou todas entram, ou nenhuma.
    public func despachar(_ subtarefas: [Subtarefa]) throws -> [String] {
        func recusar(_ motivo: String) -> Recusa {
            anotador?.decidir(
                .equipe,
                "Equipe recusou \(subtarefas.count) subtarefa(s): \(motivo)",
                resultado: "recusadas",
                motivo: motivo,
                campos: [
                    "aceitas": "",
                    "recusadas": subtarefas.map(\.resumo).joined(separator: "; "),
                ],
                falhou: true
            )
            return Recusa(description: motivo)
        }
        guard aberta else { throw recusar("A tarefa já acabou.") }
        guard !subtarefas.isEmpty else { throw recusar("Faltou dizer as subtarefas.") }
        let livres = limites.porTarefa - vagas.count
        guard subtarefas.count <= livres else {
            throw recusar(livres == 0
                ? "Esta tarefa já usou os \(limites.porTarefa) subagentes. Siga você mesmo."
                : "Só cabem mais \(livres) nesta tarefa.")
        }
        var novas: [Vaga] = []
        for subtarefa in subtarefas {
            guard !subtarefa.resumo.isEmpty, !subtarefa.instrucoes.isEmpty else {
                throw recusar("Cada subtarefa precisa de `resumo` e `instrucoes`.")
            }
            guard subtarefa.resumo.count <= Subtarefa.maximoDoResumo else {
                throw recusar("O `resumo` passa de \(Subtarefa.maximoDoResumo) caracteres. Deixe o detalhe nas `instrucoes`.")
            }
            var faixa = 0
            if let anterior = subtarefa.refazerDe {
                guard let antiga = vagas.first(where: { $0.retrato.id == anterior }), antiga.retrato.etapa.acabou else {
                    throw recusar("`refazer_de` precisa ser um subagente que já terminou.")
                }
                faixa = antiga.faixa
            }
            let id = "s\(vagas.count + novas.count + 1)"
            novas.append(Vaga(
                subtarefa: subtarefa, acimaDe: faixa,
                retrato: Subagente(id: id, papel: subtarefa.papel, resumo: subtarefa.resumo)
            ))
        }
        vagas += novas
        let ids = novas.map(\.retrato.id)
        anotador?.decidir(
            .equipe,
            "Equipe aceitou \(ids.count) subtarefa(s)",
            resultado: "aceitas",
            campos: [
                "aceitas": ids.joined(separator: ", "),
                "recusadas": "",
            ]
        )
        avancar()
        return ids
    }

    /// Volta assim que houver relato novo, ninguém mais trabalhando ou o prazo acabar.
    public func esperar(ate prazo: Duration) async -> Situacao {
        let fim = ContinuousClock.now + prazo
        while aberta, !Task.isCancelled, !temNovidade, temTrabalho, ContinuousClock.now < fim {
            await proximaMudanca(ate: fim)
        }
        var novos: [Relato] = []
        for posicao in vagas.indices where vagas[posicao].retrato.etapa.acabou && !vagas[posicao].lido {
            vagas[posicao].lido = true
            novos.append(Relato(quem: vagas[posicao].retrato, texto: vagas[posicao].texto))
        }
        return Situacao(novos: novos, rodando: retratos.filter { !$0.etapa.acabou })
    }

    // MARK: Para o agente

    /// Segura a edição do agente principal enquanto um subagente mexe na pasta.
    func esperarEditor() async {
        while aberta, !Task.isCancelled, editando { await proximaMudanca(ate: nil) }
    }

    /// Para todos e só volta quando pararam. Devolve o motivo se a pasta ficou com edição que ninguém conferiu.
    @discardableResult
    func encerrar() async -> String? {
        guard aberta else { return nil }
        aberta = false
        let pendente = vagas.first { $0.subtarefa.papel.edita && !($0.retrato.etapa.acabou && $0.lido) }
        for posicao in vagas.indices {
            if vagas[posicao].retrato.etapa == .naFila { vagas[posicao].retrato.etapa = .cancelado }
            vagas[posicao].trabalho?.cancel()
        }
        mudou()
        for trabalho in vagas.compactMap(\.trabalho) { await trabalho.value }
        avisar.finish()
        return pendente.map { "Terminou sem conferir o que o subagente \($0.retrato.rotulo) editou." }
    }

    // MARK: Trabalho

    private var temNovidade: Bool { vagas.contains { $0.retrato.etapa.acabou && !$0.lido } }
    private var temTrabalho: Bool { vagas.contains { !$0.retrato.etapa.acabou } }
    private var emCurso: [Vaga] { vagas.filter { $0.trabalho != nil && !$0.retrato.etapa.acabou } }
    private var editando: Bool { emCurso.contains { $0.subtarefa.papel.edita } }

    /// Começa quem puder. Um editor na fila não segura quem só vai ler.
    private func avancar() {
        for posicao in vagas.indices where aberta && vagas[posicao].retrato.etapa == .naFila {
            guard emCurso.count < limites.aoMesmoTempo else { break }
            if vagas[posicao].subtarefa.papel.edita, editando { continue }
            vagas[posicao].retrato.etapa = .escolhendo
            vagas[posicao].trabalho = Task { await self.trabalhar(posicao) }
        }
        mudou()
    }

    private func trabalhar(_ posicao: Int) async {
        let vaga = vagas[posicao]
        let inicio = Date()
        var rastroSub = ContextoDaTrilha.atual(ou: .subagente)
        rastroSub.origem = .subagente
        rastroSub.quem = vaga.retrato.rotulo
        if rastroSub.tarefa == nil { rastroSub.tarefa = tarefaDaEquipe }

        await ContextoDaTrilha.$rastro.withValue(rastroSub) {
            do {
                let escolha = try await roteador.escolher(vaga.subtarefa, acimaDe: vaga.acimaDe)
                if escolha.modelo.provedor == .gpt, contemLicao(vaga.subtarefa) {
                    throw Recusa(description: "Instruções para subagente do GPT não podem conter texto de lições do projeto.")
                }
                guard let motor = roteador.motor(de: escolha.modelo) else { throw Recusa(description: "Sem motor para \(escolha.modelo.nome).") }
                try Task.checkCancellation()
                vagas[posicao].faixa = escolha.modelo.faixa
                vagas[posicao].retrato.modelo = escolha.modelo.nome
                vagas[posicao].retrato.esforco = escolha.esforco
                vagas[posicao].retrato.motivo = escolha.motivo
                vagas[posicao].retrato.etapa = .trabalhando
                mudou()

                let retrato = vagas[posicao].retrato
                anotador?.anotar(
                    .trabalhoInicio,
                    "Subagente \(retrato.rotulo): \(vaga.subtarefa.resumo)",
                    campos: [
                        "rotulo": retrato.rotulo,
                        "papel": vaga.subtarefa.papel.rawValue,
                        "modelo": escolha.modelo.id,
                        "titulo": vaga.subtarefa.resumo,
                    ]
                )

                let tarefa = Tarefa(
                    instrucoes: Instrucoes.paraSubagente(vaga.subtarefa), pasta: pasta, modelo: escolha.modelo.id,
                    esforco: escolha.esforco, somenteLeitura: !vaga.subtarefa.papel.edita, repositorio: repositorio
                )
                let texto = try await motor.executar(tarefa) { acao in await self.permitir(acao, a: retrato) }
                try Task.checkCancellation()
                terminar(posicao, .concluido, texto)
            } catch is CancellationError {
                terminar(posicao, .cancelado, "Interrompido.")
            } catch {
                terminar(posicao, .falhou, "\(error)")
            }
            let retratoFinal = vagas[posicao].retrato
            anotador?.anotar(
                .trabalhoFim,
                "Subagente \(retratoFinal.rotulo): \(retratoFinal.etapa.rawValue)",
                campos: [
                    "rotulo": retratoFinal.rotulo,
                    "situacao": retratoFinal.etapa.rawValue,
                    "titulo": vaga.subtarefa.resumo,
                ],
                duracao: max(0, Date().timeIntervalSince(inicio)),
                falhou: retratoFinal.etapa != .concluido
            )
        }
        avancar()
    }

    private func contemLicao(_ subtarefa: Subtarefa) -> Bool {
        guard !licoesIncluidas.isEmpty else { return false }
        let texto = Self.normalizarTexto(subtarefa.instrucoes + "\n" + subtarefa.resumo)
        return licoesIncluidas.contains { texto.contains($0) }
    }

    private static func normalizarTexto(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private func terminar(_ posicao: Int, _ etapa: Subagente.Etapa, _ texto: String) {
        vagas[posicao].retrato.etapa = etapa
        vagas[posicao].texto = String(texto.prefix(Self.maximoDoRelato))
    }

    /// A trava de leitura vem antes da política: ela vale mesmo para o que a política libera.
    private func permitir(_ acao: Acao, a subagente: Subagente) async -> Bool {
        guard aberta else { return false }
        if case .edicao = acao, !subagente.papel.edita { return false }
        return await autorizar(acao, subagente)
    }

    // MARK: Avisos

    private func mudou() {
        avisar.yield(retratos)
        let acordar = esperas.values
        esperas = [:]
        for espera in acordar { espera.resume() }
    }

    private func proximaMudanca(ate fim: ContinuousClock.Instant?) async {
        let id = UUID()
        let relogio = fim.map { fim in
            Task {
                try await Task.sleep(until: fim)
                self.acordar(id)
            }
        }
        defer { relogio?.cancel() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { espera in
                if Task.isCancelled { espera.resume() } else { esperas[id] = espera }
            }
        } onCancel: {
            Task { await self.acordar(id) }
        }
    }

    private func acordar(_ id: UUID) { esperas.removeValue(forKey: id)?.resume() }
}
