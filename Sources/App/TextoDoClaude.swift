#if os(macOS)
import Dominio
import SwiftUI

/// Uma resposta do Claude: negrito, código, listas e tabelas, sem depender de uma biblioteca de Markdown.
struct TextoDoClaude: View {
    let texto: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownDoChat.blocos(texto).enumerated()), id: \.offset) { _, bloco in
                switch bloco {
                case .texto(let texto):
                    Text(Self.formatado(texto))
                case .codigo(let codigo):
                    Text(codigo)
                        .font(.callout.monospaced())
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                case .tabela(let tabela):
                    TabelaDoClaude(tabela: tabela)
                case .divisoria:
                    Divider()
                }
            }
        }
        .textSelection(.enabled)
    }

    /// O Markdown de dentro da linha. Títulos viram negrito e marcadores de lista viram `•`.
    static func formatado(_ texto: String) -> AttributedString {
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false).map { linha -> String in
            if linha.hasPrefix("#"), let titulo = linha.wholeMatch(of: /#{1,6}\s+(.+)/)?.1 {
                return "**\(titulo.replacing("**", with: ""))**"
            }
            return String(linha.replacing(/^(\s*)[-*]\s+/) { "\($0.1)• " })
        }
        let opcoes = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let junto = linhas.joined(separator: "\n")
        return (try? AttributedString(markdown: junto, options: opcoes)) ?? AttributedString(junto)
    }
}

/// Tabela da resposta: cabeçalho em negrito, alinhamento por coluna e uma linha fina entre as linhas.
private struct TabelaDoClaude: View {
    let tabela: TabelaDoChat

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
            GridRow {
                ForEach(Array(tabela.cabecalho.enumerated()), id: \.offset) { coluna, celula in
                    Text(TextoDoClaude.formatado(celula))
                        .fontWeight(.semibold)
                        .gridColumnAlignment(alinhamento(da: coluna))
                }
            }
            Divider()
            ForEach(Array(tabela.linhas.enumerated()), id: \.offset) { indice, linha in
                if indice > 0 { Divider().opacity(0.5) }
                GridRow {
                    ForEach(Array(linha.enumerated()), id: \.offset) { _, celula in
                        Text(TextoDoClaude.formatado(celula))
                    }
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
    }

    private func alinhamento(da coluna: Int) -> HorizontalAlignment {
        switch tabela.alinhamentos[coluna] {
        case .esquerda: .leading
        case .centro: .center
        case .direita: .trailing
        }
    }
}
#endif
