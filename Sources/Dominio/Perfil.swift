import Foundation

/// O que o assistente sabe de você, item por item. Você vê, corrige e apaga cada um.
///
/// Só a parte de trabalho vai para as tarefas de repositório e para o índice: o PR pode ser público.
public struct Perfil: Codable, Hashable, Sendable {
    public enum Categoria: String, Codable, CaseIterable, Hashable, Sendable {
        case gostos, rotina, pessoas, objetivos, irritacoes, trabalho

        public var titulo: String {
            switch self {
            case .gostos: "Gostos"
            case .rotina: "Rotina"
            case .pessoas: "Pessoas importantes"
            case .objetivos: "Objetivos"
            case .irritacoes: "O que irrita"
            case .trabalho: "Trabalho"
            }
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
        /// Chat, Perguntar…, iniciativa e rotinas: tudo.
        case assistente
        /// Tarefas de repositório e o índice: só o trabalho.
        case tarefa
    }

    public static let maximoParaOAssistente = 6_000
    public static let maximoParaTarefa = 2_000
    /// Uma ou duas frases.
    public static let maximoDoItem = 500

    public var itens: [Item]

    public init(itens: [Item] = []) { self.itens = itens }

    public func itens(de categoria: Categoria) -> [Item] { itens.filter { $0.categoria == categoria } }

    /// Vazio quando não há o que contar.
    public func texto(para destino: Destino) -> String {
        switch destino {
        case .tarefa:
            var linhas: [String] = []
            var sobra = Self.maximoParaTarefa
            for item in itens(de: .trabalho) {
                let linha = "- " + Self.emUmaLinha(item.texto)
                guard linha.count + 1 <= sobra else { continue }
                sobra -= linha.count + 1
                linhas.append(linha)
            }
            return linhas.joined(separator: "\n")
        case .assistente:
            let cabem = escolhidos(cabendo: Self.maximoParaOAssistente)
            return Categoria.allCases.compactMap { categoria in
                let linhas = itens(de: categoria).filter { cabem.contains($0.id) }.map { "- " + Self.emUmaLinha($0.texto) }
                return linhas.isEmpty ? nil : "\(categoria.titulo):\n" + linhas.joined(separator: "\n")
            }.joined(separator: "\n\n")
        }
    }

    /// Os mais novos de cada categoria, um de cada vez: nenhuma fica sem espaço por causa das outras.
    private func escolhidos(cabendo maximo: Int) -> Set<Item.ID> {
        var filas = Categoria.allCases.map { itens(de: $0).sorted { $0.quando > $1.quando } }
        var sobra = maximo - filas.indices.filter { !filas[$0].isEmpty }.map { Categoria.allCases[$0].titulo.count + 4 }.reduce(0, +)
        var escolhidos: Set<Item.ID> = []
        while filas.contains(where: { !$0.isEmpty }) {
            for posicao in filas.indices where !filas[posicao].isEmpty {
                let item = filas[posicao].removeFirst()
                let custo = Self.emUmaLinha(item.texto).count + 3
                guard custo <= sobra else { continue }
                sobra -= custo
                escolhidos.insert(item.id)
            }
        }
        return escolhidos
    }

    private static func emUmaLinha(_ texto: String) -> String {
        texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: O que veio do `memoria perfil`

    /// A lista de fontes é para você conferir, não para o agente: ela tem caminhos do seu computador.
    public static func paraOAgente(_ perfil: String) -> String {
        let semFontes = perfil.components(separatedBy: "\n## Fontes").first ?? perfil
        return semFontes.replacingOccurrences(of: #"( ?\[\d+\])+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Cada tópico do Markdown vira um item de trabalho, sem os `[n]` nem a lista de fontes. Títulos ficam de fora.
    public static func importar(_ markdown: String, em data: Date) -> [Item] {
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
            let limpo = Segredos.ocultar(texto)
            let cabe = limpo.count <= maximoDoItem ? limpo : String(limpo.prefix(maximoDoItem - 1)) + "…"
            return Item(categoria: .trabalho, texto: cabe, origem: .destilado, criado: data)
        }
    }

    /// Uma proposta nova do `memoria perfil` troca a anterior. O que você escreveu ou corrigiu fica.
    public mutating func trocarDestilados(por novos: [Item]) {
        itens.removeAll { $0.categoria == .trabalho && $0.origem == .destilado }
        itens += novos
    }

    // MARK: Edição

    public struct ItemGrande: Error, Hashable, CustomStringConvertible {
        public let description = "Um item tem até \(Perfil.maximoDoItem) letras. Divida em dois."
    }

    /// Em uma linha, sem segredo conhecido. Vazio quando não sobra nada.
    public static func normalizado(_ texto: String) throws -> String {
        let limpo = emUmaLinha(Segredos.ocultar(texto))
        guard limpo.count <= maximoDoItem else { throw ItemGrande() }
        return limpo
    }

    /// Nulo quando o texto está vazio, ou quando a categoria já tem um item igual.
    @discardableResult
    public mutating func acrescentar(_ texto: String, em categoria: Categoria, origem: Origem, quando: Date) throws -> Item? {
        let texto = try Self.normalizado(texto)
        guard !texto.isEmpty, !itens(de: categoria).contains(where: { Self.igual($0.texto, texto) }) else { return nil }
        let item = Item(categoria: categoria, texto: texto, origem: origem, criado: quando)
        itens.append(item)
        return item
    }

    /// O que você corrigir passa a ser seu. Texto vazio apaga o item.
    public mutating func editar(_ id: Item.ID, texto: String, categoria: Categoria? = nil, quando: Date) throws {
        guard let posicao = itens.firstIndex(where: { $0.id == id }) else { return }
        let texto = try Self.normalizado(texto)
        guard !texto.isEmpty else { return apagar(id) }
        let categoria = categoria ?? itens[posicao].categoria
        guard texto != itens[posicao].texto || categoria != itens[posicao].categoria else { return }
        itens[posicao].texto = texto
        itens[posicao].categoria = categoria
        itens[posicao].origem = .voce
        itens[posicao].atualizado = quando
    }

    public mutating func apagar(_ id: Item.ID) { itens.removeAll { $0.id == id } }

    // MARK: Aprender

    /// O que o aprendiz tirou de uma fala sua.
    public struct Fato: Hashable, Sendable {
        public let categoria: Categoria
        public let texto: String
        /// O item que este corrige. Nulo num fato novo.
        public let substitui: Item.ID?

        public init(categoria: Categoria, texto: String, substitui: Item.ID? = nil) {
            self.categoria = categoria
            self.texto = texto
            self.substitui = substitui
        }
    }

    /// O que foi anotado, guardado na mensagem para dar para desfazer.
    public struct Anotacao: Codable, Hashable, Identifiable, Sendable {
        /// O item como ficou.
        public let item: Item
        /// Como ele era. Nulo quando o item é novo.
        public let antes: Item?
        public var desfeita = false

        public init(item: Item, antes: Item?) {
            self.item = item
            self.antes = antes
        }

        public var id: Item.ID { item.id }
    }

    /// Mais que isso de uma fala só é o aprendiz inventando.
    public static let maximoDeFatos = 5

    /// Anota o que é novo e corrige o que mudou. Nunca apaga. Devolve só o que de fato mudou.
    public mutating func anotar(_ fatos: [Fato], origem: Origem, quando: Date) -> [Anotacao] {
        var feitas: [Anotacao] = []
        for fato in fatos.prefix(Self.maximoDeFatos) {
            let limpo = Self.emUmaLinha(Segredos.ocultar(fato.texto))
            let texto = limpo.count <= Self.maximoDoItem ? limpo : String(limpo.prefix(Self.maximoDoItem - 1)) + "…"
            guard !texto.isEmpty, !itens.contains(where: { Self.igual($0.texto, texto) }) else { continue }
            if let id = fato.substitui, let posicao = itens.firstIndex(where: { $0.id == id }) {
                let antes = itens[posicao]
                itens[posicao].texto = texto
                itens[posicao].origem = origem
                itens[posicao].atualizado = quando
                feitas.append(Anotacao(item: itens[posicao], antes: antes))
            } else {
                let item = Item(categoria: fato.categoria, texto: texto, origem: origem, criado: quando)
                itens.append(item)
                feitas.append(Anotacao(item: item, antes: nil))
            }
        }
        return feitas
    }

    /// Volta ao que era. Se você mexeu no item depois, ele é seu e fica como está: devolve falso.
    @discardableResult
    public mutating func desfazer(_ anotacao: Anotacao) -> Bool {
        guard let posicao = itens.firstIndex(where: { $0.id == anotacao.item.id }), itens[posicao] == anotacao.item else { return false }
        if let antes = anotacao.antes { itens[posicao] = antes } else { itens.remove(at: posicao) }
        return true
    }

    /// Sem diferença de maiúsculas, acentos e pontuação final.
    static func igual(_ um: String, _ outro: String) -> Bool {
        func chave(_ texto: String) -> String {
            texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
                .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        }
        return chave(um) == chave(outro)
    }
}
