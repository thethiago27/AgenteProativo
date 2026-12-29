#if os(macOS)
import Dominio
import SwiftUI

/// O Feed na janela principal: o que o assistente achou para você, por dia, com as suas reações.
struct FeedView: View {
    let painel: Painel
    @State private var filtro = FiltroDoFeed.tudo
    /// Os que você viu agora pela primeira vez: a marca de novo fica até você sair do Feed.
    @State private var recentes: Set<ItemDoFeed.ID> = []
    @Environment(\.openWindow) private var abrirJanela

    private var feed: Feed { painel.feed }

    var body: some View {
        TimelineView(.everyMinute) { tempo in
            VStack(spacing: 0) {
                if let erro = painel.erroDoArquivoDoFeed { faixa(erro, icone: "exclamationmark.triangle") }
                if painel.montandoFeed { andamento }
                Group {
                    if !feed.ligado {
                        desligado
                    } else if feed.itens.isEmpty {
                        vazio(tempo.date)
                    } else {
                        itens(tempo.date)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle("Feed")
        .toolbar {
            if feed.ligado {
                Picker("Mostrar", selection: $filtro) {
                    ForEach(FiltroDoFeed.allCases, id: \.self) { Text($0.titulo) }
                }
                .help("Escolher o que aparece")
                if !painel.montandoFeed {
                    Button("Atualizar agora", systemImage: "arrow.clockwise") { painel.atualizarFeed() }
                        .help("Atualizar agora").disabled(!painel.podeAtualizarFeed)
                }
            }
        }
    }

    // MARK: Sem Itens

    private var desligado: some View {
        ContentUnavailableView {
            Label("Feed", systemImage: "newspaper")
        } description: {
            Text("""
                O assistente procura na internet notícias, achados e promoções com a sua cara, uma vez por dia, e aprende com o que te interessa. Usa o seu \
                plano do Claude e a pesquisa do ChatGPT.
                """)
        } actions: {
            Button("Abrir Ajustes › Feed", action: abrirAjustes)
        }
    }

    private func vazio(_ agora: Date) -> some View {
        ContentUnavailableView {
            Label(painel.montandoFeed ? "Montando o seu feed" : "Ainda não há itens", systemImage: "newspaper")
        } description: {
            if let ultima = feed.ultimaVez(agora: agora) { Text(ultima) }
            if let falha = feed.falha { Text(falha) }
            if let proxima = semProxima ?? painel.proximaDoFeed(em: agora) { Text(proxima) }
        } actions: {
            if semProxima != nil { Button("Abrir Ajustes › Feed", action: abrirAjustes) }
        }
    }

    /// Por que não há próxima vez, embora o Feed esteja ligado.
    private var semProxima: String? {
        if !painel.temAssistente { return "O feed precisa do assistente, que está desligado em Ajustes › Conexões." }
        if painel.ajustesDoFeed == nil { return "O horário do feed no config.json não é válido." }
        return painel.temPesquisa ? nil : "O feed precisa da pesquisa na internet. Entre com o ChatGPT em Ajustes › Conexões."
    }

    private var andamento: some View {
        HStack {
            ProgressView().controlSize(.small)
            Text("Montando o feed agora. Pode levar alguns minutos.").font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.35))
    }

    // MARK: Itens

    @ViewBuilder private func itens(_ agora: Date) -> some View {
        let grupos = feed.grupos(filtro: filtro)
        if grupos.isEmpty {
            ContentUnavailableView("Nada em \(filtro.titulo)", systemImage: "line.3.horizontal.decrease.circle")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(grupos, id: \.dia) { grupo in
                        Text(titulo(grupo.dia, agora: agora)).font(.title3.weight(.semibold)).padding(.top, 8).accessibilityAddTraits(.isHeader)
                        ForEach(grupo.itens) { item in
                            cartao(item, agora: agora).onAppear {
                                guard item.visto == nil else { return }
                                recentes.insert(item.id)
                                painel.viu(item)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            // Cada filtro começa do alto.
            .id(filtro)
        }
    }

    /// Os textos vieram da internet: aparecem como texto simples, sem Markdown e sem links.
    private func cartao(_ item: ItemDoFeed, agora: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Label(item.tipo.titulo, systemImage: icone(item.tipo))
                if recentes.contains(item.id) { Text("Novo").foregroundStyle(.tint) }
                Spacer()
                // O dia está no título do grupo.
                Text(verbatim: "\(item.site) · \(Rotina.hora(item.chegou))")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text(verbatim: item.titulo).font(.headline)
            Text(verbatim: item.resumo).font(.callout)
            if item.tipo == .promocao { promocao(item, agora: agora) }
            Label { Text(verbatim: item.porque) } icon: { Image(systemName: "sparkles") }
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: item.temas.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            acoes(item)
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 10))
    }

    private func promocao(_ item: ItemDoFeed, agora: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let preco = item.preco { Text(verbatim: preco).font(.callout.weight(.semibold)) }
            // O preço muda: sem saber quando foi visto, ele engana.
            if let lido = item.lidoEm {
                Text("Página lida \(Rotina.quando(lido, agora: agora)). Confira antes de comprar.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func acoes(_ item: ItemDoFeed) -> some View {
        HStack(spacing: 8) {
            reacao(.interessa, "Me interessa", "hand.thumbsup", item)
            reacao(.naoInteressa, "Não me interessa", "hand.thumbsdown", item)
            Spacer()
            Button("Conversar sobre isto", systemImage: "bubble.left") { painel.conversar(sobre: item) }.disabled(!painel.conversas.pronto)
            Button("Abrir", systemImage: "safari") { painel.abrir(item) }.help(item.link)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.top, 4)
    }

    private func reacao(_ reacao: Reacao, _ titulo: String, _ icone: String, _ item: ItemDoFeed) -> some View {
        let marcada = item.reacao == reacao
        return Button { painel.reagir(reacao, em: item) } label: { Label(titulo, systemImage: marcada ? icone + ".fill" : icone) }
            .tint(marcada ? (reacao == .interessa ? .accentColor : .orange) : nil)
            .accessibilityAddTraits(marcada ? .isSelected : [])
            .help(marcada ? "Tocar de novo tira a reação" : "O feed aprende com isto")
    }

    private func icone(_ tipo: TipoDeItem) -> String {
        switch tipo {
        case .noticia: "newspaper"
        case .achado: "star"
        case .promocao: "tag"
        }
    }

    private func titulo(_ dia: Date, agora: Date) -> String {
        let calendario = Calendar.current
        if calendario.isDate(dia, inSameDayAs: agora) { return "Hoje" }
        if let ontem = calendario.date(byAdding: .day, value: -1, to: agora), calendario.isDate(dia, inSameDayAs: ontem) { return "Ontem" }
        let texto = dia.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).weekday(.wide).day().month(.wide))
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }

    private func faixa(_ texto: String, icone: String) -> some View {
        Label(texto, systemImage: icone)
            .font(.callout)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.orange.opacity(0.12))
    }

    private func abrirAjustes() {
        painel.aba = .feed
        abrirJanela(id: Janela.ajustes)
    }
}
#endif
