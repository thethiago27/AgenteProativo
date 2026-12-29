#if os(macOS)
import Dominio
import SwiftUI

/// Liga e desliga o Feed, diz quando ele roda, o que usa e o que aprendeu com as reações.
struct FeedAjustesView: View {
    let painel: Painel

    private var feed: Feed { painel.feed }

    var body: some View {
        Form {
            Section {
                Toggle("Montar o feed", isOn: Binding(get: { feed.ligado }, set: { painel.ligarFeed($0) }))
                    .disabled(!painel.temAssistente || painel.erroDoArquivoDoFeed != nil)
                if painel.temAssistente {
                    if !painel.temPesquisa {
                        aviso("O feed precisa da pesquisa na internet. Entre com o ChatGPT em Conexões.", icone: "magnifyingglass")
                    }
                    if let ajustes = painel.ajustesDoFeed {
                        explicacao("""
                            \(horario(ajustes)), o assistente procura na internet notícias, achados e promoções com a sua cara e põe até \
                            \(ajustes.itensPorVez) \(ajustes.itensPorVez == 1 ? "item" : "itens") no feed, na janela principal. Cada vez usa o seu plano do Claude e a \
                            pesquisa do ChatGPT. Ele não compra, não assina e não muda nada.
                            """)
                    }
                } else {
                    explicacao("O feed precisa do assistente, que está desligado em Conexões.")
                }
                Toggle("Avisar quando chegarem itens", isOn: Binding(get: { feed.avisar }, set: { painel.avisarDoFeed($0) }))
                    .disabled(painel.erroDoArquivoDoFeed != nil)
            }

            Section("Quando") {
                TimelineView(.everyMinute) { tempo in
                    VStack(alignment: .leading, spacing: 6) { situacao(tempo.date) }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    explicacao("Atualizar agora não tira a próxima vez. O horário e a quantidade mudam em assistente.feed, no config.json.")
                    Spacer()
                    Button("Atualizar agora") { painel.atualizarFeed() }.controlSize(.small).disabled(!painel.podeAtualizarFeed)
                }
            }

            Section("O que ele aprendeu") {
                if painel.interessesDoFeed.motivos.isEmpty {
                    explicacao("Ainda não há reações suficientes para mudar os temas e os tipos do feed.")
                } else {
                    ForEach(painel.interessesDoFeed.motivos, id: \.self) { motivo in
                        Label(motivo, systemImage: "sparkles").font(.caption).textSelection(.enabled)
                    }
                }
                HStack {
                    explicacao("""
                        Sai só do que você faz no feed: Me interessa, Não me interessa, Abrir, Conversar sobre isto e o que você viu e deixou passar. Vai ao \
                        Claude só ao montar o feed, e nunca ao Gemini nem ao ChatGPT.
                        """)
                    Spacer()
                    Button("Esquecer o que aprendeu") { painel.esquecerFeed() }.controlSize(.small).disabled(painel.erroDoArquivoDoFeed != nil)
                }
            }

            if painel.erroDoArquivoDoFeed != nil || painel.erroDoHorarioDoFeed != nil {
                Section {
                    ForEach([painel.erroDoArquivoDoFeed, painel.erroDoHorarioDoFeed].compactMap(\.self), id: \.self) { erro in
                        Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerFeed() }
    }

    @ViewBuilder private func situacao(_ agora: Date) -> some View {
        if painel.montandoFeed {
            Label("Montando o feed agora", systemImage: "gearshape.2").font(.caption).foregroundStyle(.secondary)
        }
        if let ultima = feed.ultimaVez(agora: agora) { explicacao(ultima) } else if !painel.montandoFeed { explicacao("O feed ainda não foi montado.") }
        if let falha = feed.falha { aviso(falha, icone: "exclamationmark.triangle") }
        if let proxima = painel.proximaDoFeed(em: agora) { explicacao(proxima) }
        if feed.leuSuspeito {
            aviso(
                "Da última vez, um texto da internet parecia dar ordens ao assistente. Os itens dele ficaram de fora.", icone: "exclamationmark.shield"
            )
        }
        if feed.semNotificacao {
            aviso("Os itens chegaram sem notificação, porque as notificações do app estão desligadas nos Ajustes do Sistema.", icone: "bell.slash")
        }
    }

    private func horario(_ ajustes: AjustesDoFeed) -> String {
        let descricao = ajustes.horario.descricao
        return descricao.prefix(1).uppercased() + descricao.dropFirst()
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    private func aviso(_ texto: String, icone: String) -> some View {
        Label(texto, systemImage: icone).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
    }
}
#endif
