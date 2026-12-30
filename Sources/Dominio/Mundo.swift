import Foundation

/// `relogio` acompanha a hora do Mac.
public enum Ceu: String, Codable, CaseIterable, Sendable {
    case relogio, amanhecer, dia, entardecer, noite, aurora

    /// O céu de verdade nessa hora.
    public func agora(_ data: Date, fuso: TimeZone = .current) -> Ceu {
        guard self == .relogio else { return self }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return switch calendario.component(.hour, from: data) {
        case 5..<8: .amanhecer
        case 8..<17: .dia
        case 17..<19: .entardecer
        default: .noite
        }
    }
}

public enum Chao: String, Codable, CaseIterable, Sendable { case grama, areia, neve, pedra, lua }

public struct Ambiente: Codable, Hashable, Sendable {
    public var ceu: Ceu
    public var chao: Chao
    public init(ceu: Ceu = .relogio, chao: Chao = .grama) { (self.ceu, self.chao) = (ceu, chao) }
}

/// O que ficou de uma Visita.
public struct RelatoDeVisita: Codable, Hashable, Sendable {
    public let quando: Date
    /// O que o Assistente contou, numa ou duas frases.
    public let texto: String
    public let criou: Int
    public let mudou: Int
    public let tirou: Int

    public init(quando: Date, texto: String, criou: Int, mudou: Int, tirou: Int) {
        self.quando = quando
        self.texto = texto
        self.criou = criou
        self.mudou = mudou
        self.tirou = tirou
    }

    public var mexeu: Bool { criou + mudou + tirou > 0 }
}

/// Uma Criação que saiu do Mundo e ainda pode voltar.
public struct Guardada: Codable, Hashable, Identifiable, Sendable {
    public let criacao: Criacao
    public let quando: Date
    public var id: UUID { criacao.id }
}

/// Quando o Assistente visita o Espaço, do `assistente.espaco` do `config.json`.
public struct AjustesDoEspaco: Hashable, Sendable {
    /// Todo dia, às 18h.
    public static let horarioPadrao = try! ExpressaoCron("0 18 * * *")
    public static let tolerancia: TimeInterval = 3 * 3_600
    public let horario: ExpressaoCron
    public init(horario: ExpressaoCron = AjustesDoEspaco.horarioPadrao) { self.horario = horario }
}

/// O conteúdo do `conhecimento/mundo.json`: as Criações, o Ambiente e o estado das Visitas.
public struct Mundo: Codable, Hashable, Sendable {
    /// Até onde se constrói, a partir da Praça.
    public static let raio = 60.0
    /// O centro, onde ficam as Lanternas.
    public static let raioDaPraca = 6.0
    /// Sem contar as Casas.
    public static let maximoDeCriacoes = 60
    public static let diasDasGuardadas = 30
    public static let maximoDeGuardadas = 40
    public static let maximoDeRelatos = 60

    public internal(set) var criacoes: [Criacao] = []
    public internal(set) var ambiente = Ambiente()
    public internal(set) var guardadas: [Guardada] = []
    /// Do mais antigo para o mais novo.
    public internal(set) var relatos: [RelatoDeVisita] = []
    var proximoNumero = 1

    /// As Visitas estão ligadas.
    public internal(set) var ligado = false
    /// Notificar quando uma Visita trouxer Novidades.
    public var avisar = true
    public internal(set) var ligadoEm: Date?
    public var pedirAgora = false
    /// O último horário que já teve a sua vez.
    public var ultimaOcorrencia: Date?
    public var tentativas = 0
    /// Quando rodou a última Visita, tenha dado certo ou não.
    public var ultimaVisita: Date?
    /// Por que ela não mexeu em nada, ou por que espera.
    public var motivo: String?
    public var falha: String?

    public init() {}

    /// Um arquivo de outra versão abre com o que falta no valor de fábrica.
    public init(from decoder: any Decoder) throws {
        let campos = try decoder.container(keyedBy: CodingKeys.self)
        criacoes = try campos.decodeIfPresent([Criacao].self, forKey: .criacoes) ?? []
        ambiente = try campos.decodeIfPresent(Ambiente.self, forKey: .ambiente) ?? Ambiente()
        guardadas = try campos.decodeIfPresent([Guardada].self, forKey: .guardadas) ?? []
        relatos = try campos.decodeIfPresent([RelatoDeVisita].self, forKey: .relatos) ?? []
        let maior = (criacoes.map(\.numero) + guardadas.map(\.criacao.numero)).max() ?? 0
        proximoNumero = max(maior + 1, try campos.decodeIfPresent(Int.self, forKey: .proximoNumero) ?? 1)
        ligado = try campos.decodeIfPresent(Bool.self, forKey: .ligado) ?? false
        avisar = try campos.decodeIfPresent(Bool.self, forKey: .avisar) ?? true
        ligadoEm = try campos.decodeIfPresent(Date.self, forKey: .ligadoEm)
        pedirAgora = try campos.decodeIfPresent(Bool.self, forKey: .pedirAgora) ?? false
        ultimaOcorrencia = try campos.decodeIfPresent(Date.self, forKey: .ultimaOcorrencia)
        tentativas = try campos.decodeIfPresent(Int.self, forKey: .tentativas) ?? 0
        ultimaVisita = try campos.decodeIfPresent(Date.self, forKey: .ultimaVisita)
        motivo = try campos.decodeIfPresent(String.self, forKey: .motivo)
        falha = try campos.decodeIfPresent(String.self, forKey: .falha)
    }

    // MARK: O que há

    /// As que a pessoa ainda não viu, da mais antiga para a mais nova.
    public var novidades: [Criacao] { criacoes.filter(\.nova).sorted { ($0.mudada ?? $0.criada, $0.numero) < ($1.mudada ?? $1.criada, $1.numero) } }
    /// Fora as Casas.
    public var imaginadas: Int { criacoes.count { $0.projeto == nil } }

    public func criacao(_ id: Criacao.ID) -> Criacao? { criacoes.first { $0.id == id } }

    /// Pelo código (`C3`), com ou sem o C.
    public func criacao(codigo: String) -> Criacao? {
        let codigo = codigo.trimmingCharacters(in: .whitespaces).uppercased()
        guard let numero = Int(codigo.hasPrefix("C") ? String(codigo.dropFirst()) : codigo) else { return nil }
        return criacoes.first { $0.numero == numero }
    }

    public func casa(de projeto: String) -> Criacao? { criacoes.first { $0.projeto == projeto } }

    // MARK: O que a pessoa faz

    /// Ligadas pela primeira vez, as Visitas começam por uma já: senão o Espaço ficaria vazio até o horário.
    public mutating func ligar(_ sim: Bool, agora: Date) {
        guard sim != ligado else { return }
        ligado = sim
        tentativas = 0
        pedirAgora = sim && relatos.isEmpty
        if sim { ligadoEm = agora }
    }

    /// Só a primeira vez conta.
    public mutating func ver(_ ids: Set<Criacao.ID>, agora: Date) {
        for posicao in criacoes.indices where criacoes[posicao].nova && ids.contains(criacoes[posicao].id) { criacoes[posicao].vista = agora }
    }

    /// Volta para o lugar dela ou, se ele foi ocupado, para a vaga mais próxima. Falso quando não há vaga.
    @discardableResult
    public mutating func devolver(_ id: Criacao.ID, agora: Date) -> Bool {
        guard let posicao = guardadas.firstIndex(where: { $0.id == id }) else { return false }
        var volta = guardadas[posicao].criacao
        guard volta.projeto == nil, imaginadas < Self.maximoDeCriacoes, let vaga = vaga(raio: volta.raio, perto: volta.lugar) else { return false }
        volta.lugar = vaga
        volta.vista = volta.vista ?? agora
        guardadas.remove(at: posicao)
        criacoes.append(volta)
        return true
    }

    // MARK: As Visitas

    /// Este horário teve a sua vez. Nulo quando a Visita foi um pedido da pessoa, que não gasta horário.
    public mutating func encerrar(_ ocorrencia: Date?) {
        guard let ocorrencia else { return }
        ultimaOcorrencia = ocorrencia
        tentativas = 0
    }

    public mutating func relatar(_ relato: RelatoDeVisita) {
        relatos.append(relato)
        ultimaVisita = relato.quando
        (motivo, falha) = (nil, nil)
    }

    /// Esquece as guardadas vencidas e os relatos mais antigos.
    public mutating func podar(em agora: Date) {
        guardadas.removeAll { agora.timeIntervalSince($0.quando) > Double(Self.diasDasGuardadas) * 86_400 }
        if guardadas.count > Self.maximoDeGuardadas { guardadas.removeFirst(guardadas.count - Self.maximoDeGuardadas) }
        if relatos.count > Self.maximoDeRelatos { relatos.removeFirst(relatos.count - Self.maximoDeRelatos) }
    }

    /// O que a notificação diz.
    public static func aviso(de novas: [Criacao], relato: String) -> (titulo: String, texto: String) {
        let nomes = novas.prefix(3).map(\.nome).joined(separator: ", ")
        return (novas.count == 1 ? "Algo novo no Espaço: \(nomes)" : "\(novas.count) novidades no Espaço", relato.isEmpty ? nomes : relato)
    }
}
