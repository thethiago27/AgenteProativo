#if os(macOS)
import AppKit
import Observation
import SwiftUI

enum Janela {
    /// O começo deste nome também diz ao `Painel` se a conversa está na frente.
    static let principal = "conversar"
    static let ajustes = "ajustes"
    static let trilha = "trilha"
}

extension NSApplication {
    /// Só depois de um clique seu. O `activate()` novo espera o app da frente ceder a vez, e a janela nasceria atrás dele.
    func virParaFrente() { activate(ignoringOtherApps: true) }
}

/// Abre a janela principal quando você abre o app ou clica nele no Dock. Quando é o Mac que o abre, no login, ele fica só
/// na barra de menu.
@MainActor @Observable
final class Delegado: NSObject, NSApplicationDelegate {
    /// Cada aumento é um pedido para abrir a janela. Só uma view consegue abrir janelas: quem atende é a `IconeView`.
    private(set) var pedidos = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let evento = NSAppleEventManager.shared().currentAppleEvent
        let motivo = evento?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        if motivo != OSType(keyAELaunchedAsLogInItem) { pedidos += 1 }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows else { return true }
        pedidos += 1
        return false
    }
}

/// O ícone da barra de menu. É a única view que existe desde que o app abre.
struct IconeView: View {
    let painel: Painel
    let delegado: Delegado
    @Environment(\.openWindow) private var abrirJanela

    var body: some View {
        Image(systemName: painel.icone)
            .onChange(of: delegado.pedidos, initial: true) { _, pedidos in
                guard pedidos > 0 else { return }
                abrirJanela(id: Janela.principal)
                if painel.apresentarConexoes() { abrirJanela(id: Janela.ajustes) }
            }
    }
}

/// Com uma janela aberta, o app aparece no Dock e tem menus. Sem nenhuma, volta a ser só da barra de menu, e o agente segue.
struct NoDock: ViewModifier {
    @MainActor private static var abertas = 0

    func body(content: Content) -> some View {
        content
            .onAppear {
                Self.abertas += 1
                NSApplication.shared.setActivationPolicy(.regular)
                NSApplication.shared.virParaFrente()
            }
            .onDisappear {
                Self.abertas -= 1
                if Self.abertas == 0 { NSApplication.shared.setActivationPolicy(.accessory) }
            }
    }
}

struct Comandos: Commands {
    let painel: Painel
    @Environment(\.openWindow) private var abrirJanela

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Ajustes…") { abrirJanela(id: Janela.ajustes) }.keyboardShortcut(",")
        }
        // Encerra o agente também, e espera ele guardar o que está fazendo.
        CommandGroup(replacing: .appTermination) {
            Button("Encerrar Agente Proativo") { painel.sair() }.keyboardShortcut("q")
        }
        CommandGroup(before: .windowList) {
            Button("Trilha") { abrirJanela(id: Janela.trilha) }
                .keyboardShortcut("t", modifiers: [.command, .option])
        }
        // Não há um livro de ajuda para abrir.
        CommandGroup(replacing: .help) {}
    }
}
#endif
