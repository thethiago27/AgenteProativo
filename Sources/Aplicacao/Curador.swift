import Dominio
import Foundation

/// Decide quando roda uma Curadoria e guarda o que ela trouxe.
///
/// Quem o acorda é o app, no mesmo ciclo das rotinas e da Iniciativa e depois delas: assim só há uma sessão do Claude por vez.
public actor Curador {
    /// Quanto esperar pelo plano quando ninguém diz quando ele renova.
    static let esperaPeloPlano: TimeInterval = 3_600
    static let tentativasPorOcorrencia = 2
    /// Quanto esperar pela segunda tentativa: a internet ou o Claude podem ter caído por um instante.
    static let esperaPelaTentativa: TimeInterval = 300

    private let mural: Mural
    private let preparador: Preparador
    private let ajustes: AjustesDoFeed
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?

    /// Só na memória: ao reabrir o app, não custa conferir o plano de novo.
    private var adiadaAte: Date?
    /// Quando ele viu o pedido da pessoa pela primeira vez. Um pedido também não espera o plano para sempre.
    private var pedidoEm: Date?

    /// Se há uma Curadoria rodando agora.
    public nonisolated let andamento: AsyncStream<Bool>
    private let avisar: AsyncStream<Bool>.Continuation

    /// `preparador` traz a memória, a personalidade e a internet, com as travas de sempre.
    public init(
        mural: Mural, preparador: Preparador, ajustes: AjustesDoFeed = AjustesDoFeed(), agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        anotador: (any Anotador)? = nil
    ) {
        self.mural = mural
        self.preparador = preparador
        self.ajustes = ajustes
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
        (andamento, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Roda no máximo uma Curadoria e devolve quando quer passar de novo. `entregar` notifica que chegaram Itens e diz se o macOS
    /// mostrou a notificação.
    ///
    /// Com o Feed ou a Pesquisa desligados, ou o `feed.json` estragado, nada roda.
    @discardableResult
    public func passar(entregar: @Sendable ([ItemDoFeed]) async -> Bool) async -> Date? {
        guard preparador.pesquisa, let feed = try? await mural.ler(), feed.ligado else {
            pedidoEm = nil
            return nil
        }
        let instante = agora()
        var ocorrencia: Date?
        let desde = max(feed.ligadoEm ?? .distantPast, feed.ultimaOcorrencia ?? .distantPast)
        switch AgendaDosMomentos.devida(ajustes.horario, desde: desde, agora: instante, tolerancia: AjustesDoFeed.tolerancia, fuso: fuso()) {
        case .rodar(let horario): ocorrencia = horario
        case .perdida(let horario):
            let quando = Rotina.quando(horario, agora: instante, fuso: fuso())
            await mural.registrar { feed, _ in
                feed.encerrar(horario)
                feed.motivo = "A vez de \(quando) passou da tolerância de 3 horas."
                feed.falha = nil
            }
        case nil: break
        }
        pedidoEm = feed.pedirAgora ? pedidoEm ?? instante : nil
        var interrompida = false
        if ocorrencia != nil || feed.pedirAgora, adiadaAte.map({ $0 <= instante }) != false {
            adiadaAte = nil
            interrompida = await !montar(feed, ocorrencia, entregar)
        }
        return await proximaPassada(interrompida: interrompida)
    }

    /// Um pedido da pessoa e o horário que já está na vez saem numa Curadoria só. O próximo horário continua valendo. Falso quando ela foi
    /// interrompida, e a vez continua como estava.
    private func montar(_ feed: Feed, _ ocorrencia: Date?, _ entregar: @Sendable ([ItemDoFeed]) async -> Bool) async -> Bool {
        let instante = agora(), fuso = fuso()
        let interesses = InteressesDoFeed.calcular(feed.itens, desde: feed.aprendizadoDesde, agora: instante, fuso: fuso)
        let contexto = ContextoDaCuradoria(feed, interesses: interesses, itensPorVez: ajustes.itensPorVez, agora: instante)
        avisar.yield(true)
        defer { avisar.yield(false) }
        let rastro = Rastro(origem: .feed)
        // O app está fechando: a ocorrência e o pedido ficam para quando ele voltar, e os Itens se perdem.
        guard let colheita = await ContextoDaTrilha.$rastro.withValue(rastro, operation: {
            try? await preparador.curar(
                TriagemDoFeed.Contexto(feed, interesses: interesses, itensPorVez: ajustes.itensPorVez, agora: instante),
                Instrucoes.pedido(contexto, em: instante, fuso: fuso), agora: agora, anotador: anotador,
                instrucoes: { Instrucoes.daCuradoria(perfil: $0, alma: $1, pesquisa: $2) }
            )
        }) else { return false }

        let duracao = max(0, agora().timeIntervalSince(instante))
        anotador?.anotar(
            .trabalhoFim,
            "Curadoria do Feed: \(colheita.itens.count) entrou(ram), \(colheita.recusados) recusado(s)",
            campos: [
                "entraram": "\(colheita.itens.count)",
                "recusados": "\(colheita.recusados)",
            ],
            duracao: duracao,
            falhou: colheita.falha != nil && colheita.itens.isEmpty,
            rastro: rastro
        )

        guard colheita.itens.isEmpty else {
            await guardar(colheita, ocorrencia, entregar)
            return true
        }
        switch colheita.falha {
        case nil: await encerrar(ocorrencia, motivo: colheita.motivo, suspeito: colheita.suspeito)
        case is PesquisaSemCota: await encerrar(ocorrencia, motivo: "A cota da pesquisa acabou.", suspeito: colheita.suspeito)
        case ErroDoMotor.limiteDoPlano(let ate)?: await adiar(ate, ocorrencia)
        case let falha?: await falhou("\(falha)", ocorrencia, suspeito: colheita.suspeito)
        }
        return true
    }

    private func guardar(_ colheita: Curadoria.Colheita, _ ocorrencia: Date?, _ entregar: @Sendable ([ItemDoFeed]) async -> Bool) async {
        let falha = colheita.falha.map { $0 is PesquisaSemCota ? "A cota da pesquisa acabou no meio." : "\($0)" }
        do {
            try await mural.guardarCuradoria(colheita.itens, suspeito: colheita.suspeito, ocorrencia: ocorrencia, falha: falha)
        } catch {
            return await falhou("Não consegui gravar feed.json: \(error)", ocorrencia, suspeito: colheita.suspeito)
        }
        // A pessoa pode ter mudado de ideia enquanto a sessão rodava: os Itens ficam, mas ninguém a chama.
        guard let feed = try? await mural.ler(), feed.ligado, feed.avisar else { return }
        if await !entregar(colheita.itens) { await mural.registrar { feed, _ in feed.semNotificacao = true } }
    }

    private func encerrar(_ ocorrencia: Date?, motivo: String?, suspeito: Bool) async {
        await mural.registrar { feed, agora in
            feed.registrar(ultima: agora, trouxe: 0, motivo: motivo, suspeito: suspeito)
            feed.encerrar(ocorrencia)
            feed.pedirAgora = false
        }
    }

    /// Um horário tem duas tentativas. Um pedido da pessoa tem uma: ela vê a falha e pode pedir de novo.
    private func falhou(_ falha: String, _ ocorrencia: Date?, suspeito: Bool) async {
        await mural.registrar { feed, agora in
            feed.registrar(ultima: agora, trouxe: 0, falha: falha, suspeito: suspeito)
            feed.pedirAgora = false
            guard ocorrencia != nil else { return }
            feed.tentativas += 1
            if feed.tentativas >= Self.tentativasPorOcorrencia { feed.encerrar(ocorrencia) }
        }
    }

    /// O plano está no teto: nada foi gasto, e a vez continua valendo até o fim da Tolerância.
    private func adiar(_ ate: Date?, _ ocorrencia: Date?) async {
        let instante = agora(), fuso = fuso()
        let volta = ate.flatMap { $0 > instante ? $0 : nil } ?? instante.addingTimeInterval(Self.esperaPeloPlano)
        adiadaAte = volta
        let quando = Rotina.quando(volta, agora: instante, fuso: fuso)
        let limite = (ocorrencia ?? pedidoEm ?? instante).addingTimeInterval(AjustesDoFeed.tolerancia)
        await mural.registrar { feed, _ in
            feed.motivo = nil
            feed.falha = volta <= limite ? "O plano está no teto. Volto \(quando)." : "O plano está no teto até \(quando), e a vez passou."
            if volta > limite {
                feed.encerrar(ocorrencia)
                feed.pedirAgora = false
            }
        }
    }

    private func proximaPassada(interrompida: Bool) async -> Date? {
        guard let feed = try? await mural.ler(), feed.ligado else { return nil }
        let instante = agora()
        let adiada = adiadaAte.flatMap { $0 > instante ? $0 : nil }
        // Um horário que falhou uma vez ainda tem outra, e ninguém mais acordaria o app para ela.
        let tentativa = feed.tentativas > 0 && adiada == nil ? instante.addingTimeInterval(Self.esperaPelaTentativa) : nil
        // A pessoa pode ter pedido enquanto esta passada acabava. Depois de uma interrupção, o pedido é o mesmo, e não volta na hora: seria
        // uma Curadoria atrás da outra, gastando o plano.
        let pedido = feed.pedirAgora && !interrompida && adiada == nil ? instante : nil
        return [adiada, tentativa, pedido, ajustes.horario.proxima(depoisDe: instante, fuso: fuso())].compactMap(\.self).min()
    }
}
