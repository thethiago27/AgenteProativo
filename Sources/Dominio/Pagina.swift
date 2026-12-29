import Foundation

/// Uma página da internet em texto, como o Claude a lê: com os títulos e os links, sem o que serve ao navegador.
public struct Pagina: Hashable, Sendable {
    public static let maximo = 30_000

    public let titulo: String?
    public let texto: String
    /// Passou do máximo, e o resto ficou de fora.
    public let cortada: Bool
    /// A capa que a página indica para quem a compartilha. Só o endereço, que o site escolhe: confira antes de baixar.
    public let imagem: URL?

    public init(titulo: String? = nil, texto: String, imagem: URL? = nil, maximo: Int = Self.maximo) {
        let limpo = texto.replacingOccurrences(of: "\r\n", with: "\n").replacing(/\n[ \t]*\n\s*\n/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let nome = titulo?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        self.titulo = nome.isEmpty ? nil : String(nome.prefix(300))
        self.texto = String(limpo.prefix(maximo))
        cortada = limpo.count > maximo
        self.imagem = imagem
    }

    /// `endereco` completa os links relativos.
    public init(html: String, endereco: URL, maximo: Int = Self.maximo) {
        var conversor = ConversorDeHTML(html, endereco: endereco, maximo: maximo)
        conversor.converter()
        self.init(titulo: conversor.titulo, texto: conversor.saida, imagem: conversor.imagem, maximo: maximo)
    }
}

/// Lê o HTML de uma passada, sem montar a árvore e sem baixar nada do que ele cita. HTML quebrado não é erro: o que não
/// der para entender vira texto.
private struct ConversorDeHTML {
    private(set) var titulo: String?
    private(set) var saida = ""

    private let bytes: [UInt8]
    private let endereco: URL
    private let maximo: Int
    private var posicao = 0
    /// Dentro de `<pre>`, os espaços são do autor.
    private var preformatado = false
    private var espacoPendente = false
    /// O link aberto: para onde vai e onde o texto dele começa em `saida`.
    private var link: (href: String, inicio: Int)?
    /// O que cada `<meta>` de capa trouxe, pelo nome dela.
    private var capas: [String: String] = [:]

    init(_ html: String, endereco: URL, maximo: Int) {
        bytes = Array(html.utf8)
        self.endereco = endereco
        self.maximo = maximo
    }

    /// O que fica dentro delas é código, desenho ou só aparece sem JavaScript.
    private static let mudas: Set<String> = ["script", "style", "noscript", "template", "svg", "iframe", "object", "canvas", "math", "select", "textarea"]
    private static let blocos: Set<String> = [
        "p", "div", "section", "article", "main", "header", "footer", "nav", "aside", "ul", "ol", "dl", "dd", "dt", "table", "tr", "form",
        "figure", "figcaption", "blockquote", "details", "summary", "hr", "address", "body",
    ]

    /// Os nomes que uma capa pode ter, do preferido ao último.
    private static let nomesDaCapa = ["og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src"]

    var imagem: URL? {
        Self.nomesDaCapa.lazy.compactMap { capas[$0] }.compactMap { URL(string: $0, relativeTo: endereco)?.absoluteURL }
            .first { ["http", "https"].contains($0.scheme?.lowercased()) }
    }

    mutating func converter() {
        // Bem mais do que cabe: daqui para a frente tudo seria cortado.
        while posicao < bytes.count, saida.utf8.count < maximo * 5 {
            guard bytes[posicao] == UInt8(ascii: "<") else {
                // Um texto sem fim é cortado antes de ser lido: o que passa disto não caberia.
                let limite = min(bytes.count, posicao + maximo * 10)
                let fim = bytes[posicao..<limite].firstIndex(of: UInt8(ascii: "<")) ?? limite
                escrever(texto(posicao..<fim))
                posicao = fim
                continue
            }
            if comeca("<!--") {
                posicao = achar("-->", de: posicao + 4).map { $0 + 3 } ?? bytes.count
            } else if posicao + 1 < bytes.count, [UInt8(ascii: "!"), UInt8(ascii: "?")].contains(bytes[posicao + 1]) {
                posicao = bytes[posicao...].firstIndex(of: UInt8(ascii: ">")).map { $0 + 1 } ?? bytes.count
            } else if let marca = lerMarca() {
                tratar(marca)
            } else {
                // Um `<` solto, como em "a < b".
                escrever("<")
                posicao += 1
            }
        }
        fecharLink()
    }

    // MARK: Marcas

    private struct Marca {
        var nome: String
        var fecha: Bool
        /// Só os que interessam.
        var atributos: [String: String] = [:]
    }

    private static let atributos: [String: Set<String>] = ["a": ["href"], "meta": ["property", "name", "content"]]

    private mutating func tratar(_ marca: Marca) {
        switch (marca.nome, marca.fecha) {
        case ("title", false):
            let fim = achar("</title", de: posicao) ?? bytes.count
            // Um desenho no meio da página também pode ter título.
            if titulo == nil { titulo = Entidades.decodificar(texto(posicao..<fim)) }
            posicao = fim
        case let (nome, false) where Self.mudas.contains(nome):
            posicao = achar("</\(nome)", de: posicao) ?? bytes.count
        case ("meta", false):
            let conteudo = marca.atributos["content"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Uma página com várias capas põe a principal primeiro.
            if !conteudo.isEmpty, let nome = (marca.atributos["property"] ?? marca.atributos["name"])?.lowercased(), Self.nomesDaCapa.contains(nome),
               capas[nome] == nil { capas[nome] = conteudo }
        case ("br", _): quebrar(1)
        case ("pre", let fecha):
            // Um `</pre>` sobrando não abre nada.
            guard fecha == preformatado else { break }
            quebrar(fecha ? 1 : 2)
            saida += "```"
            preformatado = !fecha
            quebrar(fecha ? 2 : 1)
        case ("li", false):
            quebrar(1)
            if link == nil { saida += "- " }
        case ("td", true), ("th", true): escrever(" | ")
        case ("a", let fecha):
            fecharLink()
            if !fecha, let href = marca.atributos["href"] {
                soltarEspaco()
                link = (href, saida.utf8.count)
                saida += "["
            }
        case let (nome, fecha) where nome.count == 2 && nome.first == "h" && ("1"..."6").contains(nome.last!):
            quebrar(2)
            if !fecha, link == nil { saida += String(repeating: "#", count: Int(String(nome.last!))!) + " " }
        case let (nome, _) where Self.blocos.contains(nome): quebrar(["p", "table", "blockquote"].contains(nome) ? 2 : 1)
        default: break
        }
    }

    /// Só links para outra página. O destino vai com os parênteses escapados, para não fechar o link antes da hora.
    private func destino(_ href: String) -> String? {
        let href = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !href.isEmpty, !href.hasPrefix("#"), let url = URL(string: href, relativeTo: endereco)?.absoluteURL, ["http", "https"].contains(url.scheme?.lowercased())
        else { return nil }
        return url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    private mutating func fecharLink() {
        guard let aberto = link else { return }
        link = nil
        let inicio = saida.utf8.index(saida.startIndex, offsetBy: aberto.inicio)
        // Um link só com imagem não diz nada, e um que não leva a uma página é só texto.
        if saida.utf8.count > aberto.inicio + 1, let destino = destino(aberto.href) { saida += "](\(destino))" } else { saida.remove(at: inicio) }
    }

    // MARK: Escrever

    private mutating func escrever(_ cru: String) {
        let texto = Entidades.decodificar(cru)
        if preformatado { return saida += texto }
        for letra in texto {
            if letra.isWhitespace {
                espacoPendente = true
            } else {
                soltarEspaco()
                saida.append(letra)
            }
        }
    }

    private mutating func soltarEspaco() {
        // No começo da linha ou de um link, o espaço não separa nada.
        if espacoPendente, let ultima = saida.last, ultima != "\n", !(link != nil && ultima == "[") { saida += " " }
        espacoPendente = false
    }

    /// Termina a linha com pelo menos `quantas` quebras. Dentro de um link, vira um espaço: ele precisa caber numa linha.
    private mutating func quebrar(_ quantas: Int) {
        if link != nil { return espacoPendente = true }
        espacoPendente = false
        guard !saida.isEmpty else { return }
        let ja = saida.reversed().prefix(quantas).prefix { $0 == "\n" }.count
        saida += String(repeating: "\n", count: quantas - ja)
    }

    // MARK: Ler

    private func texto(_ trecho: Range<Int>) -> String { String(decoding: bytes[trecho], as: UTF8.self) }

    private func comeca(_ marca: String) -> Bool { bytes[posicao...].starts(with: marca.utf8) }

    /// Sem diferenciar maiúsculas. `marca` vem em minúsculas.
    private func achar(_ marca: String, de inicio: Int) -> Int? {
        let procurada = Array(marca.utf8)
        var i = inicio
        while i + procurada.count <= bytes.count {
            guard let proxima = bytes[i...].firstIndex(of: procurada[0]), proxima + procurada.count <= bytes.count else { return nil }
            if zip(bytes[proxima...], procurada).allSatisfy({ Self.minuscula($0) == $1 }) { return proxima }
            i = proxima + 1
        }
        return nil
    }

    private static func minuscula(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte | 0x20 : byte }
    private static func espaco(_ byte: UInt8) -> Bool { [0x20, 0x09, 0x0A, 0x0C, 0x0D].contains(byte) }

    /// Anda até depois do `>`. Nulo, sem andar, quando não é uma marca.
    private mutating func lerMarca() -> Marca? {
        var i = posicao + 1
        let fecha = i < bytes.count && bytes[i] == UInt8(ascii: "/")
        if fecha { i += 1 }
        guard i < bytes.count, (0x61...0x7A).contains(Self.minuscula(bytes[i])) else { return nil }
        let fimDaMarca: (UInt8) -> Bool = { Self.espaco($0) || $0 == UInt8(ascii: ">") || $0 == UInt8(ascii: "/") }
        func ler(ate parar: (UInt8) -> Bool) -> Range<Int> {
            let inicio = i
            while i < bytes.count, !parar(bytes[i]) { i += 1 }
            return inicio..<i
        }
        var marca = Marca(nome: texto(ler(ate: fimDaMarca)).lowercased(), fecha: fecha)
        let interessam = Self.atributos[marca.nome] ?? []
        while i < bytes.count, bytes[i] != UInt8(ascii: ">") {
            if Self.espaco(bytes[i]) || bytes[i] == UInt8(ascii: "/") { i += 1; continue }
            let atributo = ler { fimDaMarca($0) || $0 == UInt8(ascii: "=") }
            while i < bytes.count, Self.espaco(bytes[i]) { i += 1 }
            guard i < bytes.count, bytes[i] == UInt8(ascii: "=") else { continue }
            i += 1
            while i < bytes.count, Self.espaco(bytes[i]) { i += 1 }
            guard i < bytes.count else { break }
            let valor: Range<Int>
            if bytes[i] == UInt8(ascii: "\"") || bytes[i] == UInt8(ascii: "'") {
                let aspas = bytes[i]
                i += 1
                valor = ler { $0 == aspas }
                i += 1
            } else {
                valor = ler { Self.espaco($0) || $0 == UInt8(ascii: ">") }
            }
            // Vale o primeiro, como no navegador.
            guard !interessam.isEmpty else { continue }
            let nome = texto(atributo).lowercased()
            if interessam.contains(nome), marca.atributos[nome] == nil { marca.atributos[nome] = Entidades.decodificar(texto(valor)) }
        }
        posicao = min(i + 1, bytes.count)
        return marca
    }
}

/// `&eacute;`, `&#233;` e `&#xE9;` viram "é". Uma que não esteja aqui fica como veio.
enum Entidades {
    /// As do Latin-1, na ordem dos códigos a partir de 160.
    private static let latinas = """
        nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil \
        sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute \
        Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc \
        atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide \
        oslash ugrave uacute ucirc uuml yacute thorn yuml
        """
    private static let nomes: [String: String] = {
        var nomes = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—", "hellip": "…", "bull": "•",
            "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„", "lsaquo": "‹", "rsaquo": "›",
            "euro": "€", "trade": "™", "larr": "←", "rarr": "→", "uarr": "↑", "darr": "↓", "ensp": " ", "emsp": " ", "thinsp": " ",
            "minus": "−", "le": "≤", "ge": "≥", "ne": "≠", "zwnj": "", "zwj": "\u{200D}",
        ]
        for (posicao, nome) in latinas.split(separator: " ").enumerated() { nomes[String(nome)] = String(UnicodeScalar(UInt8(160 + posicao))) }
        return nomes
    }()

    static func decodificar(_ texto: String) -> String {
        guard texto.contains("&") else { return texto }
        return texto.replacing(/&(?:#[xX]([0-9a-fA-F]{1,6})|#([0-9]{1,7})|([A-Za-z][A-Za-z0-9]{1,30}));/) { achado in
            if let nome = achado.3 { return nomes[String(nome)] ?? String(achado.0) }
            let codigo = achado.1.flatMap { UInt32($0, radix: 16) } ?? achado.2.flatMap { UInt32($0) }
            return codigo.flatMap(UnicodeScalar.init).map { $0 == "\0" ? "\u{FFFD}" : String($0) } ?? "\u{FFFD}"
        }
    }
}
