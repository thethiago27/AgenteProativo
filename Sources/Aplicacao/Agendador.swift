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
    public var tipo: Rotina.Tipo
    public var titulo: String
    public var objetivo: String
    public var cron: String
    public var umaVez: Bool
    public var fim: Date?

    public init(tipo: Rotina.Tipo = .lembrete, titulo: String, objetivo: String, cron: String, umaVez: Bool, fim: Date? = nil) {
        self.tipo = tipo
        self.titulo = titulo
        self.objetivo = objetivo
        self.cron = cron
        self.umaVez = umaVez
        self.fim = fim
    }
}

/// Guarda as rotinas e roda as que venceram. Quem o acorda é o app, em dois ciclos: `rodar` cuida dos lembretes e
/// `trabalhar`, do que usa o Claude. Uma pesquisa pode levar minutos, e um lembrete não espera por ela.
public actor Agendador {
    /// De quanto em quanto tempo ele confere, mesmo sem nada marcado: o relógio e o fuso do Mac podem mudar.
    public static let espera: TimeInterval = 60
    /// Uma notificação mais atrasada que isto diz para quando era.
    static let atraso: TimeInterval = 300
    /// Quanto esperar pelo plano quando ninguém diz quando ele renova.
    static let esperaPeloPlano: TimeInterval = 3_600

    private let arquivo: any ArquivoDeRotinas
    private let limites: LimitesDasRotinas
    private let notificar: @Sendable (_ titulo: String, _ texto: String) async -> Bool
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    /// Nulas até a primeira leitura que der certo.
    private var rotinas: [Rotina]?
    /// Quando o Claude foi usado, inclusive por rotinas que já não existem.
    private var execucoes: [Date] = []
    /// As que encontraram o plano no teto. Só na memória: ao reabrir o app, não custa conferir de novo.
    private var adiadas: [Rotina.ID: Date] = [:]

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
        execucoes = lidas.flatMap { $0.execucoes ?? [] }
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
    public func montar(_ pedido: PedidoDeRotina, suas: String, origem: Rotina.Origem, leuPessoal: Bool = false) throws -> Rotina {
        let rotina = try Rotina(
            tipo: pedido.tipo, titulo: pedido.titulo, objetivo: pedido.objetivo, cron: ExpressaoCron(pedido.cron), umaVez: pedido.umaVez,
            pedido: suas, origem: origem, fim: pedido.fim, leuPessoal: leuPessoal, criada: agora()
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

    // MARK: Lembretes

    /// Manda os lembretes que venceram e diz quando voltar: na hora do próximo ou em `espera`, o que vier antes.
    @discardableResult
    public func rodar() async -> Date {
        let agora = agora()
        for rotina in vencendo(comClaude: false) {
            // Relida a cada volta: você pode ter mexido nela enquanto a anterior notificava.
            guard let rotina = achar(rotina.id) else { continue }
            if let marcada = marcada(rotina, em: agora) { await lembrar(rotina, marcada: marcada, em: agora) }
            await expirar(rotina.id, em: agora)
        }
        return voltar(comClaude: false, em: agora)
    }

    private func vencendo(comClaude: Bool) -> [Rotina] { ((try? ler()) ?? []).filter { $0.tipo.usaOClaude == comClaude } }
    private func achar(_ id: Rotina.ID) -> Rotina? { rotinas?.first { $0.id == id } }

    /// Para quando era, se já passou da hora.
    private func marcada(_ rotina: Rotina, em agora: Date) -> Date? {
        guard rotina.ativa, let marcada = rotina.proxima(limites, fuso: fuso()), marcada <= agora else { return nil }
        return marcada
    }

    private func voltar(comClaude: Bool, em agora: Date) -> Date {
        let proximas = vencendo(comClaude: comClaude).filter(\.ativa).compactMap { $0.proxima(limites, fuso: fuso()) }.filter { $0 > agora }
        return min(proximas.min() ?? .distantFuture, agora.addingTimeInterval(Self.espera))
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

    // MARK: Alertas e pesquisas

    /// Roda, uma de cada vez, as que usam o Claude, e diz quando voltar, como `rodar`.
    ///
    /// `preparar` é o `ExecutorDeRotina`. `entregar` põe o aviso na conversa e notifica: devolve falso quando a notificação
    /// não saiu, e lança quando nem a conversa deu para gravar.
    @discardableResult
    public func trabalhar(
        preparar: @Sendable (Rotina) async throws -> Desfecho, entregar: @Sendable (Aviso, Rotina) async throws -> Bool
    ) async -> Date {
        for rotina in vencendo(comClaude: true) {
            guard !Task.isCancelled else { break }
            // Cada uma pode levar minutos: a hora e a rotina são as de agora.
            let agora = agora()
            guard let rotina = achar(rotina.id) else { continue }
            if marcada(rotina, em: agora) != nil {
                if let motivo = espera(rotina, em: agora) {
                    if rotina.falha != motivo { mudar(rotina.id) { $0.esperar(motivo) } }
                } else {
                    await executar(rotina, em: agora, preparar, entregar)
                }
            }
            await expirar(rotina.id, em: self.agora())
        }
        return voltar(comClaude: true, em: agora())
    }

    /// Por que uma rotina que está na hora ainda não pode rodar.
    private func espera(_ rotina: Rotina, em agora: Date) -> String? {
        if let ate = adiadas[rotina.id] {
            guard ate <= agora else { return "O plano está no teto. Ela roda \(Rotina.quando(ate, agora: agora, fuso: fuso()))." }
            adiadas[rotina.id] = nil
        }
        execucoes.removeAll { !(0..<86_400).contains(agora.timeIntervalSince($0)) }
        guard execucoes.count >= limites.execucoesPorDia, let primeira = execucoes.min() else { return nil }
        let vaga = Rotina.quando(primeira.addingTimeInterval(86_400), agora: agora, fuso: fuso())
        return "As rotinas já rodaram \(execucoes.count) vezes em 24 horas, que é o máximo. Ela roda \(vaga)."
    }

    private func executar(
        _ rotina: Rotina, em agora: Date, _ preparar: @Sendable (Rotina) async throws -> Desfecho,
        _ entregar: @Sendable (Aviso, Rotina) async throws -> Bool
    ) async {
        guard mudar(rotina.id, { $0.comecar(em: agora) }) else { return }
        execucoes.append(agora)
        do {
            switch try await preparar(rotina) {
            case .nada(let motivo): concluir(rotina.id) { $0.terminar(aviso: nil, motivo: motivo, falha: nil) }
            case .aviso(let aviso):
                // Apagada no meio, ela não avisa mais.
                guard let atual = achar(rotina.id) else { return }
                let notificou = try await entregar(aviso, atual)
                concluir(rotina.id) {
                    $0.terminar(
                        aviso: aviso.resumo, leuPessoal: aviso.leuPessoal,
                        falha: notificou ? nil : "O aviso está na conversa, mas as notificações do app estão desligadas nos Ajustes do Sistema."
                    )
                }
            }
        } catch is CancellationError {
            adiar(rotina, motivo: rotina.falha)
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            adiar(rotina, ate: ate)
        } catch let erro as PesquisaSemCota {
            adiar(rotina, ate: erro.ate, conta: true)
        } catch {
            let motivo = "\(error)"
            // Uma falha passageira só fica na lista. Você precisa saber da que não vai ter outra vez e, uma vez só, da que
            // depende de você e para todas.
            var soVoceResolve = false
            if case ErroDoMotor.precisaDeVoce = error { soVoceResolve = !([rotina] + (rotinas ?? [])).contains { $0.falha == motivo } }
            mudar(rotina.id) { $0.terminar(aviso: nil, falha: motivo) }
            if rotina.umaVez || soVoceResolve { _ = await notificar("Não consegui rodar \"\(rotina.titulo)\"", motivo) }
        }
    }

    private func adiar(_ rotina: Rotina, ate: Date?, conta: Bool = false) {
        let agora = agora()
        adiadas[rotina.id] = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
        adiar(rotina, motivo: espera(rotina, em: agora), conta: conta)
    }

    /// Ela volta a estar na hora. `conta` quando o Claude já foi usado, e aí vale para o teto do dia.
    private func adiar(_ rotina: Rotina, motivo: String?, conta: Bool = false) {
        if !conta, !execucoes.isEmpty { execucoes.removeLast() }
        mudar(rotina.id) { $0.voltar(a: rotina, falha: motivo, conta: conta) }
    }

    /// O que roda uma vez só já cumpriu o papel e some, a menos que você tenha marcado outra data no meio.
    private func concluir(_ id: Rotina.ID, _ mudanca: (inout Rotina) -> Void) {
        mudar(id, mudanca)
        if let rotina = achar(id), rotina.umaVez, rotina.encerrada, rotina.falha == nil { tirar(id) }
    }

    // MARK: Fim

    private func expirar(_ id: Rotina.ID, em agora: Date) async {
        guard let rotina = achar(id), !rotina.encerrada, let expira = rotina.expira(limites), expira <= agora else { return }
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
