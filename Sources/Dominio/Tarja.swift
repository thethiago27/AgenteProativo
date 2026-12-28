import Foundation

/// Reconhece as senhas usadas na sessão sem guardar o texto delas.
///
/// Para cada senha, guarda só o comprimento em escalares Unicode (NFC) e um resumo de 64 bits feito com `Hasher`,
/// que o Swift sorteia a cada execução do processo.
public struct Tarja: Sendable {
    public static let marca = "••••"

    /// Comprimento em escalares NFC → resumos das senhas lembradas daquele comprimento.
    private var marcas: [Int: Set<Int>] = [:]

    public init() {}

    public var vazia: Bool { marcas.isEmpty }

    public mutating func lembrar(_ senha: Senha) {
        let escalares = senha.usar { Array($0.precomposedStringWithCanonicalMapping.unicodeScalars) }
        guard !escalares.isEmpty else { return }
        marcas[escalares.count, default: []].insert(Self.resumo(escalares[...]))
    }

    public func tarjar(_ texto: String) -> String {
        guard !marcas.isEmpty, !texto.isEmpty else { return texto }
        let escalares = Array(texto.precomposedStringWithCanonicalMapping.unicodeScalars)
        let total = escalares.count
        var faixas: [Range<Int>] = []

        for (tamanho, resumos) in marcas where tamanho <= total {
            for inicio in 0...(total - tamanho) {
                let fim = inicio + tamanho
                if resumos.contains(Self.resumo(escalares[inicio..<fim])) {
                    faixas.append(inicio..<fim)
                }
            }
        }
        guard !faixas.isEmpty else { return texto }

        faixas.sort { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
        var mescladas: [Range<Int>] = []
        for faixa in faixas {
            if let ultima = mescladas.last, faixa.lowerBound < ultima.upperBound {
                mescladas[mescladas.count - 1] = ultima.lowerBound..<max(ultima.upperBound, faixa.upperBound)
            } else {
                mescladas.append(faixa)
            }
        }

        var resultado = String()
        resultado.reserveCapacity(texto.count)
        var cursor = 0
        for faixa in mescladas {
            if cursor < faixa.lowerBound {
                resultado.unicodeScalars.append(contentsOf: escalares[cursor..<faixa.lowerBound])
            }
            resultado.append(Self.marca)
            cursor = faixa.upperBound
        }
        if cursor < total {
            resultado.unicodeScalars.append(contentsOf: escalares[cursor..<total])
        }
        return resultado
    }

    private static func resumo(_ janela: ArraySlice<UnicodeScalar>) -> Int {
        var hasher = Hasher()
        hasher.combine(janela.count)
        for escalar in janela { hasher.combine(escalar.value) }
        return hasher.finalize()
    }
}
