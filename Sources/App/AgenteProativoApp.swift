#if os(macOS)
import SwiftUI

@main
struct AgenteProativoApp: App {
    @State private var painel = Painel()
    @State private var pergunta = Pergunta()

    var body: some Scene {
        MenuBarExtra {
            PainelView(painel: painel)
        } label: {
            Image(systemName: painel.icone)
        }
        .menuBarExtraStyle(.window)

        // Só abrem quando pedidas: o app continua sendo de barra de menu.
        Window("Conversar", id: "conversar") {
            ConversarView(painel: painel, conversas: painel.conversas)
        }
        .defaultSize(width: 860, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Perguntar à memória", id: "perguntar") {
            PerguntarView(pergunta: pergunta)
        }
        .defaultSize(width: 620, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("E-mail e calendário", id: "fontes") {
            FontesView(painel: painel)
        }
        .defaultSize(width: 560, height: 480)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Assistente", id: "assistente") {
            AssistenteView(painel: painel)
        }
        .defaultSize(width: 640, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
#else
@main
enum AgenteProativoApp {
    static func main() { print("O app roda só no macOS. O núcleo compila e é testado também no Linux.") }
}
#endif
