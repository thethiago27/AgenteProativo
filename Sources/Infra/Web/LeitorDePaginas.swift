import Aplicacao
import Dominio
import Foundation

/// Lê Trechos de página, preços e feeds RSS/Atom usando `LeitorHTTP` e `Pagina`, com as travas de `EnderecoDaWeb` e sem cookies/login (Req 17.5, 17.6, 17.12, 17.20).
public struct LeitorDePaginasWeb: Sendable {
    /// Bem mais do que o navegador do assistente lê: aqui nada vai para um modelo, e um corte pareceria uma mudança na página.
    public static let maximoDeTexto = 1_000_000

    private let leitorHTTP: LeitorHTTP

    public init(leitorHTTP: LeitorHTTP = LeitorHTTP(maximoDeTexto: Self.maximoDeTexto)) {
        self.leitorHTTP = leitorHTTP
    }

    public func lerPagina(url: String, titulo: String) async throws -> ResultadoDaFonte {
        let destino = try validarEndereco(url)
        let (pagina, _) = try await lerComTravas(destino)
        let lidas = pagina.cortada ? nil : Self.extrairTrecho(de: pagina.texto, titulo: titulo)
        guard let hashes = lidas else {
            return ResultadoDaFonte(
                leitura: Acompanhamento.Leitura(
                    conta: "publico",
                    facetas: [.principal: .incompleta(motivo: pagina.cortada ? Self.grandeDemais : "trecho ausente")],
                    campos: .pagina(FatosDaPagina(url: url, titulo: titulo, hashesDasLinhas: []))
                ),
                pedidos: 1, respostas304: 0
            )
        }
        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: "publico",
                facetas: [.principal: .completa],
                campos: .pagina(FatosDaPagina(url: url, titulo: titulo, hashesDasLinhas: hashes))
            ),
            pedidos: 1, respostas304: 0
        )
    }

    public func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> ResultadoDaFonte {
        let destino = try validarEndereco(url)
        let (pagina, _) = try await lerComTravas(destino)
        // O nome no título da página não diz onde o preço está: só vale quando o texto não cita o produto.
        let textos = [pagina.texto, [pagina.titulo, pagina.texto].compactMap(\.self).joined(separator: "\n")]
        let achado = textos.lazy.compactMap { Self.extrairPreco(de: $0, produto: produto, variante: variante, moeda: moeda) }.first
        guard let centavos = achado else {
            let motivo = pagina.cortada ? Self.grandeDemais : "não achei o preço de \(produto) em \(moeda) perto do nome do produto"
            return ResultadoDaFonte(
                leitura: Acompanhamento.Leitura(
                    conta: "publico",
                    facetas: [.principal: .incompleta(motivo: motivo)],
                    campos: .preco(FatosDePreco(produto: produto, variante: variante, moeda: moeda, centavos: 0))
                ),
                pedidos: 1, respostas304: 0
            )
        }
        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: "publico",
                facetas: [.principal: .completa],
                campos: .preco(FatosDePreco(produto: produto, variante: variante, moeda: moeda, centavos: centavos))
            ),
            pedidos: 1, respostas304: 0
        )
    }

    public func lerRSS(url: String) async throws -> ResultadoDaFonte {
        let destino = try validarEndereco(url)
        let (pagina, _) = try await lerComTravas(destino)
        let lidos = pagina.cortada ? nil : Self.extrairFeed(de: pagina.texto)
        guard let itens = lidos else {
            return ResultadoDaFonte(
                leitura: Acompanhamento.Leitura(
                    conta: "publico",
                    facetas: [.principal: .incompleta(motivo: pagina.cortada ? Self.grandeDemais : "feed RSS/Atom inválido")],
                    campos: .rss(FatosDeRSS(itens: []))
                ),
                pedidos: 1, respostas304: 0
            )
        }
        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: "publico",
                facetas: [.principal: .completa],
                campos: .rss(FatosDeRSS(itens: itens))
            ),
            pedidos: 1, respostas304: 0
        )
    }

    private static let grandeDemais = "a página é grande demais para conferir inteira"

    private func validarEndereco(_ urlTexto: String) throws -> URL {
        do {
            return try EnderecoDaWeb(urlTexto).url
        } catch {
            throw ErroDeFonteDeAcompanhamento.semAcesso(error.description)
        }
    }

    private func lerComTravas(_ url: URL) async throws -> (pagina: Pagina, endereco: URL) {
        do {
            return try await leitorHTTP.ler(url) { proximo in
                try EnderecoDaWeb(proximo.absoluteString).url
            }
        } catch let erro as EnderecoDaWeb.Recusa {
            throw ErroDeFonteDeAcompanhamento.semAcesso(erro.description)
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch let erro as FalhaNaWeb where erro.semInternet {
            throw ErroDeFonteDeAcompanhamento.semInternet("Sem conexão com a internet.")
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("\(error)")
        }
    }

    // MARK: Extratores puros

    /// Extrai as linhas do Trecho que vai do título escolhido até o próximo título de mesmo nível ou maior, retornando os hashes em ordem (Req 17.5, 17.6).
    public static func extrairTrecho(de markdown: String, titulo: String) -> [String]? {
        let alvo = normalizar(titulo)
        guard !alvo.isEmpty else { return nil }
        let linhas = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var nivelEncontrado: Int?
        var coletadas: [String] = []

        for linha in linhas {
            let aparada = linha.trimmingCharacters(in: .whitespaces)
            let nivel = nivelDeTitulo(aparada)
            if let nivelAlvo = nivelEncontrado {
                if let nivel, nivel <= nivelAlvo { break }
                if !aparada.isEmpty { coletadas.append(Impressao.hash(aparada)) }
            } else if let nivel {
                let textoTitulo = String(aparada.dropFirst(nivel)).trimmingCharacters(in: .whitespaces)
                if normalizar(textoTitulo) == alvo {
                    nivelEncontrado = nivel
                }
            }
        }
        return nivelEncontrado == nil ? nil : coletadas
    }

    /// O preço em centavos que vem depois da primeira menção ao produto e, com ela, da variante. Pula frete, parcelas e o preço
    /// antigo. Nulo se não houver um por perto: um preço de outro produto daria um aviso falso (Req 17.12).
    public static func extrairPreco(de texto: String, produto: String, variante: String?, moeda: String) -> Int? {
        let texto = normalizar(texto)
        // Só a palavra inteira: "M4" não é o "M40".
        func achar(_ nome: String, depoisDe inicio: String.Index) -> Range<String.Index>? {
            let nome = normalizar(nome)
            guard !nome.isEmpty else { return nil }
            let palavra = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: nome) + #"(?![\p{L}\p{N}])"#
            return texto.range(of: palavra, options: .regularExpression, range: inicio..<texto.endIndex)
        }
        guard var nome = achar(produto, depoisDe: texto.startIndex) else { return nil }
        if let variante, !variante.allSatisfy(\.isWhitespace) {
            // A variante pode estar no próprio nome do produto.
            guard let achada = achar(variante, depoisDe: nome.lowerBound) else { return nil }
            if achada.upperBound > nome.upperBound { nome = achada }
        }

        let codigo = moeda.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let simbolo = switch codigo {
        case "BRL": #"R\$|BRL"#
        case "USD": #"US\$|USD|\$"#
        case "EUR": "€|EUR"
        default: NSRegularExpression.escapedPattern(for: codigo)
        }
        let padrao = #"(?<![A-Za-z])(?:\#(simbolo))\s*([0-9]{1,3}(?:[.,][0-9]{3})+(?:[.,][0-9]{2})?|[0-9]+(?:[.,][0-9]{2})?)(?![0-9]|[.,][0-9])"#
        guard !codigo.isEmpty, let regex = try? NSRegularExpression(pattern: padrao, options: .caseInsensitive) else { return nil }
        for match in regex.matches(in: texto, range: NSRange(nome.upperBound..., in: texto)) {
            guard let tudo = Range(match.range, in: texto), let numero = Range(match.range(at: 1), in: texto) else { continue }
            guard texto.distance(from: nome.upperBound, to: tudo.lowerBound) <= Self.distanciaDoPreco else { return nil }
            if ehOutroValor(antes: texto[nome.upperBound..<tudo.lowerBound], depois: texto[tudo.upperBound...].prefix(30)) { continue }
            return converterCentavos(String(texto[numero]))
        }
        return nil
    }

    /// Até quantas letras depois do nome o preço ainda é dele.
    private static let distanciaDoPreco = 600

    /// Parcela, frete, desconto ou o "de" de um "de X por Y".
    private static func ehOutroValor(antes: Substring, depois: Substring) -> Bool {
        let antes = String(antes.suffix(40)), depois = String(depois)
        let outros = #"(?:\d+\s*x(?:\s+de)?|\bfrete(?: de)?|\bacima de|\beconomize|\bdesconto(?: de)?|\bcupom(?: de)?|\bera|\bantes|\bwas|\blist price)\s*:?\s*$"#
        if antes.range(of: outros, options: .regularExpression) != nil { return true }
        return antes.range(of: #"\b(?:de|from)\s*:?\s*$"#, options: .regularExpression) != nil
            && depois.range(of: #"^\W*(?:por|to)\b"#, options: .regularExpression) != nil
    }

    /// Extrai IDs estáveis (`guid` ou `link` em RSS; `id` ou `link href` em Atom) (Req 17.3, 17.4).
    public static func extrairFeed(de xml: String) -> [String]? {
        let lower = xml.lowercased()
        let ehRSS = lower.contains("<rss") || lower.contains("<channel")
        let ehAtom = lower.contains("<feed") && lower.contains("<entry")
        guard ehRSS || ehAtom else { return nil }

        let blocoTag = ehAtom ? "entry" : "item"
        let padraoBloco = #"(?is)<\s*\#(blocoTag)\b[^>]*>([\s\S]*?)<\s*/\s*\#(blocoTag)\s*>"#
        guard let regexBloco = try? NSRegularExpression(pattern: padraoBloco) else { return nil }
        let matches = regexBloco.matches(in: xml, range: NSRange(xml.startIndex..., in: xml))
        var itens: [String] = []
        for m in matches {
            guard let range = Range(m.range(at: 1), in: xml) else { continue }
            let corpo = String(xml[range])
            if ehAtom {
                if let id = extrairTag("id", em: corpo) ?? extrairAtributoLink(em: corpo) {
                    itens.append(id)
                }
            } else {
                if let id = extrairTag("guid", em: corpo) ?? extrairTag("link", em: corpo) {
                    itens.append(id)
                }
            }
        }
        return itens
    }

    /// Detecta `<link rel="alternate" type="application/rss+xml|atom+xml" href="...">` em HTML (Req 18.2).
    public static func detectarFeed(em html: String, base: URL) -> URL? {
        let padrao = #"(?is)<link\b[^>]*rel\s*=\s*["']alternate["'][^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: padrao) else { return nil }
        for m in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(m.range, in: html) else { continue }
            let tag = String(html[range])
            let lower = tag.lowercased()
            guard lower.contains("application/rss+xml") || lower.contains("application/atom+xml") else { continue }
            if let href = extrairAtributo("href", em: tag),
               let url = URL(string: href, relativeTo: base)?.absoluteURL,
               ["http", "https"].contains(url.scheme?.lowercased()) {
                return url
            }
        }
        return nil
    }

    private static func nivelDeTitulo(_ linha: String) -> Int? {
        let cerquilhas = linha.prefix { $0 == "#" }.count
        guard (1...6).contains(cerquilhas), linha.dropFirst(cerquilhas).first == " " else { return nil }
        return cerquilhas
    }

    private static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    /// O separador com só dois dígitos depois é o dos centavos. Os outros separam milhares, em qualquer moeda.
    private static func converterCentavos(_ bruto: String) -> Int? {
        let digitos = bruto.filter(\.isNumber)
        guard (1...14).contains(digitos.count), let valor = Int(digitos) else { return nil }
        let temCentavos = bruto.dropLast(2).last.map { ".,".contains($0) } ?? false
        return temCentavos ? valor : valor * 100
    }

    private static func extrairTag(_ nome: String, em xml: String) -> String? {
        let padrao = #"(?is)<\s*\#(nome)\b[^>]*>([\s\S]*?)<\s*/\s*\#(nome)\s*>"#
        guard let regex = try? NSRegularExpression(pattern: padrao),
              let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let range = Range(match.range(at: 1), in: xml)
        else { return nil }
        var texto = String(xml[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        if texto.hasPrefix("<![CDATA[") && texto.hasSuffix("]]>") {
            texto = String(texto.dropFirst(9).dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return texto.isEmpty ? nil : texto
    }

    private static func extrairAtributoLink(em xml: String) -> String? {
        let padrao = #"(?is)<\s*link\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: padrao),
              let match = regex.firstMatch(in: xml, range: NSRange(xml.startIndex..., in: xml)),
              let range = Range(match.range, in: xml)
        else { return nil }
        return extrairAtributo("href", em: String(xml[range]))
    }

    private static func extrairAtributo(_ nome: String, em tag: String) -> String? {
        let padrao = #"(?i)\#(nome)\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: padrao),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let range = Range(match.range(at: 1), in: tag)
        else { return nil }
        let valor = String(tag[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        return valor.isEmpty ? nil : valor
    }
}
