import Foundation

/// Um horário em formato cron: minuto, hora, dia do mês, mês e dia da semana.
///
/// Segue as tarefas agendadas do Claude Code: `*`, valores, listas, intervalos e passos. Domingo é 0 ou 7. Com dia do mês
/// e dia da semana juntos, basta um dos dois.
public struct ExpressaoCron: Hashable, Sendable {
    public struct Invalida: Error, Hashable, CustomStringConvertible {
        public let description: String
    }

    /// Os cinco campos, com um espaço entre eles.
    public let texto: String
    private let minutos: [Int]
    private let horas: [Int]
    private let dias: [Int]
    private let meses: [Int]
    /// De 0, domingo, a 6.
    private let semana: [Int]

    public init(_ texto: String) throws(Invalida) {
        let campos = texto.split(whereSeparator: \.isWhitespace)
        guard campos.count == 5 else {
            throw Invalida(description: "O horário precisa de 5 campos: minuto, hora, dia do mês, mês e dia da semana. Exemplo: 0 9 * * 1-5")
        }
        self.texto = campos.joined(separator: " ")
        minutos = try Self.ler(campos[0], "minuto", 0...59)
        horas = try Self.ler(campos[1], "hora", 0...23)
        dias = try Self.ler(campos[2], "dia do mês", 1...31)
        meses = try Self.ler(campos[3], "mês", 1...12)
        semana = Set(try Self.ler(campos[4], "dia da semana", 0...7).map { $0 % 7 }).sorted()
    }

    /// O minuto exato de uma data, para o que roda uma vez só. O cron não tem ano: passada a data, ele aponta para o ano seguinte.
    public init(em data: Date, fuso: TimeZone = .current) {
        let partes = Self.calendario(fuso).dateComponents([.minute, .hour, .day, .month], from: data)
        minutos = [partes.minute ?? 0]
        horas = [partes.hour ?? 0]
        dias = [partes.day ?? 1]
        meses = [partes.month ?? 1]
        semana = Array(0...6)
        texto = "\(minutos[0]) \(horas[0]) \(dias[0]) \(meses[0]) *"
    }

    private static func ler(_ campo: Substring, _ nome: String, _ faixa: ClosedRange<Int>) throws(Invalida) -> [Int] {
        let erro = Invalida(description: "Não entendi o campo \(nome) do horário: \(campo). Vale de \(faixa.lowerBound) a \(faixa.upperBound), com *, listas, intervalos e passos.")
        var valores: Set<Int> = []
        for parte in campo.split(separator: ",", omittingEmptySubsequences: false) {
            guard let achado = parte.wholeMatch(of: /(?:\*|([0-9]{1,2})(?:-([0-9]{1,2}))?)(?:\/([0-9]{1,2}))?/) else { throw erro }
            let inicio = achado.1.flatMap { Int($0) }
            let fim = achado.2.flatMap { Int($0) }
            let passo = achado.3.flatMap { Int($0) }
            // `5/15` quer dizer coisas diferentes em cada cron.
            if inicio != nil, fim == nil, passo != nil { throw erro }
            let (de, ate) = (inicio ?? faixa.lowerBound, fim ?? inicio ?? faixa.upperBound)
            guard de <= ate, faixa.contains(de), faixa.contains(ate), passo != 0 else { throw erro }
            valores.formUnion(stride(from: de, through: ate, by: passo ?? 1))
        }
        return valores.sorted()
    }

    private static func calendario(_ fuso: TimeZone) -> Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario
    }

    // MARK: Quando

    /// Nula quando o dia não existe, como 30 de fevereiro.
    ///
    /// No horário de verão, uma hora pulada roda logo depois, e uma hora repetida roda só na primeira vez.
    public func proxima(depoisDe data: Date, fuso: TimeZone = .current) -> Date? {
        let calendario = Self.calendario(fuso)
        let hoje = calendario.dateComponents([.year, .month, .day, .hour], from: data)
        guard let ano = hoje.year, let mes = hoje.month, let dia = hoje.day, let hora = hoje.hour else { return nil }
        // 29 de fevereiro pode levar oito anos: de 2096 a 2104.
        for salto in 0...100 {
            let (outroAno, outroMes) = (ano + (mes - 1 + salto) / 12, (mes - 1 + salto) % 12 + 1)
            guard meses.contains(outroMes),
                  let primeiro = calendario.date(from: DateComponents(year: outroAno, month: outroMes, day: 1, hour: 12)),
                  let total = calendario.range(of: .day, in: .month, for: primeiro)?.count
            else { continue }
            let semanaDoPrimeiro = calendario.component(.weekday, from: primeiro) - 1
            for outroDia in (salto == 0 ? dia : 1)...total where roda(dia: outroDia, semana: (semanaDoPrimeiro + outroDia - 1) % 7) {
                // Uma hora de folga: a que o horário de verão pulou cai na seguinte.
                let desde = salto == 0 && outroDia == dia ? hora - 1 : 0
                for outraHora in horas where outraHora >= desde {
                    for minuto in minutos {
                        let partes = DateComponents(year: outroAno, month: outroMes, day: outroDia, hour: outraHora, minute: minuto)
                        if let achada = calendario.date(from: partes), achada > data { return achada }
                    }
                }
            }
        }
        return nil
    }

    private var todoDiaDoMes: Bool { dias.count == 31 }
    private var todoDiaDaSemana: Bool { semana.count == 7 }

    private func roda(dia: Int, semana outra: Int) -> Bool {
        if todoDiaDoMes { return semana.contains(outra) }
        if todoDiaDaSemana { return dias.contains(dia) }
        return dias.contains(dia) || semana.contains(outra)
    }

    /// Os minutos do dia em que roda, em ordem.
    private var noDia: [Int] { horas.flatMap { hora in minutos.map { hora * 60 + $0 } } }

    private var intervalos: [Int] {
        let noDia = noDia
        return zip(noDia, noDia.dropFirst() + [noDia[0] + 24 * 60]).map { $1 - $0 }
    }

    /// Em minutos, no pior caso: como se dois dias seguidos sempre rodassem.
    public var menorIntervalo: Int { intervalos.min() ?? 24 * 60 }

    // MARK: Em português

    /// "toda segunda às 9h", "de segunda a sexta às 9h e 18h30", "a cada 30 minutos".
    public var descricao: String {
        let (dia, hora) = (emQueDias, aQueHoras)
        if hora.hasPrefix("a cada") || hora.hasPrefix("de hora") { return dia == "todo dia" ? hora : "\(dia), \(hora)" }
        return dia + (hora.hasPrefix("às") || hora.hasPrefix("à ") ? " " : ", ") + hora
    }

    private var aQueHoras: String {
        let noDia = noDia
        if noDia.count <= 4 { return (noDia[0] / 60 == 1 ? "à " : "às ") + Self.lista(noDia.map(Self.hora)) }
        let faixa = "das \(Self.hora(noDia[0])) às \(Self.hora(noDia[noDia.count - 1]))"
        // O último intervalo é o da virada do dia.
        let passos = Set(intervalos.dropLast())
        guard passos.count == 1, let passo = passos.first else { return "\(noDia.count) vezes por dia, \(faixa)" }
        let ritmo = switch passo {
        case 1: "a cada minuto"
        case 60: "de hora em hora"
        case let passo where passo % 60 == 0: "a cada \(passo / 60) horas"
        default: "a cada \(passo) minutos"
        }
        return noDia[0] == 0 && intervalos.last == passo ? ritmo : "\(ritmo), \(faixa)"
    }

    private var emQueDias: String {
        let noMes = meses.count == 12 ? nil : Self.lista(meses.map { Self.nomesDosMeses[$0 - 1] })
        let naSemana = if semana == [1, 2, 3, 4, 5] {
            "de segunda a sexta"
        } else {
            Self.todaSemana(semana)
        }
        let numeros = dias.count > 6 ? "\(dias.count) dias" : (dias.count == 1 ? "dia " : "dias ") + Self.lista(dias.map(String.init))
        let doMes = numeros + (noMes.map { " de \($0)" } ?? (dias.count > 6 ? " por mês" : " de cada mês"))
        if todoDiaDoMes && todoDiaDaSemana { return "todo dia" + (noMes.map { " em \($0)" } ?? "") }
        if todoDiaDoMes { return naSemana + (noMes.map { " em \($0)" } ?? "") }
        return todoDiaDaSemana ? doMes : "\(doMes) e \(naSemana)"
    }

    /// Domingo vai no fim, como se fala.
    private static func todaSemana(_ dias: [Int]) -> String {
        let ordem = dias.filter { $0 > 0 } + dias.filter { $0 == 0 }
        return ([0, 6].contains(ordem[0]) ? "todo " : "toda ") + lista(ordem.map { nomesDaSemana[$0] })
    }

    /// "9h", "18h30".
    static func hora(_ minutos: Int) -> String {
        let (hora, resto) = minutos.quotientAndRemainder(dividingBy: 60)
        return "\(hora)h" + (resto == 0 ? "" : resto < 10 ? "0\(resto)" : "\(resto)")
    }

    private static func lista(_ itens: [String]) -> String {
        itens.count < 2 ? itens.joined() : itens.dropLast().joined(separator: ", ") + " e " + itens[itens.count - 1]
    }

    private static let nomesDaSemana = ["domingo", "segunda", "terça", "quarta", "quinta", "sexta", "sábado"]
    private static let nomesDosMeses = [
        "janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro",
    ]
}

/// No arquivo, é o próprio texto.
extension ExpressaoCron: Codable {
    public init(from decoder: any Decoder) throws { try self.init(decoder.singleValueContainer().decode(String.self)) }

    public func encode(to encoder: any Encoder) throws {
        var caixa = encoder.singleValueContainer()
        try caixa.encode(texto)
    }
}
