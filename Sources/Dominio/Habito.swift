import Foundation

/// Algo que a pessoa costuma fazer no Mac, sempre nas mesmas horas.
public struct Habito: Hashable, Identifiable, Sendable {
    /// Os dias em que ele acontece.
    public enum Dias: Hashable, Sendable {
        case uteis
        /// Como no cron: de 0, domingo, a 6.
        case semana(Int)

        var chave: String {
            switch self {
            case .uteis: "1-5"
            case .semana(let dia): "\(dia)"
            }
        }

        var texto: String {
            switch self {
            case .uteis: "De segunda a sexta"
            case .semana(let dia): ["Todo domingo", "Toda segunda", "Toda terça", "Toda quarta", "Toda quinta", "Toda sexta", "Todo sábado"][dia]
            }
        }
    }

    public let dias: Dias
    /// A primeira hora e a última, de 0 a 23.
    public let de: Int
    public let ate: Int
    public let app: String
    public let pacote: String
    /// Uma só, quando ela domina a hora. Senão, as principais, da que toma mais tempo para a que toma menos, ou nenhuma, se não der para dizer.
    public let atividades: [AtividadeNaTela]
    /// Em quantos dias diferentes ele apareceu.
    public let vezes: Int

    /// Um app em que ela alterna, como um editor com código, plano e leitura.
    public var misturado: Bool { atividades.count != 1 }

    /// O app nesses dias, seja qual for a atividade. Um hábito que passa de "programando" a misturado não é outro.
    public var noApp: String { "\(dias.chave) \(pacote)" }

    /// Sem as horas: se o hábito muda um pouco de horário, ainda é o que você mandou esquecer.
    public var id: String { "\(noApp) \(misturado ? Self.misto : atividades[0].rawValue)" }
    private static let misto = "misto"

    /// Quem esqueceu "programando no Kiro" não quer "no Kiro, entre programar e escrever" no lugar, e vice-versa.
    func esquecido(em esquecidos: Set<String>) -> Bool {
        ([Self.misto] + atividades.map(\.rawValue)).contains { esquecidos.contains("\(noApp) \($0)") }
    }

    /// "De segunda a sexta, das 9h às 11h: programando no Xcode" ou "[…]: no Kiro, entre escrever e programar"
    public var texto: String {
        "\(dias.texto), das \(ExpressaoCron.hora(de * 60)) às \(ExpressaoCron.hora((ate + 1) % 24 * 60)): \(oQue)"
    }

    private var oQue: String {
        guard misturado else { return BlocoDeTela.descrever(atividades[0], app, "") }
        guard let ultima = atividades.last else { return "no \(app)" }
        return "no \(app), entre \(atividades.dropLast().map(\.verbo).joined(separator: ", ")) e \(ultima.verbo)"
    }

    /// Como vai para a seção Rotina da memória.
    public var paraAMemoria: String { "\(texto) (percebido pela tela em \(vezes) dias)" }
}

/// Acha os hábitos na conta por hora, só com regras em código.
public enum DetectorDeHabitos {
    /// Menos que isto na hora é passagem.
    static let minutosNaHora = 15.0
    static let minimoDeDias = 3
    /// Em quantos dos dias em que ela usou o Mac naquela hora.
    static let parteDosDias = 0.6
    /// Quanto do tempo no app uma atividade precisa tomar para falar por ele.
    static let parteQueDomina = 0.6
    /// Menos que isto do tempo no app não entra em "entre escrever e programar".
    static let parteQueConta = 0.2
    public static let maximo = 12

    /// Um hábito é o mesmo app, na mesma hora, em 3 dias ou mais e em pelo menos 60% dos dias em que houve algo na tela naquela hora.
    /// Horas seguidas viram um só. O que já vale de segunda a sexta não se repete dia por dia.
    public static func detectar(_ horas: [HoraNaTela], esquecidos: Set<String>) -> [Habito] {
        let uteis = achar(horas.filter { (1...5).contains($0.diaDaSemana) }, .uteis)
        let porDia = (0...6).flatMap { dia in
            achar(horas.filter { $0.diaDaSemana == dia }, .semana(dia)).filter { doDia in
                !(1...5).contains(dia) || !uteis.contains {
                    $0.pacote == doDia.pacote && ($0.misturado || doDia.misturado || $0.atividades == doDia.atividades)
                }
            }
        }
        return Array(
            (uteis + porDia).filter { !$0.esquecido(em: esquecidos) }
                .sorted { ($1.vezes, $0.de, $0.id) < ($0.vezes, $1.de, $1.id) }
                .prefix(maximo)
        )
    }

    /// O que houve num app, hora a hora.
    private struct NoApp {
        var nome = ""
        var minutos: [Int: [AtividadeNaTela: Double]] = [:]
        var porDia: [Int: [Date: [AtividadeNaTela: Double]]] = [:]

        mutating func somar(_ hora: HoraNaTela) {
            nome = hora.app
            minutos[hora.hora, default: [:]][hora.atividade, default: 0] += hora.minutos
            porDia[hora.hora, default: [:]][hora.dia, default: [:]][hora.atividade, default: 0] += hora.minutos
        }

        /// Em quantos dias houve tempo bastante naquela hora, só nesta atividade ou, sem ela, no app inteiro.
        func dias(_ hora: Int, _ atividade: AtividadeNaTela? = nil) -> Int {
            (porDia[hora] ?? [:]).values.count { doDia in
                (atividade.map { doDia[$0] ?? 0 } ?? doDia.values.reduce(0, +)) >= minutosNaHora
            }
        }

        /// As atividades nessas horas, da que tomou mais tempo para a que tomou menos, com a parte de cada uma.
        func partes(_ horas: ClosedRange<Int>) -> [(atividade: AtividadeNaTela, parte: Double)] {
            let soma = horas.reduce(into: [AtividadeNaTela: Double]()) { $0.merge(minutos[$1] ?? [:], uniquingKeysWith: +) }
            let total = soma.values.reduce(0, +)
            guard total > 0 else { return [] }
            return soma.map { ($0.key, $0.value / total) }.sorted { ($1.parte, $0.atividade.rawValue) < ($0.parte, $1.atividade.rawValue) }
        }
    }

    private static func achar(_ horas: [HoraNaTela], _ dias: Habito.Dias) -> [Habito] {
        var diasDaHora: [Int: Set<Date>] = [:]
        var apps: [String: NoApp] = [:]
        for hora in horas {
            diasDaHora[hora.hora, default: []].insert(hora.dia)
            apps[hora.pacote, default: NoApp()].somar(hora)
        }
        return apps.flatMap { pacote, app -> [Habito] in
            func firme(_ hora: Int, _ atividade: AtividadeNaTela? = nil) -> Bool {
                let vistos = app.dias(hora, atividade)
                return vistos >= minimoDeDias && Double(vistos) >= parteDosDias * Double(diasDaHora[hora]?.count ?? 0)
            }
            /// A atividade que fala por essas horas: toma a maior parte do tempo e é um hábito por si em alguma delas.
            func dominante(_ faixa: ClosedRange<Int>) -> AtividadeNaTela? {
                guard let maior = app.partes(faixa).first, maior.parte >= parteQueDomina, faixa.contains(where: { firme($0, maior.atividade) }) else { return nil }
                return maior.atividade
            }
            func habito(_ faixa: ClosedRange<Int>, _ atividades: [AtividadeNaTela]) -> Habito {
                let unica = atividades.count == 1 ? atividades[0] : nil
                return Habito(
                    dias: dias, de: faixa.lowerBound, ate: faixa.upperBound, app: app.nome, pacote: pacote, atividades: atividades,
                    vezes: faixa.map { app.dias($0, unica) }.max() ?? 0
                )
            }
            return faixas(apps[pacote]?.minutos.keys.filter { firme($0) }.sorted() ?? []).flatMap { faixa -> [Habito] in
                let porHora = faixa.map { dominante($0...$0) }
                // Cada hora tem a sua atividade: uma manhã de código e uma tarde de texto são dois hábitos.
                if !porHora.contains(nil) {
                    return Set(porHora).compactMap(\.self).flatMap { atividade in
                        faixas(faixa.filter { porHora[$0 - faixa.lowerBound] == atividade }).map { habito($0, [atividade]) }
                    }
                }
                // Uma hora misturada no meio não parte a manhã em três.
                if let atividade = dominante(faixa) { return [habito(faixa, [atividade])] }
                let principais = app.partes(faixa).filter { $0.atividade != .outra }.prefix(3).enumerated()
                    .filter { $0.offset < 2 || $0.element.parte >= parteQueConta }.map(\.element.atividade)
                return [habito(faixa, principais.count > 1 ? principais : [])]
            }
        }
    }

    /// 9, 10, 11 e 15 viram 9...11 e 15...15.
    private static func faixas(_ horas: [Int]) -> [ClosedRange<Int>] {
        horas.reduce(into: []) { faixas, hora in
            if let ultima = faixas.last, ultima.upperBound + 1 == hora { faixas[faixas.count - 1] = ultima.lowerBound...hora } else { faixas.append(hora...hora) }
        }
    }
}

/// O que da tela pode ir ao Claude: tempo por atividade, o que está na frente, um problema que não sai e os hábitos.
public struct ResumoDaTela: Hashable, Sendable {
    public struct Uso: Hashable, Sendable {
        public let descricao: String
        public let minutos: Int
    }

    public static let maximoDeUsos = 12
    /// Um erro que acabou de aparecer é trabalho normal. Só depois disto vale oferecer ajuda.
    public static let minutosTravada = 10

    /// Do que tomou mais tempo para o que tomou menos.
    public var hoje: [Uso] = []
    /// Só se ela ainda está nele.
    public var atual: BlocoDeTela?
    public var habitos: [Habito] = []

    public init() {}

    public var vazio: Bool { hoje.isEmpty && atual == nil && habitos.isEmpty }

    /// Há quantos minutos o mesmo problema está na tela. Nulo antes de `minutosTravada`.
    public func travada(em agora: Date) -> Int? {
        guard let desde = atual?.travadaDesde else { return nil }
        let minutos = Int(agora.timeIntervalSince(desde) / 60)
        return minutos >= Self.minutosTravada ? minutos : nil
    }

    public static func montar(_ diario: DiarioDaTela, intervalo: TimeInterval, agora: Date, fuso: TimeZone) -> ResumoDaTela {
        var resumo = ResumoDaTela()
        let calendario = AjustesDaIniciativa.calendario(fuso)
        let deHoje = diario.blocos.filter { calendario.isDate($0.inicio, inSameDayAs: agora) }
        var grupos: [(primeiro: BlocoDeTela, segundos: TimeInterval)] = []
        for bloco in deHoje {
            if let posicao = grupos.firstIndex(where: {
                $0.primeiro.pacote == bloco.pacote && $0.primeiro.atividade == bloco.atividade
                    && DiarioDaTela.mesmoAssunto($0.primeiro.assunto, bloco.assunto) && $0.primeiro.assunto.isEmpty == bloco.assunto.isEmpty
            }) { grupos[posicao].segundos += bloco.duracao } else { grupos.append((bloco, bloco.duracao)) }
        }
        resumo.hoje = grupos.map { Uso(descricao: $0.primeiro.descricao, minutos: Int(($0.segundos / 60).rounded())) }
            .filter { $0.minutos >= Int(DiarioDaTela.minutosQueContam) }
            .sorted { ($1.minutos, $0.descricao) < ($0.minutos, $1.descricao) }
            .prefix(maximoDeUsos).map(\.self)
        if let ultimo = diario.blocos.last, agora.timeIntervalSince(ultimo.fim) <= intervalo * 2 { resumo.atual = ultimo }
        resumo.habitos = DetectorDeHabitos.detectar(diario.todasAsHoras(fuso: fuso), esquecidos: diario.esquecidos)
        return resumo
    }

    /// "2h10", "45min"
    public static func tempo(_ minutos: Int) -> String {
        let resto = minutos % 60
        if minutos < 60 { return "\(minutos)min" }
        return resto == 0 ? "\(minutos / 60)h" : "\(minutos / 60)h" + (resto < 10 ? "0" : "") + "\(resto)"
    }
}
