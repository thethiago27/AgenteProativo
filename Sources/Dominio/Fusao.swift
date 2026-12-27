import Foundation

/// Junta listas ordenadas sem comparar as notas de uma com as da outra (Reciprocal Rank Fusion).
///
/// Vale a posição, não a nota: o cosseno do modelo da Apple fica todo espremido perto de 0,8
/// e o BM25 não tem escala fixa, então somar os dois valores crus não separa nada.
public enum Fusao {
    public static func porPosicao(_ listas: [[Int64]], k: Double = 60) -> [Int64: Double] {
        var pontos: [Int64: Double] = [:]
        for lista in listas {
            for (posicao, id) in lista.enumerated() { pontos[id, default: 0] += 1 / (k + Double(posicao + 1)) }
        }
        return pontos
    }
}

/// As palavras de uma pergunta que valem procurar.
public enum Termos {
    public static func de(_ texto: String, maximo: Int = 16) -> [String] {
        let simples = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        var vistos: Set<String> = []
        var termos: [String] = []
        for palavra in simples.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let termo = String(palavra)
            guard termo.count >= 2, !vazias.contains(termo), vistos.insert(termo).inserted else { continue }
            termos.append(termo)
            if termos.count == maximo { break }
        }
        return termos
    }

    private static let vazias: Set<String> = [
        "as", "os", "um", "uma", "uns", "umas", "de", "da", "do", "das", "dos", "em", "na", "no", "nas", "nos", "ao", "aos",
        "para", "pra", "por", "com", "sem", "que", "se", "ou", "como", "mais", "menos", "muito", "sobre", "entre", "ate",
        "quando", "onde", "qual", "quais", "porque", "isso", "isto", "esse", "essa", "este", "esta", "meu", "minha", "meus",
        "minhas", "eu", "ele", "ela", "ser", "sao", "foi", "era", "tem", "ter", "ja", "nao",
        "the", "and", "for", "with", "from", "that", "this", "are", "was", "into", "your", "our", "how", "what", "when",
        "where", "which", "did", "does", "my", "of", "to", "in", "on", "is", "it", "an",
    ]
}
