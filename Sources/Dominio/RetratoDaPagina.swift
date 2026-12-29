import Foundation

/// Referência opaca a um nó da página (sessão do quadro no CDP + `backendNodeId`).
public struct AlvoNaPagina: Hashable, Sendable {
    public let sessao: String
    public let no: Int

    public init(sessao: String, no: Int) {
        self.sessao = sessao
        self.no = no
    }
}

public enum TipoDeCampo: Hashable, Sendable {
    case texto
    case senha
    case lista(opcoes: [String])
    case marcar(Bool)
    case escolha(Bool)
}

public enum TipoDeElemento: Hashable, Sendable {
    case link(destino: String?)
    case campo(TipoDeCampo)
    case botao
}

public struct ElementoDaPagina: Hashable, Sendable {
    public let alvo: AlvoNaPagina
    public let tipo: TipoDeElemento
    public let rotulo: String
    /// Nulo em Campo sensível quando lido do Chrome.
    public var valor: String?
    public let sensivel: Bool
    public let desativado: Bool
    public var preenchidoPorLogin: Bool
    /// Identificador do formulário a que pertence, para juntar rótulos do mesmo formulário sem valores.
    public let formulario: Int?

    public init(
        alvo: AlvoNaPagina, tipo: TipoDeElemento, rotulo: String, valor: String? = nil,
        sensivel: Bool = false, desativado: Bool = false, preenchidoPorLogin: Bool = false, formulario: Int? = nil
    ) {
        self.alvo = alvo
        self.tipo = tipo
        self.rotulo = rotulo
        self.valor = valor
        self.sensivel = sensivel
        self.desativado = desativado
        self.preenchidoPorLogin = preenchidoPorLogin
        self.formulario = formulario
    }
}

public struct RetratoDaPagina: Hashable, Sendable {
    public enum Bloco: Hashable, Sendable {
        case texto(String)
        case elemento(ElementoDaPagina)
    }

    public let endereco: String
    public let titulo: String?
    /// Na ordem de leitura, com os quadros no lugar deles.
    public let blocos: [Bloco]

    public init(endereco: String, titulo: String? = nil, blocos: [Bloco]) {
        self.endereco = endereco
        self.titulo = titulo
        self.blocos = blocos
    }
}

/// Dados crus de um nó vindos da árvore de acessibilidade + `DOMSnapshot`, antes da classificação.
public struct ElementoBruto: Hashable, Sendable {
    public let papel: String
    public let marca: String
    public let tipoInput: String?
    public let href: String?
    public let autocomplete: String?
    public let editavel: Bool
    public let clicavel: Bool
    public let marcado: Bool
    public let opcoes: [String]

    public init(
        papel: String = "", marca: String = "", tipoInput: String? = nil, href: String? = nil,
        autocomplete: String? = nil, editavel: Bool = false, clicavel: Bool = false,
        marcado: Bool = false, opcoes: [String] = []
    ) {
        self.papel = papel
        self.marca = marca
        self.tipoInput = tipoInput
        self.href = href
        self.autocomplete = autocomplete
        self.editavel = editavel
        self.clicavel = clicavel
        self.marcado = marcado
        self.opcoes = opcoes
    }
}

public enum Classificacao {
    private static let papeisDeTexto: Set<String> = ["textbox", "searchbox", "spinbutton"]
    private static let papeisDeLista: Set<String> = ["combobox", "listbox"]
    private static let papeisDeBotao: Set<String> = ["button", "menuitem", "tab", "menuitemcheckbox", "menuitemradio", "treeitem"]
    private static let tiposInputBotao: Set<String> = ["submit", "button", "reset", "image"]

    public static func de(_ bruto: ElementoBruto) -> (tipo: TipoDeElemento, sensivel: Bool)? {
        let papel = bruto.papel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let marca = bruto.marca.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tipoInput = bruto.tipoInput?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokensAutocomplete = (bruto.autocomplete ?? "")
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        let autocompleteSensivel = tokensAutocomplete.contains { $0.hasPrefix("cc-") || $0 == "one-time-code" }

        // 1. Campo de senha.
        if marca == "input", tipoInput == "password" {
            return (.campo(.senha), true)
        }

        // 2. Campos de marcar, escolha única e lista.
        if (marca == "input" && tipoInput == "checkbox") || papel == "checkbox" || papel == "switch" {
            return (.campo(.marcar(bruto.marcado)), autocompleteSensivel)
        }
        if (marca == "input" && tipoInput == "radio") || papel == "radio" {
            return (.campo(.escolha(bruto.marcado)), autocompleteSensivel)
        }
        if marca == "select" || papeisDeLista.contains(papel) {
            return (.campo(.lista(opcoes: bruto.opcoes)), autocompleteSensivel)
        }

        // 3. Input que é botão ou oculto.
        if marca == "input", let tipoInput {
            if tipoInput == "hidden" { return nil }
            if tiposInputBotao.contains(tipoInput) { return (.botao, false) }
        }

        // 4. Campos de texto (ou qualquer elemento com autocomplete sensível).
        if marca == "textarea" || marca == "input" || bruto.editavel || papeisDeTexto.contains(papel) || autocompleteSensivel {
            return (.campo(.texto), autocompleteSensivel)
        }

        // 5. Links `http` ou `https`.
        if marca == "a" || papel == "link" {
            if let href = bruto.href?.trimmingCharacters(in: .whitespacesAndNewlines), !href.isEmpty {
                let baixo = href.lowercased()
                if baixo.hasPrefix("http://") || baixo.hasPrefix("https://") {
                    return (.link(destino: href), false)
                }
            }
            // `a href="#"`, `javascript:` ou sem destino http/https conta como botão.
            return (.botao, false)
        }

        // 6. Botões e qualquer outro elemento clicável.
        if marca == "button" || papeisDeBotao.contains(papel) || bruto.clicavel {
            return (.botao, false)
        }

        // 7. O resto é texto.
        return nil
    }

    /// Botão que só conta como botão porque reage ao clique: um `div` com o ouvinte que React e Ember põem
    /// no contêiner do app e em cada cartão, ou um `a` sem destino. Sem papel de botão ou link, o nome que o
    /// Chrome dá a ele não traz o texto de dentro, então o retrato precisa descer nos filhos dele.
    public static func soReageAoClique(_ bruto: ElementoBruto) -> Bool {
        guard case .botao? = de(bruto)?.tipo else { return false }
        let papel = bruto.papel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let marca = bruto.marca.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if marca == "button" || marca == "input" { return false }
        return !papeisDeBotao.contains(papel) && papel != "link"
    }
}

/// Transforma um `RetratoDaPagina` no texto paginado de `ver_pagina` e no mapa de Códigos.
public struct ApresentacaoDaPagina: Hashable, Sendable {
    public static let maximoPorParte = 30_000
    public static let maximoDoValor = 100

    /// Cada parte com o cabeçalho `Parte N de M\n` no início e no máximo `maximoPorParte` caracteres.
    public let partes: [String]
    /// Só o corpo de cada parte, sem o cabeçalho `Parte N de M\n`.
    public let corpos: [String]
    /// O texto completo, sem cabeçalhos de parte.
    public let textoCompleto: String
    /// Mapa de Código (`e1`, `e2`…) para o Elemento correspondente.
    public let codigos: [String: ElementoDaPagina]
    /// Os Códigos na ordem em que aparecem.
    public let ordem: [String]

    public init(retrato: RetratoDaPagina, maximoPorParte: Int = Self.maximoPorParte) {
        let limite = max(100, maximoPorParte)
        var linhas: [(texto: String, elemento: Bool)] = []
        var codigos: [String: ElementoDaPagina] = [:]
        var ordem: [String] = []

        if let titulo = retrato.titulo.map(Self.umaLinha), !titulo.isEmpty {
            linhas.append(("Título: \(titulo)", false))
            if !retrato.blocos.isEmpty { linhas.append(("", false)) }
        }

        for bloco in retrato.blocos {
            switch bloco {
            case .texto(let texto):
                for linha in texto.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                    linhas.append((String(linha), false))
                }
            case .elemento(let elemento):
                let codigo = "e\(ordem.count + 1)"
                codigos[codigo] = elemento
                ordem.append(codigo)
                linhas.append((Self.formatar(elemento, codigo: codigo), true))
            }
        }

        // Reserva espaço para o cabeçalho `Parte N de M\n`. Recalcula caso o total mude o número de dígitos.
        let reservaInicial = 32
        var corposBrutos = Self.partir(linhas, limiteDoCorpo: max(40, limite - reservaInicial))
        let total = max(1, corposBrutos.count)
        let maiorCabecalho = "Parte \(total) de \(total)\n".count
        if maiorCabecalho > reservaInicial {
            corposBrutos = Self.partir(linhas, limiteDoCorpo: max(40, limite - maiorCabecalho))
        }

        let corpos = corposBrutos.isEmpty ? [""] : corposBrutos
        let totalFinal = corpos.count
        self.corpos = corpos
        self.partes = corpos.enumerated().map { indice, corpo in
            "Parte \(indice + 1) de \(totalFinal)\n\(corpo)"
        }
        self.textoCompleto = corpos.joined(separator: "\n")
        self.codigos = codigos
        self.ordem = ordem
    }

    private static func partir(_ linhas: [(texto: String, elemento: Bool)], limiteDoCorpo: Int) -> [String] {
        guard !linhas.isEmpty else { return [""] }
        // Quebra apenas linhas de texto puro que ultrapassem o limite sozinhas; linha de Elemento nunca é dividida.
        var expandidas: [String] = []
        for item in linhas {
            if !item.elemento && item.texto.count > limiteDoCorpo {
                var inicio = item.texto.startIndex
                while inicio < item.texto.endIndex {
                    let fim = item.texto.index(inicio, offsetBy: limiteDoCorpo, limitedBy: item.texto.endIndex) ?? item.texto.endIndex
                    expandidas.append(String(item.texto[inicio..<fim]))
                    inicio = fim
                }
            } else {
                expandidas.append(item.texto)
            }
        }

        var partes: [String] = []
        var atual: [String] = []
        var tamanhoAtual = 0

        for linha in expandidas {
            let custo = atual.isEmpty ? linha.count : (1 + linha.count)
            if !atual.isEmpty && tamanhoAtual + custo > limiteDoCorpo {
                partes.append(atual.joined(separator: "\n"))
                atual = [linha]
                tamanhoAtual = linha.count
            } else {
                atual.append(linha)
                tamanhoAtual += custo
            }
        }
        if !atual.isEmpty { partes.append(atual.joined(separator: "\n")) }
        return partes
    }

    private static func formatar(_ elemento: ElementoDaPagina, codigo: String) -> String {
        let rotulo = umaLinha(elemento.rotulo)
        let sufixoDesativado = elemento.desativado ? " (desativado)" : ""
        switch elemento.tipo {
        case .link(let destino):
            let host = destino.flatMap { URL(string: $0)?.host }.map(Site.normalizado)
            if let host, !host.isEmpty {
                return "[\(codigo)] link \"\(rotulo)\" → \(host)\(sufixoDesativado)"
            }
            return "[\(codigo)] link \"\(rotulo)\"\(sufixoDesativado)"
        case .botao:
            return "[\(codigo)] botão \"\(rotulo)\"\(sufixoDesativado)"
        case .campo(let tipoCampo):
            return formatarCampo(elemento, tipo: tipoCampo, codigo: codigo, rotulo: rotulo) + sufixoDesativado
        }
    }

    private static func formatarCampo(_ elemento: ElementoDaPagina, tipo: TipoDeCampo, codigo: String, rotulo: String) -> String {
        let ocultarValor = elemento.sensivel || elemento.preenchidoPorLogin
        let temValor = (elemento.valor.map { !$0.isEmpty } ?? false) || elemento.preenchidoPorLogin

        switch tipo {
        case .senha:
            return "[\(codigo)] campo de senha \"\(rotulo)\" (\(temValor ? "preenchido" : "vazio"))"
        case .texto:
            if ocultarValor {
                let nome = elemento.sensivel ? "campo sensível" : "campo"
                return "[\(codigo)] \(nome) \"\(rotulo)\" (\(temValor ? "preenchido" : "vazio"))"
            }
            if let valor = elemento.valor, !valor.isEmpty {
                return "[\(codigo)] campo \"\(rotulo)\" = \"\(valorCurto(valor))\""
            }
            return "[\(codigo)] campo \"\(rotulo)\" (vazio)"
        case .lista(let opcoes):
            var base: String
            if ocultarValor {
                base = "[\(codigo)] lista \"\(rotulo)\" (\(temValor ? "preenchido" : "vazio"))"
            } else if let valor = elemento.valor, !valor.isEmpty {
                base = "[\(codigo)] lista \"\(rotulo)\" = \"\(valorCurto(valor))\""
            } else {
                base = "[\(codigo)] lista \"\(rotulo)\" (vazio)"
            }
            if !ocultarValor && !opcoes.isEmpty {
                let lista = opcoes.prefix(10).map(umaLinha).filter { !$0.isEmpty }.joined(separator: ", ")
                if !lista.isEmpty { base += " [opções: \(lista)]" }
            }
            return base
        case .marcar(let marcado):
            return "[\(codigo)] caixa \"\(rotulo)\" (\(marcado ? "marcado" : "desmarcado"))"
        case .escolha(let marcado):
            return "[\(codigo)] opção \"\(rotulo)\" (\(marcado ? "marcado" : "desmarcado"))"
        }
    }

    private static func valorCurto(_ valor: String) -> String {
        let limpo = umaLinha(valor)
        return limpo.count > maximoDoValor ? String(limpo.prefix(maximoDoValor)) + "…" : limpo
    }

    private static func umaLinha(_ texto: String) -> String {
        texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
