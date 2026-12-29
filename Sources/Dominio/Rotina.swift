import Foundation

public struct LimitesDasRotinas: Hashable, Sendable {
    /// Em minutos.
    public var intervaloMinimo: Int
    /// Quanto vale uma rotina sem data de fim.
    public var expiraEmDias: Int
    public var ativas: Int
    /// Das que usam o Claude, somadas, em 24 horas.
    public var execucoesPorDia: Int

    public init(intervaloMinimo: Int = 30, expiraEmDias: Int = 30, ativas: Int = 20, execucoesPorDia: Int = 24) {
        self.intervaloMinimo = max(1, intervaloMinimo)
        self.expiraEmDias = max(1, expiraEmDias)
        self.ativas = max(1, ativas)
        self.execucoesPorDia = max(1, execucoesPorDia)
    }
}

/// Algo que o app faz sozinho num horário.
public struct Rotina: Codable, Hashable, Identifiable, Sendable {
    public enum Tipo: String, Codable, Sendable {
        /// Só notifica: não usa o Claude.
        case lembrete
        /// Confere se algo aconteceu e só avisa quando acontece.
        case alerta
        /// Traz o que há de novo sobre um assunto.
        case pesquisa
        /// Confere uma fonte em código neste Mac, sem usar o Claude nas verificações.
        case acompanhamento

        public var usaOClaude: Bool { self == .alerta || self == .pesquisa }

        public var comArtigo: String { (self == .pesquisa ? "a " : "o ") + rawValue }
        /// "Lembrete criado", "Pesquisa criada".
        public var criado: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() + (self == .pesquisa ? " criada" : " criado") }
    }

    public enum Origem: String, Codable, Sendable {
        /// Você pediu na conversa.
        case pedido
        /// A ideia foi do assistente, e você confirmou.
        case sugestao
    }

    public struct Invalida: Error, Hashable, CustomStringConvertible {
        public let description: String
        public init(_ motivo: String) { description = motivo }
    }

    public static let maximoDoTitulo = 120
    public static let maximoDoObjetivo = 1_000
    public static let maximoDoPedido = 2_000

    public let id: UUID
    public let tipo: Tipo
    public private(set) var titulo: String
    /// Num lembrete, o texto da notificação. Nos outros, o que o Claude deve procurar.
    public private(set) var objetivo: String
    public private(set) var cron: ExpressaoCron
    public private(set) var umaVez: Bool
    /// O que você escreveu quando ela foi criada.
    public let pedido: String
    public let origem: Origem
    /// Você disse até quando. Nulo expira sozinha, menos o que roda uma vez só.
    public private(set) var fim: Date?
    /// Quando começa a reunião que ela acompanha: dali em diante não há o que conferir. Muda junto com a reunião. Não existia nas
    /// primeiras versões.
    public private(set) var acabaEm: Date?
    public private(set) var pausada = false
    /// Expirou, ou rodou uma vez só e a notificação não saiu. Fica na lista até você renovar, editar ou apagar.
    public private(set) var encerrada = false
    /// A próxima execução é a primeira depois daqui.
    public private(set) var desde: Date
    /// A expiração conta daqui.
    public private(set) var renovada: Date
    public private(set) var ultimaExecucao: Date?
    public private(set) var ultimoAviso: String?
    /// Por que a última execução não deu certo, ou por que a próxima está esperando.
    public private(set) var falha: String?
    /// Por que a última execução não avisou nada. Os três daqui para baixo não existiam nas primeiras versões.
    public private(set) var ultimoMotivo: String?
    /// Quando ela usou o Claude nas últimas 24 horas.
    public private(set) var execucoes: [Date]?
    /// Ela nasceu numa conversa que leu e-mail ou agenda, ou já avisou depois de ler. O texto dela pode citar os dois, e isso
    /// não volta atrás.
    public private(set) var leuPessoal: Bool?

    public init(
        id: UUID = UUID(), tipo: Tipo, titulo: String, objetivo: String, cron: ExpressaoCron, umaVez: Bool, pedido: String = "",
        origem: Origem, fim: Date? = nil, acabaEm: Date? = nil, leuPessoal: Bool = false, criada: Date
    ) throws(Invalida) {
        self.id = id
        self.tipo = tipo
        (self.titulo, self.objetivo) = try Self.textos(tipo, titulo, objetivo)
        self.cron = cron
        self.umaVez = umaVez
        self.pedido = String(pedido.prefix(Self.maximoDoPedido))
        self.origem = origem
        self.fim = umaVez ? nil : fim
        self.acabaEm = acabaEm
        self.leuPessoal = leuPessoal ? true : nil
        desde = criada
        renovada = criada
    }

    private static func textos(_ tipo: Tipo, _ titulo: String, _ objetivo: String) throws(Invalida) -> (String, String) {
        let titulo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let objetivo = objetivo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty, titulo.count <= maximoDoTitulo, objetivo.count <= maximoDoObjetivo else {
            throw Invalida("Preencha o título, com até \(maximoDoTitulo) letras. O texto pode ter até \(maximoDoObjetivo).")
        }
        guard !tipo.usaOClaude || !objetivo.isEmpty else { throw Invalida("Diga no texto o que procurar e quando avisar.") }
        return (titulo, objetivo)
    }

    public var ativa: Bool { !pausada && !encerrada }

    /// Quando ela para sozinha. Nulo no que roda uma vez só.
    public func expira(_ limites: LimitesDasRotinas) -> Date? {
        if umaVez { return nil }
        return [fim, acabaEm].compactMap(\.self).min() ?? renovada.addingTimeInterval(Double(limites.expiraEmDias) * 86_400)
    }

    /// Chegou a hora marcada da reunião. Ela pode ter sido adiada desde a última verificação.
    public func chegouAReuniao(em agora: Date) -> Bool {
        guard ativa, let acabaEm, acabaEm <= agora else { return false }
        return fim.map { $0 > agora } ?? true
    }

    /// Pode estar no passado: foi perdida com o app fechado, e ainda vai rodar. Nula quando ela não roda mais.
    public func proxima(_ limites: LimitesDasRotinas, fuso: TimeZone = .current) -> Date? {
        guard !encerrada, let proxima = cron.proxima(depoisDe: desde, fuso: fuso) else { return nil }
        return expira(limites).map { proxima <= $0 } == false ? nil : proxima
    }

    /// Vale para uma rotina nova e para a que você editou.
    public func conferir(_ limites: LimitesDasRotinas, em agora: Date, fuso: TimeZone = .current) throws(Invalida) {
        if !umaVez, cron.menorIntervalo < limites.intervaloMinimo {
            throw Invalida("Ela rodaria a cada \(cron.menorIntervalo) minutos, e o mínimo é \(limites.intervaloMinimo).")
        }
        guard let proxima = cron.proxima(depoisDe: desde, fuso: fuso) else { throw Invalida("Esse dia não existe: ela nunca rodaria.") }
        // O cartão pode ter ficado esperando.
        guard !umaVez || proxima > agora else { throw Invalida("Esse horário já passou.") }
        if let expira = expira(limites), proxima > expira {
            throw Invalida(fim == nil && acabaEm == nil ? "A primeira vez seria depois de \(limites.expiraEmDias) dias, quando ela já teria expirado. Diga até quando ela vale."
                : "Ela acabaria antes de rodar a primeira vez.")
        }
    }

    // MARK: Mudanças

    /// Ao ser criada. O horário do que roda uma vez só já está decidido.
    public mutating func valer(em agora: Date) {
        renovada = agora
        if !umaVez { desde = agora }
    }

    public mutating func editar(titulo: String, objetivo: String, cron: ExpressaoCron, fim: Date?, em agora: Date) throws(Invalida) {
        (self.titulo, self.objetivo) = try Self.textos(tipo, titulo, objetivo)
        self.fim = umaVez ? nil : fim
        if encerrada { renovada = agora }
        if encerrada || cron != self.cron { desde = agora }
        self.cron = cron
        encerrada = false
        falha = nil
    }

    public mutating func pausar() { pausada = true }

    /// O que se repete segue do próximo horário. O que roda uma vez só e foi perdido na pausa ainda roda.
    public mutating func retomar(em agora: Date) {
        pausada = false
        if !umaVez { desde = agora }
    }

    /// Mais um período inteiro, sem data de fim.
    public mutating func renovar(em agora: Date) {
        if encerrada { desde = agora }
        renovada = agora
        fim = nil
        encerrada = false
        falha = nil
    }

    /// Antes de rodar, para não rodar duas vezes. As execuções perdidas contam como uma só.
    public mutating func comecar(em agora: Date) {
        desde = agora
        ultimaExecucao = agora
        encerrada = umaVez
        guard tipo.usaOClaude else { return }
        execucoes = recentes(em: agora) + [agora]
        // Só aparece se o app cair antes de `terminar`.
        falha = "O app fechou no meio da última execução."
    }

    public func recentes(em agora: Date) -> [Date] {
        (execucoes ?? []).filter { (0..<86_400).contains(agora.timeIntervalSince($0)) }
    }

    public mutating func terminar(aviso: String?, motivo: String? = nil, leuPessoal: Bool = false, falha: String?) {
        if let aviso { ultimoAviso = aviso }
        if leuPessoal { self.leuPessoal = true }
        ultimoMotivo = motivo
        self.falha = falha
    }

    /// Está na hora, mas ainda não dá para rodar.
    public mutating func esperar(_ motivo: String) { falha = motivo }

    /// A execução não chegou ao fim: ela volta a estar na hora, a menos que você tenha mudado o horário no meio. `conta` se
    /// ela usou o Claude mesmo assim.
    public mutating func voltar(a antes: Rotina, falha: String?, conta: Bool = false) {
        self.falha = falha
        if !conta { execucoes = antes.execucoes }
        guard desde == ultimaExecucao else { return }
        (desde, ultimaExecucao, encerrada) = (antes.desde, antes.ultimaExecucao, antes.encerrada)
    }

    /// A reunião mudou de horário.
    public mutating func acabar(em data: Date) { acabaEm = data }

    public mutating func encerrar() {
        encerrada = true
        pausada = false
    }

    // MARK: Em português

    /// "todo dia às 9h" ou, no que roda uma vez só, "amanhã às 9h".
    public func horario(agora: Date, fuso: TimeZone = .current) -> String {
        guard umaVez else { return cron.descricao }
        return cron.proxima(depoisDe: desde, fuso: fuso).map { Self.quando($0, agora: agora, fuso: fuso) } ?? cron.descricao
    }

    /// "às 9h", "à 1h30".
    public static func hora(_ data: Date, fuso: TimeZone = .current) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let partes = calendario.dateComponents([.hour, .minute], from: data)
        let minutos = (partes.hour ?? 0) * 60 + (partes.minute ?? 0)
        return (minutos / 60 == 1 ? "à " : "às ") + ExpressaoCron.hora(minutos)
    }

    /// "hoje às 9h", "terça-feira, 5 de janeiro às 18h30". O ano só aparece quando não é o atual.
    public static func quando(_ data: Date, agora: Date, fuso: TimeZone = .current) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let hora = " " + Self.hora(data, fuso: fuso)
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: agora), to: calendario.startOfDay(for: data)).day
        switch dias {
        case -1: return "ontem" + hora
        case 0: return "hoje" + hora
        case 1: return "amanhã" + hora
        default:
            var formato = Date.FormatStyle(locale: Locale(identifier: "pt_BR"), calendar: calendario, timeZone: fuso).weekday(.wide).day().month(.wide)
            if calendario.component(.year, from: data) != calendario.component(.year, from: agora) { formato = formato.year() }
            return data.formatted(formato) + hora
        }
    }
}
