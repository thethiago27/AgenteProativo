import Foundation

/// Os dias de que uma pergunta fala: "amanhã", "sexta-feira", "semana que vem", "15/01".
///
/// Busca por sentido não entende data, então isto vira filtro. Só reconhece o que é claro:
/// "segunda via do boleto" não é segunda-feira.
public enum Periodo {
    public static func de(_ pergunta: String, agora: Date = .now, calendario: Calendar = .current) -> DateInterval? {
        let texto = pergunta.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
        let hoje = calendario.startOfDay(for: agora)

        func dias(_ inicio: Int, _ quantos: Int = 1) -> DateInterval? {
            guard let comeco = calendario.date(byAdding: .day, value: inicio, to: hoje),
                  let fim = calendario.date(byAdding: .day, value: inicio + quantos, to: hoje)
            else { return nil }
            return DateInterval(start: comeco, end: fim)
        }
        func contem(_ padrao: String) -> Bool { texto.range(of: "\\b(?:\(padrao))\\b", options: .regularExpression) != nil }

        if let data = dataEscrita(texto, hoje: hoje, calendario: calendario) {
            return calendario.dateInterval(of: .day, for: data)
        }

        // Domingo é 1 no calendário. Aqui a semana vai de segunda a domingo.
        let diaDaSemana = (calendario.component(.weekday, from: hoje) + 5) % 7
        if contem("semana que vem|(?:proxima|outra) semana") { return dias(7 - diaDaSemana, 7) }
        if contem("(?:semana|ultima semana) passada|ultima semana") { return dias(-7 - diaDaSemana, 7) }
        if contem("(?:n?esta|n?essa) semana") { return dias(-diaDaSemana, 7) }

        if let (alvo, passado) = diaCitado(texto) {
            let adiante = (alvo - diaDaSemana + 7) % 7
            return dias(passado ? (adiante == 0 ? -7 : adiante - 7) : adiante)
        }

        if contem("depois de amanha") { return dias(2) }
        if contem("amanha") { return dias(1) }
        if contem("anteontem") { return dias(-2) }
        if contem("ontem") { return dias(-1) }
        if contem("hoje") { return dias(0) }
        return nil
    }

    private static let nomes = ["segunda", "terca", "quarta", "quinta", "sexta", "sabado", "domingo"]
    private static let meses = [
        "janeiro", "fevereiro", "marco", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro",
    ]

    /// O dia da semana, de 0 (segunda) a 6 (domingo), e se é o que já passou.
    private static func diaCitado(_ texto: String) -> (dia: Int, passado: Bool)? {
        // "segunda" a "sexta" também são ordinais: só valem com "-feira", com "na", "nesta", "próxima" antes
        // ou com "que vem" ou "passada" depois.
        let ordinais = "segunda|terca|quarta|quinta|sexta"
        let padroes = [
            "\\b(\(ordinais))[- ]feira\\b(\\s+passada)?",
            "\\b(\(ordinais))\\s+(passada|que vem)\\b",
            "\\b(?:na|n?esta|n?essa|proxima|ultima)\\s+(\(ordinais))\\b(?!\\s+(?:via|vez|parcela|parte|opcao|etapa|fase|semana|tentativa|versao))",
            "\\b(sabado|domingo)\\b(\\s+passado)?",
        ]
        for padrao in padroes {
            guard let achado = capturar(padrao, em: texto), let nome = achado.first ?? nil, let dia = nomes.firstIndex(of: nome)
            else { continue }
            let depois = achado.dropFirst().first.flatMap { $0 } ?? ""
            let ultimo = texto.range(of: "\\bultim[ao]\\s+\(nome)\\b", options: .regularExpression) != nil
            return (dia, depois.contains("passad") || ultimo)
        }
        return nil
    }

    /// `15/01`, `15/01/2027` e "15 de janeiro", mas não "24/7". Sem ano, vale o mais próximo de hoje.
    private static func dataEscrita(_ texto: String, hoje: Date, calendario: Calendar) -> Date? {
        let dia: Int, mes: Int, ano: Int?
        if let achado = capturar(#"(?<![\d/])(?!24/7\b(?!/))(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?(?![\d/])"#, em: texto),
           let d = achado[0].flatMap(Int.init), let m = achado[1].flatMap(Int.init) {
            (dia, mes) = (d, m)
            ano = achado[2].flatMap(Int.init).map { $0 < 100 ? 2000 + $0 : $0 }
        } else if let achado = capturar("\\b(\\d{1,2})[oº]? de (\(meses.joined(separator: "|")))(?: de (\\d{4}))?\\b", em: texto),
                  let d = achado[0].flatMap(Int.init), let m = achado[1].flatMap(meses.firstIndex(of:)) {
            (dia, mes) = (d, m + 1)
            ano = achado[2].flatMap(Int.init)
        } else {
            return nil
        }

        func montar(_ ano: Int) -> Date? {
            let partes = DateComponents(year: ano, month: mes, day: dia)
            // O calendário aceita 31/02 e devolve março.
            guard let data = calendario.date(from: partes), calendario.component(.day, from: data) == dia,
                  calendario.component(.month, from: data) == mes
            else { return nil }
            return data
        }
        if let ano { return montar(ano) }
        let atual = calendario.component(.year, from: hoje)
        return [atual - 1, atual, atual + 1].compactMap(montar)
            .min { abs($0.timeIntervalSince(hoje)) < abs($1.timeIntervalSince(hoje)) }
    }

    private static func capturar(_ padrao: String, em texto: String) -> [String?]? {
        guard let expressao = try? NSRegularExpression(pattern: padrao),
              let achado = expressao.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto))
        else { return nil }
        let grupos = (1..<max(1, achado.numberOfRanges)).map { Range(achado.range(at: $0), in: texto).map { String(texto[$0]) } }
        return grupos
    }
}
