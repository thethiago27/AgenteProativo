import Dominio
import Foundation

/// Decide quando o Assistente visita o Espaço sozinho e guarda o que ele fez.
///
/// Quem o acorda é o app, no mesmo ciclo das rotinas, da Iniciativa e do Feed, e depois deles: assim só há uma sessão do Claude por
/// vez. As regras de horário, tolerância e tentativas são as do `Curador`.
public actor Visitante {
    static let esperaPeloPlano: TimeInterval = 3_600
    static let tentativasPorOcorrencia = 2
    static let esperaPelaTentativa: TimeInterval = 300

    private let zelador: Zelador
    private let preparador: Preparador
    private let ajustes: AjustesDoEspaco
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?

    /// Só na memória: ao reabrir o app, não custa conferir o plano de novo.
    private var adiadaAte: Date?
    /// Quando ele viu o pedido da pessoa pela primeira vez. Um pedido também não espera o plano para sempre.
    private var pedidoEm: Date?

    /// Se há uma Visita acontecendo agora.
    public nonisolated let andamento: AsyncStream<Bool>
    private let avisar: AsyncStream<Bool>.Continuation

    public init(
        zelador: Zelador, preparador: Preparador, ajustes: AjustesDoEspaco = AjustesDoEspaco(), agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }, anotador: (any Anotador)? = nil
    ) {
        self.zelador = zelador
        self.preparador = preparador
        self.ajustes = ajustes
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
        (andamento, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Faz no máximo uma Visita e devolve quando quer passar de novo. `entregar` notifica o que há de novo. Com as Visitas desligadas ou o
    /// `mundo.json` estragado, nada roda.
    @discardableResult
    public func passar(entregar: @Sendable ([Criacao], String) async -> Void) async -> Date? {
        guard let mundo = try? await zelador.ler(), mundo.ligado else {
            pedidoEm = nil
            return nil
        }
        let instante = agora()
        var ocorrencia: Date?
        let desde = max(mundo.ligadoEm ?? .distantPast, mundo.ultimaOcorrencia ?? .distantPast)
        switch AgendaDosMomentos.devida(ajustes.horario, desde: desde, agora: instante, tolerancia: AjustesDoEspaco.tolerancia, fuso: fuso()) {
        case .rodar(let horario): ocorrencia = horario
        case .perdida(let horario):
            let quando = Rotina.quando(horario, agora: instante, fuso: fuso())
            await zelador.registrar { mundo, _ in
                mundo.encerrar(horario)
                mundo.motivo = "A vez de \(quando) passou da tolerância de 3 horas."
                mundo.falha = nil
            }
        case nil: break
        }
        pedidoEm = mundo.pedirAgora ? pedidoEm ?? instante : nil
        var interrompida = false
        if ocorrencia != nil || mundo.pedirAgora, adiadaAte.map({ $0 <= instante }) != false {
            adiadaAte = nil
            interrompida = await !visitar(ocorrencia, entregar)
        }
        return await proximaPassada(interrompida: interrompida)
    }

    /// Falso quando ela foi interrompida: o Mundo fica como estava, e a vez também.
    private func visitar(_ ocorrencia: Date?, _ entregar: @Sendable ([Criacao], String) async -> Void) async -> Bool {
        guard let (mundo, sinais) = try? await zelador.paraVisitar() else { return true }
        let instante = agora(), fuso = fuso()
        avisar.yield(true)
        defer { avisar.yield(false) }
        let rastro = Rastro(origem: .espaco)
        guard let colheita = await ContextoDaTrilha.$rastro.withValue(rastro, operation: {
            try? await preparador.visitar(
                mundo, sinais: sinais, Instrucoes.pedido(daVisitaA: mundo, sinais: sinais, em: instante, fuso: fuso), agora: agora, anotador: anotador
            )
        }) else { return false }

        anotador?.anotar(
            .trabalhoFim, "Visita ao Espaço: \(colheita.obras.count) obra(s)", campos: ["obras": "\(colheita.obras.count)"],
            duracao: max(0, agora().timeIntervalSince(instante)), falhou: colheita.falha != nil && colheita.obras.isEmpty, rastro: rastro
        )
        // Quem só olhou e contou algo também fez uma Visita.
        guard colheita.obras.isEmpty, colheita.relato.isEmpty || colheita.falha != nil else {
            await guardar(colheita, ocorrencia, entregar)
            return true
        }
        switch colheita.falha {
        case ErroDoMotor.limiteDoPlano(let ate)?: await adiar(ate, ocorrencia)
        case let falha?: await falhou("\(falha)", ocorrencia)
        case nil: await falhou("O Claude terminou sem criar nem contar nada.", ocorrencia)
        }
        return true
    }

    private func guardar(_ colheita: Visita.Colheita, _ ocorrencia: Date?, _ entregar: @Sendable ([Criacao], String) async -> Void) async {
        let novas: [Criacao]
        do {
            novas = try await zelador.guardarVisita(
                colheita.obras, relato: colheita.relato, ocorrencia: ocorrencia, falha: colheita.falha.map { "A visita caiu antes do fim: \($0)" }
            )
        } catch {
            return await falhou("Não consegui gravar mundo.json: \(error)", ocorrencia)
        }
        // A pessoa pode ter mudado de ideia enquanto a sessão rodava.
        guard !novas.isEmpty, let mundo = try? await zelador.ler(), mundo.ligado, mundo.avisar else { return }
        await entregar(novas, colheita.relato)
    }

    /// Um horário tem duas tentativas. Um pedido da pessoa tem uma: ela vê a falha e pode pedir de novo.
    private func falhou(_ falha: String, _ ocorrencia: Date?) async {
        await zelador.registrar { mundo, agora in
            mundo.ultimaVisita = agora
            mundo.motivo = nil
            mundo.falha = falha
            mundo.pedirAgora = false
            guard ocorrencia != nil else { return }
            mundo.tentativas += 1
            if mundo.tentativas >= Self.tentativasPorOcorrencia { mundo.encerrar(ocorrencia) }
        }
    }

    /// O plano está no teto: nada foi gasto, e a vez continua valendo até o fim da tolerância.
    private func adiar(_ ate: Date?, _ ocorrencia: Date?) async {
        let instante = agora(), fuso = fuso()
        let volta = ate.flatMap { $0 > instante ? $0 : nil } ?? instante.addingTimeInterval(Self.esperaPeloPlano)
        adiadaAte = volta
        let quando = Rotina.quando(volta, agora: instante, fuso: fuso)
        let limite = (ocorrencia ?? pedidoEm ?? instante).addingTimeInterval(AjustesDoEspaco.tolerancia)
        await zelador.registrar { mundo, _ in
            mundo.motivo = nil
            mundo.falha = volta <= limite ? "O plano está no teto. Volto \(quando)." : "O plano está no teto até \(quando), e a vez passou."
            if volta > limite {
                mundo.encerrar(ocorrencia)
                mundo.pedirAgora = false
            }
        }
    }

    private func proximaPassada(interrompida: Bool) async -> Date? {
        guard let mundo = try? await zelador.ler(), mundo.ligado else { return nil }
        let instante = agora()
        let adiada = adiadaAte.flatMap { $0 > instante ? $0 : nil }
        let tentativa = mundo.tentativas > 0 && adiada == nil ? instante.addingTimeInterval(Self.esperaPelaTentativa) : nil
        // Depois de uma interrupção, o pedido é o mesmo, e não volta na hora: seria uma Visita atrás da outra, gastando o plano.
        let pedido = mundo.pedirAgora && !interrompida && adiada == nil ? instante : nil
        return [adiada, tentativa, pedido, ajustes.horario.proxima(depoisDe: instante, fuso: fuso())].compactMap(\.self).min()
    }
}
