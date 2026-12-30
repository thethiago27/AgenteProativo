import Foundation

/// Algo que aconteceu e vale lembrar depois: uma decisão, um combinado, uma reunião, uma conversa ou o resumo de um dia.
public struct Episodio: Codable, Hashable, Identifiable, Sendable {
    public enum Tipo: String, Codable, CaseIterable, Sendable {
        case decisao, combinado, reuniao, conversa, dia

        public var titulo: String {
            switch self {
            case .decisao: "Decisão"
            case .combinado: "Combinado"
            case .reuniao: "Reunião"
            case .conversa: "Conversa"
            case .dia: "Dia"
            }
        }
    }

    public static let maximoDoTitulo = 160
    public static let maximoDoResumo = 1_500
    public static let maximoDePessoas = 10
    public static let maximoDeDecisoes = 10
    public static let maximoDaDecisao = 300

    public let id: UUID
    public var tipo: Tipo
    public var quando: Date
    /// Uma linha, até 160 caracteres.
    public var titulo: String
    /// Até 1.500 caracteres.
    public var resumo: String
    /// Até 10 nomes.
    public var pessoas: [String]
    /// Repositório `dono/repo`.
    public var projeto: String?
    /// Até 10 decisões, cada uma com até 300 caracteres.
    public var decisoes: [String]
    public var pessoal: Bool
    public var procedencia: Procedencia
    public var conversas: [UUID]

    public init(
        id: UUID = UUID(), tipo: Tipo, quando: Date, titulo: String, resumo: String,
        pessoas: [String] = [], projeto: String? = nil, decisoes: [String] = [],
        pessoal: Bool = false, procedencia: Procedencia, conversas: [UUID] = []
    ) {
        self.id = id
        self.tipo = tipo
        self.quando = quando
        self.titulo = titulo
        self.resumo = resumo
        self.pessoas = pessoas
        self.projeto = projeto
        self.decisoes = decisoes
        self.pessoal = pessoal
        self.procedencia = procedencia
        self.conversas = conversas
    }

    /// Pessoal: `episodioPessoal`, escopo pessoal. Senão: `episodio`, escopo do projeto ou global.
    public var documento: Documento {
        var linhas: [String] = []
        if !resumo.isEmpty { linhas.append(resumo) }
        if !pessoas.isEmpty { linhas.append("Pessoas: \(pessoas.joined(separator: ", "))") }
        if !decisoes.isEmpty {
            linhas.append("Decisões:\n" + decisoes.map { "- \($0)" }.joined(separator: "\n"))
        }
        let escopo = pessoal ? Escopo.pessoal : (projeto.flatMap { $0.isEmpty ? nil : $0 } ?? Escopo.global)
        return Documento(
            tipo: pessoal ? .episodioPessoal : .episodio,
            titulo: titulo,
            texto: linhas.joined(separator: "\n\n"),
            escopo: escopo,
            etiquetas: [tipo.rawValue] + pessoas,
            data: quando
        )
    }

    /// O Episódio limpo e dentro dos tetos. Nulo se o título ficou vazio.
    func saneado() -> Episodio? {
        let tituloLimpo = Pendencia.limparTexto(titulo, maximo: Self.maximoDoTitulo, umaLinha: true)
        guard !tituloLimpo.isEmpty else { return nil }
        var copia = self
        copia.titulo = tituloLimpo
        copia.resumo = Pendencia.limparTexto(resumo, maximo: Self.maximoDoResumo, umaLinha: false)
        copia.pessoas = Pendencia.limparPessoas(pessoas, maximo: Self.maximoDePessoas)
        copia.projeto = Pendencia.limparProjeto(projeto)
        copia.decisoes = Array(decisoes.compactMap { texto -> String? in
            let limpa = Pendencia.limparTexto(texto, maximo: Self.maximoDaDecisao, umaLinha: true)
            return limpa.isEmpty ? nil : limpa
        }.prefix(Self.maximoDeDecisoes))
        return copia
    }
}

/// O conteúdo do `conhecimento/diario.json`.
public struct Episodios: Codable, Hashable, Sendable {
    public static let diasParaPodar = 365
    public static let maximoDeEpisodios = 2_000

    public private(set) var itens: [Episodio]

    public init(itens: [Episodio] = []) { self.itens = itens }

    /// Mesmo dia e título igual: fica o que já estava.
    public mutating func registrar(_ novos: [Episodio], fuso: TimeZone = .current) {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        for novo in novos {
            guard let limpo = novo.saneado() else { continue }
            let duplicado = itens.contains { existente in
                calendario.isDate(existente.quando, inSameDayAs: limpo.quando)
                    && DocumentoMarkdown.iguais(existente.titulo, limpo.titulo)
            }
            if !duplicado { itens.append(limpo) }
        }
    }

    /// Troca o título e o resumo e marca origem "você" e Confiança alta.
    @discardableResult
    public mutating func corrigir(_ id: Episodio.ID, titulo: String, resumo: String, agora: Date) -> Bool {
        guard let indice = itens.firstIndex(where: { $0.id == id }) else { return false }
        let tituloLimpo = Pendencia.limparTexto(titulo, maximo: Episodio.maximoDoTitulo, umaLinha: true)
        guard !tituloLimpo.isEmpty else { return false }
        itens[indice].titulo = tituloLimpo
        itens[indice].resumo = Pendencia.limparTexto(resumo, maximo: Episodio.maximoDoResumo, umaLinha: false)
        itens[indice].procedencia.origem = .voce
        itens[indice].procedencia.confianca = .alta
        itens[indice].procedencia.mudado = agora
        itens[indice].procedencia.confirmado = agora
        itens[indice].procedencia.reverEm = nil
        return true
    }

    @discardableResult
    public mutating func esquecer(_ id: Episodio.ID) -> Bool {
        guard let indice = itens.firstIndex(where: { $0.id == id }) else { return false }
        itens.remove(at: indice)
        return true
    }

    /// Mantém os Episódios dos últimos 365 dias e até 2.000, apagando os mais antigos primeiro.
    public mutating func podar(em agora: Date) {
        let limite = agora.addingTimeInterval(-Double(Self.diasParaPodar) * 86_400)
        itens.removeAll { $0.quando < limite }
        guard itens.count > Self.maximoDeEpisodios else { return }
        let manter = Set(
            itens.indices
                .sorted { (itens[$0].quando, $0) > (itens[$1].quando, $1) }
                .prefix(Self.maximoDeEpisodios)
        )
        itens = itens.enumerated().compactMap { manter.contains($0.offset) ? $0.element : nil }
    }

    /// Episódios ligados por pessoas em comum, título parecido ou mesmo projeto.
    public func ligados(pessoas: [String], titulo: String, projeto: String?) -> [Episodio] {
        let nomesBuscados = Set(pessoas.map(Self.normalizarPessoa).filter { !$0.isEmpty })
        let projetoLimpo = projeto?.trimmingCharacters(in: .whitespacesAndNewlines)
        return itens.filter { episodio in
            if !nomesBuscados.isEmpty {
                let doEpisodio = Set(episodio.pessoas.map(Self.normalizarPessoa).filter { !$0.isEmpty })
                if !nomesBuscados.isDisjoint(with: doEpisodio) { return true }
            }
            if !titulo.isEmpty {
                if DocumentoMarkdown.iguais(episodio.titulo, titulo) || Acompanhamento.ligados(episodio.titulo, titulo) { return true }
            }
            if let projetoLimpo, !projetoLimpo.isEmpty, let epProjeto = episodio.projeto, DocumentoMarkdown.iguais(epProjeto, projetoLimpo) {
                return true
            }
            return false
        }
    }

    /// Sem maiúsculas, acentos e espaços repetidos.
    static func normalizarPessoa(_ nome: String) -> String {
        nome.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
