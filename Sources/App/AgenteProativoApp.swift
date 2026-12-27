#if os(macOS)
import SwiftUI

@main
struct AgenteProativoApp: App {
    @State private var painel = Painel()

    var body: some Scene {
        MenuBarExtra {
            PainelView(painel: painel)
        } label: {
            Image(systemName: painel.icone)
        }
        .menuBarExtraStyle(.window)
    }
}
#else
@main
enum AgenteProativoApp {
    static func main() { print("O app roda só no macOS. O núcleo compila e é testado também no Linux.") }
}
#endif
