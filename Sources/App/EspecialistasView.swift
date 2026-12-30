#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

/// Aba Ajustes › Especialistas: cria, edita e apaga Perfis de especialista somente leitura (Req 24).
struct EspecialistasView: View {
    let painel: Painel
    @State private var mostrandoNovo = false
    @State private var editando: PerfilDeEspecialista?
    @State private var apagando: PerfilDeEspecialista?

    var body: some View {
        Form {
            Section {
                Text("""
                    Especialistas rodam análises somente leitura em duas etapas (Pesquisador + Conferente) usando apenas \
                    as ferramentas, os projetos e o orçamento que você autorizar. Ficam guardados na pasta do app, fora do \
                    alcance do assistente.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                Button("Novo especialista", systemImage: "plus") { mostrandoNovo = true }
            }

            if let erro = painel.erroDosEspecialistas {
                Section {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            Section("Perfis configurados") {
                if painel.perfisDeEspecialista.isEmpty {
                    Text("Nenhum especialista cadastrado ainda. Enquanto a lista estiver vazia, a ferramenta `delegar` fica desligada.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(painel.perfisDeEspecialista, id: \.nome) { perfil in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(perfil.nome).font(.headline)
                                Spacer()
                                Button("Editar") { editando = perfil }.controlSize(.small)
                                Button("Apagar", role: .destructive) { apagando = perfil }.controlSize(.small)
                            }
                            if !perfil.objetivo.isEmpty {
                                Text(perfil.objetivo).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                            }
                            Text("Ferramentas: " + perfil.ferramentas.map(\.rotulo).sorted().joined(separator: ", "))
                                .font(.caption).foregroundStyle(.secondary)
                            if !perfil.projetos.isEmpty {
                                Text("Projetos: " + perfil.projetos.map(\.description).joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Text("Orçamento por sessão: até \(perfil.orcamento.pesquisas) pesquisas · \(perfil.orcamento.paginas) páginas · \(perfil.orcamento.minutos) min")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerEspecialistas() }
        .sheet(isPresented: $mostrandoNovo) {
            EditorDeEspecialistaSheet(painel: painel, existente: nil)
        }
        .sheet(item: Binding(
            get: { editando.map(PerfilIdentificado.init) },
            set: { editando = $0?.perfil }
        )) { item in
            EditorDeEspecialistaSheet(painel: painel, existente: item.perfil)
        }
        .confirmationDialog(
            "Apagar este especialista?",
            isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } },
            presenting: apagando
        ) { perfil in
            Button("Apagar", role: .destructive) { painel.apagarEspecialista(perfil.nome) }
        } message: { perfil in
            Text("O perfil \"\(perfil.nome)\" será removido deste Mac.")
        }
    }
}

private struct PerfilIdentificado: Identifiable {
    let perfil: PerfilDeEspecialista
    var id: String { perfil.nome }
}

extension FerramentaDeLeitura {
    var rotulo: String {
        switch self {
        case .pesquisa: "Pesquisar na internet"
        case .paginas: "Abrir páginas"
        case .memoria: "Consultar memória de trabalho"
        case .pessoal: "Ler e-mail e agenda"
        case .pendencias: "Ver pendências"
        case .agente: "Ver o agente"
        case .investigar: "Investigar a memória"
        }
    }
}

private struct EditorDeEspecialistaSheet: View {
    let painel: Painel
    let existente: PerfilDeEspecialista?
    @Environment(\.dismiss) private var fechar

    @State private var nome: String
    @State private var objetivo: String
    @State private var ferramentas: Set<FerramentaDeLeitura>
    @State private var projetosSelecionados: Set<Repositorio>
    @State private var pesquisas: Int
    @State private var paginas: Int
    @State private var minutos: Int
    @State private var erro: String?

    init(painel: Painel, existente: PerfilDeEspecialista?) {
        self.painel = painel
        self.existente = existente
        _nome = State(initialValue: existente?.nome ?? "")
        _objetivo = State(initialValue: existente?.objetivo ?? "")
        _ferramentas = State(initialValue: existente?.ferramentas ?? [.memoria])
        _projetosSelecionados = State(initialValue: Set(existente?.projetos ?? []))
        _pesquisas = State(initialValue: existente?.orcamento.pesquisas ?? 4)
        _paginas = State(initialValue: existente?.orcamento.paginas ?? 6)
        _minutos = State(initialValue: existente?.orcamento.minutos ?? 5)
    }

    var body: some View {
        Form {
            Section(existente == nil ? "Novo especialista" : "Editar especialista") {
                TextField("Nome", text: $nome)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Objetivo (até 1.000 caracteres)").font(.caption).foregroundStyle(.secondary)
                    TextEditor(text: $objetivo)
                        .frame(minHeight: 72)
                        .font(.body)
                    Text("\(objetivo.count)/1000")
                        .font(.caption2)
                        .foregroundStyle(objetivo.count > 1000 ? .red : .secondary)
                }
            }

            Section("Ferramentas de leitura permitidas") {
                ForEach(FerramentaDeLeitura.allCases, id: \.self) { ferr in
                    Toggle(ferr.rotulo, isOn: Binding(
                        get: { ferramentas.contains(ferr) },
                        set: { if $0 { ferramentas.insert(ferr) } else { ferramentas.remove(ferr) } }
                    ))
                }
            }

            if !painel.projetosConhecidos.isEmpty {
                Section("Projetos no escopo") {
                    ForEach(painel.projetosConhecidos, id: \.self) { repo in
                        Toggle(repo.description, isOn: Binding(
                            get: { projetosSelecionados.contains(repo) },
                            set: { if $0 { projetosSelecionados.insert(repo) } else { projetosSelecionados.remove(repo) } }
                        ))
                    }
                }
            }

            Section("Orçamento por sessão (Req 24.4)") {
                Stepper("Pesquisas: \(pesquisas) (máx. 12)", value: $pesquisas, in: 0...12)
                Stepper("Páginas: \(paginas) (máx. 15)", value: $paginas, in: 0...15)
                Stepper("Tempo: \(minutos) min (1 a 10)", value: $minutos, in: 1...10)
            }

            if let erro {
                Section {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Cancelar", role: .cancel) { fechar() }
                    Button("Salvar", action: salvar).buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500, height: 560)
    }

    private func salvar() {
        let perfil = PerfilDeEspecialista(
            nome: nome.trimmingCharacters(in: .whitespacesAndNewlines),
            objetivo: objetivo.trimmingCharacters(in: .whitespacesAndNewlines),
            ferramentas: ferramentas,
            projetos: projetosSelecionados.sorted { $0.description < $1.description },
            orcamento: OrcamentoDeEspecialista(pesquisas: pesquisas, paginas: paginas, minutos: minutos)
        )
        Task {
            erro = await painel.salvarEspecialista(perfil, nomeAnterior: existente?.nome)
            if erro == nil { fechar() }
        }
    }
}
#endif
