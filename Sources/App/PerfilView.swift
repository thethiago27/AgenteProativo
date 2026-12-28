#if os(macOS)
import AppKit
import Dominio
import SwiftUI

/// O perfil, item por item. Tudo o que você muda aqui vale a partir da próxima conversa ou tarefa.
struct PerfilView: View {
    let painel: Painel
    @State private var apagando = false
    @State private var apresentacao: Apresentacao?
    /// Você terminou a apresentação: ela não volta sozinha, mesmo com o perfil vazio.
    @State private var terminou = false

    var body: some View {
        Form {
            if let apresentacao {
                ApresentacaoView(apresentacao: apresentacao) {
                    self.apresentacao = nil
                    terminou = true
                }
            }
            Section {
                explicacao("""
                    Vai inteiro para as suas conversas com o Claude. Só a parte de trabalho vai para as tarefas do agente e \
                    para a memória, porque o PR pode ser público.
                    """)
                if let motivo = painel.aprendizadoDesligado {
                    Label("Ele não aprende nas conversas: \(motivo). O perfil só muda por aqui.", systemImage: "brain")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    explicacao("Depois de cada resposta, ele anota o que você contou sobre você, com o modelo da Apple neste Mac. Cada anotação aparece na conversa, com Desfazer.")
                }
            }
            ForEach(Perfil.Categoria.allCases, id: \.self) { categoria in
                Section(categoria.titulo) {
                    ForEach(painel.perfil.itens(de: categoria)) { item in
                        ItemDoPerfilView(item: item) { painel.editar(item, texto: $0) } apagar: { painel.apagar(item) }
                    }
                    NovoItemView(categoria: categoria) { painel.acrescentar($0, em: categoria) }
                }
            }
            Section {
                if let erro = painel.erroDoPerfil {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                }
                HStack {
                    explicacao("Fica em conhecimento/perfil.json, que só você lê.")
                    Spacer()
                    if apresentacao == nil { Button("Refazer apresentação") { apresentacao = Apresentacao(painel: painel) } }
                    Button("Apagar perfil…", role: .destructive) { apagando = true }.disabled(painel.perfil.itens.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        // Com o perfil vazio, ele começa se apresentando.
        .onChange(of: painel.perfilLido && painel.perfil.itens.isEmpty, initial: true) { _, vazio in
            if vazio, apresentacao == nil, !terminou { apresentacao = Apresentacao(painel: painel) }
        }
        .confirmationDialog("Apagar o perfil inteiro?", isPresented: $apagando) {
            Button("Apagar", role: .destructive) { painel.apagarPerfil() }
        } message: {
            Text("O assistente esquece tudo o que sabe de você, inclusive a parte de trabalho. As conversas guardadas continuam onde estão.")
        }
        .onAppear { painel.lerPerfil() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in painel.lerPerfil() }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Muda no lugar. Sair do campo também grava, e texto vazio apaga.
private struct ItemDoPerfilView: View {
    let item: Perfil.Item
    let salvar: (String) -> Void
    let apagar: () -> Void
    @State private var texto = ""
    @FocusState private var editando: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Item", text: $texto, axis: .vertical)
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .focused($editando)
                    .onSubmit { gravar() }
                Text(item.deOnde).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: apagar) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Apagar")
                .accessibilityLabel("Apagar \(item.texto)")
        }
        .onAppear { texto = item.texto }
        .onChange(of: item.texto) { texto = item.texto }
        .onChange(of: editando) { if !editando { gravar() } }
    }

    private func gravar() {
        if texto != item.texto { salvar(texto) }
    }
}

private struct NovoItemView: View {
    let categoria: Perfil.Categoria
    let acrescentar: (String) -> Void
    @State private var texto = ""

    var body: some View {
        TextField("Acrescentar em \(categoria.titulo.lowercased())", text: $texto)
            .textFieldStyle(.plain)
            .foregroundStyle(.secondary)
            .onSubmit {
                acrescentar(texto)
                texto = ""
            }
    }
}

extension Perfil.Item {
    /// Para você saber o que conferir.
    var deOnde: String {
        let dia = criado.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).day().month(.defaultDigits))
        return switch origem {
        case .conversaInicial: "da apresentação"
        case .conversa: "da conversa de \(dia)"
        case .doMac(let fonte): fonte == "agenda" ? "da agenda" : fonte == "notas" ? "das suas notas, que você marcou" : "do Mac: \(fonte)"
        case .destilado: "das suas notas e conversas com o Claude Code"
        case .voce: atualizado == nil ? "escrito por você" : "corrigido por você"
        }
    }
}
#endif
