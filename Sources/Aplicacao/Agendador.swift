import Dominio
import Foundation

/// Onde as rotinas ficam guardadas.
public protocol ArquivoDeRotinas: Sendable {
    /// Vazio quando ainda não há nada.
    func carregar() throws -> [Rotina]
    func salvar(_ rotinas: [Rotina]) throws
}

/// Um débito ou reserva no registro global das últimas 24 horas (Req 9.11, 9.14).
public struct RegistroDeConsumoGlobal: Codable, Hashable, Sendable {
    public enum Situacao: String, Codable, Sendable { case reservada, debitada }

    public let id: UUID
    public var situacao: Situacao
    public var quando: Date

    public init(id: UUID, situacao: Situacao, quando: Date) {
        self.id = id
        self.situacao = situacao
        self.quando = quando
    }
}

public struct ConsumoGlobal24h: Codable, Hashable, Sendable {
    public var migrado: Bool
    public var registros: [RegistroDeConsumoGlobal]

    public init(migrado: Bool = false, registros: [RegistroDeConsumoGlobal] = []) {
        self.migrado = migrado
        self.registros = registros
    }

    public mutating func podar(em agora: Date) {
        registros.removeAll { item in
            // Reservas em curso são mantidas até reconciliação explícita; débitos vencem após 24h.
            item.situacao == .debitada && !(0..<86_400).contains(agora.timeIntervalSince(item.quando))
        }
    }

    public func ativos(em agora: Date) -> [RegistroDeConsumoGlobal] {
        registros.filter { item in
            item.situacao == .reservada || (0..<86_400).contains(agora.timeIntervalSince(item.quando))
        }
    }
}

public protocol ArquivoDeConsumoGlobal: Sendable {
    func carregar() throws -> ConsumoGlobal24h?
    func salvar(_ consumo: ConsumoGlobal24h) throws
}

public enum ResultadoDaReservaGlobal: Hashable, Sendable {
    case reservada
    case semVaga(proxima: Date)
    case indisponivel(String)
}

/// O que o Claude pediu para agendar, ainda sem conferir.
public struct PedidoDeRotina: Hashable, Sendable {
    public var tipo: Rotina.Tipo
    public var titulo: String
    public var objetivo: String
    public var cron: String
    public var umaVez: Bool
    public var fim: Date?
    /// Quando começa a reunião acompanhada.
    public var acabaEm: Date?

    public init(
        tipo: Rotina.Tipo = .lembrete, titulo: String, objetivo: String, cron: String, umaVez: Bool, fim: Date? = nil, acabaEm: Date? = nil
    ) {
        self.tipo = tipo
        self.titulo = titulo
        self.objetivo = objetivo
        self.cron = cron
        self.umaVez = umaVez
        self.fim = fim
        self.acabaEm = acabaEm
    }
}

/// Guarda as rotinas e roda as que venceram. Quem o acorda é o app, em três ciclos: `rodar` cuida dos lembretes,
/// `trabalhar`, do que usa o Claude, e `verificar`, dos Acompanhamentos em código.
public actor Agendador {
    /// De quanto em quanto tempo ele confere, mesmo sem nada marcado: o relógio e o fuso do Mac podem mudar.
    public static let espera: TimeInterval = 60
    /// Uma notificação mais atrasada que isto diz para quando era.
    static let atraso: TimeInterval = 300
    /// Por quanto tempo tentar reler a agenda depois da hora marcada da reunião.
    static let esperaPelaReuniao: TimeInterval = 3_600
    /// Quanto esperar pelo plano quando ninguém diz quando ele renova.
    static let esperaPeloPlano: TimeInterval = 3_600

    private let arquivo: any ArquivoDeRotinas
    private let arquivoDeConsumo: (any ArquivoDeConsumoGlobal)?
    public let limites: LimitesDasRotinas
    private let notificar: @Sendable (_ titulo: String, _ texto: String) async -> Bool
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?
    /// Nulas até a primeira leitura que der certo.
    private var rotinas: [Rotina]?
    /// Registro global de consumo em 24h (migrado uma vez das rotinas legadas).
    private var consumo: ConsumoGlobal24h?
    private var erroNoConsumo: String?
    /// As que encontraram o plano no teto. Só na memória: ao reabrir o app, não custa conferir de novo.
    private var adiadas: [Rotina.ID: Date] = [:]
    /// Data mínima até quando o plano está adiado globalmente (para análises e sessões).
    private var planoAdiadoAte: Date?

    /// As rotinas a cada mudança, para a aba Rotinas.
    public nonisolated let mudancas: AsyncStream<[Rotina]>
    private let avisar: AsyncStream<[Rotina]>.Continuation

    /// `notificar` devolve falso quando o Mac não deixa: as notificações do app estão desligadas.
    public init(
        arquivo: any ArquivoDeRotinas,
        arquivoDeConsumo: (any ArquivoDeConsumoGlobal)? = nil,
        limites: LimitesDasRotinas = LimitesDasRotinas(),
        notificar: @escaping @Sendable (_ titulo: String, _ texto: String) async -> Bool,
        agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        anotador: (any Anotador)? = nil
    ) {
        self.arquivo = arquivo
        self.arquivoDeConsumo = arquivoDeConsumo
        self.limites = limites
        self.notificar = notificar
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Um arquivo estragado é um erro, e não uma lista vazia: gravar por cima apagaria as suas rotinas.
    @discardableResult
    public func ler() throws -> [Rotina] {
        if let rotinas { return rotinas }
        let lidas = try arquivo.carregar()
        rotinas = lidas
        carregarEMigrarConsumo(com: lidas)
        avisar.yield(lidas)
        return lidas
    }

    private func carregarEMigrarConsumo(com lidas: [Rotina]) {
        guard consumo == nil else { return }
        if let arquivoDeConsumo {
            do {
                if var existente = try arquivoDeConsumo.carregar() {
                    if !existente.migrado {
                        migrarLegadas(lidas, em: &existente)
                        try arquivoDeConsumo.salvar(existente)
                    }
                    consumo = existente
                    erroNoConsumo = nil
                } else {
                    var novo = ConsumoGlobal24h(migrado: false, registros: [])
                    migrarLegadas(lidas, em: &novo)
                    try arquivoDeConsumo.salvar(novo)
                    consumo = novo
                    erroNoConsumo = nil
                }
            } catch {
                // Um arquivo ilegível NÃO equivale a saldo livre (Req 9.14).
                consumo = nil
                erroNoConsumo = "Não consegui ler o consumo global de 24h: \(error)"
            }
        } else {
            var emMemoria = ConsumoGlobal24h(migrado: false, registros: [])
            migrarLegadas(lidas, em: &emMemoria)
            consumo = emMemoria
            erroNoConsumo = nil
        }
    }

    private func migrarLegadas(_ lidas: [Rotina], em registro: inout ConsumoGlobal24h) {
        let agoraAtual = agora()
        // Preserva multiplicidade de execuções legadas (uma entrada por timestamp).
        for rotina in lidas {
            for data in (rotina.execucoes ?? []) where (0..<86_400).contains(agoraAtual.timeIntervalSince(data)) {
                registro.registros.append(RegistroDeConsumoGlobal(id: UUID(), situacao: .debitada, quando: data))
            }
        }
        registro.migrado = true
        registro.podar(em: agoraAtual)
    }

    private func gravar(_ novas: [Rotina]) throws {
        try arquivo.salvar(novas)
        rotinas = novas
        avisar.yield(novas)
    }

    // MARK: Consumo global 24h (Req 9.11, 9.14)

    public func reservasAtivas() -> [RegistroDeConsumoGlobal] {
        consumo?.registros.filter { $0.situacao == .reservada } ?? []
    }

    public func consumoAtual(em data: Date? = nil) -> Int? {
        if rotinas == nil { _ = try? ler() }
        guard let c = consumo else { return nil }
        return c.ativos(em: data ?? agora()).count
    }

    public func motivoDoPlanoAdiado(em data: Date? = nil) -> Date? {
        let ref = data ?? agora()
        guard let ate = planoAdiadoAte, ate > ref else {
            planoAdiadoAte = nil
            return nil
        }
        return ate
    }

    public func registrarPlanoNoTeto(ate: Date?) {
        let ref = agora()
        planoAdiadoAte = ate.flatMap { $0 > ref ? $0 : nil } ?? ref.addingTimeInterval(Self.esperaPeloPlano)
    }

    /// Serializa a última vaga para todas as sessões sujeitas ao teto global de 24h por ID estável.
    public func reservarVaga(id: UUID, em data: Date? = nil) -> ResultadoDaReservaGlobal {
        let ref = data ?? agora()
        if rotinas == nil {
            do { _ = try ler() } catch { return .indisponivel("Cadastro de rotinas indisponível: \(error)") }
        }
        guard var atual = consumo else {
            return .indisponivel(erroNoConsumo ?? "Registro de consumo indisponível.")
        }
        atual.podar(em: ref)
        // Idempotente por ID estável: nunca cobra duas vezes o mesmo ID.
        if atual.registros.contains(where: { $0.id == id }) {
            return .reservada
        }
        let ativos = atual.ativos(em: ref)
        if ativos.count >= limites.execucoesPorDia {
            let primeira = ativos.map(\.quando).min() ?? ref
            return .semVaga(proxima: primeira.addingTimeInterval(86_400))
        }
        atual.registros.append(RegistroDeConsumoGlobal(id: id, situacao: .reservada, quando: ref))
        do {
            if let arquivoDeConsumo { try arquivoDeConsumo.salvar(atual) }
            consumo = atual
            return .reservada
        } catch {
            return .indisponivel("Não consegui persistir a reserva global: \(error)")
        }
    }

    /// Converte uma reserva em débito com hora de início (nunca duplica o mesmo ID).
    public func confirmarInicio(id: UUID, em data: Date? = nil) throws {
        let ref = data ?? agora()
        guard var atual = consumo else {
            throw Rotina.Invalida(erroNoConsumo ?? "Registro de consumo indisponível.")
        }
        atual.podar(em: ref)
        if let idx = atual.registros.firstIndex(where: { $0.id == id }) {
            if atual.registros[idx].situacao == .debitada { return }
            atual.registros[idx].situacao = .debitada
            atual.registros[idx].quando = ref
        } else {
            atual.registros.append(RegistroDeConsumoGlobal(id: id, situacao: .debitada, quando: ref))
        }
        if let arquivoDeConsumo { try arquivoDeConsumo.salvar(atual) }
        consumo = atual
    }

    /// Libera uma reserva somente quando está confirmado que a sessão não iniciou.
    public func liberarReserva(id: UUID) {
        guard var atual = consumo else { return }
        guard let idx = atual.registros.firstIndex(where: { $0.id == id && $0.situacao == .reservada }) else { return }
        atual.registros.remove(at: idx)
        if let arquivoDeConsumo {
            guard (try? arquivoDeConsumo.salvar(atual)) != nil else { return }
        }
        consumo = atual
    }

    /// Reconcilia reservas pendentes no reinício: sem confirmação de não-início, converte conservadoramente em débito.
    public func reconciliarReservas(confirmadasSemInicio: Set<UUID>) {
        let ref = agora()
        guard var atual = consumo else { return }
        var mudou = false
        var novos: [RegistroDeConsumoGlobal] = []
        for var reg in atual.registros {
            if reg.situacao == .reservada {
                if confirmadasSemInicio.contains(reg.id) {
                    mudou = true
                    continue
                } else {
                    reg.situacao = .debitada
                    mudou = true
                }
            }
            novos.append(reg)
        }
        atual.registros = novos
        atual.podar(em: ref)
        if mudou {
            if let arquivoDeConsumo { _ = try? arquivoDeConsumo.salvar(atual) }
            consumo = atual
        }
    }

    // MARK: Reconciliação de acompanhamentos (Req 11.5–11.7)

    /// Reconcilia `rotinas.json` e os arquivos de monitor no `Acompanhador` antes dos ciclos.
    public func reconciliarAcompanhamentos(com acompanhador: Acompanhador) async {
        do {
            let lidas = try ler()
            let ids = Set(lidas.filter { $0.tipo == .acompanhamento }.map(\.id))
            await acompanhador.reconciliar(idsValidos: ids, cadastroLegivel: true)
            await acompanhador.reconciliarNotificacoesIncertas()
        } catch {
            // Cadastro indisponível suspende ciclos sem apagar nenhum arquivo.
            await acompanhador.reconciliar(idsValidos: [], cadastroLegivel: false)
        }
    }

    /// Cria monitor no arquivo primeiro, depois cadastra a rotina; se o cadastro falhar, limpa o arquivo órfão (Req 11.7).
    public func criarAcompanhamento(
        _ rotina: Rotina, alvo: AlvoDeAcompanhamento, criterio: Criterio,
        pedeAnalise: Bool = false, no acompanhador: Acompanhador
    ) async throws -> PreviaDeCriacao {
        guard rotina.tipo == .acompanhamento else {
            throw Rotina.Invalida("Tipo de rotina precisa ser acompanhamento.")
        }
        let atuais = try ler()
        var nova = rotina
        nova.valer(em: agora())
        try nova.conferir(limites, em: agora(), fuso: fuso())
        try caber(em: atuais)

        let previa = try await acompanhador.criar(nova.id, alvo: alvo, criterio: criterio, pedeAnalise: pedeAnalise)
        do {
            // O cartão pode ter esperado, e a reunião, mudado de horário.
            if let inicio = previa.leitura.inicioDaReuniao { nova.acabar(em: inicio) }
            try criar(nova)
            return previa
        } catch {
            await acompanhador.apagar(nova.id)
            throw error
        }
    }

    /// Remove do cadastro de forma durável ANTES de limpar o arquivo do monitor (Req 11.6).
    @discardableResult
    public func apagarAcompanhamento(_ id: Rotina.ID, no acompanhador: Acompanhador) async throws -> Bool {
        let removeu = try apagar(id)
        await acompanhador.apagar(id)
        return removeu
    }

    public func pausarAcompanhamento(_ id: Rotina.ID, no acompanhador: Acompanhador) async throws {
        try pausar(id)
        await acompanhador.pausar(id)
    }

    public func retomarAcompanhamento(_ id: Rotina.ID, no acompanhador: Acompanhador) async throws {
        try retomar(id)
        await acompanhador.retomar(id)
    }

    // MARK: Criar

    /// Lança com o motivo quando o horário ou os limites não deixam.
    public func montar(_ pedido: PedidoDeRotina, suas: String, origem: Rotina.Origem, leuPessoal: Bool = false) throws -> Rotina {
        let rotina = try Rotina(
            tipo: pedido.tipo, titulo: pedido.titulo, objetivo: pedido.objetivo, cron: ExpressaoCron(pedido.cron), umaVez: pedido.umaVez,
            pedido: suas, origem: origem, fim: pedido.fim, acabaEm: pedido.acabaEm, leuPessoal: leuPessoal, criada: agora()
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
            throw Rotina.Invalida("Já há \(limites.ativas) rotinas ativas, que é o máximo. Pause ou apague uma em Ajustes › Rotinas.")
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
        for rotina in vencendoLembretes() {
            guard let rotina = achar(rotina.id) else { continue }
            if let marcada = marcada(rotina, em: agora) { await lembrar(rotina, marcada: marcada, em: agora) }
            await expirar(rotina.id, em: agora)
        }
        return voltar(vencendoLembretes(), em: agora)
    }

    private func vencendoLembretes() -> [Rotina] { ((try? ler()) ?? []).filter { $0.tipo == .lembrete } }
    private func vencendoComClaude() -> [Rotina] { ((try? ler()) ?? []).filter { $0.tipo.usaOClaude } }
    private func vencendoAcompanhamentos() -> [Rotina] { ((try? ler()) ?? []).filter { $0.tipo == .acompanhamento } }
    private func achar(_ id: Rotina.ID) -> Rotina? { rotinas?.first { $0.id == id } }

    /// Para quando era, se já passou da hora.
    private func marcada(_ rotina: Rotina, em agora: Date) -> Date? {
        guard rotina.ativa, let marcada = rotina.proxima(limites, fuso: fuso()), marcada <= agora else { return nil }
        return marcada
    }

    private func voltar(_ grupo: [Rotina], em agora: Date) -> Date {
        let proximas = grupo.filter(\.ativa).compactMap { $0.proxima(limites, fuso: fuso()) }.filter { $0 > agora }
        return min(proximas.min() ?? .distantFuture, agora.addingTimeInterval(Self.espera))
    }

    private func lembrar(_ rotina: Rotina, marcada: Date, em agora: Date) async {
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

    // MARK: Acompanhamentos (ciclo próprio, sem Claude — Req 7.1, 8.1, 8.2, 8.10, 8.13)

    /// Roda uma Verificação por Acompanhamento vencido, uma de cada vez, fora do Teto de execuções.
    @discardableResult
    public func verificar(
        acompanhar: @Sendable (Rotina, Date) async -> ResultadoDaVerificacao,
        entregar: @Sendable (Entrega, Rotina) async -> Void
    ) async -> Date {
        for rotina in vencendoAcompanhamentos() {
            guard !Task.isCancelled else { break }
            let agoraAtual = agora()
            guard let rotina = achar(rotina.id) else { continue }
            // Req 8.13: se a validade acabou durante uma espera, encerra sem começar outra verificação. A hora da reunião pede uma
            // última, porque ela pode ter sido adiada.
            let chegouAReuniao = rotina.chegouAReuniao(em: agoraAtual)
            if !chegouAReuniao, let expira = rotina.expira(limites), expira <= agoraAtual {
                await expirar(rotina.id, em: agoraAtual)
                continue
            }
            guard let marcada = marcada(rotina, em: agoraAtual) ?? (chegouAReuniao ? rotina.acabaEm : nil) else { continue }

            // Marca início da verificação sem contar no teto do Claude (usaOClaude == false).
            let antes = rotina
            let rastroAcomp = Rastro(origem: .acompanhamento, rotina: rotina.id)
            let resultado = await ContextoDaTrilha.$rastro.withValue(rastroAcomp) {
                await acompanhar(rotina, marcada)
            }
            if chegouAReuniao, !resultado.encerrado, resultado.inicioDaReuniao == nil {
                // Não deu para saber se ela mudou. Tenta por mais um tempo antes de encerrar.
                if let acabaEm = rotina.acabaEm, agora().timeIntervalSince(acabaEm) >= Self.esperaPelaReuniao {
                    await expirar(rotina.id, em: agora())
                }
                continue
            }
            if resultado.recusada != nil {
                // Em Espera da Fonte ou backoff, não desloca a cadência nem marca erro extra.
                continue
            }
            if resultado.descartada || resultado.erroDeGravacao != nil {
                continue
            }
            if mudar(rotina.id, { r in
                r.comecar(em: agoraAtual)
                if let inicio = resultado.inicioDaReuniao { r.acabar(em: inicio) }
                if resultado.encerrado { r.encerrar() }
                r.terminar(aviso: resultado.entregas.last?.textoParaDespacho, falha: nil)
            }) {
                // Se a entrega já está pronta (sem Análise), despacha imediatamente.
                if let atualizada = achar(rotina.id) {
                    for entrega in resultado.entregas where entrega.estado == .pronta {
                        await entregar(entrega, atualizada)
                    }
                }
            } else {
                _ = antes
            }
            await expirar(rotina.id, em: agora())
        }
        return voltar(vencendoAcompanhamentos(), em: agora())
    }

    /// Depois de um "Executar agora": o alvo pode ter acabado, e a reunião, mudado de horário.
    public func anotar(_ resultado: ResultadoDaVerificacao, em id: Rotina.ID) {
        guard resultado.encerrado || resultado.inicioDaReuniao != nil else { return }
        mudar(id) { rotina in
            if let inicio = resultado.inicioDaReuniao { rotina.acabar(em: inicio) }
            if resultado.encerrado { rotina.encerrar() }
        }
    }

    // MARK: Alertas e pesquisas

    /// Roda, uma de cada vez, as que usam o Claude, e diz quando voltar, como `rodar`.
    @discardableResult
    public func trabalhar(
        preparar: @Sendable (Rotina) async throws -> Desfecho, entregar: @Sendable (Aviso, Rotina) async throws -> Bool
    ) async -> Date {
        for rotina in vencendoComClaude() {
            guard !Task.isCancelled else { break }
            let agora = agora()
            guard let rotina = achar(rotina.id) else { continue }
            if marcada(rotina, em: agora) != nil {
                if let motivo = espera(rotina, em: agora) {
                    ContextoDaTrilha.$rastro.withValue(Rastro(origem: .rotina, rotina: rotina.id)) {
                        anotador?.decidir(
                            .rotina,
                            "Rotina esperando: \(rotina.titulo)",
                            resultado: "esperar",
                            motivo: motivo,
                            campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString]
                        )
                    }
                    if rotina.falha != motivo { mudar(rotina.id) { $0.esperar(motivo) } }
                } else {
                    await executar(rotina, em: agora, preparar, entregar)
                }
            }
            await expirar(rotina.id, em: self.agora())
        }
        return voltar(vencendoComClaude(), em: agora())
    }

    /// Por que uma rotina que está na hora ainda não pode rodar.
    private func espera(_ rotina: Rotina, em agora: Date) -> String? {
        if let ate = adiadas[rotina.id] {
            guard ate <= agora else { return "O plano está no teto. Ela roda \(Rotina.quando(ate, agora: agora, fuso: fuso()))." }
            adiadas[rotina.id] = nil
        }
        if let erroNoConsumo { return erroNoConsumo }
        guard var atual = consumo else { return "Registro de consumo indisponível." }
        atual.podar(em: agora)
        consumo = atual
        let ativos = atual.ativos(em: agora)
        guard ativos.count >= limites.execucoesPorDia, let primeira = ativos.map(\.quando).min() else { return nil }
        let vaga = Rotina.quando(primeira.addingTimeInterval(86_400), agora: agora, fuso: fuso())
        return "As rotinas já rodaram \(ativos.count) vezes em 24 horas, que é o máximo. Ela roda \(vaga)."
    }

    private func executar(
        _ rotina: Rotina, em agora: Date, _ preparar: @Sendable (Rotina) async throws -> Desfecho,
        _ entregar: @Sendable (Aviso, Rotina) async throws -> Bool
    ) async {
        let rastro = Rastro(origem: .rotina, rotina: rotina.id)
        let reservaID = UUID()
        switch reservarVaga(id: reservaID, em: agora) {
        case .reservada:
            ContextoDaTrilha.$rastro.withValue(rastro) {
                anotador?.decidir(
                    .rotina,
                    "Rotina roda agora: \(rotina.titulo)",
                    resultado: "rodar",
                    campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString]
                )
            }
        case .semVaga(let proxima):
            let vaga = Rotina.quando(proxima, agora: agora, fuso: fuso())
            let motivo = "As rotinas já rodaram \(limites.execucoesPorDia) vezes em 24 horas, que é o máximo. Ela roda \(vaga)."
            ContextoDaTrilha.$rastro.withValue(rastro) {
                anotador?.decidir(.rotina, "Rotina sem vaga: \(rotina.titulo)", resultado: "esperar", motivo: motivo, campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString])
            }
            mudar(rotina.id) { $0.esperar(motivo) }
            return
        case .indisponivel(let motivo):
            ContextoDaTrilha.$rastro.withValue(rastro) {
                anotador?.decidir(.rotina, "Rotina indisponível: \(rotina.titulo)", resultado: "esperar", motivo: motivo, campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString])
            }
            mudar(rotina.id) { $0.esperar(motivo) }
            return
        }

        guard mudar(rotina.id, { $0.comecar(em: agora) }) else {
            liberarReserva(id: reservaID)
            return
        }
        do {
            try confirmarInicio(id: reservaID, em: agora)
        } catch {
            liberarReserva(id: reservaID)
            mudar(rotina.id) { $0.voltar(a: rotina, falha: "\(error)", conta: false) }
            return
        }

        let inicio = self.agora()
        await ContextoDaTrilha.$rastro.withValue(rastro) {
            do {
                switch try await preparar(rotina) {
                case .nada(let motivo):
                    concluir(rotina.id) { $0.terminar(aviso: nil, motivo: motivo, falha: nil) }
                    anotador?.anotar(
                        .trabalhoFim,
                        "Rotina \(rotina.titulo): nada novo",
                        campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "nadaNovo", "motivo": motivo],
                        duracao: max(0, self.agora().timeIntervalSince(inicio))
                    )
                case .aviso(let aviso):
                    guard let atual = achar(rotina.id) else { return }
                    let notificou = try await entregar(aviso, atual)
                    concluir(rotina.id) {
                        $0.terminar(
                            aviso: aviso.resumo, leuPessoal: aviso.leuPessoal,
                            falha: notificou ? nil : "O aviso está na conversa, mas as notificações do app estão desligadas nos Ajustes do Sistema."
                        )
                    }
                    anotador?.anotar(
                        .trabalhoFim,
                        "Rotina \(rotina.titulo): avisou",
                        campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "avisou"],
                        duracao: max(0, self.agora().timeIntervalSince(inicio))
                    )
                }
            } catch is CancellationError {
                adiar(rotina, reservaID: reservaID, motivo: rotina.falha)
                anotador?.anotar(
                    .trabalhoFim,
                    "Rotina \(rotina.titulo): cancelada",
                    campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "cancelada"],
                    duracao: max(0, self.agora().timeIntervalSince(inicio))
                )
            } catch ErroDoMotor.limiteDoPlano(let ate) {
                registrarPlanoNoTeto(ate: ate)
                adiar(rotina, reservaID: reservaID, ate: ate)
                anotador?.anotar(
                    .trabalhoFim,
                    "Rotina \(rotina.titulo): adiada pelo plano",
                    campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "adiada"],
                    duracao: max(0, self.agora().timeIntervalSince(inicio))
                )
            } catch let erro as PesquisaSemCota {
                adiar(rotina, reservaID: reservaID, ate: erro.ate, conta: true)
                anotador?.anotar(
                    .trabalhoFim,
                    "Rotina \(rotina.titulo): pesquisa sem cota",
                    campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "semCota"],
                    duracao: max(0, self.agora().timeIntervalSince(inicio))
                )
            } catch {
                let motivo = "\(error)"
                var soVoceResolve = false
                if case ErroDoMotor.precisaDeVoce = error { soVoceResolve = !([rotina] + (rotinas ?? [])).contains { $0.falha == motivo } }
                mudar(rotina.id) { $0.terminar(aviso: nil, falha: motivo) }
                if rotina.umaVez || soVoceResolve { _ = await notificar("Não consegui rodar \"\(rotina.titulo)\"", motivo) }
                anotador?.anotar(
                    .trabalhoFim,
                    "Rotina \(rotina.titulo): falhou",
                    campos: ["titulo": rotina.titulo, "rotina": rotina.id.uuidString, "desfecho": "falhou", "motivo": motivo],
                    duracao: max(0, self.agora().timeIntervalSince(inicio)),
                    falhou: true
                )
            }
        }
    }

    private func adiar(_ rotina: Rotina, reservaID: UUID, ate: Date?, conta: Bool = false) {
        let agora = agora()
        adiadas[rotina.id] = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
        adiar(rotina, reservaID: reservaID, motivo: espera(rotina, em: agora), conta: conta)
    }

    /// Ela volta a estar na hora. `conta` quando o Claude já foi usado, e aí vale para o teto do dia.
    private func adiar(_ rotina: Rotina, reservaID: UUID, motivo: String?, conta: Bool = false) {
        if !conta, var atual = consumo {
            atual.registros.removeAll { $0.id == reservaID }
            if let arquivoDeConsumo { _ = try? arquivoDeConsumo.salvar(atual) }
            consumo = atual
        }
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
        if rotina.fim == nil, rotina.acabaEm == nil, !rotina.pausada {
            _ = await notificar("A rotina \"\(rotina.titulo)\" expirou", "Ela já não roda. Para continuar, renove em Ajustes › Rotinas.")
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
