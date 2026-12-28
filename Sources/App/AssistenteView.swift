#if os(macOS)
import SwiftUI

/// O que o assistente sabe e pode fazer, num lugar só.
struct AssistenteView: View {
    let painel: Painel

    var body: some View {
        TabView {
            Tab("Perfil", systemImage: "person.text.rectangle") { PerfilView(painel: painel) }
            Tab("Iniciativa", systemImage: "lightbulb") { IniciativaView(painel: painel) }
            Tab("Rotinas", systemImage: "bell.badge") { RotinasView(painel: painel) }
            Tab("Permissões", systemImage: "checkmark.shield") { PermissoesView(painel: painel) }
        }
        .frame(minWidth: 560, minHeight: 460)
    }
}
#endif
