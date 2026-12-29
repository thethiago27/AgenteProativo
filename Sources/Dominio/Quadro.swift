import Foundation

public struct EstadoDaFonte: Hashable, Codable, Sendable {
    public let fonte: String
    public var ultimaAtualizacaoValida: Date?
    public var ultimaFalhaEm: Date?
    public var motivoDaFalha: String?

    public init(fonte: String, ultimaAtualizacaoValida: Date? = nil, ultimaFalhaEm: Date? = nil, motivoDaFalha: String? = nil) {
        self.fonte = fonte
        self.ultimaAtualizacaoValida = ultimaAtualizacaoValida
        self.ultimaFalhaEm = ultimaFalhaEm
        self.motivoDaFalha = motivoDaFalha
    }

    public var atrasado: Bool {
        guard let falha = ultimaFalhaEm, motivoDaFalha != nil else { return false }
        guard let valida = ultimaAtualizacaoValida else { return true }
        return falha > valida
    }

    /// O estado de uma Seção que depende de várias Fontes. Se alguma falhou, a Seção está atrasada, mesmo que as outras tenham
    /// respondido (Req 23.5). Nulo sem nenhuma.
    public static func juntar(_ fontes: [EstadoDaFonte]) -> EstadoDaFonte? {
        let atrasadas = fontes.filter(\.atrasado).sorted { $0.fonte < $1.fonte }
        guard !atrasadas.isEmpty else {
            return fontes.max { ($0.ultimaAtualizacaoValida ?? .distantPast) < ($1.ultimaAtualizacaoValida ?? .distantPast) }
        }
        let validas = atrasadas.map { $0.ultimaAtualizacaoValida ?? .distantPast }.min()
        return EstadoDaFonte(
            fonte: atrasadas.map(\.fonte).joined(separator: ", "), ultimaAtualizacaoValida: validas == .distantPast ? nil : validas,
            ultimaFalhaEm: atrasadas.compactMap(\.ultimaFalhaEm).max(),
            motivoDaFalha: atrasadas.count == 1 ? atrasadas[0].motivoDaFalha
                : atrasadas.map { "\($0.fonte): \($0.motivoDaFalha ?? "")" }.joined(separator: "; ")
        )
    }
}

public struct EstadoDePRDoAgente: Hashable, Codable, Sendable {
    public let repositorio: Repositorio
    public let numero: Int
    public let url: String
    public let branch: String
    public let rascunho: Bool
    public let situacao: SituacaoDoPR
    public let atualizadoEm: Date

    public init(
        repositorio: Repositorio, numero: Int, url: String, branch: String,
        rascunho: Bool, situacao: SituacaoDoPR, atualizadoEm: Date
    ) {
        self.repositorio = repositorio
        self.numero = numero
        self.url = url
        self.branch = branch
        self.rascunho = rascunho
        self.situacao = situacao
        self.atualizadoEm = atualizadoEm
    }
}

public struct ResumoDeProjetoNoQuadro: Hashable, Sendable {
    public let repositorio: Repositorio
    public let licoes: Int
    public let tarefasRecentes: Int

    public init(repositorio: Repositorio, licoes: Int, tarefasRecentes: Int) {
        self.repositorio = repositorio
        self.licoes = licoes
        self.tarefasRecentes = tarefasRecentes
    }
}

public struct ItemDoQuadro: Hashable, Identifiable, Sendable {
    public enum Destino: Hashable, Sendable {
        case assunto(Chat.ID)
        case pr(Repositorio, numero: Int, url: String?)
        case rotina(Rotina.ID)
        case projeto(Repositorio)
        case plano(UUID)
        case ajustes(String)
    }

    public let id: String
    public let titulo: String
    public let detalhe: String
    public let situacao: String
    public let destino: Destino

    public init(id: String, titulo: String, detalhe: String, situacao: String, destino: Destino) {
        self.id = id
        self.titulo = titulo
        self.detalhe = detalhe
        self.situacao = situacao
        self.destino = destino
    }
}

public struct SecaoDoQuadro: Hashable, Identifiable, Sendable {
    public enum Tipo: String, Hashable, Codable, Sendable, CaseIterable {
        case projetos, prs, pendencias, objetivos

        public var titulo: String {
            switch self {
            case .projetos: "Projetos"
            case .prs: "PRs"
            case .pendencias: "Pendências"
            case .objetivos: "Objetivos"
            }
        }
    }

    public let tipo: Tipo
    public let fonte: String
    public let ultimaAtualizacaoValida: Date?
    public let atrasado: Bool
    public let motivoDoAtraso: String?
    public let itens: [ItemDoQuadro]

    public var id: Tipo { tipo }

    public init(
        tipo: Tipo, fonte: String, ultimaAtualizacaoValida: Date?,
        atrasado: Bool, motivoDoAtraso: String?, itens: [ItemDoQuadro]
    ) {
        self.tipo = tipo
        self.fonte = fonte
        self.ultimaAtualizacaoValida = ultimaAtualizacaoValida
        self.atrasado = atrasado
        self.motivoDoAtraso = motivoDoAtraso
        self.itens = itens
    }
}

public struct Quadro: Hashable, Sendable {
    public let secoes: [SecaoDoQuadro]

    public init(secoes: [SecaoDoQuadro]) {
        self.secoes = secoes
    }

    public func secao(_ tipo: SecaoDoQuadro.Tipo) -> SecaoDoQuadro? {
        secoes.first { $0.tipo == tipo }
    }

    private static func situacao(de rotina: Rotina, _ monitor: Acompanhamento) -> String {
        if monitor.estado.encerrado || rotina.encerrada { return "encerrado" }
        if case .parado = monitor.estado { return "parado" }
        return rotina.pausada || monitor.estado.paradoOuPausado ? "pausado" : "acompanhando"
    }

    public static func montar(
        projetos: [ResumoDeProjetoNoQuadro],
        prsAcompanhados: [(rotina: Rotina, monitor: Acompanhamento)],
        prsDoAgente: [EstadoDePRDoAgente],
        pendencias: [Pendencia],
        planos: [Plano],
        fontes: [SecaoDoQuadro.Tipo: EstadoDaFonte]
    ) -> Quadro {
        func montarSecao(_ tipo: SecaoDoQuadro.Tipo, padraoFonte: String, itens: [ItemDoQuadro]) -> SecaoDoQuadro {
            let estado = fontes[tipo]
            return SecaoDoQuadro(
                tipo: tipo,
                fonte: estado?.fonte ?? padraoFonte,
                ultimaAtualizacaoValida: estado?.ultimaAtualizacaoValida,
                atrasado: estado?.atrasado ?? false,
                motivoDoAtraso: estado?.atrasado == true ? estado?.motivoDaFalha : nil,
                itens: itens
            )
        }

        let itensProjetos = projetos.sorted { $0.repositorio.description < $1.repositorio.description }.map { p in
            ItemDoQuadro(
                id: "projeto:\(p.repositorio)",
                titulo: p.repositorio.description,
                detalhe: "\(p.licoes) lição(ões) · \(p.tarefasRecentes) tarefa(s) recente(s)",
                situacao: "ativo",
                destino: .projeto(p.repositorio)
            )
        }

        var itensPRs: [ItemDoQuadro] = []
        var vistos = Set<String>()
        for (rotina, monitor) in prsAcompanhados {
            guard case let .pr(repo, numero) = monitor.alvo else { continue }
            let chave = "\(repo)#\(numero)"
            vistos.insert(chave)
            let bloqueios = monitor.condicoesAbertas.filter { $0.tipo == .bloqueio }.count
            let detalhe = bloqueios > 0 ? "\(bloqueios) bloqueio(s)" : (monitor.motivoDoSilencio ?? "acompanhando")
            let destino: ItemDoQuadro.Destino = monitor.entregas.last(where: { $0.assunto != nil })?.assunto.map { .assunto($0) }
                ?? .rotina(rotina.id)
            itensPRs.append(ItemDoQuadro(
                id: "pr-monitor:\(rotina.id.uuidString)",
                titulo: "\(chave) — \(rotina.titulo)",
                detalhe: detalhe,
                situacao: situacao(de: rotina, monitor),
                destino: destino
            ))
        }
        for pr in prsDoAgente.sorted(by: { ($0.repositorio.description, $0.numero) < ($1.repositorio.description, $1.numero) }) {
            let chave = "\(pr.repositorio)#\(pr.numero)"
            guard !vistos.contains(chave) else { continue }
            itensPRs.append(ItemDoQuadro(
                id: "pr-agente:\(chave)",
                titulo: chave,
                detalhe: pr.rascunho ? "Rascunho (\(pr.branch))" : pr.branch,
                situacao: pr.situacao.rawValue,
                destino: .pr(pr.repositorio, numero: pr.numero, url: pr.url)
            ))
        }

        let itensPendencias = pendencias.filter { $0.situacao == .aberta || $0.situacao == .sugerida }.map { p in
            ItemDoQuadro(
                id: "pendencia:\(p.id.uuidString)",
                titulo: p.titulo,
                detalhe: p.projeto ?? p.tipo.titulo,
                situacao: p.situacao.rawValue,
                destino: .ajustes("pendencias")
            )
        }

        let itensObjetivos = planos.map { plano in
            let aprovadas = plano.etapas.count { $0.veredito == .aprovado }
            let situacao = switch plano.situacao {
            case .concluido: "concluído"
            case .cancelado: "cancelado"
            case .pausado: "pausado"
            case .ativo: plano.etapas.contains { $0.estado == .bloqueada } ? "bloqueado" : "em andamento"
            }
            return ItemDoQuadro(
                id: "plano:\(plano.id.uuidString)",
                titulo: plano.objetivo,
                detalhe: "\(aprovadas)/\(plano.etapas.count) etapas aprovadas",
                situacao: situacao,
                destino: .plano(plano.id)
            )
        }

        return Quadro(secoes: [
            montarSecao(.projetos, padraoFonte: "Memórias de projeto", itens: itensProjetos),
            montarSecao(.prs, padraoFonte: "Acompanhamentos e GitHub", itens: itensPRs),
            montarSecao(.pendencias, padraoFonte: "Vigia e Livro de pendências", itens: itensPendencias),
            montarSecao(.objetivos, padraoFonte: "Condutor de planos", itens: itensObjetivos),
        ])
    }
}
