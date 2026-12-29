import Foundation

/// Uma sessão da Iniciativa. `livre` é a Chamada que ela decide fazer a cada intervalo, sem hora marcada. Os outros têm hora:
/// a do relógio ou a da reunião.
public enum Momento: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
    case livre, manha, reuniao, fimDoDia, semana

    public var rotulo: String {
        switch self {
        case .livre: "Chamada livre"
        case .manha: "Resumo da manhã"
        case .reuniao: "Preparação de reunião"
        case .fimDoDia: "Fechamento do dia"
        case .semana: "Revisão da semana"
        }
    }
}

/// Quando os Momentos rodam e quanto eles esperam. Os horários são crons de 5 campos, lidos no fuso do Mac.
public struct AjustesDosMomentos: Hashable, Sendable {
    /// De segunda a sexta, às 8h30.
    public static let manhaPadrao = try! ExpressaoCron("30 8 * * 1-5")
    /// De segunda a sexta, às 18h.
    public static let fimDoDiaPadrao = try! ExpressaoCron("0 18 * * 1-5")
    /// Na sexta, às 17h.
    public static let semanaPadrao = try! ExpressaoCron("0 17 * * 5")

    public var manha: ExpressaoCron
    public var fimDoDia: ExpressaoCron
    public var semana: ExpressaoCron
    /// Quanto antes da reunião a preparação roda, em segundos.
    public var antecedencia: TimeInterval
    /// Quantas preparações de reunião rodam por dia.
    public var preparacoesPorDia: Int

    public init(
        manha: ExpressaoCron = AjustesDosMomentos.manhaPadrao, fimDoDia: ExpressaoCron = AjustesDosMomentos.fimDoDiaPadrao,
        semana: ExpressaoCron = AjustesDosMomentos.semanaPadrao, antecedenciaEmMinutos: Int = 60, preparacoesPorDia: Int = 4
    ) {
        self.manha = manha
        self.fimDoDia = fimDoDia
        self.semana = semana
        antecedencia = TimeInterval(max(1, antecedenciaEmMinutos) * 60)
        self.preparacoesPorDia = max(0, preparacoesPorDia)
    }

    /// Quanto depois do horário um Momento perdido ainda roda, com o app fechado ou o Mac dormindo. A preparação de reunião e a
    /// Chamada livre não têm horário de relógio, então não têm o que tolerar.
    public func tolerancia(_ momento: Momento) -> TimeInterval {
        switch momento {
        case .manha, .fimDoDia: 3 * 3_600
        case .semana: 24 * 3_600
        case .reuniao, .livre: 0
        }
    }
}

/// O que a Iniciativa lembra de um Momento de uma vez para outra.
public struct EstadoDoMomento: Codable, Hashable, Sendable {
    public var ligado = false
    /// Os horários de antes disto não contam: ligado às 10h, o resumo das 8h30 de hoje não roda.
    public var ligadoEm: Date?
    /// O último horário que já teve a sua vez, tenha rodado ou sido dado por perdido.
    public var ultimaOcorrencia: Date?
    /// Quantas vezes falhou o horário que está na vez.
    public var tentativas = 0
    /// Por que ele ficou quieto da última vez.
    public var motivo: String?
    public var falha: String?

    public init(
        ligado: Bool = false, ligadoEm: Date? = nil, ultimaOcorrencia: Date? = nil, tentativas: Int = 0, motivo: String? = nil, falha: String? = nil
    ) {
        self.ligado = ligado
        self.ligadoEm = ligadoEm
        self.ultimaOcorrencia = ultimaOcorrencia
        self.tentativas = tentativas
        self.motivo = motivo
        self.falha = falha
    }
}

/// Os horários de relógio dos Momentos: o que está na vez e o que já passou do ponto.
public enum AgendaDosMomentos {
    public enum Ocorrencia: Hashable, Sendable { case rodar(Date), perdida(Date) }

    /// A última ocorrência do cron depois de `desde` e até `agora`. Até o fim da Tolerância, inclusive, ela roda. Depois, é perdida.
    /// As anteriores a ela nunca rodam: quem chama guarda a data como o `desde` da vez seguinte, quando a ocorrência rodou ou foi
    /// dada por perdida.
    public static func devida(_ cron: ExpressaoCron, desde: Date, agora: Date, tolerancia: TimeInterval, fuso: TimeZone) -> Ocorrencia? {
        guard let ultima = ultima(cron, depoisDe: desde, ate: agora, tolerancia: tolerancia, fuso: fuso) else { return nil }
        return agora.timeIntervalSince(ultima) <= tolerancia ? .rodar(ultima) : .perdida(ultima)
    }

    /// Procura de trás para a frente, com uma janela que dobra até achar. Assim não passa por todas as ocorrências desde `desde`,
    /// que podem ser muitas se o Mac ficou semanas fechado.
    private static func ultima(_ cron: ExpressaoCron, depoisDe desde: Date, ate agora: Date, tolerancia: TimeInterval, fuso: TimeZone) -> Date? {
        guard desde < agora else { return nil }
        var janela = max(tolerancia, 60)
        // 64 dobras passam de qualquer data. O limite só garante que o laço termina.
        for _ in 0..<64 {
            let inicio = max(desde, agora.addingTimeInterval(-janela))
            var achada: Date?
            var proxima = cron.proxima(depoisDe: inicio, fuso: fuso)
            while let data = proxima, data <= agora {
                achada = data
                proxima = cron.proxima(depoisDe: data, fuso: fuso)
            }
            if achada != nil || inicio == desde { return achada }
            janela *= 2
        }
        return nil
    }
}

/// A preparação de reuniões: qual está na vez e como ela é lembrada.
public enum Preparacoes {
    /// A primeira reunião, pela hora de começar, que pede preparação agora: `agora` está entre o início menos a Antecedência (vale) e
    /// o início (não vale), ela tem participante além da pessoa, não é de dia inteiro, começa dentro da Janela da iniciativa, não está
    /// em `preparadas` e a série dela não está em `silenciadas` até depois de `agora`. Com `preparacoesPorDia` preparações já feitas
    /// no dia de `agora`, nenhuma sai.
    public static func proxima(
        _ compromissos: [Compromisso], agora: Date, janela: AjustesDaIniciativa, ajustes: AjustesDosMomentos,
        preparadas: [String: Date], silenciadas: [String: Date], fuso: TimeZone
    ) -> Compromisso? {
        let calendario = AjustesDaIniciativa.calendario(fuso)
        let deHoje = preparadas.values.count { calendario.isDate($0, inSameDayAs: agora) }
        guard deHoje < ajustes.preparacoesPorDia else { return nil }

        func elegivel(_ compromisso: Compromisso) -> Bool {
            guard !compromisso.diaInteiro, !compromisso.participantes.isEmpty else { return false }
            guard agora >= compromisso.inicio.addingTimeInterval(-ajustes.antecedencia), agora < compromisso.inicio else { return false }
            guard janela.dentro(compromisso.inicio, fuso: fuso), preparadas[marca(compromisso)] == nil else { return false }
            return silenciadas[serie(compromisso.titulo)].map { $0 <= agora } ?? true
        }
        return compromissos.filter(elegivel).min { ($0.inicio, $0.titulo) < ($1.inicio, $1.titulo) }
    }

    /// Uma reunião de cada vez: a hora de começar e o título, como a agenda do Panorama.
    public static func marca(_ compromisso: Compromisso) -> String { "\(Int(compromisso.inicio.timeIntervalSince1970)) \(compromisso.titulo)" }

    /// Todas as reuniões com o mesmo título: sem maiúsculas, acentos nem espaços a mais, "Daily" e "daily " são a mesma.
    public static func serie(_ titulo: String) -> String {
        titulo.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
