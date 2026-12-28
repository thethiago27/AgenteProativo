import Foundation

/// Quando o assistente pode pensar sozinho, e quantas vezes pode te chamar.
public struct AjustesDaIniciativa: Hashable, Sendable {
    public struct Invalido: Error, Hashable, CustomStringConvertible {
        public let description: String
    }

    public let intervalo: TimeInterval
    /// Em minutos desde a meia-noite.
    public let de: Int
    public let ate: Int
    public let chamadasPorDia: Int

    /// Os horários vêm como "08:00". Com `ate` antes de `de`, vale a noite.
    public init(intervaloEmMinutos: Int = 30, de: String = "08:00", ate: String = "20:00", chamadasPorDia: Int = 3) throws(Invalido) {
        intervalo = TimeInterval(max(10, intervaloEmMinutos) * 60)
        self.de = try Self.minutos(de)
        self.ate = try Self.minutos(ate)
        self.chamadasPorDia = max(1, chamadasPorDia)
        guard self.de != self.ate else { throw Invalido(description: "O horário da iniciativa começa e termina em \(de).") }
    }

    private static func minutos(_ texto: String) throws(Invalido) -> Int {
        let partes = texto.split(separator: ":", omittingEmptySubsequences: false).map { $0.allSatisfy(\.isNumber) ? Int($0) : nil }
        guard partes.count == 2, let hora = partes[0], let minuto = partes[1], (0..<60).contains(minuto), (0...1_440).contains(hora * 60 + minuto) else {
            throw Invalido(description: "O horário \"\(texto)\" da iniciativa não existe. Escreva como \"08:00\".")
        }
        return hora * 60 + minuto
    }

    public func dentro(_ data: Date, fuso: TimeZone = .current) -> Bool {
        let partes = Self.calendario(fuso).dateComponents([.hour, .minute], from: data)
        let agora = (partes.hour ?? 0) * 60 + (partes.minute ?? 0)
        return de < ate ? (de..<ate).contains(agora) : agora >= de || agora < ate
    }

    /// "das 8h às 20h"
    public var horario: String { "das \(ExpressaoCron.hora(de)) às \(ExpressaoCron.hora(ate))" }

    static func calendario(_ fuso: TimeZone) -> Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario
    }
}

/// Uma vez em que o assistente te chamou por conta própria.
public struct Chamada: Codable, Hashable, Identifiable, Sendable {
    public let conversa: Chat.ID
    public let titulo: String
    /// Para não repetir a mesma coisa. Nas Chamadas antigas, só o começo.
    public private(set) var resumo: String
    public let quando: Date
    /// Você respondeu "Agora não".
    public var dispensada = false
    /// De que Momento ela veio. Nulo é a Chamada livre, que é o que toda Chamada era antes dos Momentos.
    public var momento: Momento?
    /// Tema da Chamada, usado pelas Preferencias. Opcional para abrir arquivos de versões anteriores.
    public var assunto: Assunto?
    /// Quando a pessoa abriu a conversa.
    public var aberta: Date?
    /// Quando a pessoa respondeu na conversa.
    public var respondida: Date?
    /// `true` = Útil, `false` = Não ajudou.
    public var avaliacao: Bool?

    public var id: Chat.ID { conversa }

    /// A que ela decide fazer a cada intervalo, e não a de um Momento.
    public var livre: Bool { (momento ?? .livre) == .livre }

    public init(
        conversa: Chat.ID, titulo: String, resumo: String, quando: Date,
        dispensada: Bool = false, momento: Momento? = nil, assunto: Assunto? = nil,
        aberta: Date? = nil, respondida: Date? = nil, avaliacao: Bool? = nil
    ) {
        self.conversa = conversa
        self.titulo = titulo
        self.resumo = resumo
        self.quando = quando
        self.dispensada = dispensada
        self.momento = momento
        self.assunto = assunto
        self.aberta = aberta
        self.respondida = respondida
        self.avaliacao = avaliacao
    }

    mutating func cortarResumo(em maximo: Int) {
        if resumo.count > maximo { resumo = String(resumo.prefix(maximo)) }
    }
}

/// O que a iniciativa lembra de uma vez para outra.
public struct MemoriaDaIniciativa: Codable, Hashable, Sendable {
    /// As Preferencias olham as Chamadas de 60 dias, e 3 livres por dia já são 180.
    public static let maximoDeChamadas = 200
    /// Só as mais novas guardam o resumo inteiro. O das outras fica com o começo, para o arquivo não crescer.
    public static let chamadasComResumoInteiro = 50
    public static let maximoDoResumoAntigo = 400

    /// Nasce desligada: ela lê e-mails e agenda e usa o seu plano sem você pedir na hora.
    public var ligada = false
    public var ultima: Date?
    /// O que o último panorama tinha. Só o que não está aqui é novidade.
    public var conhecidas: Set<String> = []
    /// Da mais antiga para a mais nova.
    public private(set) var chamadas: [Chamada] = []
    /// Por que ela ficou quieta da última vez.
    public var motivo: String?
    public var falha: String?
    /// O que cada Momento lembra. Um Momento sem estado está desligado. Os cinco daqui para baixo não existiam nas primeiras versões.
    public var momentos: [Momento: EstadoDoMomento] = [:]
    /// As reuniões que já tiveram preparação, pela `Preparacoes.marca`, e quando.
    public var preparadas: [String: Date] = [:]
    /// As séries de reuniões sem preparação, pela `Preparacoes.serie`, até quando.
    public var seriesSilenciadas: [String: Date] = [:]
    /// Os Padrões que já foram para a revisão da semana, pela chave deles. Não voltam.
    public var padroesSugeridos: Set<String> = []
    /// As Reações de antes disto não contam. Nula, contam todas.
    public var aprendizadoDesde: Date?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case ligada, ultima, conhecidas, chamadas, motivo, falha
        case momentos, preparadas, seriesSilenciadas, padroesSugeridos, aprendizadoDesde
    }

    /// O arquivo de uma versão anterior abre com os campos novos vazios.
    public init(from decoder: any Decoder) throws {
        let recipiente = try decoder.container(keyedBy: CodingKeys.self)
        ligada = try recipiente.decode(Bool.self, forKey: .ligada)
        ultima = try recipiente.decodeIfPresent(Date.self, forKey: .ultima)
        conhecidas = try recipiente.decode(Set<String>.self, forKey: .conhecidas)
        chamadas = try recipiente.decode([Chamada].self, forKey: .chamadas)
        motivo = try recipiente.decodeIfPresent(String.self, forKey: .motivo)
        falha = try recipiente.decodeIfPresent(String.self, forKey: .falha)
        momentos = try recipiente.decodeIfPresent([Momento: EstadoDoMomento].self, forKey: .momentos) ?? [:]
        preparadas = try recipiente.decodeIfPresent([String: Date].self, forKey: .preparadas) ?? [:]
        seriesSilenciadas = try recipiente.decodeIfPresent([String: Date].self, forKey: .seriesSilenciadas) ?? [:]
        padroesSugeridos = try recipiente.decodeIfPresent(Set<String>.self, forKey: .padroesSugeridos) ?? []
        aprendizadoDesde = try recipiente.decodeIfPresent(Date.self, forKey: .aprendizadoDesde)
    }

    public mutating func chamou(_ chamada: Chamada) {
        chamadas = (chamadas + [chamada]).suffix(Self.maximoDeChamadas)
        for posicao in chamadas.indices.dropLast(Self.chamadasComResumoInteiro) { chamadas[posicao].cortarResumo(em: Self.maximoDoResumoAntigo) }
    }

    /// Falso quando ela não é mais lembrada.
    @discardableResult
    public mutating func dispensar(_ conversa: Chat.ID) -> Bool {
        guard let posicao = chamadas.firstIndex(where: { $0.conversa == conversa }) else { return false }
        chamadas[posicao].dispensada = true
        return true
    }

    /// Marca a primeira vez em que a pessoa abriu a conversa da Chamada. Falso quando ela não existe ou já estava aberta.
    @discardableResult
    public mutating func abriu(_ conversa: Chat.ID, em agora: Date) -> Bool {
        guard let posicao = chamadas.firstIndex(where: { $0.conversa == conversa }), chamadas[posicao].aberta == nil else { return false }
        chamadas[posicao].aberta = agora
        return true
    }

    /// Marca a primeira resposta da pessoa na conversa da Chamada.
    @discardableResult
    public mutating func respondeu(_ conversa: Chat.ID, em agora: Date) -> Bool {
        guard let posicao = chamadas.firstIndex(where: { $0.conversa == conversa }), chamadas[posicao].respondida == nil else { return false }
        chamadas[posicao].respondida = agora
        if chamadas[posicao].aberta == nil { chamadas[posicao].aberta = agora }
        return true
    }

    /// Registra Útil (`true`) ou Não ajudou (`false`).
    @discardableResult
    public mutating func avaliar(_ conversa: Chat.ID, util: Bool) -> Bool {
        guard let posicao = chamadas.firstIndex(where: { $0.conversa == conversa }) else { return false }
        chamadas[posicao].avaliacao = util
        return true
    }

    /// Só as Chamadas livres: as dos Momentos ficam fora de `chamadasPorDia`.
    public func chamadas(noDiaDe data: Date, fuso: TimeZone = .current) -> Int {
        let calendario = AjustesDaIniciativa.calendario(fuso)
        return chamadas.count { $0.livre && calendario.isDate($0.quando, inSameDayAs: data) }
    }
}
