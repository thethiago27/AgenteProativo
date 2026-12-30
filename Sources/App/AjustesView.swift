#if os(macOS)
import AppKit
import Infra
import SwiftUI

enum AbaDosAjustes: Hashable { case geral, conexoes, logins, pendencias, memoria, personalidade, indice, iniciativa, tela, feed, rotinas, especialistas, permissoes }

/// O que o app sabe, de onde ele lê e o que pode fazer, num lugar só.
struct AjustesView: View {
    @Bindable var painel: Painel

    var body: some View {
        TabView(selection: $painel.aba) {
            Tab("Geral", systemImage: "gearshape", value: AbaDosAjustes.geral) { GeralView(painel: painel) }
            Tab("Conexões", systemImage: "link", value: AbaDosAjustes.conexoes) { ConexoesView(painel: painel) }
            Tab("Logins", systemImage: "key", value: AbaDosAjustes.logins) { LoginsView(painel: painel) }
            Tab("Pendências", systemImage: "checklist", value: AbaDosAjustes.pendencias) { PendenciasView(painel: painel) }
            Tab("Memória", systemImage: "person.text.rectangle", value: AbaDosAjustes.memoria) { MemoriaArquivoView(painel: painel) }
            Tab("Personalidade", systemImage: "sparkles", value: AbaDosAjustes.personalidade) { PersonalidadeView(painel: painel) }
            Tab("Índice", systemImage: "books.vertical", value: AbaDosAjustes.indice) { MemoriaView(painel: painel, acervo: painel.acervo) }
            // O SwiftUI aceita até 10 de uma vez.
            Group {
                Tab("Iniciativa", systemImage: "lightbulb", value: AbaDosAjustes.iniciativa) { IniciativaView(painel: painel) }
                Tab("Tela", systemImage: "eye", value: AbaDosAjustes.tela) { TelaView(painel: painel) }
                Tab("Feed", systemImage: "newspaper", value: AbaDosAjustes.feed) { FeedAjustesView(painel: painel) }
                Tab("Rotinas", systemImage: "bell.badge", value: AbaDosAjustes.rotinas) { RotinasView(painel: painel) }
                Tab("Especialistas", systemImage: "person.2.badge.gearshape", value: AbaDosAjustes.especialistas) { EspecialistasView(painel: painel) }
            }
            Tab("Permissões", systemImage: "checkmark.shield", value: AbaDosAjustes.permissoes) { PermissoesView(painel: painel) }
        }
        // Na barra de cima, tantas abas não cabem e somem num menu.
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
                explicacao("Opcional: modelo, limites e os horários da iniciativa e do feed mudam nele. Reabra o app depois de editar. O resto fica em Conexões.")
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
