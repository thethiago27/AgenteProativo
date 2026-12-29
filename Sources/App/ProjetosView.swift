#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

/// Sub-aba Memória › Projetos: lista e edita as Memórias de projeto, Lições com Aplicação/Gatilho/Exposições e Canais sem cobertura (Req 14, 15, 16.12).
struct ProjetosView: View {
    let painel: Painel
    @State private var escolhido: Repositorio?
    @State private var mostrandoProcedencias = false
    @State private var definindoGatilhoPara: Licao?

    private var repoAtual: Repositorio? {
        if let escolhido, painel.projetosConhecidos.contains(escolhido) { return escolhido }
        return painel.projetosConhecidos.first
    }

    var body: some View {
        Form {
            Section {
                Text("""
                    Cada projeto tem sua própria memória (até 20.000 caracteres; até 8.000 entram nas tarefas do agente \
                    naquele repositório). As Lições guardam identidade, Aplicação, Gatilho opcional e registro de Exposições.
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
                    secaoDeLicoes(repo)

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

            // Req 14.4: Canais sem cobertura de observação de Lições.
            Section("Canais sem cobertura") {
                ForEach(RegistroDeExposicoes.canaisSemCobertura, id: \.self) { canal in
                    Label(canal, systemImage: "eye.slash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
        .sheet(item: Binding(
            get: { definindoGatilhoPara.map(LicaoIdentificada.init) },
            set: { definindoGatilhoPara = $0?.licao }
        )) { item in
            DefinirGatilhoSheet(painel: painel, licao: item.licao)
        }
    }

    @ViewBuilder
    private func secaoDeLicoes(_ repo: Repositorio) -> some View {
        let licoes = painel.licoesDosProjetos[repo] ?? []
        let catalogo = GuardaDeLicoes.ferramentasDoApp.merging(GuardaDeLicoes.ferramentasNativas) { a, _ in a }
        Section("Lições (\(licoes.count))") {
            if licoes.isEmpty {
                Text("Nenhuma lição registrada neste projeto ainda.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(licoes, id: \.identidade.id) { licao in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(licao.texto)
                                .font(.callout)
                                .textSelection(.enabled)
                            Spacer()
                            Text("rev. \(licao.identidade.revisao) · \(licao.secao)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 12) {
                            Picker("Aplicação", selection: Binding(
                                get: { licao.aplicacao },
                                set: { painel.mudarAplicacao(licao, para: $0) }
                            )) {
                                Text("Permanente").tag(Aplicacao.permanente)
                                Text("Contextual").tag(Aplicacao.contextual)
                                Text("Não classificada").tag(Aplicacao.naoClassificada)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .controlSize(.small)

                            Spacer()

                            Button("Definir gatilho") { definindoGatilhoPara = licao }
                                .controlSize(.small)
                            if licao.gatilho != nil && licao.gatilho?.modo != .desligado {
                                Button("Desligar gatilho") { painel.desligarGatilho(licao) }
                                    .controlSize(.small)
                            }
                            Button("Esquecer", role: .destructive) { painel.esquecerLicao(licao) }
                                .controlSize(.small)
                        }

                        if let gatilho = licao.gatilho {
                            let motivoInvalido = gatilho.invalidez(ferramentas: catalogo)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text("Gatilho: \(gatilho.ferramenta).\(gatilho.campo) (\(gatilho.comparacao == .prefixo ? "prefixo" : "contém") \"\(gatilho.texto)\")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Picker("Modo", selection: Binding(
                                        get: { gatilho.modo },
                                        set: { painel.mudarModoDoGatilho(licao, para: $0) }
                                    )) {
                                        Text("Desligado").tag(ModoDoGatilho.desligado)
                                        Text("Observação").tag(ModoDoGatilho.observacao)
                                        Text("Apresentação").tag(ModoDoGatilho.apresentacao)
                                    }
                                    .pickerStyle(.menu)
                                    .labelsHidden()
                                    .controlSize(.mini)
                                }
                                if let motivoInvalido {
                                    Label("Gatilho inválido: \(motivoInvalido)", systemImage: "exclamationmark.triangle")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                }
                            }
                        } else {
                            Text("Sem gatilho configurado.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }

                        let exposicoes = painel.exposicoesPorLicao[licao.identidade.id] ?? []
                        if !exposicoes.isEmpty {
                            DisclosureGroup("Últimas exposições (\(exposicoes.count))") {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(exposicoes.prefix(10), id: \.self) { exp in
                                        VStack(alignment: .leading, spacing: 1) {
                                            HStack {
                                                Text("\(rotuloSinal(exp.sinal)) · \(exp.canal.rawValue)")
                                                    .font(.caption2.weight(.medium))
                                                Spacer()
                                                Text(exp.data.formatted(date: .abbreviated, time: .shortened))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Text(exp.motivo).font(.caption2).foregroundStyle(.secondary)
                                            // Req 16.12: mostrar resultado estritamente como relação a investigar, nunca como causalidade.
                                            if exp.sinal == .resultado {
                                                Text("Relação a investigar (não indica que a lição causou o desfecho).")
                                                    .font(.caption2)
                                                    .foregroundStyle(.indigo)
                                            }
                                        }
                                        .padding(.vertical, 2)
                                    }
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func rotuloSinal(_ sinal: Sinal) -> String {
        switch sinal {
        case .correspondencia: "Correspondência"
        case .inclusao: "Inclusão"
        case .envioConfirmado: "Envio confirmado"
        case .reensino: "Reensino"
        case .resultado: "Resultado (relação a investigar)"
        }
    }
}

private struct LicaoIdentificada: Identifiable {
    let licao: Licao
    var id: UUID { licao.identidade.id }
}

private struct DefinirGatilhoSheet: View {
    let painel: Painel
    let licao: Licao
    @Environment(\.dismiss) private var fechar

    private let catalogo: [String: Set<String>] = GuardaDeLicoes.ferramentasDoApp.merging(GuardaDeLicoes.ferramentasNativas) { a, _ in a }
    private var ferramentasOrdenadas: [String] { catalogo.keys.sorted() }

    @State private var ferramenta: String
    @State private var campo: String
    @State private var comparacao: GatilhoDaLicao.Comparacao
    @State private var texto: String
    @State private var erro: String?

    init(painel: Painel, licao: Licao) {
        self.painel = painel
        self.licao = licao
        let fInicial = licao.gatilho?.ferramenta ?? "propor_tarefa"
        _ferramenta = State(initialValue: fInicial)
        _campo = State(initialValue: licao.gatilho?.campo ?? "titulo")
        _comparacao = State(initialValue: licao.gatilho?.comparacao ?? .conteudo)
        _texto = State(initialValue: licao.gatilho?.texto ?? "")
    }

    private var camposDaFerramenta: [String] {
        (catalogo[ferramenta] ?? []).sorted()
    }

    var body: some View {
        Form {
            Section("Gatilho para a lição") {
                Text(licao.texto).font(.caption).foregroundStyle(.secondary)
                Picker("Ferramenta", selection: $ferramenta) {
                    ForEach(ferramentasOrdenadas, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: ferramenta) {
                    if let primeiro = camposDaFerramenta.first, !camposDaFerramenta.contains(campo) {
                        campo = primeiro
                    }
                }
                Picker("Campo", selection: $campo) {
                    ForEach(camposDaFerramenta, id: \.self) { Text($0).tag($0) }
                }
                Picker("Comparação", selection: $comparacao) {
                    Text("Contém").tag(GatilhoDaLicao.Comparacao.conteudo)
                    Text("Começa com (prefixo)").tag(GatilhoDaLicao.Comparacao.prefixo)
                }
                TextField("Texto (1 a 120 caracteres)", text: $texto)
                Text("Todo gatilho novo nasce no modo desligado. Depois de salvar, escolha Observação ou Apresentação.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let erro {
                Section {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            Section {
                HStack {
                    Spacer()
                    Button("Cancelar", role: .cancel) { fechar() }
                    Button("Salvar gatilho", action: salvar).buttonStyle(.borderedProminent)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 340)
    }

    private func salvar() {
        // Req 15.2: cria cada gatilho novo no modo desligado.
        let gatilho = GatilhoDaLicao(
            ferramenta: ferramenta,
            campo: campo,
            comparacao: comparacao,
            texto: texto.trimmingCharacters(in: .whitespacesAndNewlines),
            modo: .desligado
        )
        if let motivo = gatilho.invalidez(ferramentas: catalogo) {
            erro = motivo
            return
        }
        Task {
            erro = await painel.definirGatilho(licao, gatilho: gatilho)
            if erro == nil { fechar() }
        }
    }
}
#endif
