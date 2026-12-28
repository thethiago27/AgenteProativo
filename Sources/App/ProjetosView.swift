#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

/// Sub-aba Memória › Projetos: lista e edita as Memórias de projeto (`conhecimento/projetos/<dono>/<repo>.md`).
struct ProjetosView: View {
    let painel: Painel
    @State private var escolhido: Repositorio?
    @State private var mostrandoProcedencias = false

    private var repoAtual: Repositorio? {
        if let escolhido, painel.projetosConhecidos.contains(escolhido) { return escolhido }
        return painel.projetosConhecidos.first
    }

    var body: some View {
        Form {
            Section {
                Text("""
                    Cada projeto tem sua própria memória (até 20.000 caracteres; até 8.000 entram nas tarefas do agente \
                    naquele repositório). As seções Funcionou, Falhou e Precisou de você guardam lições das tarefas.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                if let erro = painel.erroDosProjetos {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }

            if painel.projetosConhecidos.isEmpty {
                Section {
                    Text("Nenhum projeto conhecido ainda. Marque repositórios em Conexões ou converse sobre um projeto local.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Projeto") {
                    Picker("Repositório", selection: Binding(
                        get: { repoAtual ?? painel.projetosConhecidos[0] },
                        set: { escolhido = $0; painel.lerProjeto($0) }
                    )) {
                        ForEach(painel.projetosConhecidos, id: \.self) { repo in
                            Text(repo.description).tag(repo)
                        }
                    }
                    if let repo = repoAtual {
                        HStack {
                            Text("conhecimento/projetos/\(CaminhoDoProjeto.relativo(repo))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Ver a procedência de tudo") { mostrandoProcedencias = true }
                                .controlSize(.small)
                        }
                    }
                }

                if let repo = repoAtual {
                    let documento = painel.documentosDosProjetos[repo] ?? DocumentoMarkdown(ModeloInicial.projeto(repo))
                    EditorDeArquivoMarkdownSection(
                        titulo: repo.description,
                        documento: documento,
                        caminho: painel.caminhoDoProjeto(repo),
                        limiteDoPrompt: CadernoDeProjetos.maximoParaTarefa,
                        erro: painel.erroDosProjetos,
                        recarregar: { painel.lerProjeto(repo) },
                        salvar: { texto, esperado in try await painel.salvarProjeto(texto, em: repo, seAindaFor: esperado) },
                        recriar: {
                            Task { _ = try? await painel.salvarProjeto(ModeloInicial.projeto(repo), em: repo, seAindaFor: nil) }
                        }
                    )
                    .id(repo)

                    RegistrosRecentesSection(
                        registros: painel.registrosDosProjetos[repo] ?? [],
                        desfazer: { await painel.desfazerRegistroDoProjeto($0, em: repo) }
                    )
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerProjetos() }
        .sheet(isPresented: $mostrandoProcedencias) {
            if let repo = repoAtual {
                ProcedenciaDeTudoSheet(
                    titulo: "Procedência de \(repo.description)",
                    fichas: painel.procedenciasDosProjetos[repo] ?? []
                )
            }
        }
    }
}
#endif
