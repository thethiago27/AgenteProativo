#if os(macOS)
import AppKit
import Dominio
import RealityKit
import SwiftUI

/// O Espaço na janela principal: a pessoa entra, passeia e vê o que o assistente imaginou. Só existe enquanto está na tela.
struct EspacoView: View {
    let painel: Painel
    let conversas: Conversas
    /// Só enquanto dá para ver a janela. O RealityKit continuaria desenhando para ninguém, e não aceita a mesma raiz de volta: cada vez
    /// que ela reaparece, a cena é outra, com a câmera onde estava.
    @State private var cena: CenaDoEspaco?
    @State private var mira: CenaDoEspaco.Mira?
    @State private var luz: EnvironmentResource?
    @State private var escolha: CenaDoEspaco.Alvo?
    /// As Novidades de um passeio, na ordem, e em qual ele está.
    @State private var passeio: [Criacao.ID] = []
    @State private var arrasto = CGSize.zero
    @State private var pinca = 1.0
    @State private var roda = RodaDoMouse()
    @Environment(\.accessibilityReduceMotion) private var menosMovimento
    @Environment(\.openWindow) private var abrirJanela

    private var mundo: Mundo { painel.mundo }

    var body: some View {
        ZStack {
            if let erro = painel.erroDoMundo {
                ContentUnavailableView {
                    Label("Não consegui abrir o Espaço", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(erro).textSelection(.enabled)
                } actions: {
                    Button("Tentar de novo") { painel.lerMundo() }
                }
            } else {
                Color.clear
                if let cena { desenho(cena).id(ObjectIdentifier(cena)) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Por cima, e não ao lado: a altura do texto numa coluna estreita viraria a altura mínima da janela.
        .overlay(alignment: .bottomLeading) {
            if painel.erroDoMundo == nil { VStack(alignment: .leading, spacing: 10) { rodape }.padding(16) }
        }
        .background(OlhoDaJanela { $0 ? entrar() : sair() })
        .navigationTitle("Espaço")
        .toolbar { barra }
        .onAppear(perform: entrar)
        .onDisappear(perform: sair)
        .onChange(of: mundo) { mostrar() }
        .onChange(of: painel.sinaisDasCasas) { mostrar() }
        .onChange(of: painel.lanternasDoEspaco.lanternas) { mostrar() }
        .onChange(of: menosMovimento) { cena?.parada = menosMovimento }
        .task {
            // Com o céu no relógio, ele muda sozinho ao longo do dia.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                mostrar()
            }
        }
    }

    // MARK: O desenho

    private func desenho(_ cena: CenaDoEspaco) -> some View {
        RealityView { conteudo in
            conteudo.camera = .virtual
            conteudo.add(cena.raiz)
            // Depois de uma pausa, um salto só: a câmera não pode atravessar o Mundo num quadro.
            _ = conteudo.subscribe(to: SceneEvents.Update.self) { evento in cena.passar(min(evento.deltaTime, 0.1)) }
        } update: { conteudo in
            if let luz { conteudo.environment = .skybox(luz) }
        }
        .gesture(DragGesture(minimumDistance: 3).onChanged { valor in
            cena.girar(
                horizontal: (valor.translation.width - arrasto.width) * 0.006, vertical: (valor.translation.height - arrasto.height) * 0.005
            )
            arrasto = valor.translation
        }.onEnded { _ in arrasto = .zero })
        .simultaneousGesture(MagnifyGesture().onChanged { valor in
            cena.aproximar(valor.magnification / pinca)
            pinca = valor.magnification
        }.onEnded { _ in pinca = 1 })
        .simultaneousGesture(SpatialTapGesture().targetedToAnyEntity().onEnded { valor in
            switch CenaDoEspaco.alvo(de: valor.entity) {
            case .criacao(let id)?:
                if let criacao = mundo.criacao(id) { escolher(criacao) }
            case .lanterna(let id)?: escolha = .lanterna(id)
            case .chao?:
                fechar()
                if let ponto = valor.hitTest(point: valor.location, in: .local).first?.position { cena.irPara(ponto) }
            case nil: break
            }
        })
        .onHover { roda.sobre = $0 }
        .accessibilityElement()
        .accessibilityLabel("O mundo do assistente em 3D, com \(mundo.criacoes.count) construções")
        .accessibilityHint("Para ir a uma delas, use o menu Lugares")
    }

    private func entrar() {
        guard cena == nil else { return }
        painel.lerMundo()
        painel.assentarProjetos()
        let nova = CenaDoEspaco()
        nova.parada = menosMovimento
        cena = nova
        roda.ouvir { cena?.aproximar($0) }
        mostrar()
        if let mira { nova.mirar(mira) } else { nova.verTudo() }
    }

    private func sair() {
        guard let cena else { return }
        roda.parar()
        mira = cena.mira
        self.cena = nil
    }

    private func mostrar() {
        guard let cena else { return }
        if case .criacao(let id)? = escolha, mundo.criacao(id) == nil { fechar() }
        if case .lanterna(let id)? = escolha, !painel.lanternasDoEspaco.lanternas.contains(where: { $0.id == id }) { fechar() }
        guard cena.mostrar(mundo, sinais: painel.sinaisDasCasas, lanternas: painel.lanternasDoEspaco.lanternas, agora: .now) else { return }
        Task { if let nova = await cena.pintarOCeu() { luz = nova } }
    }

    // MARK: Escolher

    private func escolher(_ criacao: Criacao) {
        if !passeio.contains(criacao.id) { passeio = [] }
        escolha = .criacao(criacao.id)
        cena?.irPara(criacao)
        if criacao.nova { painel.viu([criacao.id]) }
    }

    private func fechar() { (escolha, passeio) = (nil, []) }

    private func comecarPasseio() {
        passeio = mundo.novidades.map(\.id)
        if let primeira = passeio.first.flatMap(mundo.criacao) { escolher(primeira) }
    }

    /// A próxima do passeio que ainda existe.
    private func proxima(depoisDe id: Criacao.ID) -> Criacao? {
        guard let posicao = passeio.firstIndex(of: id) else { return nil }
        return passeio.dropFirst(posicao + 1).lazy.compactMap(mundo.criacao).first
    }

    // MARK: Os cartões

    @ViewBuilder private var rodape: some View {
        switch escolha {
        case .criacao(let id)?: if let criacao = mundo.criacao(id) { cartao(criacao) }
        case .lanterna(let id)?:
            if let lanterna = painel.lanternasDoEspaco.lanternas.first(where: { $0.id == id }) { cartao(lanterna) }
        case .chao?, nil: resumo
        }
    }

    private func cartao(_ criacao: Criacao) -> some View {
        Cartao(fechar: fechar) {
            VStack(alignment: .leading, spacing: 3) {
                Text(criacao.nome).font(.headline)
                Text(criacao.frase).fixedSize(horizontal: false, vertical: true)
            }
            .textSelection(.enabled)
            if let projeto = criacao.projeto, let sinal = painel.sinaisDasCasas[projeto] {
                Label(sinal.motivo ?? "Está tudo calmo por aqui.", systemImage: sinal.icone).foregroundStyle(sinal.cor).font(.callout)
            }
            Text(Self.quando(criacao)).font(.caption).foregroundStyle(.secondary)
            HStack {
                if let seguinte = proxima(depoisDe: criacao.id) {
                    Button("Próxima novidade") { escolher(seguinte) }.buttonStyle(.borderedProminent)
                }
                Button("Conversar sobre isto") { conversas.novoAssunto(com: "Sobre \"\(criacao.nome)\" (\(criacao.codigo)), no Espaço: ") }
                if criacao.projeto == nil {
                    Button("Tirar") { painel.tirar(criacao) }.help("Fica guardada por \(Mundo.diasDasGuardadas) dias, no menu Lugares")
                } else {
                    Button("Ver no Quadro") { conversas.abrirQuadro() }
                }
            }
            .controlSize(.small)
        }
    }

    private func cartao(_ lanterna: Lanterna) -> some View {
        Cartao(fechar: fechar) {
            Text(lanterna.titulo).font(.headline).textSelection(.enabled)
            Label(
                lanterna.atrasada ? "Uma pendência sua, com o prazo vencido." : "Uma pendência sua.",
                systemImage: lanterna.atrasada ? "exclamationmark.circle" : "checklist"
            ).foregroundStyle(lanterna.atrasada ? .red : .secondary).font(.callout)
            Button("Abrir as pendências") {
                painel.aba = .pendencias
                abrirJanela(id: Janela.ajustes)
            }.controlSize(.small)
        }
    }

    @ViewBuilder private var resumo: some View {
        let novas = mundo.novidades.count
        if painel.visitandoEspaco {
            Cartao { Label("O assistente está aqui, imaginando.", systemImage: "wand.and.sparkles") }
        } else if novas > 0 {
            Cartao {
                Text(novas == 1 ? "Há uma novidade aqui." : "Há \(novas) novidades aqui.").font(.headline)
                if let relato { Text(relato.texto).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                Button("Ver o que mudou", action: comecarPasseio).buttonStyle(.borderedProminent)
            }
        } else if mundo.imaginadas == 0 {
            Cartao {
                Text("Este mundo é do assistente").font(.headline)
                Text("""
                    Ele constrói aqui o que imaginar. As casas são os seus projetos, e as lanternas da praça são as suas pendências. Você pode pedir algo na \
                    conversa ou deixar que ele venha sozinho uma vez por dia.
                    """).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Pedir algo") { conversas.novoAssunto(com: "Crie no Espaço ") }
                    if !mundo.ligado, painel.temAssistente { Button("Deixar vir sozinho") { painel.ligarEspaco(true) } }
                }.controlSize(.small)
            }
        } else if let relato {
            Cartao {
                Text(relato.texto).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Text("Visita de \(relato.quando.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
            }
        }
        if painel.lanternasDoEspaco.sobra > 0 {
            Text("E mais \(painel.lanternasDoEspaco.sobra) pendências sem lanterna.").font(.caption).padding(.horizontal, 10).padding(.vertical, 5)
                .background(.regularMaterial, in: .capsule)
        }
    }

    private var relato: RelatoDeVisita? { mundo.relatos.last { !$0.texto.isEmpty } }

    private static func quando(_ criacao: Criacao) -> String {
        func dia(_ data: Date) -> String { data.formatted(date: .abbreviated, time: .omitted) }
        guard criacao.autor == .assistente else { return "Ainda no desenho padrão. O assistente pode refazer." }
        return criacao.mudada.map { "Mudada em \(dia($0))" } ?? "Imaginada em \(dia(criacao.criada))"
    }

    // MARK: A barra

    @ToolbarContentBuilder private var barra: some ToolbarContent {
        ToolbarItemGroup {
            Menu("Lugares", systemImage: "map") {
                Button("Ver tudo") { fechar(); cena?.verTudo() }
                Button("Praça") { fechar(); cena?.irParaAPraca() }
                lista("Imaginadas", mundo.criacoes.filter { $0.projeto == nil })
                lista("Projetos", mundo.criacoes.filter { $0.projeto != nil })
                if !mundo.guardadas.isEmpty {
                    Menu("Trazer de volta") {
                        ForEach(mundo.guardadas.reversed()) { guardada in Button(guardada.criacao.nome) { painel.devolver(guardada.id) } }
                    }
                }
            }
            .help("Ir a um lugar do mundo")
            Button("Pedir algo", systemImage: "bubble.left") { conversas.novoAssunto(com: "Crie no Espaço ") }
                .help("Pedir algo para o Espaço na conversa")
            if mundo.ligado {
                Button("Visitar agora", systemImage: "wand.and.sparkles") { painel.visitarEspacoAgora() }
                    .disabled(!painel.podeVisitarEspaco)
                    .help("Deixar o assistente imaginar algo agora. Usa o seu plano do Claude.")
            }
        }
    }

    @ViewBuilder private func lista(_ titulo: String, _ criacoes: [Criacao]) -> some View {
        if !criacoes.isEmpty {
            Section(titulo) {
                ForEach(criacoes.sorted { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }) { criacao in
                    Button(criacao.nova ? "\(criacao.nome) (nova)" : criacao.nome) { escolher(criacao) }
                }
            }
        }
    }
}

/// O cartão que flutua sobre o Mundo.
private struct Cartao<Conteudo: View>: View {
    var fechar: (() -> Void)?
    @ViewBuilder let conteudo: Conteudo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) { conteudo }
            .frame(maxWidth: 380, alignment: .leading)
            .padding(14)
            .padding(.trailing, fechar == nil ? 0 : 18)
            .background(.regularMaterial, in: .rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if let fechar {
                    Button("Fechar", systemImage: "xmark", action: fechar)
                        .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut(.cancelAction).padding(10)
                }
            }
    }
}

/// Diz se dá para ver algum pedaço da janela: falso com ela fechada, minimizada ou toda coberta. O SwiftUI não conta isso.
private struct OlhoDaJanela: NSViewRepresentable {
    let mudou: @MainActor (Bool) -> Void

    final class Vista: NSView {
        var mudou: (@MainActor (Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(conferir), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }

        @objc private func conferir() { mudou?(window?.occlusionState.contains(.visible) ?? false) }
    }

    func makeNSView(context: Context) -> Vista {
        let vista = Vista()
        vista.mudou = mudou
        return vista
    }

    func updateNSView(_ vista: Vista, context: Context) { vista.mudou = mudou }
}

/// A roda do mouse e os dois dedos no trackpad, que o SwiftUI não entrega fora de uma lista.
@MainActor
private final class RodaDoMouse {
    var sobre = false
    private var monitor: Any?

    func ouvir(_ aproximar: @escaping @MainActor (Double) -> Void) {
        parar()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] evento in
            let quanto = evento.scrollingDeltaY * (evento.hasPreciseScrollingDeltas ? 0.004 : 0.05)
            let usou = MainActor.assumeIsolated {
                guard let self, self.sobre else { return false }
                aproximar(exp(quanto))
                return true
            }
            return usou ? nil : evento
        }
    }

    func parar() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

private extension SinalDaCasa {
    var icone: String {
        switch self {
        case .calmo: "checkmark.circle"
        case .trabalhando: "hammer"
        case .problema: "exclamationmark.triangle"
        }
    }

    var cor: Color {
        switch self {
        case .calmo: .secondary
        case .trabalhando: .blue
        case .problema: .red
        }
    }
}
#endif
