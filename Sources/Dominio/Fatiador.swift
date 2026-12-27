import Foundation

/// Corta um texto em pedaços pequenos sem separar o que vai junto: primeiro por título,
/// depois por parágrafo, depois por linha e só em último caso no meio de uma linha.
public enum Fatiador {
    public struct Parte: Hashable, Sendable {
        /// Título markdown sob o qual o pedaço começa, ou vazio.
        public let secao: String
        public let texto: String
    }

    public static func fatiar(_ texto: String, maximo: Int = 900) -> [Parte] {
        var partes: [Parte] = []
        for secao in secoes(texto) {
            for pedaco in quebrar(secao.corpo, maximo: maximo, em: ["\n\n", "\n", " "]) {
                // Seções curtas vizinhas viram um pedaço só, para não indexar migalhas.
                if let ultima = partes.last, ultima.texto.count + pedaco.count + 2 <= maximo {
                    partes[partes.count - 1] = Parte(secao: ultima.secao, texto: ultima.texto + "\n\n" + pedaco)
                } else {
                    partes.append(Parte(secao: secao.titulo, texto: pedaco))
                }
            }
        }
        return partes
    }

    private static func secoes(_ texto: String) -> [(titulo: String, corpo: String)] {
        var secoes: [(titulo: String, corpo: String)] = []
        var titulo = ""
        var linhas: [Substring] = []
        var emCodigo = false

        func fechar() {
            let corpo = linhas.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !corpo.isEmpty { secoes.append((titulo, corpo)) }
            linhas = []
        }

        for linha in texto.split(separator: "\n", omittingEmptySubsequences: false) {
            if linha.drop(while: \.isWhitespace).hasPrefix("```") { emCodigo.toggle() }
            let cerquilhas = linha.prefix { $0 == "#" }.count
            // "# comentário" dentro de um bloco de código não é título.
            if !emCodigo, (1...6).contains(cerquilhas), linha.dropFirst(cerquilhas).first == " " {
                fechar()
                titulo = linha.dropFirst(cerquilhas).trimmingCharacters(in: .whitespaces)
            }
            linhas.append(linha)
        }
        fechar()
        return secoes
    }

    private static func quebrar(_ texto: String, maximo: Int, em separadores: [String]) -> [String] {
        guard texto.count > maximo else { return [texto] }
        guard let separador = separadores.first else {
            var cortes: [String] = []
            var resto = Substring(texto)
            while !resto.isEmpty {
                cortes.append(String(resto.prefix(maximo)))
                resto = resto.dropFirst(maximo)
            }
            return cortes
        }

        var pedacos: [String] = []
        var atual = ""
        for parte in texto.components(separatedBy: separador) {
            for menor in quebrar(parte, maximo: maximo, em: Array(separadores.dropFirst())) {
                if atual.isEmpty {
                    atual = menor
                } else if atual.count + separador.count + menor.count <= maximo {
                    atual += separador + menor
                } else {
                    pedacos.append(atual)
                    atual = menor
                }
            }
        }
        pedacos.append(atual)
        return pedacos.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
