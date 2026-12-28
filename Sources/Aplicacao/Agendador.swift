import Dominio
import Foundation

/// Onde as rotinas ficam guardadas.
public protocol ArquivoDeRotinas: Sendable {
    /// Vazio quando ainda não há nada.
    func carregar() throws -> [Rotina]
    func salvar(_ rotinas: [Rotina]) throws
}

/// O que o Claude pediu para agendar, ainda sem conferir.
public struct PedidoDeRotina: Hashable, Sendable {
    public var titulo: String
    public var objetivo: String
    public var cron: String
    public var umaVez: Bool
    public var fim: Date?

    public init(titulo: String, objetivo: String, cron: String, umaVez: Bool, fim: Date? = nil) {
        self.titulo = titulo
        self.objetivo = objetivo
        self.cron = cron
        self.umaVez = umaVez
        self.fim = fim
    }
}

/// Guarda as rotinas e roda as que venceram. Quem o acorda é o app: ver `rodar`.
public actor Agendador {
    /// De quanto em quanto tempo ele confere, mesmo sem nada marcado: o relógio e o fuso do Mac podem mudar.
    public static let espera: TimeInterval = 60
    /// Uma notificação mais atrasada que isto diz para quando era.
    static let atraso: TimeInterval = 300

    private let arquivo: any ArquivoDeRotinas
    private let limites: LimitesDasRotinas
    private let notificar: @Sendable (_ titulo: String, _ texto: String) async -> Bool
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    /// Nulas até a primeira leitura que der certo.
    private var rotinas: [Rotina]?

    /// As rotinas a cada mudança, para a aba Rotinas.
    public nonisolated let mudancas: AsyncStream<[Rotina]>
    private let avisar: AsyncStream<[Rotina]>.Continuation

    /// `notificar` devolve falso quando o Mac não deixa: as notificações do app estão desligadas.
    public init(
        arquivo: any ArquivoDeRotinas, limites: LimitesDasRotinas = LimitesDasRotinas(),
        notificar: @escaping @Sendable (_ titulo: String, _ texto: String) async -> Bool,
        agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivo = arquivo
        self.limites = limites
        self.notificar = notificar
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Um arquivo estragado é um erro, e não uma lista vazia: gravar por cima apagaria as suas rotinas.
    @discardableResult
    public func ler() throws -> [Rotina] {
        if let rotinas { return rotinas }
        let lidas = try arquivo.carregar()
        rotinas = lidas
        avisar.yield(lidas)
        return lidas
    }

    private func gravar(_ novas: [Rotina]) throws {
        try arquivo.salvar(novas)
        rotinas = novas
        avisar.yield(novas)
    }

    // MARK: Criar

    /// Lança com o motivo quando o horário ou os limites não deixam.
    public func montar(_ pedido: PedidoDeRotina, suas: String, origem: Rotina.Origem) throws -> Rotina {
        let rotina = try Rotina(
            tipo: .lembrete, titulo: pedido.titulo, objetivo: pedido.objetivo, cron: ExpressaoCron(pedido.cron), umaVez: pedido.umaVez,
            pedido: suas, origem: origem, fim: pedido.fim, criada: agora()
        )
        try rotina.conferir(limites, em: agora(), fuso: fuso())
        try caber(em: ler())
        return rotina
    }

    /// Um cartão pode ter esperado dias: tudo é conferido de novo, e o que se repete conta a partir de agora.
    public func criar(_ rotina: Rotina) throws {
        let atuais = try ler()
        guard !atuais.contains(where: { $0.id == rotina.id }) else { return }
        var nova = rotina
        nova.valer(em: agora())
        try nova.conferir(limites, em: agora(), fuso: fuso())
        try caber(em: atuais)
        try gravar(atuais + [nova])
    }

    private func caber(em atuais: [Rotina]) throws {
        guard atuais.count(where: \.ativa) < limites.ativas else {
            throw Rotina.Invalida("Já há \(limites.ativas) rotinas ativas, que é o máximo. Pause ou apague uma em Assistente… › Rotinas.")
        }
    }

    // MARK: Para a aba Rotinas

    public func editar(_ id: Rotina.ID, titulo: String, objetivo: String, cron: ExpressaoCron, fim: Date?) throws {
        try mexer(id) { rotina in
            try rotina.editar(titulo: titulo, objetivo: objetivo, cron: cron, fim: fim, em: agora())
            try rotina.conferir(limites, em: agora(), fuso: fuso())
        }
    }

    public func pausar(_ id: Rotina.ID) throws { try mexer(id) { $0.pausar() } }
    public func retomar(_ id: Rotina.ID) throws { try mexer(id) { $0.retomar(em: agora()) } }
    public func renovar(_ id: Rotina.ID) throws { try mexer(id) { $0.renovar(em: agora()) } }

    /// Falso quando ela já não existia: um lembrete some depois de avisar.
    @discardableResult
    public func apagar(_ id: Rotina.ID) throws -> Bool {
        let atuais = try ler()
        guard atuais.contains(where: { $0.id == id }) else { return false }
        try gravar(atuais.filter { $0.id != id })
        return true
    }

    private func mexer(_ id: Rotina.ID, _ mudanca: (inout Rotina) throws -> Void) throws {
        var novas = try ler()
        guard let posicao = novas.firstIndex(where: { $0.id == id }) else { throw Rotina.Invalida("Essa rotina não existe mais.") }
        let estavaAtiva = novas[posicao].ativa
        try mudanca(&novas[posicao])
        if !estavaAtiva, novas[posicao].ativa { try caber(em: novas.filter { $0.id != id }) }
        try gravar(novas)
    }

    // MARK: Rodar

    /// Roda o que venceu e diz quando voltar: na próxima execução ou em `espera`, o que vier antes.
    @discardableResult
    public func rodar() async -> Date {
        let agora = agora()
        for id in ((try? ler()) ?? []).map(\.id) {
            // Relida a cada volta: você pode ter mexido nela enquanto a anterior notificava.
            guard let rotina = rotinas?.first(where: { $0.id == id }) else { continue }
            // Alertas e pesquisas precisam do Claude: só o lembrete roda aqui.
            if rotina.ativa, rotina.tipo == .lembrete, let marcada = rotina.proxima(limites, fuso: fuso()), marcada <= agora {
                await lembrar(rotina, marcada: marcada, em: agora)
            }
            await expirar(rotina.id, em: agora)
        }
        let limite = agora.addingTimeInterval(Self.espera)
        return (rotinas ?? []).filter(\.ativa).compactMap { $0.proxima(limites, fuso: fuso()) }.filter { $0 > agora }.min().map { min($0, limite) } ?? limite
    }

    private func lembrar(_ rotina: Rotina, marcada: Date, em agora: Date) async {
        // Marcada antes de notificar, e na memória mesmo sem conseguir gravar: senão ela repetiria a cada volta.
        guard mudar(rotina.id, { $0.comecar(em: agora) }) else { return }
        var partes = rotina.objetivo.isEmpty ? [] : [rotina.objetivo]
        if agora.timeIntervalSince(marcada) > Self.atraso { partes.append("Era para \(Rotina.quando(marcada, agora: agora, fuso: fuso())).") }
        let texto = partes.joined(separator: "\n")
        if await notificar(rotina.titulo, texto) {
            if rotina.umaVez { tirar(rotina.id) } else { mudar(rotina.id) { $0.terminar(aviso: texto, falha: nil) } }
        } else {
            mudar(rotina.id) { $0.terminar(aviso: nil, falha: "Não consegui avisar: as notificações do app estão desligadas nos Ajustes do Sistema.") }
        }
    }

    private func expirar(_ id: Rotina.ID, em agora: Date) async {
        guard let rotina = rotinas?.first(where: { $0.id == id }), !rotina.encerrada, let expira = rotina.expira(limites), expira <= agora else { return }
        mudar(id) { $0.encerrar() }
        // A data de fim foi você que escolheu, e o que está pausado não avisa. Só o que pararia sem você saber.
        if rotina.fim == nil, !rotina.pausada {
            _ = await notificar("A rotina \"\(rotina.titulo)\" expirou", "Ela já não roda. Para continuar, renove em Assistente… › Rotinas.")
        }
    }

    /// Falso quando ela foi apagada no meio.
    @discardableResult
    private func mudar(_ id: Rotina.ID, _ mudanca: (inout Rotina) -> Void) -> Bool {
        guard var novas = rotinas, let posicao = novas.firstIndex(where: { $0.id == id }) else { return false }
        mudanca(&novas[posicao])
        aplicar(novas)
        return true
    }

    private func tirar(_ id: Rotina.ID) { aplicar((rotinas ?? []).filter { $0.id != id }) }

    private func aplicar(_ novas: [Rotina]) {
        rotinas = novas
        try? arquivo.salvar(novas)
        avisar.yield(novas)
    }

    // MARK: Para o Claude

    /// Com o dia da semana e o ano: se ele errou a data, a pessoa percebe na resposta.
    public func descrever(_ rotina: Rotina) -> String {
        guard let proxima = rotina.proxima(limites, fuso: fuso()) else { return rotina.cron.descricao }
        let quando = "\(Instrucoes.dia(proxima, fuso: fuso())), \(Instrucoes.hora(proxima, fuso: fuso()))"
        return rotina.umaVez ? "uma vez só, em \(quando)" : "\(rotina.cron.descricao). A primeira vez é \(quando)"
    }
}
