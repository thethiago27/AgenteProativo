#if os(macOS)
import Aplicacao
import Dominio
import Infra
import SwiftUI

/// O Feed na janela principal: o que o assistente achou para você, por dia, com as suas reações.
struct FeedView: View {
    let painel: Painel
    @State private var filtro = FiltroDoFeed.tudo
    /// Os que você viu agora pela primeira vez: a marca de novo fica até você sair do Feed.
    @State private var recentes: Set<ItemDoFeed.ID> = []
    @State private var acompanhandoItem: ItemDoFeed?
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
        .sheet(item: $acompanhandoItem) { item in
            AcompanharItemDoFeedSheet(painel: painel, item: item)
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
                        Text(titulo(grupo.dia, agora: agora)).font(.title.bold()).padding(.top, 12).accessibilityAddTraits(.isHeader)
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
        let cor: Color = switch item.tipo {
        case .noticia: .indigo
        case .achado: .teal
        case .promocao: .orange
        }
        return VStack(alignment: .leading, spacing: 0) {
            if let capa = painel.capasDoFeed[item.id] { CapaDoItem(arquivo: capa) }
            conteudo(item, cor: cor, agora: agora)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary) }
    }

    private func conteudo(_ item: ItemDoFeed, cor: Color, agora: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label(item.tipo.titulo, systemImage: icone(item.tipo))
                    .fontWeight(.semibold)
                    .foregroundStyle(cor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(cor.opacity(0.1), in: Capsule())
                Text(verbatim: item.site).lineLimit(1).truncationMode(.middle)
                Spacer()
                if recentes.contains(item.id) { Text("Novo").bold().foregroundStyle(.tint) }
                Text(verbatim: Rotina.hora(item.chegou)).monospacedDigit()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text(verbatim: item.titulo)
                .font(.system(.title2, design: .serif, weight: .bold))
            Text(verbatim: item.resumoNoCartao)
                .font(.system(size: 15))
                .lineSpacing(5)
                .lineLimit(nil)
            if item.tipo == .promocao { promocao(item, agora: agora) }
            Divider()
            Label { Text(verbatim: item.porque) } icon: { Image(systemName: "sparkles") }
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: item.temas.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            acoes(item)
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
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
        ViewThatFits(in: .horizontal) {
            botoes(item)
            botoes(item).labelStyle(.iconOnly)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func botoes(_ item: ItemDoFeed) -> some View {
        HStack(spacing: 8) {
            reacao(.interessa, "Me interessa", "hand.thumbsup", item)
            reacao(.naoInteressa, "Não me interessa", "hand.thumbsdown", item)
            Spacer()
            Button("Acompanhar", systemImage: "dot.radiowaves.left.and.right") { acompanhandoItem = item }
                .disabled(!painel.temRotinas)
            Button("Conversar sobre isto", systemImage: "bubble.left") { painel.conversar(sobre: item) }.disabled(!painel.conversas.pronto)
            Button("Ver fonte", systemImage: "safari") { painel.abrir(item) }.help(item.link)
        }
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

/// A capa da matéria, lida do disco. O espaço dela já nasce reservado, para o cartão não pular quando a imagem chega.
private struct CapaDoItem: View {
    let arquivo: URL
    @State private var imagem: NSImage?

    var body: some View {
        Color.clear
            // A proporção com que os sites desenham a capa: outra cortaria o que está escrito nela.
            .aspectRatio(1200.0 / 630, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { if let imagem { Image(nsImage: imagem).resizable().scaledToFill() } }
            .background(.quaternary.opacity(0.35))
            .clipped()
            .accessibilityHidden(true)
            .task(id: arquivo) {
                let arquivo = arquivo
                let dados = await Task.detached { try? Data(contentsOf: arquivo) }.value
                imagem = dados.flatMap(NSImage.init(data:))
            }
    }
}

/// Folha de Acompanhar a partir de um Item do Feed: só fontes públicas da internet/GitHub, prévia clara antes de ativar (Req 18).
private struct AcompanharItemDoFeedSheet: View {
    let painel: Painel
    let item: ItemDoFeed
    @Environment(\.dismiss) private var fechar

    private enum Opcao: String, Hashable, Identifiable {
        case release, rss, pagina, preco, tema
        var id: String { rawValue }
    }

    @State private var opcao: Opcao
    @State private var feedURL: String
    @State private var detectandoFeed = false
    @State private var tituloTrecho = ""
    @State private var produto: String
    @State private var variante = ""
    @State private var moeda = "BRL"
    @State private var limiteReais = ""
    @State private var frequenciaCron = "0 */6 * * *"
    @State private var diasValidade = 30
    @State private var salvando = false
    @State private var erro: String?

    private let repoGitHub: Repositorio?

    init(painel: Painel, item: ItemDoFeed) {
        self.painel = painel
        self.item = item
        let repo = Self.extrairRepoGitHub(de: item.link)
        self.repoGitHub = repo
        if repo != nil {
            _opcao = State(initialValue: .release)
        } else if item.tipo == .promocao || item.preco != nil {
            _opcao = State(initialValue: .preco)
        } else {
            _opcao = State(initialValue: .pagina)
        }
        _feedURL = State(initialValue: Self.pareceFeed(item.link) ? item.link : "")
        _produto = State(initialValue: item.titulo)
    }

    private var opcoesCompatíveis: [Opcao] {
        var lista: [Opcao] = []
        if repoGitHub != nil { lista.append(.release) }
        if !feedURL.isEmpty { lista.append(.rss) }
        lista.append(.pagina)
        if item.tipo == .promocao || item.preco != nil { lista.append(.preco) }
        lista.append(.tema)
        return lista
    }

    var body: some View {
        Form {
            Section("Acompanhar a partir do Feed") {
                Text(item.titulo).font(.headline)
                Text(item.site).font(.caption).foregroundStyle(.secondary)
                Picker("O que acompanhar", selection: $opcao) {
                    ForEach(opcoesCompatíveis) { op in
                        Text(rotulo(op)).tag(op)
                    }
                }
                if detectandoFeed {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Verificando se a página oferece feed RSS/Atom…").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Detalhes") {
                switch opcao {
                case .release:
                    if let repo = repoGitHub {
                        LabeledContent("Repositório", value: repo.description)
                    }
                case .rss:
                    TextField("Endereço do feed RSS/Atom", text: $feedURL)
                case .pagina:
                    TextField("Título da seção (Trecho) na página", text: $tituloTrecho)
                case .preco:
                    TextField("Produto", text: $produto)
                    TextField("Variante (opcional)", text: $variante)
                    Picker("Moeda", selection: $moeda) {
                        Text("BRL (R$)").tag("BRL")
                        Text("USD ($)").tag("USD")
                        Text("EUR (€)").tag("EUR")
                    }
                    TextField("Avisar abaixo de (ex.: 499,90)", text: $limiteReais)
                case .tema:
                    Label(
                        "Cada verificação usa o seu plano do Claude e cria uma pesquisa sobre o tema.",
                        systemImage: "sparkles"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }

                Picker("Frequência", selection: $frequenciaCron) {
                    Text("A cada 6 horas").tag("0 */6 * * *")
                    Text("Uma vez por dia (9h)").tag("0 9 * * *")
                    Text("Uma vez por semana (seg 9h)").tag("0 9 * * 1")
                }
                Stepper("Validade: \(diasValidade) dias", value: $diasValidade, in: 1...90)
            }

            // Req 18.3: prévia clara antes de ativar (Fonte, condição, frequência, validade, destino, custo).
            Section("Prévia antes de ativar") {
                LabeledContent("Fonte", value: descricaoFonte)
                LabeledContent("Condição", value: descricaoCondicao)
                LabeledContent("Frequência", value: (try? ExpressaoCron(frequenciaCron).descricao) ?? frequenciaCron)
                LabeledContent("Validade", value: "\(diasValidade) dias (até \(dataFim.formatted(date: .abbreviated, time: .omitted)))")
                LabeledContent("Destino", value: "Conversa central e notificação do macOS")
                LabeledContent("Custo", value: opcao == .tema ? "Usa o plano do Claude a cada vez (pesquisa)" : "Zero do plano do Claude (confere em código)")
            }

            if let erro {
                Section {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Cancelar", role: .cancel) { fechar() }
                    Button(salvando ? "Verificando…" : "Ativar") { ativar() }
                        .buttonStyle(.borderedProminent)
                        .disabled(salvando)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 560)
        .task {
            guard feedURL.isEmpty, let endereco = try? EnderecoDaWeb(item.link) else { return }
            detectandoFeed = true
            defer { detectandoFeed = false }
            if let (dados, _) = try? await URLSession.shared.data(from: endereco.url),
               let html = String(data: dados, encoding: .utf8),
               let encontrado = LeitorDePaginasWeb.detectarFeed(em: html, base: endereco.url) {
                feedURL = encontrado.absoluteString
            }
        }
    }

    private var dataFim: Date {
        Date().addingTimeInterval(Double(diasValidade) * 86_400)
    }

    private var descricaoFonte: String {
        switch opcao {
        case .release: repoGitHub.map { "GitHub (\($0.description))" } ?? item.site
        case .rss: feedURL.isEmpty ? item.site : feedURL
        case .pagina, .preco: item.site
        case .tema: "Pesquisa pública sobre \(item.temas.first ?? item.titulo)"
        }
    }

    private var descricaoCondicao: String {
        switch opcao {
        case .release: "Nova versão estável publicada"
        case .rss: "Itens novos no feed RSS/Atom"
        case .pagina: tituloTrecho.isEmpty ? "Mudança no Trecho escolhido" : "Mudança no Trecho \"\(tituloTrecho)\""
        case .preco: "Preço de \(produto) abaixo de \(limiteReais.isEmpty ? "—" : limiteReais) \(moeda)"
        case .tema: "Novidades sobre \(item.temas.joined(separator: ", "))"
        }
    }

    private func rotulo(_ op: Opcao) -> String {
        switch op {
        case .release: "Última versão estável (GitHub)"
        case .rss: "Itens novos do site (RSS/Atom)"
        case .pagina: "Trecho da página"
        case .preco: "Alerta de preço"
        case .tema: "Novidades do tema (usa Claude)"
        }
    }

    private func ativar() {
        erro = nil
        guard let cron = try? ExpressaoCron(frequenciaCron) else {
            erro = "Frequência inválida."
            return
        }
        salvando = true
        Task {
            defer { salvando = false }
            switch opcao {
            case .release:
                guard let repo = repoGitHub else { erro = "Link não é um repositório do GitHub."; return }
                erro = await painel.criarAcompanhamentoDoFeed(
                    titulo: "Release \(repo.description)", alvo: .release(repo), criterio: .release, cron: cron, fim: dataFim
                )
            case .rss:
                guard (try? EnderecoDaWeb(feedURL)) != nil else { erro = "Endereço de feed inválido."; return }
                erro = await painel.criarAcompanhamentoDoFeed(
                    titulo: "Feed \(item.site)", alvo: .rss(url: feedURL), criterio: .rss, cron: cron, fim: dataFim
                )
            case .pagina:
                let trecho = tituloTrecho.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trecho.isEmpty else { erro = "Informe o título do Trecho da página."; return }
                erro = await painel.criarAcompanhamentoDoFeed(
                    titulo: "\(item.site) — \(trecho)", alvo: .pagina(url: item.link, titulo: trecho),
                    criterio: .pagina(titulo: trecho), cron: cron, fim: dataFim
                )
            case .preco:
                guard let centavos = Self.parseCentavos(limiteReais), centavos > 0 else {
                    erro = "Informe um valor numérico positivo (ex.: 499,90)."
                    return
                }
                let prod = produto.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !prod.isEmpty else { erro = "Informe o nome do produto."; return }
                let varLimpa = variante.trimmingCharacters(in: .whitespacesAndNewlines)
                erro = await painel.criarAcompanhamentoDoFeed(
                    titulo: "Preço de \(prod)",
                    alvo: .preco(url: item.link, produto: prod, variante: varLimpa.isEmpty ? nil : varLimpa, moeda: moeda, limiteEmCentavos: centavos),
                    criterio: .preco(limiteEmCentavos: centavos), cron: cron, fim: dataFim
                )
            case .tema:
                let tema = item.temas.first ?? item.titulo
                erro = await painel.criarPesquisaDoFeed(
                    titulo: "Novidades: \(tema)",
                    objetivo: "Pesquisar novidades públicas relevantes sobre \(item.temas.joined(separator: ", ")) (origem: \(item.titulo)).",
                    cron: cron, fim: dataFim
                )
            }
            if erro == nil { fechar() }
        }
    }

    private static func extrairRepoGitHub(de link: String) -> Repositorio? {
        guard let url = URL(string: link), url.host?.lowercased() == "github.com" else { return nil }
        let comps = url.pathComponents.filter { $0 != "/" }
        guard comps.count >= 2 else { return nil }
        return Repositorio("\(comps[0])/\(comps[1])")
    }

    private static func pareceFeed(_ link: String) -> Bool {
        let lower = link.lowercased()
        return lower.hasSuffix(".xml") || lower.hasSuffix(".rss") || lower.hasSuffix(".atom") || lower.contains("/feed")
    }

    private static func parseCentavos(_ bruto: String) -> Int? {
        let limpo = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "R$", with: "")
            .replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        if limpo.contains(",") {
            let norm = limpo.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
            return Double(norm).map { Int(($0 * 100).rounded()) }
        }
        return Double(limpo).map { Int(($0 * 100).rounded()) }
    }
}
#endif
