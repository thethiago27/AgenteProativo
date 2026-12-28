#if os(macOS)
import AppKit
import Infra
import SwiftUI

/// O que o app sabe, de onde ele lê e o que pode fazer, num lugar só.
struct AjustesView: View {
    let painel: Painel

    var body: some View {
        TabView {
            Tab("Geral", systemImage: "gearshape") { GeralView(painel: painel) }
            Tab("Memória", systemImage: "person.text.rectangle") { MemoriaArquivoView(painel: painel) }
            Tab("Personalidade", systemImage: "sparkles") { PersonalidadeView(painel: painel) }
            Tab("Fontes", systemImage: "tray.and.arrow.down") { FontesView(painel: painel) }
            Tab("Índice", systemImage: "books.vertical") { MemoriaView(painel: painel, acervo: painel.acervo) }
            Tab("Iniciativa", systemImage: "lightbulb") { IniciativaView(painel: painel) }
            Tab("Rotinas", systemImage: "bell.badge") { RotinasView(painel: painel) }
            Tab("Permissões", systemImage: "checkmark.shield") { PermissoesView(painel: painel) }
        }
        // Na barra de cima, sete abas não cabem e somem num menu.
        .tabViewStyle(.sidebarAdaptable)
        .frame(minWidth: 700, minHeight: 460)
    }
}

private struct GeralView: View {
    let painel: Painel

    var body: some View {
        Form {
            Section {
                Toggle("Abrir no login", isOn: Binding(get: { painel.abreNoLogin }, set: { painel.abrirNoLogin($0) }))
                explicacao("No login, ele abre só na barra de menu. Fechar as janelas não para o agente: para isso, use Pausar ou Sair, no menu.")
            }
            Section("Configuração") {
                LabeledContent("config.json") {
                    Button("Mostrar no Finder") { NSWorkspace.shared.activateFileViewerSelecting([Configuracao.arquivo]) }
                        .disabled(!FileManager.default.fileExists(atPath: Configuracao.arquivo.path))
                }
                explicacao("Repositórios, modelo, limites e os horários da iniciativa ficam nele. Reabra o app depois de mudar.")
            }
            if let erro = painel.erro {
                Section { Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
