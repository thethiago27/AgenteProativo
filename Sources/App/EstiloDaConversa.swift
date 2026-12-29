#if os(macOS)
import SwiftUI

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
                    sugestao("calendar", .indigo, "Como está minha agenda hoje?")
                    Divider().padding(.leading, 46)
                    sugestao("envelope", .teal, "Quais e-mails precisam de resposta?")
                    Divider().padding(.leading, 46)
                    sugestao("checklist", .orange, "Organize minhas pendências por prioridade.")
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

    private func sugestao(_ icone: String, _ cor: Color, _ texto: String) -> some View {
        Button { sugerir(texto) } label: {
            HStack(spacing: 10) {
                Image(systemName: icone).foregroundStyle(cor).frame(width: 22)
                Text(texto).multilineTextAlignment(.leading)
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
