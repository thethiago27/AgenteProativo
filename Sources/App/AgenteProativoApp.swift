#if os(macOS)
import Dominio
import SwiftUI

@main
enum Entrada {
    @MainActor static func main() {
        guard CommandLine.arguments.contains(argumentoDasPermissoes) else { return AgenteProativoApp.main() }
        Task {
            await conferirPermissoes()
            exit(0)
        }
        RunLoop.main.run()
    }
}

struct AgenteProativoApp: App {
    @NSApplicationDelegateAdaptor private var delegado: Delegado
    @State private var painel = Painel()

    var body: some Scene {
        MenuBarExtra {
            PainelView(painel: painel)
        } label: {
            IconeView(painel: painel, delegado: delegado)
        }
        .menuBarExtraStyle(.window)

        // Quem abre a janela principal é o `Delegado`. O endereço de uma conversa, do Feed ou do Espaço também a abre, e os ajustes dizem que não o
        // atendem, senão poderiam recebê-lo.
        Window("Agente Proativo", id: Janela.principal) {
            ConversarView(painel: painel, conversas: painel.conversas).modifier(NoDock())
        }
        .handlesExternalEvents(matching: [LinkDoApp.conversa, LinkDoApp.feed, LinkDoApp.espaco])
        .defaultSize(width: 860, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .commands { Comandos(painel: painel) }

        // Não é a cena `Settings`: a partir da barra de menu, ela às vezes não abre ou abre atrás das outras.
        Window("Ajustes", id: Janela.ajustes) {
            AjustesView(painel: painel).modifier(NoDock())
        }
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 820, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)

        Window("Trilha", id: Janela.trilha) {
            TrilhaView(painel: painel).modifier(NoDock())
        }
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1080, height: 680)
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
