import Dominio
import Foundation

/// De onde o Vigia lê e-mails, agenda e GitHub. Tudo roda em código no Mac, sem nenhum motor de IA.
public struct FontesDoVigia: Sendable {
    public var emails: @Sendable (_ desde: Date) async throws -> [Trecho]
    public var agenda: @Sendable (DateInterval) async throws -> [Compromisso]
    public var estado: @Sendable () async throws -> Estado
    public var prs: @Sendable ([PullRequestDoAgente]) async throws -> [EstadoDoPR]
    public var revisoes: @Sendable () async throws -> [PRPedido]

    public init(
        emails: @escaping @Sendable (_ desde: Date) async throws -> [Trecho] = { _ in [] },
        agenda: @escaping @Sendable (DateInterval) async throws -> [Compromisso] = { _ in [] },
        estado: @escaping @Sendable () async throws -> Estado = { Estado() },
        prs: @escaping @Sendable ([PullRequestDoAgente]) async throws -> [EstadoDoPR] = { _ in [] },
        revisoes: @escaping @Sendable () async throws -> [PRPedido] = { [] }
    ) {
        self.emails = emails
        self.agenda = agenda
        self.estado = estado
        self.prs = prs
        self.revisoes = revisoes
    }
}

/// O resultado de uma conferência do Vigia, com os erros separados por fonte.
public struct BalancoDoVigia: Hashable, Sendable {
    public var conferiu: Bool
    public var abertas: Int
    public var fechadas: Int
    public var descartadas: Int
    public var falhas: [String: String]

    public init(conferiu: Bool = false, abertas: Int = 0, fechadas: Int = 0, descartadas: Int = 0, falhas: [String: String] = [:]) {
        self.conferiu = conferiu
        self.abertas = abertas
        self.fechadas = fechadas
        self.descartadas = descartadas
        self.falhas = falhas
    }
}

/// Percebe Pendências nos e-mails, na agenda e no GitHub só com regras em código. Uma conferência por vez.
public actor Vigia {
    private let livro: Livro
    private let fontes: FontesDoVigia
    private let seguimentoEmDias: Int
    private let aoDesfechoDePR: @Sendable (EstadoDoPR) async -> Void
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?
    private var conferindo = false

    public init(
        livro: Livro, fontes: FontesDoVigia, seguimentoEmDias: Int = 3,
        aoDesfechoDePR: @escaping @Sendable (EstadoDoPR) async -> Void = { _ in },
        agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        anotador: (any Anotador)? = nil
    ) {
        self.livro = livro
        self.fontes = fontes
        self.seguimentoEmDias = max(1, seguimentoEmDias)
        self.aoDesfechoDePR = aoDesfechoDePR
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
    }

    /// Confere e-mails, agenda e GitHub. Não faz nada se já há conferência rodando ou se Acompanhar pendências está desligado.
    @discardableResult
    public func conferir() async -> BalancoDoVigia {
        guard !conferindo else { return BalancoDoVigia() }
        conferindo = true
        defer { conferindo = false }

        let inicio = agora()
        let rastro = Rastro(origem: .vigia)
        let balanco = await ContextoDaTrilha.$rastro.withValue(rastro) {
            await conferirFontes()
        }
        let duracao = max(0, agora().timeIntervalSince(inicio))
        var campos: [String: String] = [
            "conferiu": balanco.conferiu ? "sim" : "nao",
            "abertas": "\(balanco.abertas)",
            "fechadas": "\(balanco.fechadas)",
            "descartadas": "\(balanco.descartadas)",
        ]
        if !balanco.falhas.isEmpty {
            campos["falhas"] = balanco.falhas.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "; ")
        }
        anotador?.anotar(
            .trabalhoFim,
            balanco.conferiu ? "Vigia: \(balanco.abertas) aberta(s), \(balanco.fechadas) fechada(s)" : "Vigia: não conferiu",
            campos: campos,
            duracao: duracao,
            falhou: !balanco.falhas.isEmpty,
            rastro: rastro
        )
        return balanco
    }

    private func conferirFontes() async -> BalancoDoVigia {

        let atual: Pendencias
        do {
            atual = try await livro.ler()
        } catch {
            return BalancoDoVigia(conferiu: false, falhas: ["livro": "\(error)"])
        }
        guard atual.acompanhar else { return BalancoDoVigia(conferiu: false) }

        var balanco = BalancoDoVigia(conferiu: true)
        let instante = agora()

        // 1. E-mails: desde 30 dias atrás, ou desde a espera aberta mais antiga, até 90 dias.
        do {
            let trinta = instante.addingTimeInterval(-30 * 86_400)
            let noventa = instante.addingTimeInterval(-90 * 86_400)
            let maisAntiga = atual.itens
                .filter { $0.situacao == .aberta && $0.chave?.hasPrefix("email:") == true }
                .map(\.desde)
                .min()
            let desde = max(noventa, min(trinta, maisAntiga ?? trinta))
            let trechos = try await fontes.emails(desde)
            let conversas = ConversaDeEmail.agrupar(trechos)
            let res = try await livro.sincronizar(.emails(conversas, seguimentoEmDias: seguimentoEmDias))
            try? await livro.registrarEstadoDoVigia(fonte: "e-mail", valida: true)
            balanco.abertas += res.abertas.count
            balanco.fechadas += res.fechadas.count
            balanco.descartadas += res.descartadas.count
        } catch {
            balanco.falhas["e-mail"] = "\(error)"
            try? await livro.registrarEstadoDoVigia(fonte: "e-mail", valida: false, motivo: "\(error)")
        }

        // 2. Agenda: próximos 14 dias.
        do {
            let horizonte = DateInterval(start: instante, duration: 14 * 86_400)
            let compromissos = try await fontes.agenda(horizonte)
            let res = try await livro.sincronizar(.agenda(compromissos, horizonte: horizonte))
            try? await livro.registrarEstadoDoVigia(fonte: "agenda", valida: true)
            balanco.abertas += res.abertas.count
            balanco.fechadas += res.fechadas.count
            balanco.descartadas += res.descartadas.count
        } catch {
            balanco.falhas["agenda"] = "\(error)"
            try? await livro.registrarEstadoDoVigia(fonte: "agenda", valida: false, motivo: "\(error)")
        }

        // 3. GitHub: PRs do Agente dos últimos 30 dias + revisões pedidas.
        do {
            let trinta = instante.addingTimeInterval(-30 * 86_400)
            let estado = try await fontes.estado()
            let prsDoAgente: [PullRequestDoAgente] = estado.historico.compactMap { registro in
                guard registro.situacao == .publicado, registro.quando >= trinta, let pr = registro.pullRequest, !pr.url.isEmpty else {
                    return nil
                }
                return PullRequestDoAgente(
                    registro: registro.id, repositorio: registro.evento.repositorio, numero: pr.numero,
                    titulo: registro.evento.titulo, url: pr.url, criadoEm: registro.quando
                )
            }
            let estados = try await fontes.prs(prsDoAgente)
            let revisoes = try await fontes.revisoes()
            let res = try await livro.sincronizar(.github(doAgente: estados, revisoes: revisoes))
            let estadosPersistidos: [EstadoDePRDoAgente] = estados.map { e in
                let situacaoPR: SituacaoDoPR = switch e.situacao {
                case .aberto: .aberto
                case .aceito: .integrado
                case .fechado: .fechado
                }
                return EstadoDePRDoAgente(
                    repositorio: e.repositorio, numero: e.numero, url: e.url,
                    branch: e.branch, rascunho: e.rascunho, situacao: situacaoPR, atualizadoEm: instante
                )
            }
            try? await livro.registrarEstadoDoVigia(fonte: "GitHub", valida: true, prsDoAgente: estadosPersistidos)
            balanco.abertas += res.abertas.count
            balanco.fechadas += res.fechadas.count
            balanco.descartadas += res.descartadas.count
            for estadoPR in estados where estadoPR.situacao == .aceito || estadoPR.situacao == .fechado {
                await aoDesfechoDePR(estadoPR)
            }
        } catch {
            balanco.falhas["GitHub"] = "\(error)"
            try? await livro.registrarEstadoDoVigia(fonte: "GitHub", valida: false, motivo: "\(error)")
        }

        return balanco
    }
}
