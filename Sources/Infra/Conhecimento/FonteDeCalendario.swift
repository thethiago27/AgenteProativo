import Aplicacao
import CryptoKit
import Dominio
import Foundation
import Synchronization
#if canImport(EventKit)
import EventKit
#endif

/// Um compromisso, já sem o que não interessa guardar (e-mails dos convidados, links).
public struct Compromisso: Hashable, Sendable {
    public var titulo: String
    public var inicio: Date
    public var fim: Date
    public var diaInteiro: Bool
    public var local: String
    public var notas: String
    public var participantes: [String]
    public var calendario: String

    public init(
        titulo: String, inicio: Date, fim: Date, diaInteiro: Bool = false, local: String = "", notas: String = "",
        participantes: [String] = [], calendario: String = ""
    ) {
        self.titulo = titulo
        self.inicio = inicio
        self.fim = fim
        self.diaInteiro = diaInteiro
        self.local = local
        self.notas = notas
        self.participantes = participantes
        self.calendario = calendario
    }
}

public enum AcessoAoCalendario: Sendable {
    case naoPerguntado, liberado, negado
}

/// A sua agenda, um documento por dia. Assim um evento repetido aparece em cada dia em que acontece,
/// e "o que tenho amanhã?" é só achar o dia.
public struct FonteDeCalendario: FonteDeConhecimento {
    public static let identificador = "calendario"
    public let nome = identificador

    private static let prefixo = "agenda:"
    private static let meses = 12
    private static let maximoDeNotas = 500

    private let acesso: @Sendable () -> AcessoAoCalendario
    /// O que acontece, no todo ou em parte, dentro do intervalo.
    private let ler: @Sendable (DateInterval) throws -> [Compromisso]
    private let calendario: Calendar
    private let agora: @Sendable () -> Date
    private let lidos = Lidos()

    /// O que a última listagem trouxe. Reler o Calendário a cada dia é lento e, depois de alguns, ele devolve vazio.
    private final class Lidos: Sendable {
        let porOrigem = Mutex<[String: [Compromisso]]>([:])
    }

    public init(
        acesso: @escaping @Sendable () -> AcessoAoCalendario, ler: @escaping @Sendable (DateInterval) throws -> [Compromisso],
        calendario: Calendar = .current, agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.acesso = acesso
        self.ler = ler
        self.calendario = calendario
        self.agora = agora
    }

    public func origens() async throws -> [Origem] {
        switch acesso() {
        // Lista vazia faz o índice esquecer a agenda: você tirou a permissão.
        case .negado: return []
        // Com um erro, nada é apagado: pode ser só o macOS que ainda não reconheceu esta versão do app.
        case .naoPerguntado: throw FonteIndisponivel("o app ainda não tem permissão para ler o calendário")
        case .liberado: break
        }
        let hoje = calendario.startOfDay(for: agora())
        guard let inicio = calendario.date(byAdding: .month, value: -Self.meses, to: hoje),
              let fim = calendario.date(byAdding: .month, value: Self.meses, to: hoje)
        else { return [] }

        let compromissos = try ler(DateInterval(start: inicio, end: fim))
        var porDia: [Date: [Compromisso]] = [:]
        for compromisso in compromissos {
            var dia = max(inicio, calendario.startOfDay(for: compromisso.inicio))
            repeat {
                porDia[dia, default: []].append(compromisso)
                guard let seguinte = calendario.date(byAdding: .day, value: 1, to: dia) else { break }
                dia = seguinte
            } while dia < min(fim, compromisso.fim)
        }
        lidos.porOrigem.withLock { $0 = Dictionary(uniqueKeysWithValues: porDia.map { (Self.prefixo + chave($0), $1) }) }
        return porDia.keys.sorted().map { dia in
            let resumo = SHA256.hash(data: Data(texto(porDia[dia]!).utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
            return Origem(id: Self.prefixo + chave(dia), assinatura: resumo)
        }
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        guard let dia = dia(origem.id), let compromissos = lidos.porOrigem.withLock({ $0[origem.id] }) else {
            throw FonteIndisponivel("o dia não estava na última leitura do calendário")
        }
        return [Documento(
            tipo: .evento, titulo: "Agenda de " + dia.formatted(estilo.weekday(.wide).day().month(.wide).year()),
            texto: texto(compromissos), escopo: Escopo.pessoal, etiquetas: ["agenda"], data: dia
        )]
    }

    // MARK: Texto

    private var estilo: Date.FormatStyle {
        Date.FormatStyle(locale: Locale(identifier: "pt_BR"), calendar: calendario, timeZone: calendario.timeZone)
    }

    private func texto(_ compromissos: [Compromisso]) -> String {
        compromissos
            .sorted { ($0.diaInteiro ? 0 : 1, $0.inicio, $0.titulo, $0.calendario) < ($1.diaInteiro ? 0 : 1, $1.inicio, $1.titulo, $1.calendario) }
            .map(linha).joined(separator: "\n\n")
    }

    private func linha(_ compromisso: Compromisso) -> String {
        let titulo = Self.emUmaLinha(compromisso.titulo)
        var partes = ["\(quando(compromisso)): \(titulo.isEmpty ? "sem título" : titulo)"]
        let local = Self.emUmaLinha(compromisso.local)
        if !local.isEmpty { partes.append("Local: \(local)") }
        if !compromisso.participantes.isEmpty {
            partes.append("Com: " + compromisso.participantes.prefix(12).map(Self.emUmaLinha).joined(separator: ", "))
        }
        if !compromisso.calendario.isEmpty { partes.append("Calendário: \(compromisso.calendario)") }
        let notas = Self.emUmaLinha(compromisso.notas)
        if !notas.isEmpty { partes.append("Notas: \(notas.prefix(Self.maximoDeNotas))") }
        return partes.joined(separator: ". ")
    }

    private func quando(_ compromisso: Compromisso) -> String {
        let hora = estilo.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        let data = estilo.day(.twoDigits).month(.twoDigits)
        let (inicio, fim) = (compromisso.inicio, compromisso.fim)
        // O fim de um evento de dia inteiro é o último segundo do dia, ou a meia-noite seguinte.
        let ultimo = compromisso.diaInteiro ? max(inicio, fim.addingTimeInterval(-1)) : fim
        let noMesmoDia = calendario.isDate(inicio, inSameDayAs: ultimo)
        if compromisso.diaInteiro {
            return noMesmoDia ? "Dia inteiro" : "De \(inicio.formatted(data)) a \(ultimo.formatted(data)), dia inteiro"
        }
        if inicio == fim { return inicio.formatted(hora) }
        if noMesmoDia { return "\(inicio.formatted(hora)) às \(fim.formatted(hora))" }
        return "De \(inicio.formatted(data)) \(inicio.formatted(hora)) a \(fim.formatted(data)) \(fim.formatted(hora))"
    }

    private static func emUmaLinha(_ texto: String) -> String {
        Links.soSite(texto).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Dia no id

    private func chave(_ dia: Date) -> String {
        let partes = calendario.dateComponents([.year, .month, .day], from: dia)
        return String(format: "%04d-%02d-%02d", partes.year ?? 0, partes.month ?? 0, partes.day ?? 0)
    }

    private func dia(_ id: String) -> Date? {
        let partes = id.dropFirst(Self.prefixo.count).split(separator: "-").compactMap { Int($0) }
        guard id.hasPrefix(Self.prefixo), partes.count == 3 else { return nil }
        return calendario.date(from: DateComponents(year: partes[0], month: partes[1], day: partes[2]))
    }
}

#if canImport(EventKit)
/// O app Calendário deste Mac, com todas as contas dele.
public enum AgendaDoMac {
    private static let chaveDoTexto = "NSCalendarsFullAccessUsageDescription"

    /// Só o app empacotado tem o texto do pedido. Fora dele, a permissão que o macOS informa é a do Terminal.
    private static var empacotado: Bool { Bundle.main.object(forInfoDictionaryKey: chaveDoTexto) != nil }

    public static func acesso() -> AcessoAoCalendario {
        guard empacotado else { return .naoPerguntado }
        return switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .liberado
        case .notDetermined: .naoPerguntado
        default: .negado
        }
    }

    public static func pedir() async throws {
        guard empacotado else { throw FonteIndisponivel("abra o app instalado para permitir o calendário") }
        _ = try await EKEventStore().requestFullAccessToEvents()
    }

    /// Uma só para o app inteiro: o macOS para de responder a quem abre várias. Só é usada pelo indexador, uma passada
    /// por vez, e criada depois da permissão, porque a que nasce antes dela não enxerga nada.
    private nonisolated(unsafe) static let agenda = EKEventStore()

    @Sendable public static func ler(_ periodo: DateInterval) throws -> [Compromisso] {
        // Descarta o que ela guardou da leitura anterior.
        agenda.reset()
        let todos = agenda.calendars(for: .event)
        // Todo Mac tem ao menos um calendário. Sem nenhum, é o sistema que não respondeu, e a agenda não pode ser esquecida.
        guard !todos.isEmpty else { throw FonteIndisponivel("o Calendário do Mac não respondeu") }
        // Aniversários e calendários assinados (feriados, jogos) não são compromissos seus.
        let calendarios = todos.filter { $0.type != .birthday && $0.type != .subscription }
        // Lista vazia significaria "todos".
        guard !calendarios.isEmpty else { return [] }
        let busca = agenda.predicateForEvents(withStart: periodo.start, end: periodo.end, calendars: calendarios)
        return agenda.events(matching: busca).compactMap { evento in
            guard let inicio = evento.startDate, let fim = evento.endDate, evento.status != .canceled else { return nil }
            let convidados = evento.attendees ?? []
            if convidados.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) { return nil }
            return Compromisso(
                titulo: evento.title ?? "", inicio: inicio, fim: fim, diaInteiro: evento.isAllDay,
                local: evento.location ?? "", notas: evento.notes ?? "",
                // Sem nome, o sistema devolve o endereço de e-mail: fica de fora.
                participantes: convidados.filter { !$0.isCurrentUser }.compactMap(\.name).filter { !$0.contains("@") },
                calendario: evento.calendar?.title ?? ""
            )
        }
    }

    public static var fonte: FonteDeCalendario { FonteDeCalendario(acesso: acesso, ler: ler) }
}
#endif
