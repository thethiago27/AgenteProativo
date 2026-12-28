#if os(macOS)
import SwiftUI

/// Uma resposta do Claude: negrito, código e listas, sem depender de uma biblioteca de Markdown.
struct TextoDoClaude: View {
    let texto: String
    /// Um e-mail ou uma página mal-intencionada poderia fazer a resposta trazer um link que leva dados no endereço.
    let comLinks: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.partes(texto).enumerated()), id: \.offset) { _, parte in
                if parte.codigo {
                    Text(parte.texto)
                        .font(.callout.monospaced())
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                } else {
                    Text(formatado(parte.texto))
                }
            }
        }
        .textSelection(.enabled)
    }

    private struct Parte {
        var codigo: Bool
        var texto: String
    }

    /// Separa os blocos entre crases. Um bloco ainda sem fim, no meio da resposta, já aparece como código.
    private static func partes(_ texto: String) -> [Parte] {
        var partes: [Parte] = []
        var (linhas, codigo): ([Substring], Bool) = ([], false)
        func fechar() {
            let junto = linhas.joined(separator: "\n")
            if junto.contains(where: { !$0.isWhitespace }) {
                partes.append(Parte(codigo: codigo, texto: codigo ? junto : junto.trimmingCharacters(in: .newlines)))
            }
            linhas = []
        }
        for linha in texto.split(separator: "\n", omittingEmptySubsequences: false) {
            if linha.drop(while: { $0 == " " }).hasPrefix("```") {
                fechar()
                codigo.toggle()
            } else {
                linhas.append(linha)
            }
        }
        fechar()
        return partes
    }

    private func formatado(_ texto: String) -> AttributedString {
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false).map { linha -> String in
            if linha.hasPrefix("#"), let titulo = linha.wholeMatch(of: /#{1,6}\s+(.+)/)?.1 {
                return "**\(titulo.replacing("**", with: ""))**"
            }
            return String(linha.replacing(/^(\s*)[-*]\s+/) { "\($0.1)• " })
        }
        let opcoes = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let junto = linhas.joined(separator: "\n")
        var formatado = (try? AttributedString(markdown: junto, options: opcoes)) ?? AttributedString(junto)
        if !comLinks { formatado.link = nil }
        return formatado
    }
}
#endif
