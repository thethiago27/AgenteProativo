#if os(macOS)
import AppKit
import Dominio
import Infra
import SwiftUI

enum AbaDosAjustes: Hashable { case geral, conexoes, logins, pendencias, memoria, personalidade, indice, iniciativa, tela, feed, espaco, rotinas, especialistas, permissoes }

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
                Tab("Espaço", systemImage: "globe.americas", value: AbaDosAjustes.espaco) { EspacoAjustesView(painel: painel) }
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
    @Environment(\.openWindow) private var abrirJanela
    @State private var confirmandoApagarTrilha = false

    var body: some View {
        Form {
            Section {
                Toggle("Abrir no login", isOn: Binding(get: { painel.abreNoLogin }, set: { painel.abrirNoLogin($0) }))
                explicacao("No login, ele abre só na barra de menu. Fechar as janelas não para o agente: para isso, use Pausar ou Sair, no menu.")
            }
            Section("Trilha") {
                Picker("Nível", selection: Binding(
                    get: { painel.nivelDaTrilha },
                    set: { painel.mudarNivelDaTrilha($0) }
                )) {
                    ForEach(NivelDaTrilha.allCases, id: \.self) { nivel in
                        Text(nivel.tituloNaTrilha).tag(nivel)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(NivelDaTrilha.allCases, id: \.self) { nivel in
                        explicacao("\(nivel.tituloNaTrilha): \(nivel.explicacaoNaTrilha)")
                    }
                }

                let situacao = painel.situacaoDaTrilha
                let ajustesTrilha = painel.ajustesDaTrilha
                let maximoMB = max(1, ajustesTrilha.maximoEmBytes / 1_000_000)
                let ocupaMB = String(format: "%.1f", Double(painel.espacoDaTrilhaEmBytes) / 1_000_000.0)
                    .replacingOccurrences(of: ".", with: ",")
                Text("Guarda \(ajustesTrilha.dias) dias, até \(maximoMB) MB. Ocupa \(ocupaMB) MB.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                HStack(spacing: 10) {
                    Button("Abrir a Trilha") {
                        abrirJanela(id: Janela.trilha)
                    }
                    Button("Mostrar no Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([Configuracao.pastaDaTrilha])
                    }
                    .disabled(!FileManager.default.fileExists(atPath: Configuracao.pastaDaTrilha.path))
                    Spacer()
                    Button("Apagar a Trilha…", role: .destructive) {
                        confirmandoApagarTrilha = true
                    }
                }

                if let aviso = painel.avisoDaTrilhaNoConfig {
                    Label(aviso, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                if let falha = situacao.falha {
                    Label("Falha na Trilha: \(falha)", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                if situacao.perdidos > 0 {
                    Label("Passos deixados de fora pela fila cheia: \(situacao.perdidos)", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
        .onAppear { painel.atualizarEspacoDaTrilha() }
        .confirmationDialog(
            "Apagar toda a Trilha?",
            isPresented: $confirmandoApagarTrilha,
            titleVisibility: .visible
        ) {
            Button("Apagar a Trilha", role: .destructive) {
                Task { await painel.apagarTrilha() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Todos os arquivos gravados na Trilha e no Rastro do protocolo serão apagados deste Mac.")
        }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
