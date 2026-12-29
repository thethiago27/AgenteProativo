#if os(macOS)
import SwiftUI

struct SugestaoDaConversa: Identifiable {
    let icone: String
    let cor: Color
    let texto: String

    var id: String { texto }

    static let todas: [SugestaoDaConversa] = [
        SugestaoDaConversa(icone: "calendar", cor: .indigo, texto: "Como está minha agenda hoje?"),
        SugestaoDaConversa(icone: "envelope", cor: .teal, texto: "Quais e-mails precisam de resposta?"),
        SugestaoDaConversa(icone: "checklist", cor: .orange, texto: "Organize minhas pendências por prioridade."),
    ]
}

struct MarcaDaConversa: View {
    var tamanho: CGFloat = 26

    var body: some View {
        Image(systemName: "waveform")
            .font(.system(size: tamanho * 0.55, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: tamanho, height: tamanho)
            .background(LinearGradient(colors: [.indigo, .blue], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: .rect(cornerRadius: tamanho * 0.34))
            .accessibilityHidden(true)
    }
}

struct InicioDaConversa: View {
    let sugerir: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                MarcaDaConversa(tamanho: 48)
                Text("Como posso ajudar?")
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .multilineTextAlignment(.center)
                VStack(spacing: 0) {
                    ForEach(Array(SugestaoDaConversa.todas.enumerated()), id: \.element.id) { indice, item in
                        if indice > 0 { Divider().padding(.leading, 46) }
                        sugestao(item)
                    }
                }
                .background(.background, in: .rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary) }
                Text("O que você escrever e o que o Claude consultar vão para a Anthropic. Usa o seu plano.")
                    .font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 420)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }

    private func sugestao(_ item: SugestaoDaConversa) -> some View {
        Button { sugerir(item.texto) } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icone).foregroundStyle(item.cor).frame(width: 22)
                Text(item.texto).multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Inserir no rascunho")
    }
}

/// Fileira compacta das Sugestões, exibida acima do campo quando o Destino é Novo assunto e o campo está vazio.
struct SugestoesCompactas: View {
    let sugerir: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SugestaoDaConversa.todas) { item in
                    Button { sugerir(item.texto) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: item.icone).foregroundStyle(item.cor)
                            Text(item.texto).lineLimit(1)
                        }
                        .font(.callout)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.background, in: Capsule())
                        .overlay { Capsule().strokeBorder(.quaternary) }
                    }
                    .buttonStyle(.plain)
                    .help("Inserir no rascunho")
                }
            }
        }
    }
}

struct BalaoDaConversa: View {
    let texto: String
    let quando: Date

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(verbatim: texto)
                .font(.system(size: 15))
                .lineSpacing(4)
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.indigo.opacity(0.13), in: UnevenRoundedRectangle(
                    topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18
                ))
            Text(quando, style: .time).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }
}
#endif
