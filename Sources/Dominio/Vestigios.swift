import Foundation

/// Os trechos pessoais que o Claude viu, para reconhecer um endereço que leve um deles para fora.
///
/// Pega a cópia, com ou sem acento, espaço e pontuação. O que for resumido ou codificado passa por aqui: disso cuida o revisor.
public struct Vestigios: Sendable {
    /// Letras e números seguidos. Menos que isso aparece por acaso em qualquer endereço.
    public static let minimo = 12

    private var janelas: Set<String> = []

    public init() {}

    public mutating func guardar(_ texto: String) { janelas.formUnion(Self.janelas(de: texto)) }

    public mutating func guardar(_ outro: Vestigios) { janelas.formUnion(outro.janelas) }

    /// Os tópicos pessoais do MEMORIA.md. Fica de fora a parte de trabalho, que também está no índice.
    public mutating func guardar(_ memoria: DocumentoMarkdown) {
        for topico in memoria.todosOsTopicos where !ModeloInicial.ehSecaoDeTrabalho(topico.secao) { guardar(topico.texto) }
    }

    /// O nome do site não conta, senão um e-mail que cite `developer.apple.com` marcaria todas as páginas dele. O que vem
    /// antes do nome conta: `consulta-da-ana.exemplo.com` também leva dados.
    public func aparecem(em endereco: EnderecoDaWeb) -> Bool {
        guard !janelas.isEmpty else { return false }
        var resto = endereco.url.path() + " " + (endereco.url.query() ?? "")
        // Codificado duas vezes, ainda é o mesmo texto.
        for _ in 0..<3 { resto = resto.removingPercentEncoding ?? resto }
        let antesDoNome = endereco.host.split(separator: ".").dropLast(2).joined(separator: " ")
        return [antesDoNome, resto].contains { !janelas.isDisjoint(with: Self.janelas(de: $0)) }
    }

    /// Procura as janelas de 12 letras ou números num texto qualquer, como o que vai num campo de formulário.
    public func aparecem(emTexto texto: String) -> Bool {
        guard !janelas.isEmpty else { return false }
        return !janelas.isDisjoint(with: Self.janelas(de: texto))
    }

    private static func janelas(de texto: String) -> [String] {
        let letras = Array(
            texto.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        )
        guard letras.count >= minimo else { return [] }
        return (0...(letras.count - minimo)).map { String(letras[$0..<($0 + minimo)]) }
    }
}
