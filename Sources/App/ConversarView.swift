#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

struct ConversarView: View {
    let painel: Painel
    @Bindable var conversas: Conversas
    @State private var apagando: Chat?
    @State private var naoVistasNaTela: [Mensagem.ID: Chat.ID] = [:]
    @Environment(\.openWindow) private var abrirJanela
    @Environment(\.controlActiveState) private var estadoDaJanela
    @FocusState private var digitando: Bool

    var body: some View {
        NavigationSplitView {
            List(selection: naTela) {
                Label("Feed", systemImage: "newspaper").badge(painel.feed.novos).tag(NaTela.feed)
                Label("Espaço", systemImage: "globe.americas").badge(painel.mundo.novidades.count).tag(NaTela.espaco)
                Label("Conversa", systemImage: "bubble.left.and.bubble.right").badge(conversas.naoVistos).tag(NaTela.conversa)
                Label("Quadro", systemImage: "rectangle.grid.2x2").tag(NaTela.quadro)
            }
            .safeAreaInset(edge: .bottom) {
                Button { abrirJanela(id: Janela.ajustes) } label: { Label("Ajustes", systemImage: "gearshape") }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 220)
            .toolbar {
                Button("Novo assunto", systemImage: "square.and.pencil", action: novoAssunto)
                    .help("Novo assunto")
                    .keyboardShortcut("n")
            }
        } detail: {
            switch conversas.tela {
            case .feed: FeedView(painel: painel)
            case .espaco: EspacoView(painel: painel, conversas: conversas)
            case .conversa: conversa
            case .quadro: QuadroView(painel: painel, conversas: conversas)
            }
        }
        .frame(minWidth: 640, minHeight: 440)
        .confirmationDialog("Apagar este assunto?", isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } }, presenting: apagando) { chat in
            Button("Apagar", role: .destructive) { conversas.apagar(chat.id) }
        } message: { chat in
            Text("\"\(chat.titulo)\" some deste Mac. As tarefas já criadas continuam.")
        }
        .onAppear {
            conversas.janela(aberta: true)
            digitando = true
            marcarVisiveisSeNaFrente()
        }
        .onDisappear { conversas.janela(aberta: false) }
        .onChange(of: estadoDaJanela) { marcarVisiveisSeNaFrente() }
        // Depois de a conversa entrar no lugar do Feed: antes disso o campo não existe para receber o cursor.
        .onChange(of: conversas.pedidosDeCampo) { Task { digitando = true } }
        .onOpenURL { url in
            conversas.abrir(url)
            NSApplication.shared.virParaFrente()
        }
    }

    private enum NaTela: Hashable { case feed, espaco, conversa, quadro }

    private var naTela: Binding<NaTela?> {
        Binding {
            switch conversas.tela {
            case .feed: .feed
            case .espaco: .espaco
            case .conversa: .conversa
            case .quadro: .quadro
            }
        } set: { escolha in
            switch escolha {
            case .feed: conversas.abrirFeed()
            case .espaco: conversas.abrirEspaco()
            case .quadro: conversas.abrirQuadro()
            case .conversa, nil: conversas.abrirConversa()
            }
        }
    }

    private var conversa: some View {
        VStack(spacing: 0) {
            mensagens
            campo
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("Conversa")
    }

    private func novoAssunto() {
        conversas.novoAssunto()
        digitando = true
    }

    private func inserirSugestao(_ texto: String) {
        if !conversas.rascunho.isEmpty { conversas.rascunho += "\n" }
        conversas.rascunho += texto
        digitando = true
    }

    private func marcarVisiveisSeNaFrente() {
        guard conversas.tela == .conversa, estadoDaJanela == .key, !naoVistasNaTela.isEmpty else { return }
        var porChat: [Chat.ID: Set<Mensagem.ID>] = [:]
        for (msgID, chatID) in naoVistasNaTela {
            porChat[chatID, default: []].insert(msgID)
        }
        naoVistasNaTela = [:]
        for (chatID, ids) in porChat {
            conversas.viu(ids, em: chatID)
        }
    }

    private struct ItemNaLista: Identifiable {
        let id: String
        let item: LinhaDoTempo.Item
    }

    private var itensDaLinha: [ItemNaLista] {
        let lista = conversas.linha.itens
        return lista.indices.map { indice in
            let item = lista[indice]
            let id: String = switch item {
            case .anteriores:
                "anteriores"
            case .dia(let data):
                "dia-\(data.timeIntervalSince1970)"
            case .cabecalho(let chatID):
                if indice + 1 < lista.count, case .mensagem(_, let msgID) = lista[indice + 1] {
                    "cab-\(chatID.uuidString)-\(msgID.uuidString)"
                } else {
                    "cab-\(chatID.uuidString)-\(indice)"
                }
            case .mensagem(_, let msgID):
                msgID.uuidString
            }
            return ItemNaLista(id: id, item: item)
        }
    }

    @ViewBuilder private var mensagens: some View {
        if conversas.temMensagens {
            ScrollViewReader { leitor in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(itensDaLinha) { entrada in
                            switch entrada.item {
                            case .anteriores(let faltam):
                                HStack {
                                    Spacer()
                                    Button("Mostrar anteriores (\(faltam))") { conversas.mostrarAnteriores() }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    Spacer()
                                }
                                .padding(.vertical, 4)

                            case .dia(let data):
                                SeparadorDeDia(dia: data)

                            case .cabecalho(let chatID):
                                if let chat = conversas.chat(chatID) {
                                    CabecalhoDoAssunto(
                                        chat: chat,
                                        chamada: painel.chamada(de: chat.id),
                                        respondendo: conversas.retrato.respondendo == chat.id,
                                        responder: {
                                            conversas.responder(chat.id, rolar: false)
                                            digitando = true
                                        },
                                        avaliar: { util in painel.avaliarChamada(chat.id, util: util) },
                                        verNaTrilha: {
                                            let data = chat.mensagens.last?.quando ?? chat.criado
                                            let dia = LinhaDaTrilha.dia(de: data, fuso: .autoupdatingCurrent)
                                            painel.abrirNaTrilha(dia: dia, fio: .assunto(chat.id))
                                            abrirJanela(id: Janela.trilha)
                                        },
                                        apagar: { apagando = chat }
                                    )
                                }

                            case .mensagem(let chatID, let msgID):
                                if let chat = conversas.chat(chatID), let mensagem = chat.mensagens.first(where: { $0.id == msgID }) {
                                    MensagemView(painel: painel, conversas: conversas, chat: chat, mensagem: mensagem)
                                        .onAppear {
                                            if mensagem.naoVista == true {
                                                naoVistasNaTela[mensagem.id] = chat.id
                                                marcarVisiveisSeNaFrente()
                                            }
                                        }
                                        .onDisappear {
                                            naoVistasNaTela.removeValue(forKey: mensagem.id)
                                        }
                                }
                            }
                        }

                        ForEach(painel.pedidos.filter { $0.conversa != nil }) { pedido in
                            PedidoNaConversaView(
                                pedido: pedido,
                                responder: { painel.responder(pedido, $0) },
                                mostrarChrome: { if let id = pedido.conversa { painel.mostrarChrome(em: id) } }
                            )
                        }

                        if conversas.respondendo {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(atividade).font(.callout).foregroundStyle(.secondary)
                            }
                        }

                        Color.clear.frame(height: 1).id("fim-da-conversa")
                    }
                    .padding(22)
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: conversas.ancora, initial: true) { _, ancora in
                    rolarAteAncora(ancora, com: leitor)
                }
                .onChange(of: conversas.linha) { _, _ in
                    rolarAteAncora(conversas.ancora, com: leitor)
                }
                .onChange(of: conversas.retrato.respondendo) { _, respondendo in
                    if respondendo != nil {
                        Task { @MainActor in leitor.scrollTo("fim-da-conversa", anchor: .bottom) }
                    }
                }
            }
        } else {
            InicioDaConversa(sugerir: inserirSugestao)
                .frame(maxHeight: .infinity)
        }
    }

    private func rolarAteAncora(_ ancora: Mensagem.ID?, com leitor: ScrollViewProxy) {
        guard let ancora else { return }
        guard conversas.linha.itens.contains(where: {
            if case .mensagem(_, let id) = $0 { return id == ancora }
            return false
        }) else { return }
        Task { @MainActor in
            leitor.scrollTo(ancora.uuidString, anchor: .top)
            conversas.limparAncora()
        }
    }

    private var atividade: String {
        switch conversas.retrato.atividade {
        case .pensando: "Pensando"
        case .escrevendo: "Escrevendo"
        case .procurando: "Procurando na memória"
        case .lendoPessoal: "Lendo e-mail e agenda"
        case .vendoAgente: "Vendo o que o agente fez"
        case .propondo: "Montando a tarefa"
        case .agendando: "Criando a rotina"
        case .pendencias: "Consultando pendências"
        case .investigando: "Consultando a memória do app"
        case .simulando: "Simulando antes de fazer"
        case .noMac(let texto): texto
        case .naWeb(let site): site.map { "Abrindo \($0)" } ?? "Pesquisando na internet"
        case .esperandoVoce: "Esperando você aprovar"
        }
    }

    private var campo: some View {
        TimelineView(.everyMinute) { tempo in
            let assuntoDestino = conversas.assuntoDoDestino(em: tempo.date)
            VStack(alignment: .leading, spacing: 8) {
                if let preparo = painel.preparo {
                    HStack { ProgressView().controlSize(.small); Text(preparo).font(.callout).foregroundStyle(.secondary) }
                } else if let erro = conversas.retrato.erro ?? (conversas.pronto ? nil : painel.erro) {
                    Label(erro, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                }

                if conversas.temMensagens, assuntoDestino == nil, conversas.rascunho.isEmpty {
                    SugestoesCompactas(sugerir: inserirSugestao)
                }

                barraDoDestino(assuntoDestino)

                HStack(alignment: .bottom) {
                    TextField("Escreva uma mensagem", text: $conversas.rascunho, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .padding(.vertical, 7)
                        .lineLimit(1...8)
                        .focused($digitando)
                        .onSubmit { conversas.enviar() }
                    if conversas.respondendo {
                        Button("Parar", systemImage: "stop.fill") { conversas.parar() }
                            .keyboardShortcut(.cancelAction)
                            .help("Parar resposta")
                    } else {
                        Button("Enviar", systemImage: "arrow.up") { conversas.enviar() }
                            .disabled(!conversas.podeEnviar)
                            .help("Enter envia, Option+Enter pula linha")
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(conversas.respondendo ? .red : .indigo)
                .padding(.leading, 16)
                .padding(.trailing, 9)
                .padding(.vertical, 9)
                .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 22))
                .overlay {
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(digitando ? Color.indigo.opacity(0.55) : Color.secondary.opacity(0.22))
                }
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 18)
            .frame(maxWidth: 780)
        }
    }

    private func barraDoDestino(_ assuntoDestino: Chat?) -> some View {
        HStack(spacing: 6) {
            if let assuntoDestino {
                Image(systemName: assuntoDestino.origem.icone).foregroundStyle(.secondary)
                Text("Continuando: \(assuntoDestino.titulo)")
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Image(systemName: "square.and.pencil").foregroundStyle(.secondary)
                Text("Novo assunto")
            }
            if conversas.destino != .automatico {
                Button {
                    conversas.limparDestino()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Voltar ao destino automático")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
    }
}

private extension OrigemDoAssunto {
    var icone: String {
        switch self {
        case .pessoa: "bubble.left"
        case .chamada: "lightbulb"
        case .rotina: "clock.arrow.circlepath"
        case .item: "newspaper"
        }
    }
}

private struct SeparadorDeDia: View {
    let dia: Date

    var body: some View {
        TimelineView(.everyMinute) { tempo in
            HStack(spacing: 12) {
                VStack { Divider() }
                Text(rotulo(em: tempo.date))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                VStack { Divider() }
            }
            .padding(.vertical, 6)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private func rotulo(em agora: Date) -> String {
        let calendario = Calendar.current
        if calendario.isDate(dia, inSameDayAs: agora) { return "Hoje" }
        if let ontem = calendario.date(byAdding: .day, value: -1, to: agora), calendario.isDate(dia, inSameDayAs: ontem) { return "Ontem" }
        var formato = Date.FormatStyle(locale: Locale(identifier: "pt_BR")).weekday(.wide).day().month(.wide)
        if calendario.component(.year, from: dia) != calendario.component(.year, from: agora) { formato = formato.year() }
        let texto = dia.formatted(formato)
        return texto.prefix(1).uppercased() + texto.dropFirst()
    }
}

private struct CabecalhoDoAssunto: View {
    let chat: Chat
    let chamada: Chamada?
    let respondendo: Bool
    let responder: () -> Void
    let avaliar: (Bool) -> Void
    let verNaTrilha: () -> Void
    let apagar: () -> Void

    private var dataInicial: Date { chat.primeira?.quando ?? chat.criado }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(chat.origem.rotulo, systemImage: chat.origem.icone)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("·").foregroundStyle(.tertiary)
                Text(chat.titulo)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("·").foregroundStyle(.tertiary)
                Text(dataInicial.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if let chamada {
                    Button {
                        avaliar(true)
                    } label: {
                        Label("Útil", systemImage: chamada.avaliacao == true ? "hand.thumbsup.fill" : "hand.thumbsup")
                    }
                    .buttonStyle(.bordered)
                    .tint(chamada.avaliacao == true ? .accentColor : nil)
                    .controlSize(.small)

                    Button {
                        avaliar(false)
                    } label: {
                        Label("Não ajudou", systemImage: chamada.avaliacao == false ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    }
                    .buttonStyle(.bordered)
                    .tint(chamada.avaliacao == false ? .orange : nil)
                    .controlSize(.small)
                }
                Button("Responder", systemImage: "arrowshape.turn.up.left", action: responder)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Menu {
                    Button("Ver na Trilha", systemImage: "point.topleft.down.to.point.bottomright.curvepath", action: verNaTrilha)
                    Divider()
                    Button("Apagar assunto…", role: .destructive, action: apagar).disabled(respondendo)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Ações do assunto")
            }

            if chat.suspeito {
                Label(
                    "Um texto da internet parecia dar ordens ao Claude, que foi avisado para não seguir.",
                    systemImage: "exclamationmark.shield"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 10))
        .contextMenu {
            Button("Ver na Trilha", systemImage: "point.topleft.down.to.point.bottomright.curvepath", action: verNaTrilha)
            Divider()
            Button("Apagar assunto…", role: .destructive, action: apagar).disabled(respondendo)
        }
    }
}

private struct MensagemView: View {
    let painel: Painel
    let conversas: Conversas
    let chat: Chat
    let mensagem: Mensagem

    var body: some View {
        if mensagem.autor == .voce {
            BalaoDaConversa(texto: mensagem.texto, quando: mensagem.quando)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    MarcaDaConversa()
                    Text("Claude").font(.headline)
                    Text(mensagem.quando, style: .time).font(.caption).foregroundStyle(.secondary)
                }
                if !mensagem.texto.isEmpty { TextoDoClaude(texto: mensagem.texto) }
                ForEach(mensagem.propostas) { proposta in
                    PropostaView(painel: painel, conversas: conversas, chatID: chat.id, proposta: proposta)
                }
                ForEach(mensagem.rotinas ?? []) { cartao in
                    RotinaNaConversaView(
                        cartao: cartao, chatID: chat.id, conversas: conversas,
                        limites: painel.limitesDasRotinas,
                        existe: painel.rotinas.contains { $0.id == cartao.id }
                    )
                }
                ForEach(mensagem.planos ?? []) { cartao in
                    PlanoNaConversaView(cartao: cartao, chatID: chat.id, conversas: conversas)
                }
                ForEach(mensagem.delegacoes ?? []) { cartao in
                    DelegacaoNaConversaView(cartao: cartao, chatID: chat.id, conversas: conversas)
                }
                ForEach(mensagem.cartoesDeHipotese ?? []) { cartao in
                    CartaoDeHipoteseView(cartao: cartao, chatID: chat.id, conversas: conversas)
                }
                if let relatorio = mensagem.relatorio {
                    RelatorioDeEspecialistaView(
                        relatorio: relatorio,
                        resolucoes: mensagem.resolucoesDeDivergencia ?? [:],
                        resolver: { afirmacaoId, escolha in
                            conversas.resolverDivergencia(afirmacaoId, escolha: escolha, naMensagem: mensagem.id, em: chat.id)
                        }
                    )
                }
                if !mensagem.fontes.isEmpty { FontesCitadas(fontes: mensagem.fontes) }
                if let aviso = mensagem.aviso {
                    Label(aviso, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                ForEach(mensagem.anotacoes ?? []) { anotacao in
                    AnotacaoView(anotacao: anotacao) { conversas.desfazer(anotacao, em: chat.id) }
                }
                ForEach(mensagem.pendencias ?? []) { mudanca in
                    MudancaNaPendenciaView(mudanca: mudanca) { conversas.desfazer(mudanca, em: chat.id) }
                }
                ForEach(mensagem.hipoteses ?? []) { nota in
                    NotaDeHipoteseView(nota: nota) { conversas.desfazer(nota, em: chat.id) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// O que ele quer fazer no Mac e precisa do seu sim, ou o pedido de controle do Chrome.
private struct PedidoNaConversaView: View {
    let pedido: Pedido
    let responder: (Resposta) -> Void
    let mostrarChrome: () -> Void

    var body: some View {
        switch pedido.tipo {
        case .permissao:
            VStack(alignment: .leading, spacing: 8) {
                Label("Posso fazer isto?", systemImage: "hand.raised").font(.callout.weight(.medium))
                Text(pedido.acao).font(.callout.monospaced()).textSelection(.enabled)
                Text(pedido.motivo).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Permitir") { responder(.aprovado) }.buttonStyle(.borderedProminent)
                    Button("Recusar") { responder(.recusado) }
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))

        case .controle(let site):
            VStack(alignment: .leading, spacing: 8) {
                Label("O Chrome é seu agora", systemImage: "globe").font(.callout.weight(.medium))
                Text(site).font(.callout.monospaced()).textSelection(.enabled)
                Text(pedido.motivo).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Devolver") { responder(.aprovado) }.buttonStyle(.borderedProminent)
                    Button("Desistir") { responder(.recusado) }
                    Spacer()
                    Button("Mostrar o Chrome", action: mostrarChrome)
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.blue.opacity(0.12), in: .rect(cornerRadius: 8))
        }
    }
}

/// O que ele anotou na memória com o que você contou. Desfazer volta o tópico ao que era.
private struct AnotacaoView: View {
    let anotacao: Perfil.Anotacao
    let desfazer: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "person.text.rectangle").foregroundStyle(.secondary)
            Text("Anotei: \(anotacao.texto) (\(anotacao.secao.lowercased()))")
                .strikethrough(anotacao.desfeita)
                .foregroundStyle(.secondary)
            if anotacao.desfeita {
                Text("· Desfeito").foregroundStyle(.tertiary)
            } else {
                Text("·").foregroundStyle(.secondary)
                Button("Desfazer", action: desfazer).buttonStyle(.link)
            }
        }
        .font(.caption)
        .help(anotacao.antes.map { "Antes: \($0)" } ?? "Tópico novo na memória")
    }
}

/// Nota inline de uma pendência aberta ou alterada na conversa, com Desfazer.
private struct MudancaNaPendenciaView: View {
    let mudanca: MudancaNaPendencia
    let desfazer: () -> Void

    private var frase: String {
        if mudanca.antes == nil {
            return "Anotei a pendência: \(mudanca.depois.titulo)"
        }
        switch mudanca.depois.situacao {
        case .feita: return "Marquei como feita: \(mudanca.depois.titulo)"
        case .descartada: return "Descartei a pendência: \(mudanca.depois.titulo)"
        case .aberta where mudanca.depois.esperarAte != nil:
            let data = mudanca.depois.esperarAte!.formatted(date: .numeric, time: .omitted)
            return "Adiei a pendência até \(data): \(mudanca.depois.titulo)"
        default: return "Atualizei a pendência: \(mudanca.depois.titulo)"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checklist").foregroundStyle(.secondary)
            Text(frase)
                .strikethrough(mudanca.desfeita)
                .foregroundStyle(.secondary)
            if mudanca.desfeita {
                Text("· Desfeito").foregroundStyle(.tertiary)
            } else {
                Text("·").foregroundStyle(.secondary)
                Button("Desfazer", action: desfazer).buttonStyle(.link)
            }
        }
        .font(.caption)
    }
}

/// A hipótese que ele anotou nesta resposta, com Desfazer enquanto ela ainda está como nasceu.
private struct NotaDeHipoteseView: View {
    let nota: NotaDeHipotese
    let desfazer: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lightbulb").foregroundStyle(.secondary)
            Text("Anotei a hipótese \(nota.hipotese.codigo): \(nota.hipotese.texto)")
                .strikethrough(nota.desfeita)
                .foregroundStyle(.secondary)
            if nota.desfeita {
                Text("· Desfeito").foregroundStyle(.tertiary)
            } else if nota.naoDeuParaDesfazer == true {
                Text("· Não deu para desfazer: ela mudou").foregroundStyle(.tertiary)
            } else {
                Text("·").foregroundStyle(.secondary)
                Button("Desfazer", action: desfazer).buttonStyle(.link)
            }
        }
        .font(.caption)
        .help(nota.hipotese.comoConfirmar.isEmpty ? "" : "Como confirmar: \(nota.hipotese.comoConfirmar)")
    }
}

/// O que ele achou sobre uma hipótese aberta. Só você diz se ela se confirmou.
private struct CartaoDeHipoteseView: View {
    let cartao: CartaoDeHipotese
    let chatID: Chat.ID
    let conversas: Conversas

    private var desfecho: String {
        switch cartao.situacao {
        case .aguardando: ""
        case .confirmada: "Confirmada"
        case .refutada: "Refutada"
        case .mantida: "Continua aberta"
        case .jaConcluida: cartao.situacaoEncontrada.map { "Já estava \($0.rotulo.lowercased())" } ?? "Ela não existe mais"
        }
    }

    var body: some View {
        if cartao.situacao == .aguardando {
            VStack(alignment: .leading, spacing: 8) {
                Label("A hipótese H\(cartao.numero) se confirmou?", systemImage: "lightbulb").font(.callout.weight(.medium))
                Text(cartao.texto).font(.callout).textSelection(.enabled)
                Text(cartao.contagemPorFonte).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Confirmar") { conversas.confirmar(cartao, em: chatID) }.buttonStyle(.borderedProminent)
                    Button("Refutar") { conversas.refutar(cartao, em: chatID) }
                    Button("Manter aberta") { conversas.manterAberta(cartao, em: chatID) }
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        } else {
            HStack(spacing: 4) {
                Image(systemName: "lightbulb").foregroundStyle(.secondary)
                Text("Hipótese H\(cartao.numero): \(cartao.texto)").foregroundStyle(.secondary)
                Text("· \(desfecho)").foregroundStyle(.tertiary)
            }
            .font(.caption)
            .help(cartao.contagemPorFonte)
        }
    }
}

/// Se você pediu, a rotina já foi criada e dá para desfazer. Se a ideia foi dele, nada acontece até você confirmar.
private struct RotinaNaConversaView: View {
    let cartao: CartaoDeRotina
    let chatID: Chat.ID
    let conversas: Conversas
    let limites: LimitesDasRotinas
    /// Um lembrete some depois de avisar, e você pode tê-lo apagado na aba Rotinas.
    let existe: Bool

    @State private var editando = false
    @State private var tituloEditado = ""
    @State private var objetivoEditado = ""
    @State private var cronEditado = ""
    @State private var temFimEditado = false
    @State private var fimEditado = Date().addingTimeInterval(30 * 86_400)
    @State private var erroDeEdicao: String?

    private var horario: String { cartao.rotina.horario(agora: .now) }
    private var tipo: Rotina.Tipo { cartao.rotina.tipo }

    private var validadeTexto: String? {
        guard let expira = cartao.rotina.expira(limites) else { return nil }
        return "Vale até " + expira.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).day().month(.wide).year())
    }

    var body: some View {
        switch cartao.situacao {
        case .aguardando:
            VStack(alignment: .leading, spacing: 8) {
                Label(tipo == .pesquisa ? "Crio esta pesquisa?" : "Crio este \(tipo.rawValue)?", systemImage: tipo.icone)
                    .font(.callout.weight(.medium))

                if cartao.deConteudoDeFora == true {
                    Label("Sugestão nascida em sessão com conteúdo de fora (e-mail, agenda ou texto suspeito). Só cria se você confirmar.", systemImage: "exclamationmark.shield")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if let justificativa = cartao.justificativa {
                    let fonte = cartao.fonteDaSugestao.map { " · Fonte: \($0)" } ?? ""
                    Text("Por quê: \(justificativa)\(fonte)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if editando {
                    VStack(alignment: .leading, spacing: 6) {
                        TextField("Título", text: $tituloEditado).textFieldStyle(.roundedBorder)
                        TextField("Texto / objetivo", text: $objetivoEditado, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...6)
                        TextField("Horário (cron de 5 campos)", text: $cronEditado)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout.monospaced())
                        Toggle("Definir data de fim", isOn: $temFimEditado).font(.caption)
                        if temFimEditado {
                            DatePicker("Data de fim", selection: $fimEditado, in: Date.now..., displayedComponents: .date)
                                .font(.caption)
                        }
                        if let erroDeEdicao {
                            Label(erroDeEdicao, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        HStack {
                            Button("Salvar edição") {
                                let fimFinal = temFimEditado ? Calendar.current.dateInterval(of: .day, for: fimEditado)?.end : nil
                                Task {
                                    let erro = await conversas.editarCartaoDeRotina(
                                        cartao, em: chatID,
                                        titulo: tituloEditado, objetivo: objetivoEditado,
                                        cron: cronEditado, fim: fimFinal
                                    )
                                    erroDeEdicao = erro
                                    if erro == nil { editando = false }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            Button("Cancelar") {
                                erroDeEdicao = nil
                                editando = false
                            }
                        }
                        .controlSize(.small)
                    }
                } else {
                    Text(cartao.rotina.titulo).font(.callout.weight(.semibold)).textSelection(.enabled)
                    if !cartao.rotina.objetivo.isEmpty { Text(cartao.rotina.objetivo).font(.callout).textSelection(.enabled) }
                    Text([horario.prefix(1).uppercased() + horario.dropFirst(), validadeTexto].compactMap(\.self).joined(separator: " · "))
                        .font(.callout).foregroundStyle(.secondary)
                }

                if tipo == .acompanhamento {
                    Text(cartao.pedeAnalise == true ? "Custo: confere em código; usa o Claude só quando houver mudança." : "Custo: zero do plano do Claude (confere em código neste Mac).")
                        .font(.caption).foregroundStyle(.secondary)
                    if let bloqueios = cartao.bloqueios, !bloqueios.isEmpty {
                        Label("Bloqueios atuais (\(bloqueios.count)): \(bloqueios.joined(separator: ", "))", systemImage: "exclamationmark.octagon")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    if let pendentes = cartao.pendentes, !pendentes.isEmpty {
                        Label("Pendentes: \(pendentes.joined(separator: ", "))", systemImage: "clock")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if tipo.usaOClaude {
                    Text("Custo: usa o seu plano do Claude a cada execução.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Custo: zero do plano do Claude (só notifica neste Mac).").font(.caption).foregroundStyle(.secondary)
                }

                if let motivo = cartao.motivo { Text(motivo).font(.caption).foregroundStyle(.secondary) }
                if !editando {
                    HStack {
                        Button("Criar \(tipo.rawValue)") { conversas.confirmar(cartao, em: chatID) }.buttonStyle(.borderedProminent)
                        Button("Editar") {
                            tituloEditado = cartao.rotina.titulo
                            objetivoEditado = cartao.rotina.objetivo
                            cronEditado = cartao.rotina.cron.texto
                            temFimEditado = cartao.rotina.fim != nil
                            fimEditado = cartao.rotina.fim ?? Date().addingTimeInterval(30 * 86_400)
                            erroDeEdicao = nil
                            editando = true
                        }
                        Button("Descartar") { conversas.descartar(cartao, em: chatID) }
                    }
                    .controlSize(.small)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
        case .criada, .descartada, .desfeita:
            HStack(spacing: 4) {
                Image(systemName: tipo.icone).foregroundStyle(.secondary)
                Text("\(cartao.situacao == .descartada ? tipo.rawValue.capitalized : "Criei"): \(cartao.rotina.titulo), \(horario)")
                    .strikethrough(cartao.situacao != .criada)
                    .foregroundStyle(.secondary)
                if cartao.situacao != .criada {
                    Text(cartao.situacao == .desfeita ? "· Desfeito" : "· Descartado").foregroundStyle(.tertiary)
                } else if existe {
                    Text("·").foregroundStyle(.secondary)
                    Button("Desfazer") { conversas.desfazer(cartao, em: chatID) }.buttonStyle(.link)
                }
            }
            .font(.caption)
            .help(cartao.rotina.objetivo)
        }
    }
}

/// Cartão de plano esperando confirmação explícita (Req 19.2).
private struct PlanoNaConversaView: View {
    let cartao: CartaoDePlano
    let chatID: Chat.ID
    let conversas: Conversas

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Plano: \(cartao.plano.objetivo)", systemImage: "list.bullet.clipboard")
                .font(.callout.weight(.semibold))
            ForEach(Array(cartao.plano.etapas.enumerated()), id: \.element.id) { idx, etapa in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(idx + 1). \(etapa.resultadoEsperado) (\(etapa.repositorio.description))")
                        .font(.caption.weight(.medium))
                    let criterios = etapa.criterios.map(\.rawValue).joined(separator: ", ")
                    let deps = etapa.dependeDe.isEmpty ? "" : " · depende de \(etapa.dependeDe.count) etapa(s)"
                    Text("Critérios: \(criterios) · até \(etapa.orcamentoDeTentativas) tentativa(s)\(deps)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            switch cartao.situacao {
            case .aguardando:
                Text("Nada começou ainda. Ao confirmar, o Condutor inicia as etapas prontas abrindo PRs em rascunho.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Confirmar plano") { conversas.confirmarPlano(cartao, em: chatID) }
                        .buttonStyle(.borderedProminent)
                    Button("Descartar") { conversas.descartarPlano(cartao, em: chatID) }
                }
                .controlSize(.small)
            case .criado:
                Label("Plano confirmado e em andamento (acompanhe no Quadro › Objetivos).", systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            case .descartado:
                Text("Plano descartado.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.indigo.opacity(0.08), in: .rect(cornerRadius: 8))
    }
}

/// Cartão de delegação para um especialista com escopo explícito e custo de 2 sessões (Req 25.3).
private struct DelegacaoNaConversaView: View {
    let cartao: CartaoDeDelegacao
    let chatID: Chat.ID
    let conversas: Conversas

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Delegar para Especialista: \(cartao.especialista)", systemImage: "person.2.badge.gearshape")
                .font(.callout.weight(.semibold))
            Text(cartao.pergunta).font(.callout).textSelection(.enabled)
            Text("Ferramentas (somente leitura): " + cartao.ferramentas.map(\.rotulo).joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary)
            if !cartao.projetos.isEmpty {
                Text("Projetos no escopo: " + cartao.projetos.map(\.description).joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !cartao.projetosExcluidos.isEmpty {
                Label("Projetos fora do escopo (ficam de fora de tudo): " + cartao.projetosExcluidos.map(\.description).joined(separator: ", "), systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.orange)
            }
            Text("Custo: \(cartao.custoEmSessoes) sessões do Claude (Pesquisador + Conferente, somente leitura).")
                .font(.caption).foregroundStyle(.secondary)
            if let motivo = cartao.motivoDeReconfirmacao {
                Label(motivo, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            switch cartao.situacao {
            case .aguardando:
                HStack {
                    Button("Confirmar delegação") { conversas.confirmarDelegacao(cartao, em: chatID) }
                        .buttonStyle(.borderedProminent)
                    Button("Descartar") { conversas.descartarDelegacao(cartao, em: chatID) }
                }
                .controlSize(.small)
            case .iniciada:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Executando Pesquisador e Conferente…").font(.caption).foregroundStyle(.secondary)
                }
            case .concluida:
                HStack {
                    Label("Delegação concluída.", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
                    if let assunto = cartao.relatorioAssuntoId {
                        Button("Abrir relatório") { conversas.responder(assunto) }.buttonStyle(.link).font(.caption)
                    }
                }
            case .descartada:
                Text("Delegação descartada.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.teal.opacity(0.08), in: .rect(cornerRadius: 8))
    }
}

/// Divergências de um Relatório de especialista com botão Resolver inline (Req 25.12, 25.13).
private struct RelatorioDeEspecialistaView: View {
    let relatorio: Relatorio
    let resolucoes: [UUID: String]
    let resolver: (UUID, String) -> Void

    @State private var resolvendo: Divergencia?
    @State private var notaPersonalizada = ""

    var body: some View {
        if relatorio.naoConferido == true {
            Label("O Conferente não respondeu no formato esperado: nada foi conferido.", systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
        }
        if !relatorio.divergencias.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Divergências apontadas pelo Conferente (\(relatorio.divergencias.count))", systemImage: "exclamationmark.bubble")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                ForEach(relatorio.divergencias, id: \.afirmacao) { div in
                    let afirmacao = relatorio.parecer.afirmacoes.first { $0.id == div.afirmacao }
                    VStack(alignment: .leading, spacing: 4) {
                        if let afirmacao {
                            Text("Afirmação: \(afirmacao.texto)")
                                .font(.caption.weight(.medium))
                        }
                        Text("Ressalva: \(div.motivo)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let escolha = resolucoes[div.afirmacao] {
                            Label("Resolvido: \(escolha)", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                        } else if resolvendo?.afirmacao == div.afirmacao {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Button("Manter Pesquisador") {
                                        resolver(div.afirmacao, "Manter parecer do Pesquisador")
                                        resolvendo = nil
                                    }
                                    Button("Aceitar Conferente") {
                                        resolver(div.afirmacao, "Aceitar ressalva do Conferente")
                                        resolvendo = nil
                                    }
                                }
                                .controlSize(.small)
                                HStack {
                                    TextField("Ou escreva sua decisão…", text: $notaPersonalizada)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.caption)
                                    Button("Salvar") {
                                        resolver(div.afirmacao, notaPersonalizada)
                                        notaPersonalizada = ""
                                        resolvendo = nil
                                    }
                                    .disabled(notaPersonalizada.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    .controlSize(.small)
                                }
                            }
                        } else {
                            Button("Resolver") {
                                resolvendo = div
                                notaPersonalizada = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.orange.opacity(0.08), in: .rect(cornerRadius: 6))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 8))
        }
    }
}

private struct FontesCitadas: View {
    let fontes: [Fonte]

    var body: some View {
        DisclosureGroup(fontes.count == 1 ? "1 fonte" : "\(fontes.count) fontes") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(fontes) { fonte in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("[\(fonte.numero)] \(fonte.titulo)").lineLimit(1)
                        Text("\(fonte.tipo.rawValue) · \(fonte.data.formatted(date: .numeric, time: .omitted)) · \(fonte.origem)")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .font(.caption)
    }
}

/// Nada acontece até você clicar em "Criar tarefa", e o que vale é o texto que está no cartão.
private struct PropostaView: View {
    let painel: Painel
    let conversas: Conversas
    let chatID: Chat.ID
    let proposta: Proposta
    @State private var titulo: String
    @State private var instrucoes: String

    init(painel: Painel, conversas: Conversas, chatID: Chat.ID, proposta: Proposta) {
        self.painel = painel
        self.conversas = conversas
        self.chatID = chatID
        self.proposta = proposta
        titulo = proposta.titulo
        instrucoes = proposta.instrucoes
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Tarefa em \(proposta.repositorio.description)", systemImage: "hammer").font(.caption).foregroundStyle(.secondary)
            switch proposta.situacao {
            case .aguardando: rascunho
            case .criada:
                Text(proposta.titulo).font(.callout.weight(.medium))
                andamento.font(.callout)
            case .descartada:
                Text(proposta.titulo).font(.callout).strikethrough().foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var rascunho: some View {
        TextField("Título", text: $titulo).textFieldStyle(.roundedBorder)
        TextField("O que o agente deve fazer", text: $instrucoes, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(3...14)
        Text("O título vira o nome do pull request, que qualquer pessoa vê se o repositório for público.")
            .font(.caption)
            .foregroundStyle(.secondary)
        HStack {
            Button("Criar tarefa") { conversas.confirmar(proposta, em: chatID, titulo: titulo, instrucoes: instrucoes) }.buttonStyle(.borderedProminent)
            Button("Descartar") { conversas.descartar(proposta, em: chatID) }
        }
        .controlSize(.small)
    }

    /// O que o agente diz da tarefa agora, não o que se sabia ao criá-la.
    @ViewBuilder private var andamento: some View {
        let estado = painel.estado
        let id = proposta.evento.id
        if estado.emAndamento?.id == id {
            Label("O agente está trabalhando nela", systemImage: "gearshape.2")
        } else if estado.fila.contains(where: { $0.id == id }) {
            Label("Na fila" + (painel.espera.map { ": \($0)" } ?? ""), systemImage: "clock")
        } else if let registro = estado.historico.first(where: { $0.evento.id == id }) {
            HStack {
                switch registro.situacao {
                case .publicado: Label("Pronta", systemImage: "checkmark.circle").foregroundStyle(.green)
                case .falhou: Label("Não deu certo", systemImage: "xmark.circle").foregroundStyle(.red)
                case .desfeito: Label("Desfeita", systemImage: "arrow.uturn.backward.circle")
                case .semMudanca, .avisado, .ignorado: Label("Terminou sem mudar nada", systemImage: "magnifyingglass.circle")
                }
                if let pr = registro.pullRequest, let url = URL(string: pr.url) { Link("PR #\(pr.numero)", destination: url) }
            }
            Text(registro.detalhe).font(.caption).foregroundStyle(.secondary).lineLimit(8).textSelection(.enabled)
        } else {
            Label("Tarefa criada", systemImage: "checkmark")
        }
    }
}
#endif
