#if os(macOS)
import Dominio
import SwiftUI

/// O que o assistente faz no Mac sem perguntar, porque você aprovou algo igual. Esquecer faz ele voltar a perguntar.
struct PermissoesView: View {
    let painel: Painel
    @State private var esquecendoTudo = false

    var body: some View {
        Form {
            Section {
                Text("""
                    Uma aprovação libera o mesmo programa e a mesma operação, com as mesmas opções e nas mesmas pastas: \
                    aprovar `brew install jq` libera `brew install wget`. Apagar de vez, enviar para fora, abrir apps e sair \
                    do sandbox nunca entram aqui: perguntam sempre.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section("Liberadas") {
                if painel.porteiro == nil {
                    Text("O assistente não alcança o Mac: falta o bloco `assistente` no config.json.").foregroundStyle(.secondary)
                } else if painel.liberadas.isEmpty {
                    Text("Nada ainda. Ele pergunta antes de cada mudança.").foregroundStyle(.secondary)
                }
                ForEach(painel.liberadas) { aprovacao in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(aprovacao.molde.texto).font(.callout.monospaced()).textSelection(.enabled)
                            Text(detalhe(aprovacao)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Esquecer") { painel.esquecer(aprovacao) }.controlSize(.small)
                    }
                }
            }
            Section {
                if let erro = painel.erroDasPermissoes {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button("Esquecer tudo…", role: .destructive) { esquecendoTudo = true }.disabled(painel.liberadas.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Esquecer todas as aprovações?", isPresented: $esquecendoTudo) {
            Button("Esquecer tudo", role: .destructive) { painel.esquecerTudo() }
        } message: {
            Text("Ele volta a perguntar antes de cada mudança no Mac.")
        }
    }

    private func detalhe(_ aprovacao: Aprovacao) -> String {
        let desde = "desde " + aprovacao.desde.formatted(date: .abbreviated, time: .omitted)
        let usos = switch aprovacao.usos {
        case 0: "ainda não usada"
        case 1: "usada 1 vez"
        default: "usada \(aprovacao.usos) vezes"
        }
        return "\(desde), \(usos)"
    }
}
#endif
