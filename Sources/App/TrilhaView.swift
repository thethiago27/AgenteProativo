#if os(macOS)
import AppKit
import Dominio
import SwiftUI

/// A Janela da Trilha: Fios na barra lateral, lista de Passos no centro e o detalhe completo à direita.
struct TrilhaView: View {
    let painel: Painel
    @State private var modelo: ModeloDaTrilha
    @State private var confirmandoApagar = false

    init(painel: Painel) {
        self.painel = painel
        _modelo = State(initialValue: ModeloDaTrilha(painel: painel))
    }

    var body: some View {
        NavigationSplitView {
            barraLateral
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 320)
        } content: {
            listaDePassos
                .navigationSplitViewColumnWidth(min: 340, ideal: 460)
        } detail: {
            if let passo = modelo.passoSelecionado() {
                DetalheDoPassoView(passo: passo, linhaJSON: modelo.linhaJSON(de: passo))
            } else {
                ContentUnavailableView(
                    "Selecione um passo",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("Escolha um passo na lista para ver o rastro, os campos e o conteúdo.")
                )
            }
        }
        .searchable(text: $modelo.visao.filtro.busca, placement: .toolbar, prompt: "Buscar na descrição, campos e conteúdo")
        .toolbar { barraDeFerramentas }
        .confirmationDialog(
            "Apagar toda a Trilha?",
            isPresented: $confirmandoApagar,
            titleVisibility: .visible
        ) {
            Button("Apagar a Trilha", role: .destructive) {
                Task {
                    await painel.apagarTrilha()
                    modelo.recarregar()
                }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todos os arquivos gravados na Trilha e no Rastro do protocolo serão apagados deste Mac.")
        }
        .onAppear { modelo.iniciar() }
        .onDisappear { modelo.parar() }
        .onChange(of: painel.pedidoDaTrilha?.id) { _, _ in
            if let pedido = painel.consumirPedidoDaTrilha() {
                modelo.atenderPedido(pedido)
            }
        }
    }

    // MARK: Barra lateral (Fios)

    private var barraLateral: some View {
        List(selection: Binding<ChaveDoFio?>(
            get: { modelo.visao.filtro.fio },
            set: { novo in
                modelo.visao.filtro.fio = novo
            }
        )) {
            HStack {
                Label("Tudo", systemImage: "tray.full")
                    .font(.callout.weight(.medium))
                Spacer()
                Text("\(modelo.visao.todos.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .tag(Optional<ChaveDoFio>.none)

            if !modelo.visao.fios.isEmpty {
                Section("Fios do dia") {
                    ForEach(modelo.visao.fios) { fio in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(modelo.titulo(de: fio))
                                    .font(.callout)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 4)
                                Text("\(fio.quantos)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(fio.origem.rotuloNaTrilha)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .tag(Optional<ChaveDoFio>.some(fio.chave))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: Lista de Passos

    private var listaDePassos: some View {
        VStack(spacing: 0) {
            avisoDeNivel
            if let erro = modelo.erroDeLeitura {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Text(erro)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.12))
            }

            if let vazia = modelo.visao.vazia {
                switch vazia {
                case .diaSemPassos:
                    ContentUnavailableView(
                        "Nenhum passo neste dia",
                        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                        description: Text("Ainda não há passos gravados em \(modelo.visao.dia).")
                    )
                case .filtrosEsconderam:
                    ContentUnavailableView {
                        Label("Nenhum passo encontrado", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Os filtros esconderam todos os passos de \(modelo.visao.dia).")
                    } actions: {
                        Button("Limpar filtros") { modelo.limparFiltros() }
                    }
                }
            } else {
                let mostrados = Array(modelo.visao.mostrados)
                ScrollViewReader { proxy in
                    List(selection: $modelo.selecionado) {
                        if modelo.visao.temMais {
                            HStack {
                                Spacer()
                                Button("Mostrar anteriores") {
                                    modelo.mostrarAnteriores()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Spacer()
                            }
                            .listRowSeparator(.hidden)
                        }

                        ForEach(mostrados) { passo in
                            LinhaDoPassoView(passo: passo)
                                .tag(passo.id)
                                .id(passo.id)
                        }
                    }
                    .listStyle(.inset)
                    .onChange(of: modelo.versaoDaCarga) { _, _ in
                        if let ultimo = mostrados.last {
                            proxy.scrollTo(ultimo.id, anchor: .bottom)
                        }
                    }
                    .onChange(of: mostrados.last?.id) { _, novoId in
                        if modelo.visao.dia == modelo.hoje, let novoId {
                            proxy.scrollTo(novoId, anchor: .bottom)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var avisoDeNivel: some View {
        switch painel.nivelDaTrilha {
        case .resumo:
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text("Nível Resumo: os textos inteiros de pedidos, respostas e saídas não são gravados.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Gravar tudo") {
                    painel.mudarNivelDaTrilha(.completa)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.4))
            Divider()

        case .desligada:
            HStack(spacing: 10) {
                Image(systemName: "pause.circle")
                    .foregroundStyle(.orange)
                Text("A Trilha está desligada: nenhum passo novo está sendo gravado.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Ligar a Trilha") {
                    painel.mudarNivelDaTrilha(.resumo)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.orange.opacity(0.12))
            Divider()

        case .completa:
            EmptyView()
        }
    }

    // MARK: Barra de ferramentas

    @ToolbarContentBuilder
    private var barraDeFerramentas: some ToolbarContent {
        ToolbarItemGroup(placement: .automatic) {
            Picker("Dia", selection: Binding<String>(
                get: { modelo.visao.dia },
                set: { novoDia in modelo.carregar(dia: novoDia) }
            )) {
                ForEach(modelo.diasDisponiveis, id: \.self) { dia in
                    Text(dia == modelo.hoje ? "Hoje (\(dia))" : dia).tag(dia)
                }
            }
            .labelsHidden()
            .help("Dia da Trilha")

            Menu {
                ForEach(CategoriaDoPasso.allCases, id: \.self) { categoria in
                    let ativa = modelo.visao.filtro.categorias.contains(categoria)
                    Button {
                        modelo.alternar(categoria: categoria)
                    } label: {
                        Label(categoria.rotuloNaTrilha, systemImage: ativa ? "checkmark" : categoria.iconeNaTrilha)
                    }
                }
                if !modelo.visao.filtro.categorias.isEmpty {
                    Divider()
                    Button("Todas as categorias") { modelo.visao.filtro.categorias.removeAll() }
                }
            } label: {
                let n = modelo.visao.filtro.categorias.count
                Label(n == 0 ? "Categorias" : "Categorias (\(n))", systemImage: "square.grid.2x2")
            }

            Menu {
                ForEach(OrigemNaTrilha.allCases, id: \.self) { origem in
                    let ativa = modelo.visao.filtro.origens.contains(origem)
                    Button {
                        modelo.alternar(origem: origem)
                    } label: {
                        if ativa {
                            Label(origem.rotuloNaTrilha, systemImage: "checkmark")
                        } else {
                            Text(origem.rotuloNaTrilha)
                        }
                    }
                }
                if !modelo.visao.filtro.origens.isEmpty {
                    Divider()
                    Button("Todas as origens") { modelo.visao.filtro.origens.removeAll() }
                }
            } label: {
                let n = modelo.visao.filtro.origens.count
                Label(n == 0 ? "Origens" : "Origens (\(n))", systemImage: "arrow.triangle.pull")
            }

            Toggle(isOn: $modelo.visao.filtro.soFalhas) {
                Label("Só falhas", systemImage: "exclamationmark.triangle")
            }
            .toggleStyle(.button)

            Button(role: .destructive) {
                confirmandoApagar = true
            } label: {
                Label("Apagar a Trilha…", systemImage: "trash")
            }
            .help("Apagar toda a Trilha")
        }
    }
}

// MARK: Linha na lista

private struct LinhaDoPassoView: View {
    let passo: PassoDaTrilha

    private static let formatoHora: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.timeZone = .autoupdatingCurrent
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(Self.formatoHora.string(from: passo.quando))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Text(passo.categoria.rotuloNaTrilha)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(corDaCategoria.opacity(0.16), in: .capsule)
                    .foregroundStyle(corDaCategoria)

                Text(passo.rastro.origem.rotuloNaTrilha)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 4)

                if let d = passo.duracao {
                    Text(TextoDoPasso.duracao(d))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if passo.falhou {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }

            Text(passo.descricao)
                .font(.callout)
                .foregroundStyle(passo.falhou ? .red : .primary)
                .lineLimit(2)
        }
        .padding(.vertical, 3)
    }

    private var corDaCategoria: Color {
        if passo.falhou { return .red }
        switch passo.categoria {
        case .modelo: return .purple
        case .ferramenta: return .blue
        case .decisao: return .orange
        case .trabalho: return .teal
        case .pessoa: return .green
        case .externo: return .indigo
        case .app: return .gray
        }
    }
}

// MARK: Detalhe do Passo

private struct DetalheDoPassoView: View {
    let passo: PassoDaTrilha
    let linhaJSON: String

    private static let formatoDataMs: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        f.timeZone = .autoupdatingCurrent
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                cabecalho
                Divider()
                secaoRastro
                if !passo.campos.isEmpty {
                    Divider()
                    secaoCampos
                }
                if !passo.conteudo.isEmpty {
                    Divider()
                    secaoConteudo
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(passo.tipo.rawValue)
                    .font(.headline.monospaced())
                if passo.falhou {
                    Label("Falhou", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.red.opacity(0.12), in: .capsule)
                }
                Spacer()
                Button("Copiar como JSON", systemImage: "doc.on.doc") {
                    copiar(linhaJSON)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            HStack(spacing: 12) {
                Text(Self.formatoDataMs.string(from: passo.quando))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let d = passo.duracao {
                    Text("·").foregroundStyle(.tertiary)
                    Text(TextoDoPasso.duracao(d))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if passo.ordem > 0 {
                    Text("·").foregroundStyle(.tertiary)
                    Text("#\(passo.ordem)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            Text(passo.descricao)
                .font(.body)
                .textSelection(.enabled)
        }
    }

    private var secaoRastro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Rastro")
                .font(.subheadline.weight(.semibold))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                linhaRastro("Origem", valor: passo.rastro.origem.rawValue, copiavel: false)
                if let motor = passo.rastro.motor { linhaRastro("Motor", valor: motor, copiavel: false) }
                if let quem = passo.rastro.quem { linhaRastro("Quem", valor: quem, copiavel: false) }
                if let conversa = passo.rastro.conversa { linhaRastro("Assunto", valor: conversa.uuidString, copiavel: true) }
                if let tarefa = passo.rastro.tarefa { linhaRastro("Tarefa", valor: tarefa, copiavel: true) }
                if let plano = passo.rastro.plano { linhaRastro("Plano", valor: plano.uuidString, copiavel: true) }
                if let rotina = passo.rastro.rotina { linhaRastro("Rotina", valor: rotina.uuidString, copiavel: true) }
                if let sessao = passo.rastro.sessao { linhaRastro("Sessão", valor: sessao, copiavel: true) }
                if let turno = passo.rastro.turno { linhaRastro("Turno", valor: turno.uuidString, copiavel: true) }
                if let chamada = passo.rastro.chamada { linhaRastro("Chamada", valor: chamada, copiavel: true) }
            }
        }
    }

    @ViewBuilder
    private func linhaRastro(_ rotulo: String, valor: String, copiavel: Bool) -> some View {
        GridRow {
            Text(rotulo)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text(valor)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                if copiavel {
                    Button {
                        copiar(valor)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                    .help("Copiar \(rotulo)")
                }
            }
        }
    }

    private var secaoCampos: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Campos")
                .font(.subheadline.weight(.semibold))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                ForEach(passo.campos.keys.sorted(), id: \.self) { chave in
                    if let valor = passo.campos[chave] {
                        GridRow {
                            Text(chave)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(valor)
                                    .font(.caption)
                                    .textSelection(.enabled)
                                if let cortado = passo.cortados[chave], passo.conteudo[chave] == nil {
                                    Text("\(cortado) caracteres cortados")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var secaoConteudo: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Conteúdo")
                .font(.subheadline.weight(.semibold))
            ForEach(passo.conteudo.keys.sorted(), id: \.self) { chave in
                if let texto = passo.conteudo[chave] {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(chave)
                                .font(.caption.weight(.semibold).monospaced())
                                .foregroundStyle(.secondary)
                            if let cortado = passo.cortados[chave] {
                                Text("(\(cortado) caracteres cortados)")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Button {
                                copiar(texto)
                            } label: {
                                Label("Copiar", systemImage: "doc.on.doc")
                                    .font(.caption2)
                            }
                            .buttonStyle(.borderless)
                        }
                        ScrollView(.horizontal) {
                            Text(texto)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 6))
                    }
                }
            }
        }
    }

    private func copiar(_ texto: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(texto, forType: .string)
    }
}
#endif
