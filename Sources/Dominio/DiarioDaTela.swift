import Foundation

/// Um tempo seguido na mesma coisa.
public struct BlocoDeTela: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let inicio: Date
    public internal(set) var fim: Date
    public let app: String
    public let pacote: String
    public let atividade: AtividadeNaTela
    public internal(set) var assunto: String
    public internal(set) var resumo: String
    /// Desde quando a tela mostra um problema, sem parar. Nulo quando não mostra.
    public internal(set) var travadaDesde: Date?

    public init(
        id: UUID = UUID(), inicio: Date, fim: Date, app: String, pacote: String, atividade: AtividadeNaTela,
        assunto: String = "", resumo: String = "", travadaDesde: Date? = nil
    ) {
        self.id = id
        self.inicio = inicio
        self.fim = fim
        self.app = app
        self.pacote = pacote
        self.atividade = atividade
        self.assunto = assunto
        self.resumo = resumo
        self.travadaDesde = travadaDesde
    }

    public var duracao: TimeInterval { max(0, fim.timeIntervalSince(inicio)) }

    /// "programando no Xcode (AgenteProativo)"
    public var descricao: String { Self.descrever(atividade, app, assunto) }

    static func descrever(_ atividade: AtividadeNaTela, _ app: String, _ assunto: String) -> String {
        "\(atividade.rotulo)\(atividade == .outra ? "" : " no") \(app)" + (assunto.isEmpty ? "" : " (\(assunto))")
    }
}

/// O que sobra de uma hora depois que os blocos dela saem: o app, a atividade e os minutos. Sem assunto nem resumo.
public struct HoraNaTela: Codable, Hashable, Sendable {
    /// O começo do dia, no fuso em que a hora foi vivida.
    public let dia: Date
    /// De 0 a 23.
    public let hora: Int
    /// Como no cron: de 0, domingo, a 6.
    public let diaDaSemana: Int
    public let app: String
    public let pacote: String
    public let atividade: AtividadeNaTela
    public internal(set) var minutos: Double

    public init(dia: Date, hora: Int, diaDaSemana: Int, app: String, pacote: String, atividade: AtividadeNaTela, minutos: Double) {
        self.dia = dia
        self.hora = hora
        self.diaDaSemana = diaDaSemana
        self.app = app
        self.pacote = pacote
        self.atividade = atividade
        self.minutos = minutos
    }
}

/// O que o app lembra da sua tela. Os blocos, com assunto e resumo, saem em 2 dias. A conta por hora fica 60.
public struct DiarioDaTela: Codable, Hashable, Sendable {
    public static let diasDeBlocos = 2
    public static let diasDeHoras = 60
    public static let maximoDeBlocos = 2_000
    /// Menos que isto numa hora é passagem, e não uso.
    static let minutosQueContam = 2.0

    /// Nasce desligado.
    public internal(set) var ligado = false
    public internal(set) var pausadoAte: Date?
    /// Do mais antigo para o mais novo.
    public internal(set) var blocos: [BlocoDeTela] = []
    public internal(set) var horas: [HoraNaTela] = []
    /// Os apps que você tirou, pelo identificador, com o nome para mostrar.
    public internal(set) var naoOlhar: [String: String] = [:]
    /// Os Hábitos que você mandou esquecer, pela chave. Não voltam.
    public internal(set) var esquecidos: Set<String> = []

    public init() {}

    public func ativo(em agora: Date) -> Bool { ligado && pausadoAte.map { $0 <= agora } != false }

    // MARK: Anotar

    /// Cada olhada vale por `intervalo`. A que continua o último bloco o estica; a que muda de app, atividade ou assunto abre outro.
    public mutating func anotar(_ leitura: LeituraDaTela, em janela: JanelaDaFrente, intervalo: TimeInterval, agora: Date) {
        let fim = agora.addingTimeInterval(intervalo)
        if var ultimo = blocos.last, continua(ultimo, janela, intervalo, agora),
           ultimo.atividade == leitura.atividade, Self.mesmoAssunto(ultimo.assunto, leitura.assunto) {
            ultimo.fim = max(ultimo.fim, fim)
            // O modelo dá nomes parecidos à mesma coisa. O primeiro fica, para a lista não dançar.
            if ultimo.assunto.isEmpty { ultimo.assunto = leitura.assunto }
            ultimo.resumo = leitura.resumo
            ultimo.travadaDesde = leitura.travada ? ultimo.travadaDesde ?? agora : nil
            blocos[blocos.count - 1] = ultimo
            return
        }
        // O bloco anterior valeria até a olhada seguinte, e ela é esta.
        if let ultimo = blocos.last, ultimo.fim > agora { blocos[blocos.count - 1].fim = max(ultimo.inicio, agora) }
        blocos.append(BlocoDeTela(
            inicio: agora, fim: fim, app: janela.app, pacote: janela.pacote, atividade: leitura.atividade,
            assunto: leitura.assunto, resumo: leitura.resumo, travadaDesde: leitura.travada ? agora : nil
        ))
    }

    /// Dá para esticar o último bloco com esta janela?
    public func continuaria(_ janela: JanelaDaFrente, intervalo: TimeInterval, agora: Date) -> Bool {
        blocos.last.map { continua($0, janela, intervalo, agora) } ?? false
    }

    /// A janela está igual à da olhada anterior. Falso quando não há bloco para esticar: então é preciso ler.
    public mutating func continuar(_ janela: JanelaDaFrente, intervalo: TimeInterval, agora: Date) -> Bool {
        guard let ultimo = blocos.last, continua(ultimo, janela, intervalo, agora) else { return false }
        blocos[blocos.count - 1].fim = max(ultimo.fim, agora.addingTimeInterval(intervalo))
        return true
    }

    /// Uma olhada perdida não parte o bloco. Duas, sim: ela pode ter saído.
    private func continua(_ bloco: BlocoDeTela, _ janela: JanelaDaFrente, _ intervalo: TimeInterval, _ agora: Date) -> Bool {
        bloco.pacote == janela.pacote && agora >= bloco.inicio && agora.timeIntervalSince(bloco.fim) <= intervalo
    }

    static func mesmoAssunto(_ um: String, _ outro: String) -> Bool {
        let (um, outro) = (Set(Termos.de(um)), Set(Termos.de(outro)))
        if um.isEmpty || outro.isEmpty { return true }
        let comuns = um.intersection(outro).count
        return comuns * 2 >= min(um.count, outro.count)
    }

    // MARK: Podar

    /// Troca os blocos de antes de ontem pela conta por hora e tira as horas velhas.
    public mutating func podar(em agora: Date, fuso: TimeZone) {
        let calendario = AjustesDaIniciativa.calendario(fuso)
        let corte = calendario.date(byAdding: .day, value: 1 - Self.diasDeBlocos, to: calendario.startOfDay(for: agora)) ?? agora
        var saem = blocos.filter { $0.inicio < corte }
        var ficam = blocos.filter { $0.inicio >= corte }
        if ficam.count > Self.maximoDeBlocos {
            saem += ficam.dropLast(Self.maximoDeBlocos)
            ficam = Array(ficam.suffix(Self.maximoDeBlocos))
        }
        if !saem.isEmpty {
            horas = Self.juntar(horas + Self.porHora(saem, calendario))
            blocos = ficam
        }
        let limite = calendario.date(byAdding: .day, value: -Self.diasDeHoras, to: calendario.startOfDay(for: agora)) ?? agora
        horas.removeAll { $0.dia < limite }
    }

    /// Tudo o que ela sabe, por hora: o que já foi resumido e os blocos de hoje e de ontem.
    func todasAsHoras(fuso: TimeZone) -> [HoraNaTela] {
        Self.juntar(horas + Self.porHora(blocos, AjustesDaIniciativa.calendario(fuso))).filter { $0.minutos >= Self.minutosQueContam }
    }

    /// Um bloco que passa da hora cheia entra um pedaço em cada hora.
    static func porHora(_ blocos: [BlocoDeTela], _ calendario: Calendar) -> [HoraNaTela] {
        blocos.flatMap { bloco -> [HoraNaTela] in
            var pedacos: [HoraNaTela] = []
            var inicio = bloco.inicio
            while inicio < bloco.fim {
                let virada = calendario.dateInterval(of: .hour, for: inicio)?.end ?? bloco.fim
                let fim = min(max(virada, inicio.addingTimeInterval(1)), bloco.fim)
                pedacos.append(HoraNaTela(
                    dia: calendario.startOfDay(for: inicio), hora: calendario.component(.hour, from: inicio),
                    diaDaSemana: calendario.component(.weekday, from: inicio) - 1, app: bloco.app, pacote: bloco.pacote,
                    atividade: bloco.atividade, minutos: fim.timeIntervalSince(inicio) / 60
                ))
                inicio = fim
            }
            return pedacos
        }
    }

    private struct Chave: Hashable { let dia: Date, hora: Int, pacote: String, atividade: AtividadeNaTela }

    private static func juntar(_ horas: [HoraNaTela]) -> [HoraNaTela] {
        var juntas: [Chave: HoraNaTela] = [:]
        for hora in horas {
            let chave = Chave(dia: hora.dia, hora: hora.hora, pacote: hora.pacote, atividade: hora.atividade)
            if let minutos = juntas[chave]?.minutos { juntas[chave]?.minutos = minutos + hora.minutos } else { juntas[chave] = hora }
        }
        return juntas.values.sorted { ($0.dia, $0.hora, $0.pacote, $0.atividade.rawValue) < ($1.dia, $1.hora, $1.pacote, $1.atividade.rawValue) }
    }
}

// MARK: Para a pessoa

extension DiarioDaTela {
    public mutating func ligar(_ sim: Bool) {
        ligado = sim
        pausadoAte = nil
    }

    public mutating func pausar(ate: Date?) { pausadoAte = ate }

    public mutating func fechar(_ pacote: String, app: String) {
        naoOlhar[pacote] = app
        blocos.removeAll { $0.pacote == pacote }
        horas.removeAll { $0.pacote == pacote }
    }

    public mutating func abrir(_ pacote: String) { naoOlhar[pacote] = nil }

    public mutating func esquecer(_ habito: Habito) { esquecidos.insert(habito.id) }

    public mutating func apagarTudo() { (blocos, horas, esquecidos) = ([], [], []) }
}
