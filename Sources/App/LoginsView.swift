#if os(macOS)
import Dominio
import SwiftUI

/// Aba Logins em Ajustes: cadastra, edita e apaga logins guardados no Keychain, sem nunca mostrar senhas.
struct LoginsView: View {
    let painel: Painel

    @State private var folhaAberta = false
    @State private var editando: Login?
    @State private var apagando: Login?

    var body: some View {
        // Tudo dentro do Form, que rola, como nas outras abas. Um texto com `fixedSize` fora dele, numa faixa fixa, fazia o
        // mínimo da aba passar da altura da janela: a barra lateral subia e o conteúdo sumia.
        Form {
            Section {
                Text("O assistente vê o nome, o site e o e-mail, nunca a senha. O primeiro uso de cada login pergunta num cartão.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Salvos") {
                if painel.loginsSalvos.isEmpty {
                    Text("Nenhum ainda. Adicione os logins que o assistente pode usar no Chrome dele, sem escrever senhas no chat.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(painel.loginsSalvos) { login in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(login.nome).font(.body.weight(.medium))
                            Text("\(login.site) · \(login.email)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Editar…") {
                            editando = login
                            folhaAberta = true
                        }
                        .controlSize(.small)
                        Button("Apagar…", role: .destructive) { apagando = login }.controlSize(.small)
                    }
                }
            }
            Section {
                if let erro = painel.erroDosLogins {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button("Adicionar…") {
                        editando = nil
                        folhaAberta = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerLogins() }
        .sheet(isPresented: $folhaAberta) {
            FormularioDeLoginView(painel: painel, editando: editando) {
                folhaAberta = false
            }
        }
        .confirmationDialog(
            "Apagar o login “\(apagando?.nome ?? "")”?",
            isPresented: Binding(get: { apagando != nil }, set: { if !$0 { apagando = nil } }),
            titleVisibility: .visible
        ) {
            Button("Apagar", role: .destructive) {
                if let alvo = apagando { painel.apagarLogin(alvo) }
                apagando = nil
            }
            Button("Cancelar", role: .cancel) { apagando = nil }
        } message: {
            Text("Ele sai do Keychain e o assistente também esquece a permissão lembrada dele.")
        }
    }
}

private struct FormularioDeLoginView: View {
    let painel: Painel
    let editando: Login?
    let fechar: () -> Void

    @State private var nome: String
    @State private var site: String
    @State private var email: String
    @State private var senha = ""
    @State private var erro: String?

    init(painel: Painel, editando: Login?, fechar: @escaping () -> Void) {
        self.painel = painel
        self.editando = editando
        self.fechar = fechar
        _nome = State(initialValue: editando?.nome ?? "")
        _site = State(initialValue: editando?.site ?? "")
        _email = State(initialValue: editando?.email ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(editando == nil ? "Adicionar login" : "Editar login")
                .font(.headline)

            Form {
                TextField("Nome", text: $nome, prompt: Text("Ex.: Banco"))
                TextField("Site", text: $site, prompt: Text("Ex.: banco.com ou https://banco.com"))
                TextField("E-mail ou usuário", text: $email, prompt: Text("Ex.: fulano@exemplo.com"))
                VStack(alignment: .leading, spacing: 4) {
                    SecureField("Senha", text: $senha)
                    if editando != nil {
                        Text("Deixe em branco para manter")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            if let erro {
                Label(erro, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("Cancelar", action: fechar).keyboardShortcut(.cancelAction)
                Button("Salvar") { salvar() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 440)
    }

    private func salvar() {
        erro = painel.salvarLogin(editando: editando, nome: nome, site: site, email: email, senha: senha)
        if erro == nil { fechar() }
    }
}
#endif
