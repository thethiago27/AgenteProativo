import Foundation

/// O tema de uma Chamada da Iniciativa.
public enum Assunto: String, Codable, CaseIterable, Sendable {
    case reuniao, pendencia, email, agenda, agente, arquivos, pesquisa, objetivo, automacao, outro

    public var titulo: String {
        switch self {
        case .reuniao: "Reunião"
        case .pendencia: "Pendência"
        case .email: "E-mail"
        case .agenda: "Agenda"
        case .agente: "Agente"
        case .arquivos: "Arquivos"
        case .pesquisa: "Pesquisa"
        case .objetivo: "Objetivo"
        case .automacao: "Automação"
        case .outro: "Outro"
        }
    }

    /// Interpreta o texto vindo do Claude; desconhecido ou vazio vira `.outro`.
    public static func de(_ texto: String?) -> Assunto {
        guard let texto else { return .outro }
        let simples = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Assunto(rawValue: simples) ?? .outro
    }
}

/// Faixa do dia usada pelas Preferencias: manhã (5h–12h), tarde (12h–18h) ou noite (18h–5h).
public enum FaixaDoDia: String, CaseIterable, Sendable {
    case manha, tarde, noite

    public var titulo: String {
        switch self {
        case .manha: "manhã"
        case .tarde: "tarde"
        case .noite: "noite"
        }
    }

    public static func de(_ data: Date, fuso: TimeZone) -> FaixaDoDia {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let hora = calendario.component(.hour, from: data)
        if (5..<12).contains(hora) { return .manha }
        if (12..<18).contains(hora) { return .tarde }
        return .noite
    }
}

/// O que a Iniciativa aprendeu a partir das Reações da pessoa. Cálculo puro, determinístico e explicável.
public struct Preferencias: Hashable, Sendable {
    public static let janelaEmDias = 60
    public static let meiaVidaEmDias = 30.0
    public static let diasDoSilencio = 30
    public static let diasDoLimite = 14

    /// O sinal mais forte de uma Chamada, pela ordem definida no design.
    enum Sinal {
        case util, naoAjudou, agoraNao, respondeu, abriu, ignorada

        var peso: Double {
            switch self {
            case .util: 3.0
            case .naoAjudou: -3.0
            case .agoraNao: -2.0
            case .respondeu: 2.0
            case .abriu: 1.0
            case .ignorada: -0.5
            }
        }

        var ehPositiva: Bool {
            switch self {
            case .util, .respondeu, .abriu: true
            case .naoAjudou, .agoraNao, .ignorada: false
            }
        }

        var ehRecusa: Bool { self == .naoAjudou || self == .agoraNao }
    }

    private let interessesAssunto: [Assunto: Double]
    private let interessesFaixa: [FaixaDoDia: Double]
    private let interessesMomento: [Momento: Double]
    private let silenciados: [Assunto: Date]
    private let faixasEvitadas: Set<FaixaDoDia>
    private let reduzirLimite: Bool
    private let recusasDosMomentos: [Momento: Int]
    public let paraOPrompt: String
    public let motivos: [String]

    public static func calcular(_ chamadas: [Chamada], desde: Date?, agora: Date, fuso: TimeZone = .current) -> Preferencias {
        // Só contam as Chamadas até `agora` e posteriores a `aprendizadoDesde`.
        let validas = chamadas.filter { chamada in
            chamada.quando <= agora && (desde.map { chamada.quando > $0 } ?? true)
        }
        let limite60 = agora.addingTimeInterval(-Double(janelaEmDias) * 86_400)
        let em60 = validas.filter { $0.quando >= limite60 }
        let limite30 = agora.addingTimeInterval(-Double(diasDoSilencio) * 86_400)
        let em30 = validas.filter { $0.quando >= limite30 }
        let limite14 = agora.addingTimeInterval(-Double(diasDoLimite) * 86_400)
        let livres14 = validas.filter { $0.livre && $0.quando >= limite14 }

        // Acumula P (positivos) e N (negativos) com decaimento de meia-vida de 30 dias.
        var posAssunto: [Assunto: Double] = [:], negAssunto: [Assunto: Double] = [:]
        var posFaixa: [FaixaDoDia: Double] = [:], negFaixa: [FaixaDoDia: Double] = [:]
        var posMomento: [Momento: Double] = [:], negMomento: [Momento: Double] = [:]
        var recusasFaixa: [FaixaDoDia: Int] = [:]

        for chamada in em60 {
            guard let sinal = Self.sinal(de: chamada, em: agora) else { continue }
            let idade = max(0, agora.timeIntervalSince(chamada.quando) / 86_400)
            let peso = abs(sinal.peso) * pow(0.5, idade / meiaVidaEmDias)

            let faixa = FaixaDoDia.de(chamada.quando, fuso: fuso)
            let momento = chamada.momento ?? .livre
            if sinal.ehPositiva {
                if let assunto = chamada.assunto { posAssunto[assunto, default: 0] += peso }
                posFaixa[faixa, default: 0] += peso
                posMomento[momento, default: 0] += peso
            } else {
                if let assunto = chamada.assunto { negAssunto[assunto, default: 0] += peso }
                negFaixa[faixa, default: 0] += peso
                negMomento[momento, default: 0] += peso
            }
            if sinal.ehRecusa { recusasFaixa[faixa, default: 0] += 1 }
        }

        func nota(_ p: Double, _ n: Double) -> Double { (p + 1.0) / (p + n + 2.0) }

        var interessesAssunto: [Assunto: Double] = [:]
        for assunto in Assunto.allCases { interessesAssunto[assunto] = nota(posAssunto[assunto] ?? 0, negAssunto[assunto] ?? 0) }
        var interessesFaixa: [FaixaDoDia: Double] = [:]
        for faixa in FaixaDoDia.allCases { interessesFaixa[faixa] = nota(posFaixa[faixa] ?? 0, negFaixa[faixa] ?? 0) }
        var interessesMomento: [Momento: Double] = [:]
        for momento in Momento.allCases { interessesMomento[momento] = nota(posMomento[momento] ?? 0, negMomento[momento] ?? 0) }

        var motivos: [String] = []

        // Assuntos silenciados: >= 3 recusas e nenhuma reação positiva nos últimos 30 dias, até 30 dias após a última recusa.
        var silenciados: [Assunto: Date] = [:]
        for assunto in Assunto.allCases {
            let doAssunto = em30.filter { $0.assunto == assunto }
            let recusas = doAssunto.filter { Self.sinal(de: $0, em: agora)?.ehRecusa == true }
            let temPositiva = doAssunto.contains { Self.sinal(de: $0, em: agora)?.ehPositiva == true }
            if recusas.count >= 3, !temPositiva, let ultima = recusas.map(\.quando).max() {
                let ate = ultima.addingTimeInterval(Double(diasDoSilencio) * 86_400)
                if agora < ate {
                    silenciados[assunto] = ate
                    let data = Self.formatarData(ate, fuso: fuso)
                    motivos.append("Assunto \"\(assunto.titulo)\" silenciado até \(data): \(recusas.count) recusas e nenhuma reação positiva nos últimos 30 dias.")
                }
            }
        }

        // Faixas evitadas: >= 4 recusas e interesse < 0,3 nos últimos 60 dias.
        var faixasEvitadas: Set<FaixaDoDia> = []
        for faixa in FaixaDoDia.allCases {
            let recusas = recusasFaixa[faixa] ?? 0
            if recusas >= 4, (interessesFaixa[faixa] ?? 0.5) < 0.3 {
                faixasEvitadas.insert(faixa)
                motivos.append("Evitando chamadas livres na faixa da \(faixa.titulo): \(recusas) recusas e interesse baixo nos últimos 60 dias.")
            }
        }

        // Limite reduzido: < 20% de reações positivas em >= 5 Chamadas livres nos últimos 14 dias.
        let positivas14 = livres14.count { Self.sinal(de: $0, em: agora)?.ehPositiva == true }
        let reduzirLimite = livres14.count >= 5 && positivas14 * 5 < livres14.count
        if reduzirLimite {
            motivos.append("Limite diário de chamadas livres reduzido à metade: \(positivas14) de \(livres14.count) chamadas recentes tiveram reação positiva.")
        }

        // Recusas seguidas de cada Momento (das mais novas para as mais antigas).
        var recusasDosMomentos: [Momento: Int] = [:]
        for momento in Momento.allCases {
            let doMomento = validas.filter { ($0.momento ?? .livre) == momento }.sorted { $0.quando > $1.quando }
            var seguidas = 0
            for chamada in doMomento {
                guard let sinal = Self.sinal(de: chamada, em: agora) else { continue }
                if sinal.ehRecusa { seguidas += 1 } else { break }
            }
            recusasDosMomentos[momento] = seguidas
        }

        let paraOPrompt = Self.montarPrompt(
            interessesAssunto: interessesAssunto, silenciados: silenciados,
            faixasEvitadas: faixasEvitadas, reduzirLimite: reduzirLimite, fuso: fuso
        )

        return Preferencias(
            interessesAssunto: interessesAssunto, interessesFaixa: interessesFaixa, interessesMomento: interessesMomento,
            silenciados: silenciados, faixasEvitadas: faixasEvitadas, reduzirLimite: reduzirLimite,
            recusasDosMomentos: recusasDosMomentos, paraOPrompt: paraOPrompt, motivos: motivos
        )
    }

    public func interesse(_ assunto: Assunto) -> Double { interessesAssunto[assunto] ?? 0.5 }
    public func interesse(_ faixa: FaixaDoDia) -> Double { interessesFaixa[faixa] ?? 0.5 }
    public func interesse(_ momento: Momento) -> Double { interessesMomento[momento] ?? 0.5 }
    public func silenciado(_ assunto: Assunto) -> Date? { silenciados[assunto] }
    public func evita(_ faixa: FaixaDoDia) -> Bool { faixasEvitadas.contains(faixa) }
    public func recusasSeguidas(_ momento: Momento) -> Int { recusasDosMomentos[momento] ?? 0 }

    /// Metade arredondada para cima quando a regra dos 14 dias vale; sempre pelo menos 1.
    public func limiteDoDia(base: Int) -> Int {
        let base = max(1, base)
        guard reduzirLimite else { return base }
        return max(1, (base + 1) / 2)
    }

    static func sinal(de chamada: Chamada, em agora: Date) -> Sinal? {
        if chamada.avaliacao == true { return .util }
        if chamada.avaliacao == false { return .naoAjudou }
        if chamada.dispensada { return .agoraNao }
        if chamada.respondida != nil { return .respondeu }
        if chamada.aberta != nil { return .abriu }
        if agora.timeIntervalSince(chamada.quando) >= 24 * 3_600 { return .ignorada }
        return nil
    }

    private static func formatarData(_ data: Date, fuso: TimeZone) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let partes = calendario.dateComponents([.day, .month, .year], from: data)
        return String(format: "%02d/%02d/%04d", partes.day ?? 1, partes.month ?? 1, partes.year ?? 2026)
    }

    private static func montarPrompt(
        interessesAssunto: [Assunto: Double], silenciados: [Assunto: Date],
        faixasEvitadas: Set<FaixaDoDia>, reduzirLimite: Bool, fuso: TimeZone
    ) -> String {
        var linhas: [String] = []
        if !silenciados.isEmpty {
            let itens = Assunto.allCases.compactMap { assunto -> String? in
                guard let ate = silenciados[assunto] else { return nil }
                return "\(assunto.rawValue) (até \(formatarData(ate, fuso: fuso)))"
            }
            linhas.append("Assuntos silenciados (não avise sobre estes em chamadas livres): \(itens.joined(separator: ", ")).")
        }
        let preferidos = Assunto.allCases.filter { (interessesAssunto[$0] ?? 0.5) >= 0.65 && silenciados[$0] == nil }.map(\.rawValue)
        if !preferidos.isEmpty {
            linhas.append("Assuntos com maior interesse: \(preferidos.joined(separator: ", ")).")
        }
        let poucoInteresse = Assunto.allCases.filter { (interessesAssunto[$0] ?? 0.5) <= 0.35 && silenciados[$0] == nil }.map(\.rawValue)
        if !poucoInteresse.isEmpty {
            linhas.append("Assuntos com pouco interesse: \(poucoInteresse.joined(separator: ", ")).")
        }
        if !faixasEvitadas.isEmpty {
            let nomes = FaixaDoDia.allCases.filter { faixasEvitadas.contains($0) }.map(\.titulo)
            linhas.append("Faixas evitadas: \(nomes.joined(separator: ", ")).")
        }
        if reduzirLimite {
            linhas.append("Frequência reduzida: prefira avisar só quando for realmente importante.")
        }
        return linhas.joined(separator: "\n")
    }
}
