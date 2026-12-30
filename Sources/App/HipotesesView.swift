#if os(macOS)
import Dominio
import SwiftUI

/// Sub-aba Memória › Hipóteses: o que o assistente anotou sem comprovar. Só você confirma, refuta ou descarta.
struct HipotesesView: View {
    let painel: Painel
    @State private var esquecendo: Hipotese?

    var body: some View {
        let ordenadas = painel.hipoteses.paraMostrar
        let abertas = ordenadas.filter { $0.situacao == .aberta }
        let concluidas = ordenadas.filter { $0.situacao != .aberta }
        Form {
            Section {
                Text("""
                    Uma hipótese é uma suposição que o assistente anotou numa conversa e que ainda não foi comprovada. Ele junta as \
                    evidências, e quem decide é você. As concluídas somem depois de \(Hipoteses.diasParaPodar) dias.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if let erro = painel.erroDasHipoteses {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            // Com o arquivo ilegível, não dá para dizer que não há nenhuma.
            if ordenadas.isEmpty, painel.erroDasHipoteses == nil {
                Section {
                    Text("Nenhuma hipótese guardada ainda.").foregroundStyle(.secondary)
                }
            }
            if !abertas.isEmpty {
                Section("Abertas (\(abertas.count))") { ForEach(abertas) { linha($0) } }
            }
            if !concluidas.isEmpty {
                Section("Concluídas (\(concluidas.count))") { ForEach(concluidas) { linha($0) } }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerHipoteses() }
        .confirmationDialog(
            "Esquecer esta hipótese?",
            isPresented: Binding { esquecendo != nil } set: { if !$0 { esquecendo = nil } },
            presenting: esquecendo
        ) { hipotese in
            Button("Esquecer", role: .destructive) { painel.esquecerHipotese(hipotese.id) }
        } message: { hipotese in
            Text("\(hipotese.codigo), \"\(hipotese.texto)\", é apagada com as evidências guardadas.")
        }
    }

    private func linha(_ hipotese: Hipotese) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(hipotese.codigo).font(.callout.monospaced()).foregroundStyle(.secondary)
                Text(hipotese.texto).font(.callout.weight(.medium)).textSelection(.enabled)
                if hipotese.pessoal {
                    Image(systemName: "lock").font(.caption2).foregroundStyle(.secondary).help("Pessoal")
                }
            }
            if !hipotese.comoConfirmar.isEmpty {
                Text("Como confirmar: \(hipotese.comoConfirmar)").font(.caption).textSelection(.enabled)
            }
            Text(metadados(hipotese)).font(.caption2).foregroundStyle(.secondary)
            if !hipotese.evidencias.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(hipotese.evidencias.enumerated()), id: \.offset) { _, evidencia in
                        Text("• \(descrever(evidencia))").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            HStack {
                if hipotese.situacao == .aberta {
                    Button("Confirmar") { painel.concluirHipotese(hipotese, como: .confirmada) }
                    Button("Refutar") { painel.concluirHipotese(hipotese, como: .refutada) }
                    Button("Descartar") { painel.concluirHipotese(hipotese, como: .descartada) }
                } else {
                    Button("Reabrir") { painel.reabrirHipotese(hipotese.id) }
                }
                Spacer()
                Button("Esquecer…") { esquecendo = hipotese }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 3)
    }

    private func metadados(_ hipotese: Hipotese) -> String {
        var partes = [hipotese.situacao.rotulo, "anotada em \(dia(hipotese.criada))"]
        if let concluida = hipotese.concluida { partes.append("concluída em \(dia(concluida))") }
        if let projeto = hipotese.projeto { partes.append(projeto) }
        if !hipotese.pessoas.isEmpty { partes.append("com \(hipotese.pessoas.joined(separator: ", "))") }
        return partes.joined(separator: " · ")
    }

    private func descrever(_ evidencia: ReferenciaDeEvidencia) -> String {
        [evidencia.fonte + ": " + evidencia.titulo, evidencia.data.map(dia)].compactMap(\.self).joined(separator: " · ")
    }

    private func dia(_ data: Date) -> String { data.formatted(date: .numeric, time: .omitted) }
}
#endif
