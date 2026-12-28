import Foundation

/// O que o assistente sabia de você antes do MEMORIA.md, item por item. Hoje serve para abrir o `perfil.json` antigo e
/// para dar nome às categorias, que viram as seções do MEMORIA.md.
public struct Perfil: Codable, Hashable, Sendable {
    public enum Categoria: String, Codable, CaseIterable, Hashable, Sendable {
        case fatos, gostos, irritacoes, rotina, pessoas, objetivos, compromissos, trabalho

        /// O título da seção do MEMORIA.md.
        public var titulo: String {
            switch self {
            case .fatos: "Fatos"
            case .gostos: "Gostos"
            case .irritacoes: "O que irrita"
            case .rotina: "Rotina"
            case .pessoas: "Pessoas importantes"
            case .objetivos: "Objetivos"
            case .compromissos: "Compromissos"
            case .trabalho: "Trabalho"
            }
        }

        /// A categoria de uma seção do MEMORIA.md, se for uma das conhecidas.
        public init?(secao: String) {
            guard let achada = Self.allCases.first(where: { DocumentoMarkdown.iguais($0.titulo, secao) }) else { return nil }
            self = achada
        }
    }

    /// De onde o item veio, para você saber o que conferir.
    public enum Origem: Codable, Hashable, Sendable {
        case conversaInicial
        case conversa(id: UUID)
        /// `fonte` é de onde, no Mac: "agenda", "notas".
        case doMac(fonte: String)
        /// `memoria perfil`, a partir das suas notas e dos seus pedidos ao Claude Code.
        case destilado
        /// Você escreveu ou corrigiu.
        case voce
    }

    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public let id: UUID
        public var categoria: Categoria
        public var texto: String
        public var origem: Origem
        public let criado: Date
        /// Nulo enquanto ninguém mexeu.
        public var atualizado: Date?

        public init(id: UUID = UUID(), categoria: Categoria, texto: String, origem: Origem, criado: Date, atualizado: Date? = nil) {
            self.id = id
            self.categoria = categoria
            self.texto = texto
            self.origem = origem
            self.criado = criado
            self.atualizado = atualizado
        }

        public var quando: Date { atualizado ?? criado }
    }

    public enum Destino: Sendable {
        /// Chat, iniciativa e rotinas: tudo.
        case assistente
        /// Tarefas de repositório e o índice: só o trabalho.
        case tarefa
    }

    /// Uma ou duas frases.
    public static let maximoDoItem = 500

    public var itens: [Item]

    public init(itens: [Item] = []) { self.itens = itens }

    // MARK: O que veio do `memoria perfil`

    /// A lista de fontes é para você conferir, não para o agente: ela tem caminhos do seu computador.
    public static func paraOAgente(_ perfil: String) -> String {
        let semFontes = perfil.components(separatedBy: "\n## Fontes").first ?? perfil
        return semFontes.replacingOccurrences(of: #"( ?\[\d+\])+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Cada tópico do Markdown vira um texto, sem os `[n]` nem a lista de fontes. Títulos ficam de fora.
    public static func importarTopicos(_ markdown: String) -> [String] {
        var textos: [String] = []
        var atual: String?
        func fechar() {
            if let atual, !atual.isEmpty { textos.append(atual) }
            atual = nil
        }
        for linha in paraOAgente(markdown).split(separator: "\n", omittingEmptySubsequences: false) {
            let linha = linha.trimmingCharacters(in: .whitespaces)
            if linha.isEmpty || linha.hasPrefix("#") {
                fechar()
            } else if let topico = linha.wholeMatch(of: /(?:[-*+]|\d+[.)])\s+(.*)/) {
                fechar()
                atual = String(topico.1).trimmingCharacters(in: .whitespaces)
            } else {
                // Continuação do tópico anterior, ou um parágrafo solto.
                atual = atual.map { $0 + " " + linha } ?? linha
            }
        }
        fechar()
        return textos.map { texto in
            let limpo = Segredos.ocultar(DocumentoMarkdown.emUmaLinha(texto))
            return limpo.count <= maximoDoItem ? limpo : String(limpo.prefix(maximoDoItem - 1)) + "…"
        }
    }

    // MARK: Edição

    public struct ItemGrande: Error, Hashable, CustomStringConvertible {
        public let description = "Um item tem até \(Perfil.maximoDoItem) letras. Divida em dois."
    }

    /// Em uma linha, sem segredo conhecido. Vazio quando não sobra nada.
    public static func normalizado(_ texto: String) throws -> String {
        let limpo = DocumentoMarkdown.emUmaLinha(Segredos.ocultar(texto))
        guard limpo.count <= maximoDoItem else { throw ItemGrande() }
        return limpo
    }

    // MARK: Aprender

    /// O que o aprendiz tirou de uma fala sua.
    public struct Fato: Hashable, Sendable {
        public let categoria: Categoria
        public let texto: String
        /// O texto do tópico que este corrige. Nulo num fato novo.
        public let substitui: String?

        public init(categoria: Categoria, texto: String, substitui: String? = nil) {
            self.categoria = categoria
            self.texto = texto
            self.substitui = substitui
        }
    }

    /// O que foi anotado, guardado na mensagem para dar para desfazer. Aponta o tópico pela seção e pelo texto.
    ///
    /// Abre também o formato de antes, em que a anotação guardava o item do perfil.
    public struct Anotacao: Codable, Hashable, Identifiable, Sendable {
        public let id: UUID
        public let secao: String
        /// O tópico como ficou.
        public let texto: String
        /// Como ele era. Nulo quando o tópico é novo.
        public let antes: String?
        public var desfeita = false

        public init(id: UUID = UUID(), secao: String, texto: String, antes: String?) {
            self.id = id
            self.secao = secao
            self.texto = texto
            self.antes = antes
        }

        private enum Chaves: String, CodingKey { case id, secao, texto, antes, desfeita, item }

        public init(from decoder: any Decoder) throws {
            let recipiente = try decoder.container(keyedBy: Chaves.self)
            desfeita = try recipiente.decodeIfPresent(Bool.self, forKey: .desfeita) ?? false
            if recipiente.contains(.item) {
                let item = try recipiente.decode(Item.self, forKey: .item)
                id = item.id
                secao = item.categoria.titulo
                texto = item.texto
                antes = try recipiente.decodeIfPresent(Item.self, forKey: .antes)?.texto
            } else {
                id = try recipiente.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
                secao = try recipiente.decode(String.self, forKey: .secao)
                texto = try recipiente.decode(String.self, forKey: .texto)
                antes = try recipiente.decodeIfPresent(String.self, forKey: .antes)
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var recipiente = encoder.container(keyedBy: Chaves.self)
            try recipiente.encode(id, forKey: .id)
            try recipiente.encode(secao, forKey: .secao)
            try recipiente.encode(texto, forKey: .texto)
            try recipiente.encodeIfPresent(antes, forKey: .antes)
            try recipiente.encode(desfeita, forKey: .desfeita)
        }
    }

    /// Mais que isso de uma fala só é o aprendiz inventando.
    public static let maximoDeFatos = 5
}
