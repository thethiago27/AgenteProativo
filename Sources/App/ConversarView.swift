#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

struct ConversarView: View {
    let painel: Painel
    @Bindable var conversas: Conversas
    @State private var apagando: Chat?
    @Environment(\.openWindow) private var abrirJanela
    @FocusState private var digitando: Bool

    var body: some View {
        NavigationSplitView {
            List(selection: naTela) {
                Label("Feed", systemImage: "newspaper").badge(painel.feed.novos).tag(NaTela.feed)
                Section("Conversas") {
                    ForEach(conversas.retrato.chats) { chat in
                        HStack(spacing: 10) {
                            Image(systemName: chat.rotina == nil ? "bubble.left" : "clock.arrow.circlepath")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chat.titulo).fontWeight(.medium).lineLimit(1)
                                if conversas.retrato.respondendo == chat.id {
                                    Text("Respondendo…").font(.caption)
                                } else {
                                    Text(chat.atualizado, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.vertical, 5)
                        .contextMenu {
                            Button("Apagar…", role: .destructive) { apagando = chat }.disabled(conversas.retrato.respondendo == chat.id)
                        }
                        .tag(NaTela.conversa(chat.id))
                    }
                }
            }
            .onDeleteCommand { apagando = conversas.respondendoAqui || conversas.noFeed ? nil : conversas.chat }
            .safeAreaInset(edge: .bottom) {
                Button { abrirJanela(id: Janela.ajustes) } label: { Label("Ajustes", systemImage: "gearshape") }
                    .buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 238)
            .toolbar {
                Button("Nova conversa", systemImage: "square.and.pencil", action: comecar).help("Nova conversa").keyboardShortcut("n")
            }
        } detail: {
            if conversas.noFeed { FeedView(painel: painel) } else { conversa }
        }
        .frame(minWidth: 640, minHeight: 440)
        .confirmationDialog("Apagar esta conversa?", isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } }, presenting: apagando) { chat in
            Button("Apagar", role: .destructive) { conversas.apagar(chat.id) }
        } message: { chat in
            Text("\"\(chat.titulo)\" some deste Mac. As tarefas já criadas continuam.")
        }
        .onAppear {
            conversas.janela(aberta: true)
            digitando = true
        }
        .onDisappear { conversas.janela(aberta: false) }
        // Depois de a conversa entrar no lugar do Feed: antes disso o campo não existe para receber o cursor.
        .onChange(of: conversas.pedidosDeCampo) { Task { digitando = true } }
        .onOpenURL { url in
            conversas.abrir(url)
            NSApplication.shared.virParaFrente()
        }
    }

    private enum NaTela: Hashable { case feed, conversa(Chat.ID) }

    /// O que está escolhido na barra lateral. Nada é uma conversa que ainda não começou.
    private var naTela: Binding<NaTela?> {
        Binding {
            conversas.noFeed ? .feed : conversas.escolhida.map(NaTela.conversa)
        } set: { escolha in
            switch escolha {
            case .feed: conversas.abrirFeed()
            case .conversa(let id): conversas.escolhida = id
            case nil: conversas.escolhida = nil
            }
        }
    }

    private var conversa: some View {
        VStack(spacing: 0) {
            if let chat = conversas.chat, let chamada = painel.chamada(de: chat.id) {
                faixaDaChamada(chamada)
            }
            if conversas.chat?.leuSuspeito == true {
                faixa("Um texto da internet parecia dar ordens ao Claude, que foi avisado para não seguir.", icone: "exclamationmark.shield")
            }
            mensagens
            campo
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(conversas.chat?.titulo ?? "Nova conversa")
    }

    private func comecar() {
        conversas.escolhida = nil
        digitando = true
    }

    private func faixa(_ texto: String, icone: String) -> some View {
        HStack {
            Label(texto, systemImage: icone).font(.callout)
            Spacer()
            Button("Nova conversa", action: comecar).controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.12))
    }

    private func faixaDaChamada(_ chamada: Chamada) -> some View {
        HStack(spacing: 8) {
            Label("\((chamada.momento ?? .livre).rotulo) — isto ajudou?", systemImage: "lightbulb").font(.callout)
            Spacer()
            Button {
                painel.avaliarChamada(chamada.conversa, util: true)
            } label: {
                Label("Útil", systemImage: chamada.avaliacao == true ? "hand.thumbsup.fill" : "hand.thumbsup")
            }
            .buttonStyle(.bordered)
            .tint(chamada.avaliacao == true ? .accentColor : nil)
            Button {
                painel.avaliarChamada(chamada.conversa, util: false)
            } label: {
                Label("Não ajudou", systemImage: chamada.avaliacao == false ? "hand.thumbsdown.fill" : "hand.thumbsdown")
            }
            .buttonStyle(.bordered)
            .tint(chamada.avaliacao == false ? .orange : nil)
        }
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.35))
    }

    @ViewBuilder private var mensagens: some View {
        if let chat = conversas.chat {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 26) {
                    ForEach(chat.mensagens) { mensagem in
                        MensagemView(painel: painel, conversas: conversas, chat: chat, mensagem: mensagem)
                    }
                    ForEach(painel.pedidos.filter { $0.conversa == chat.id }) { pedido in
                        PedidoNaConversaView(
                            pedido: pedido,
                            responder: { painel.responder(pedido, $0) },
                            mostrarChrome: { painel.mostrarChrome(em: chat.id) }
                        )
                    }
                    if conversas.respondendoAqui {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(atividade).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(22)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            // Cada conversa começa do fim, e não de onde a outra estava.
            .id(chat.id)
        } else {
            InicioDaConversa { sugestao in
                if !conversas.rascunho.isEmpty { conversas.rascunho += "\n" }
                conversas.rascunho += sugestao
                digitando = true
            }
            .frame(maxHeight: .infinity)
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
        case .noMac(let texto): texto
        case .naWeb(let site): site.map { "Abrindo \($0)" } ?? "Pesquisando na internet"
        case .esperandoVoce: "Esperando você aprovar"
        }
    }

    private var campo: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let preparo = painel.preparo {
                HStack { ProgressView().controlSize(.small); Text(preparo).font(.callout).foregroundStyle(.secondary) }
            } else if let erro = conversas.retrato.erro ?? (conversas.pronto ? nil : painel.erro) {
                Label(erro, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange).textSelection(.enabled)
            }
            HStack(alignment: .bottom) {
                TextField("Escreva uma mensagem", text: $conversas.rascunho, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .padding(.vertical, 7)
                    .lineLimit(1...8)
                    .focused($digitando)
                    .onSubmit { conversas.enviar() }
                if conversas.respondendoAqui {
                    Button("Parar", systemImage: "stop.fill") { conversas.parar() }
                        .keyboardShortcut(.cancelAction)
                        .help("Parar resposta")
                } else {
                    Button("Enviar", systemImage: "arrow.up") { conversas.enviar() }
                        .disabled(!conversas.podeEnviar)
                        .help(conversas.respondendo ? "Outra conversa está recebendo uma resposta" : "Enter envia, Option+Enter pula linha")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(conversas.respondendoAqui ? .red : .indigo)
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
                    PropostaView(painel: painel, conversas: conversas, proposta: proposta)
                }
                ForEach(mensagem.rotinas ?? []) { cartao in
                    RotinaNaConversaView(cartao: cartao, conversas: conversas, existe: painel.rotinas.contains { $0.id == cartao.id })
                }
                if !mensagem.fontes.isEmpty { FontesCitadas(fontes: mensagem.fontes) }
                if let aviso = mensagem.aviso {
                    Label(aviso, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                ForEach(mensagem.anotacoes ?? []) { anotacao in
                    AnotacaoView(anotacao: anotacao) { conversas.desfazer(anotacao) }
                }
                ForEach(mensagem.pendencias ?? []) { mudanca in
                    MudancaNaPendenciaView(mudanca: mudanca) { conversas.desfazer(mudanca) }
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

/// Se você pediu, a rotina já foi criada e dá para desfazer. Se a ideia foi dele, nada acontece até você confirmar.
private struct RotinaNaConversaView: View {
    let cartao: CartaoDeRotina
    let conversas: Conversas
    /// Um lembrete some depois de avisar, e você pode tê-lo apagado na aba Rotinas.
    let existe: Bool

    private var horario: String { cartao.rotina.horario(agora: .now) }
    private var tipo: Rotina.Tipo { cartao.rotina.tipo }

    var body: some View {
        switch cartao.situacao {
        case .aguardando:
            VStack(alignment: .leading, spacing: 8) {
                Label(tipo == .pesquisa ? "Crio esta pesquisa?" : "Crio este \(tipo.rawValue)?", systemImage: tipo.icone).font(.callout.weight(.medium))
                Text(cartao.rotina.titulo).textSelection(.enabled)
                if !cartao.rotina.objetivo.isEmpty { Text(cartao.rotina.objetivo).font(.callout).textSelection(.enabled) }
                Text(horario.prefix(1).uppercased() + horario.dropFirst()).font(.callout).foregroundStyle(.secondary)
                if tipo.usaOClaude { Text("Usa o seu plano do Claude a cada vez.").font(.caption).foregroundStyle(.secondary) }
                if let motivo = cartao.motivo { Text(motivo).font(.caption).foregroundStyle(.secondary) }
                HStack {
                    Button("Criar \(tipo.rawValue)") { conversas.confirmar(cartao) }.buttonStyle(.borderedProminent)
                    Button("Descartar") { conversas.descartar(cartao) }
                }
                .controlSize(.small)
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
                    Button("Desfazer") { conversas.desfazer(cartao) }.buttonStyle(.link)
                }
            }
            .font(.caption)
            .help(cartao.rotina.objetivo)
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
    let proposta: Proposta
    @State private var titulo: String
    @State private var instrucoes: String

    init(painel: Painel, conversas: Conversas, proposta: Proposta) {
        self.painel = painel
        self.conversas = conversas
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
            Button("Criar tarefa") { conversas.confirmar(proposta, titulo: titulo, instrucoes: instrucoes) }.buttonStyle(.borderedProminent)
            Button("Descartar") { conversas.descartar(proposta) }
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
