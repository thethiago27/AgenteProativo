import Foundation

/// O que ficou guardado de uma Evidência quando a pessoa concluiu a Hipótese.
public struct ReferenciaDeEvidencia: Codable, Hashable, Sendable {
    public static let maximoDoTitulo = 160

    /// "Diário", "Memória do projeto", "Pendência", "Tarefa do agente", "Etapa", "Hipótese" ou "Índice".
    public let fonte: String
    /// Até 160 caracteres, limpo como um título de Pendência.
    public let titulo: String
    public let data: Date?
    public let pessoal: Bool

    public init(fonte: String, titulo: String, data: Date?, pessoal: Bool) {
        self.fonte = fonte
        self.titulo = titulo
        self.data = data
        self.pessoal = pessoal
    }

    /// A mesma, com o título limpo e no teto.
    func limpa() -> ReferenciaDeEvidencia {
        ReferenciaDeEvidencia(
            fonte: fonte, titulo: Pendencia.limparTexto(titulo, maximo: Self.maximoDoTitulo, umaLinha: true), data: data, pessoal: pessoal
        )
    }
}

/// Uma suposição ainda não comprovada. Só a pessoa a confirma ou refuta.
public struct Hipotese: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, CaseIterable, Sendable { case aberta, confirmada, refutada, descartada }

    public static let maximoDoTexto = 300
    public static let maximoDePessoas = 6
    public static let maximoDeEvidencias = 10

    public let id: UUID
    public let numero: Int
    public var texto: String
    public var comoConfirmar: String
    /// `dono/repo`.
    public var projeto: String?
    public var pessoas: [String]
    public var situacao: Situacao
    public let criada: Date
    public var concluida: Date?
    public var pessoal: Bool
    public var procedencia: Procedencia
    public var evidencias: [ReferenciaDeEvidencia]

    public var codigo: String { "H\(numero)" }

    public init(
        id: UUID = UUID(), numero: Int, texto: String, comoConfirmar: String = "", projeto: String? = nil, pessoas: [String] = [],
        situacao: Situacao = .aberta, criada: Date, concluida: Date? = nil, pessoal: Bool = false, procedencia: Procedencia,
        evidencias: [ReferenciaDeEvidencia] = []
    ) {
        self.id = id
        self.numero = numero
        self.texto = texto
        self.comoConfirmar = comoConfirmar
        self.projeto = projeto
        self.pessoas = pessoas
        self.situacao = situacao
        self.criada = criada
        self.concluida = concluida
        self.pessoal = pessoal
        self.procedencia = procedencia
        self.evidencias = evidencias
    }
}

public enum ResultadoDoRegistro: Hashable, Sendable {
    case nova(Hipotese)
    case existente(Hipotese)
}

/// Por que o Caderno não fez o que foi pedido.
public struct RecusaDaHipotese: Error, Hashable, CustomStringConvertible, Sendable {
    public let description: String

    public init(_ motivo: String) { description = motivo }
}

/// O conteúdo de `conhecimento/hipoteses.json`.
public struct Hipoteses: Codable, Hashable, Sendable {
    public static let maximoDeAbertas = 100
    public static let diasParaPodar = 90
    static let avisoDeTeto = """
        Já há \(maximoDeAbertas) hipóteses abertas. A pessoa conclui ou descarta algumas em Ajustes › Memória › Hipóteses.
        """

    public private(set) var itens: [Hipotese] = []
    /// Começa em 1 e só cresce.
    public private(set) var proximoNumero = 1

    public init() {}

    private var abertas: Int { itens.count { $0.situacao == .aberta } }

    /// Com uma aberta de mesmo texto e mesmo projeto, devolve a que já existe, sem mudar nada.
    public mutating func registrar(
        texto: String, comoConfirmar: String, projeto: String?, pessoas: [String], pessoal: Bool,
        procedencia: Procedencia, em agora: Date
    ) throws -> ResultadoDoRegistro {
        let texto = Pendencia.limparTexto(texto, maximo: Hipotese.maximoDoTexto, umaLinha: true)
        guard !texto.isEmpty else { throw RecusaDaHipotese("A hipótese ficou sem texto.") }
        let projeto = Pendencia.limparProjeto(projeto)
        if let existente = itens.first(where: {
            $0.situacao == .aberta && $0.projeto?.lowercased() == projeto?.lowercased() && DocumentoMarkdown.iguais($0.texto, texto)
        }) {
            return .existente(existente)
        }
        guard abertas < Self.maximoDeAbertas else { throw RecusaDaHipotese(Self.avisoDeTeto) }

        let nova = Hipotese(
            numero: proximoNumero, texto: texto,
            comoConfirmar: Pendencia.limparTexto(comoConfirmar, maximo: Hipotese.maximoDoTexto, umaLinha: true),
            projeto: projeto, pessoas: Pendencia.limparPessoas(pessoas, maximo: Hipotese.maximoDePessoas),
            criada: agora, pessoal: pessoal, procedencia: procedencia
        )
        proximoNumero += 1
        itens.append(nova)
        return .nova(nova)
    }

    /// Só a pessoa chama: confirmada, refutada ou descartada, guardando até 10 Evidências que ela viu.
    public mutating func concluir(
        _ id: UUID, como: Hipotese.Situacao, evidencias: [ReferenciaDeEvidencia], em agora: Date
    ) throws -> Hipotese {
        guard como != .aberta else { throw RecusaDaHipotese("Concluir é confirmar, refutar ou descartar.") }
        let lugar = try lugar(de: id)
        guard itens[lugar].situacao == .aberta else { throw RecusaDaHipotese("\(itens[lugar].codigo) já não está aberta.") }
        let guardadas = evidencias.prefix(Hipotese.maximoDeEvidencias).map { $0.limpa() }
        itens[lugar].situacao = como
        itens[lugar].concluida = agora
        itens[lugar].evidencias = guardadas
        itens[lugar].pessoal = itens[lugar].pessoal || guardadas.contains(where: \.pessoal)
        return itens[lugar]
    }

    public mutating func reabrir(_ id: UUID) throws -> Hipotese {
        let lugar = try lugar(de: id)
        guard itens[lugar].situacao != .aberta else { throw RecusaDaHipotese("\(itens[lugar].codigo) já está aberta.") }
        guard abertas < Self.maximoDeAbertas else { throw RecusaDaHipotese(Self.avisoDeTeto) }
        itens[lugar].situacao = .aberta
        itens[lugar].concluida = nil
        return itens[lugar]
    }

    @discardableResult
    public mutating func esquecer(_ id: UUID) -> Bool {
        let antes = itens.count
        itens.removeAll { $0.id == id }
        return itens.count < antes
    }

    /// Só apaga se ela ainda é igual a `registrada`.
    @discardableResult
    public mutating func desfazer(_ registrada: Hipotese) -> Bool {
        guard let lugar = itens.firstIndex(of: registrada) else { return false }
        itens.remove(at: lugar)
        return true
    }

    /// Tira as concluídas há mais de 90 dias. O próximo Número não volta atrás.
    public mutating func podar(em agora: Date) {
        let limite = TimeInterval(Self.diasParaPodar) * 86_400
        itens.removeAll { hipotese in
            guard hipotese.situacao != .aberta, let concluida = hipotese.concluida else { return false }
            return agora.timeIntervalSince(concluida) > limite
        }
    }

    /// `H7`, sem contar maiúsculas e espaços em volta.
    public func pelo(codigo: String) -> Hipotese? {
        let limpo = codigo.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return itens.first { $0.codigo == limpo }
    }

    private func lugar(de id: UUID) throws -> Int {
        guard let lugar = itens.firstIndex(where: { $0.id == id }) else { throw RecusaDaHipotese("Essa hipótese não existe mais.") }
        return lugar
    }
}

extension Hipoteses {
    /// Na ordem da camada Hipóteses: as abertas primeiro e, em cada grupo, a mais nova antes.
    public var paraMostrar: [Hipotese] {
        itens.sorted { uma, outra in
            let (abertaUma, abertaOutra) = (uma.situacao == .aberta, outra.situacao == .aberta)
            if abertaUma != abertaOutra { return abertaUma }
            return (uma.criada, uma.numero) > (outra.criada, outra.numero)
        }
    }
}

extension Hipotese.Situacao {
    public var rotulo: String {
        switch self {
        case .aberta: "Aberta"
        case .confirmada: "Confirmada"
        case .refutada: "Refutada"
        case .descartada: "Descartada"
        }
    }
}

/// "Anotei a hipótese H7: …", na resposta em que ela nasceu, com Desfazer.
public struct NotaDeHipotese: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let hipotese: Hipotese
    public var desfeita: Bool
    public var naoDeuParaDesfazer: Bool?

    public init(id: UUID = UUID(), hipotese: Hipotese, desfeita: Bool = false, naoDeuParaDesfazer: Bool? = nil) {
        self.id = id
        self.hipotese = hipotese
        self.desfeita = desfeita
        self.naoDeuParaDesfazer = naoDeuParaDesfazer
    }
}

/// As Evidências de uma Hipótese aberta, para a pessoa confirmar, refutar ou manter aberta.
public struct CartaoDeHipotese: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, Sendable { case aguardando, confirmada, refutada, mantida, jaConcluida }

    public let id: UUID
    public let hipotese: UUID
    public let numero: Int
    public let texto: String
    /// Quantas Evidências vieram de cada fonte.
    public let porFonte: [String: Int]
    public let evidencias: [ReferenciaDeEvidencia]
    public var situacao: Situacao
    /// Em `jaConcluida`, a Situação que ela tinha quando a pessoa tocou.
    public var situacaoEncontrada: Hipotese.Situacao?

    public init(
        id: UUID = UUID(), hipotese: UUID, numero: Int, texto: String, porFonte: [String: Int],
        evidencias: [ReferenciaDeEvidencia], situacao: Situacao = .aguardando, situacaoEncontrada: Hipotese.Situacao? = nil
    ) {
        self.id = id
        self.hipotese = hipotese
        self.numero = numero
        self.texto = texto
        self.porFonte = porFonte
        self.evidencias = evidencias
        self.situacao = situacao
        self.situacaoEncontrada = situacaoEncontrada
    }
}

extension CartaoDeHipotese {
    /// "3 do Diário · 2 de tarefas · 1 do Índice", da fonte com mais Evidências para a com menos.
    public var contagemPorFonte: String {
        let contadas = porFonte.filter { $0.value > 0 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        guard !contadas.isEmpty else { return "Nenhuma evidência encontrada" }
        return contadas.map { "\($0.value) \(Self.deOnde($0.key))" }.joined(separator: " · ")
    }

    private static func deOnde(_ fonte: String) -> String {
        switch fonte {
        case "Diário": "do Diário"
        case "Memória": "da Memória"
        case "Memória do projeto": "da Memória do projeto"
        case "Pendência": "de pendências"
        case "Tarefa do agente": "de tarefas"
        case "Etapa": "de planos"
        case "Hipótese": "de outras hipóteses"
        case "Índice": "do Índice"
        default: "de \(fonte)"
        }
    }
}
