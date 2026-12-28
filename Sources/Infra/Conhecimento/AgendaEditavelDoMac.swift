import Aplicacao
import Dominio
import Foundation
#if canImport(EventKit)
import EventKit

/// O Calendário deste Mac, para o assistente ler e mudar na hora. O índice continua lendo pela `AgendaDoMac`.
///
/// Tem o próprio `EKEventStore`: o do índice é zerado a cada leitura, o que estragaria uma mudança no meio. É um só,
/// criado na primeira vez, depois da permissão: o macOS para de responder a quem abre vários, e o que nasce antes da
/// permissão não enxerga nada.
public actor AgendaEditavelDoMac: AgendaEditavel {
    private var loja: EKEventStore?

    public init() {}

    public func calendarios() throws -> [String] {
        let loja = try aberta()
        let padrao = loja.defaultCalendarForNewEvents
        let todos = loja.calendars(for: .event).filter(Self.aceitaEventos)
        let ordenados = todos.filter { $0 != padrao }.map(\.title).sorted()
        return (padrao.map { Self.aceitaEventos($0) ? [$0.title] : [] } ?? []) + ordenados
    }

    public func eventos(em periodo: DateInterval) throws -> [EventoNaAgenda] {
        let loja = try aberta()
        // Mudanças feitas no app Calendário ou em outro aparelho desde a última vez.
        loja.reset()
        let todos = loja.calendars(for: .event)
        guard !todos.isEmpty else { throw FonteIndisponivel("o Calendário do Mac não respondeu") }
        // Aniversários e calendários assinados (feriados, jogos) não são compromissos seus.
        let calendarios = todos.filter { $0.type != .birthday && $0.type != .subscription }
        // Lista vazia significaria "todos".
        guard !calendarios.isEmpty else { return [] }
        let busca = loja.predicateForEvents(withStart: periodo.start, end: periodo.end, calendars: calendarios)
        return loja.events(matching: busca).compactMap { evento in
            guard evento.status != .canceled else { return nil }
            if (evento.attendees ?? []).contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) { return nil }
            return Self.retrato(evento)
        }
    }

    public func criar(_ dados: DadosDoEvento) throws -> EventoNaAgenda {
        let loja = try aberta()
        let evento = EKEvent(eventStore: loja)
        guard let calendario = try calendario(dados.calendario, em: loja) ?? loja.defaultCalendarForNewEvents else {
            throw FonteIndisponivel("o Mac não tem um calendário padrão para eventos novos: escolha um em Calendário › Ajustes")
        }
        evento.calendar = calendario
        aplicar(dados, em: evento)
        try loja.save(evento, span: .thisEvent, commit: true)
        return Self.retrato(evento)
    }

    public func mudar(_ antes: EventoNaAgenda, para dados: DadosDoEvento, daquiEmDiante: Bool) throws -> EventoNaAgenda {
        let loja = try aberta()
        let evento = try achar(antes, em: loja)
        if let nome = dados.calendario, let calendario = try calendario(nome, em: loja) { evento.calendar = calendario }
        aplicar(dados, em: evento)
        try loja.save(evento, span: daquiEmDiante ? .futureEvents : .thisEvent, commit: true)
        return Self.retrato(evento)
    }

    public func apagar(_ antes: EventoNaAgenda, daquiEmDiante: Bool) throws {
        let loja = try aberta()
        let evento = try achar(antes, em: loja)
        try loja.remove(evento, span: daquiEmDiante ? .futureEvents : .thisEvent, commit: true)
    }

    // MARK: Por dentro

    private func aberta() throws -> EKEventStore {
        guard AgendaDoMac.acesso() == .liberado else {
            throw FonteIndisponivel("o app não tem permissão para o calendário: libere em Ajustes › Conexões")
        }
        if let loja { return loja }
        let nova = EKEventStore()
        loja = nova
        return nova
    }

    /// A vez certa de um evento que se repete: todas têm o mesmo id, e o que as separa é a hora em que começam.
    private func achar(_ procurado: EventoNaAgenda, em loja: EKEventStore) throws -> EKEvent {
        loja.reset()
        let inicio = procurado.compromisso.inicio
        let busca = loja.predicateForEvents(
            withStart: inicio.addingTimeInterval(-86_400), end: max(procurado.compromisso.fim, inicio).addingTimeInterval(86_400), calendars: nil
        )
        if let evento = loja.events(matching: busca).first(where: { $0.eventIdentifier == procurado.id && $0.startDate == inicio }) {
            return evento
        }
        if !procurado.compromisso.repete, let evento = loja.event(withIdentifier: procurado.id) { return evento }
        throw FonteIndisponivel("o evento mudou ou foi apagado no Calendário: use `ver_agenda` de novo")
    }

    private func calendario(_ nome: String?, em loja: EKEventStore) throws -> EKCalendar? {
        guard let nome else { return nil }
        guard let calendario = loja.calendars(for: .event).first(where: { Self.aceitaEventos($0) && $0.title == nome }) else {
            throw FonteIndisponivel("o calendário \(nome) não aceita eventos")
        }
        return calendario
    }

    private func aplicar(_ dados: DadosDoEvento, em evento: EKEvent) {
        if let titulo = dados.titulo { evento.title = titulo }
        if let diaInteiro = dados.diaInteiro { evento.isAllDay = diaInteiro }
        if let inicio = dados.inicio { evento.startDate = inicio }
        // No dia inteiro, o Calendário quer o fim dentro do último dia, não a meia-noite seguinte.
        if let fim = dados.fim { evento.endDate = evento.isAllDay ? max(evento.startDate, fim.addingTimeInterval(-1)) : fim }
        if let local = dados.local { evento.location = local.isEmpty ? nil : local }
        if let notas = dados.notas { evento.notes = notas.isEmpty ? nil : notas }
    }

    private static func aceitaEventos(_ calendario: EKCalendar) -> Bool {
        calendario.allowsContentModifications && calendario.type != .birthday && calendario.type != .subscription
    }

    private static func retrato(_ evento: EKEvent) -> EventoNaAgenda {
        let convidados = evento.attendees ?? []
        let outros = convidados.filter { !$0.isCurrentUser }
        // Um convite que outra pessoa organizou muda só aqui, e o Calendário desfaz na próxima sincronização.
        let deOutro = evento.organizer.map { !$0.isCurrentUser } ?? false
        return EventoNaAgenda(
            id: evento.eventIdentifier ?? evento.calendarItemIdentifier,
            compromisso: Compromisso(
                titulo: evento.title ?? "", inicio: evento.startDate, fim: evento.endDate, diaInteiro: evento.isAllDay,
                local: evento.location ?? "", notas: evento.notes ?? "",
                // Sem nome, o sistema devolve o endereço de e-mail: fica de fora.
                participantes: outros.compactMap(\.name).filter { !$0.contains("@") },
                calendario: evento.calendar?.title ?? "", repete: evento.hasRecurrenceRules
            ),
            comOutros: !outros.isEmpty,
            editavel: (evento.calendar?.allowsContentModifications ?? false) && !deOutro
        )
    }
}
#endif
