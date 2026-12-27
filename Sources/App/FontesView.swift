#if os(macOS)
import AppKit
import Infra
import SwiftUI

/// Liga e desliga o que é pessoal: a agenda do Mac e as contas do Gmail.
struct FontesView: View {
    let painel: Painel
    @State private var escolhendo = false
    @State private var saindo: ContaDoGmail?

    var body: some View {
        Form {
            Section("Calendário") { calendario }
            Section("Gmail") { gmail }
        }
        .formStyle(.grouped)
        .frame(minWidth: 500, minHeight: 380)
        .fileImporter(isPresented: $escolhendo, allowedContentTypes: [.json]) { painel.conectarGmail($0) }
        .confirmationDialog("Desconectar \(saindo?.id ?? "")?", isPresented: Binding { saindo != nil } set: { if !$0 { saindo = nil } }, presenting: saindo) { conta in
            Button("Desconectar e apagar", role: .destructive) { painel.desconectarGmail(conta) }
        } message: { _ in
            Text("Os e-mails desta conta saem do índice deste Mac e o acesso é devolvido ao Google. Nada muda no seu Gmail.")
        }
        // Você pode ter mudado a permissão nos Ajustes do Sistema com a janela aberta.
        .onAppear { painel.conferirCalendario() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            painel.conferirCalendario()
        }
    }

    @ViewBuilder private var calendario: some View {
        switch painel.calendario {
        case .naoPerguntado:
            LabeledContent("Agenda do Mac") {
                Button("Permitir calendário") { painel.permitirCalendario() }.buttonStyle(.borderedProminent)
            }
            explicacao("Entram 12 meses para trás e 12 para a frente, de todas as contas do app Calendário. Feriados e aniversários ficam de fora.")
        case .liberado:
            LabeledContent("Agenda do Mac") {
                Text(painel.diasDeAgenda.map { "\($0) dias com compromisso" } ?? "Ligada").foregroundStyle(.secondary)
            }
            HStack {
                explicacao("Fica só no seu Mac e nunca chega ao agente. Para desligar e apagar, tire a permissão nos Ajustes.")
                Spacer()
                abrirAjustes
            }
        case .negado:
            LabeledContent("Agenda do Mac") { Text("Desligada").foregroundStyle(.secondary) }
            HStack {
                explicacao("O macOS não pergunta duas vezes. Para ligar, permita Acesso Total em Calendários.")
                Spacer()
                abrirAjustes
            }
        }
        if let erro = painel.erroDasFontes {
            Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    @ViewBuilder private var gmail: some View {
        ForEach(painel.contas) { conta in
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent(conta.id) {
                    HStack {
                        if conta.erro != nil { Button("Conectar de novo") { painel.reconectarGmail(conta) }.disabled(painel.conectando) }
                        Button("Desconectar", role: .destructive) { saindo = conta }.disabled(painel.desconectando)
                    }
                }
                if let erro = conta.erro {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption).textSelection(.enabled)
                } else if let total = conta.total, conta.indexadas < total {
                    ProgressView(value: Double(conta.indexadas), total: Double(total)) {
                        explicacao("\(conta.indexadas) de \(total) conversas. A primeira carga vai aos poucos, com o app aberto.")
                    }
                } else {
                    explicacao(conta.total.map { "\($0) conversas" } ?? "Listando as conversas…")
                }
            }
        }
        HStack {
            explicacao("Entram os últimos 12 meses, só para leitura, sem promoções, redes sociais, fóruns, spam e lixeira. Fica no seu Mac e nunca chega ao agente.")
            Spacer()
            if painel.conectando {
                ProgressView().controlSize(.small)
                Button("Cancelar") { painel.cancelarLogin() }
            } else {
                Button("Conectar conta…") { escolhendo = true }
            }
        }
        explicacao(painel.conectando
            ? "Entre na conta e dê a permissão no navegador que abriu."
            : "O app pede o JSON do cliente criado no Google Cloud com essa mesma conta. O passo a passo está no README.")
        if let erro = painel.erroDoGmail {
            Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    private var abrirAjustes: some View {
        Button("Abrir Ajustes") {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
        }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
