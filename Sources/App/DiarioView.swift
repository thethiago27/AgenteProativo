#if os(macOS)
import Dominio
import SwiftUI

/// Sub-aba Memória › Diário: episódios registrados (decisões, combinados, reuniões, conversas e fechamentos do dia).
struct DiarioView: View {
    let painel: Painel
    @State private var corrigindo: Episodio?
    @State private var esquecendo: Episodio?

    private var ordenados: [Episodio] {
        painel.episodios.itens.sorted { $0.quando > $1.quando }
    }

    var body: some View {
        Form {
            Section {
                Text("""
                    O Diário guarda decisões, combinados e resumos com data, por até 365 dias. Episódios pessoais ficam \
                    separados e nunca entram nas tarefas do agente.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if let erro = painel.erroDoDiario {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            if ordenados.isEmpty {
                Section {
                    Text("Nenhum episódio guardado ainda.").foregroundStyle(.secondary)
                }
            } else {
                Section("Episódios (\(ordenados.count))") {
                    ForEach(ordenados) { episodio in
                        linha(episodio)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerDiario() }
        .sheet(item: $corrigindo) { episodio in
            CorrigirEpisodioSheet(episodio: episodio) { titulo, resumo in
                painel.corrigirEpisodio(episodio.id, titulo: titulo, resumo: resumo)
            }
        }
        .confirmationDialog(
            "Esquecer este episódio?",
            isPresented: Binding { esquecendo != nil } set: { if !$0 { esquecendo = nil } },
            presenting: esquecendo
        ) { episodio in
            Button("Esquecer", role: .destructive) { painel.esquecerEpisodio(episodio.id) }
        } message: { episodio in
            Text("\"\(episodio.titulo)\" sai do Diário e do índice local.")
        }
    }

    private func linha(_ episodio: Episodio) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(episodio.titulo).font(.callout.weight(.medium)).textSelection(.enabled)
                if episodio.pessoal {
                    Image(systemName: "lock").font(.caption2).foregroundStyle(.secondary).help("Pessoal")
                }
                Spacer()
                Button("Corrigir") { corrigindo = episodio }
                Button("Esquecer") { esquecendo = episodio }
            }
            .controlSize(.small)
            Text(episodio.resumo).font(.caption).textSelection(.enabled)
            if !episodio.decisoes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(episodio.decisoes, id: \.self) { decisao in
                        Text("• \(decisao)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            Text(metadados(episodio)).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }

    private func metadados(_ episodio: Episodio) -> String {
        var partes = [
            episodio.tipo.rotulo,
            episodio.quando.formatted(date: .numeric, time: .shortened),
        ]
        if let projeto = episodio.projeto { partes.append(projeto) }
        if !episodio.pessoas.isEmpty { partes.append("com \(episodio.pessoas.joined(separator: ", "))") }
        partes.append(episodio.procedencia.origem.rotulo)
        partes.append("confiança \(episodio.procedencia.confianca.rotulo)")
        return partes.joined(separator: " · ")
    }
}

private extension Episodio.Tipo {
    var rotulo: String {
        switch self {
        case .decisao: "Decisão"
        case .combinado: "Combinado"
        case .reuniao: "Reunião"
        case .conversa: "Conversa"
        case .dia: "Dia"
        }
    }
}

private struct CorrigirEpisodioSheet: View {
    let episodio: Episodio
    let salvar: (String, String) -> Void
    @Environment(\.dismiss) private var fechar
    @State private var titulo: String
    @State private var resumo: String

    init(episodio: Episodio, salvar: @escaping (String, String) -> Void) {
        self.episodio = episodio
        self.salvar = salvar
        _titulo = State(initialValue: episodio.titulo)
        _resumo = State(initialValue: episodio.resumo)
    }

    var body: some View {
        Form {
            TextField("Título", text: $titulo)
            TextField("Resumo", text: $resumo, axis: .vertical).lineLimit(3...10)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar") {
                    salvar(titulo, resumo)
                    fechar()
                }
                .buttonStyle(.borderedProminent)
                .disabled(titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }
}
#endif
