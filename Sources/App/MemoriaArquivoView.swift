#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import SwiftUI

/// A aba Memória em camadas: Você (`MEMORIA.md`), Projetos, Diário, Hipóteses e Revisar.
struct MemoriaArquivoView: View {
    private enum Camada: Hashable { case voce, projetos, diario, hipoteses, revisar }

    let painel: Painel
    @State private var camada = Camada.voce
    @State private var apagando = false
    @State private var mostrandoProcedencias = false
    @State private var apresentacao: Apresentacao?
    /// Você terminou a apresentação: ela não volta sozinha, mesmo sem tópicos.
    @State private var terminou = false

    private var rotuloRevisar: String {
        let total = painel.itensParaRevisar.count
        return total > 0 ? "Revisar (\(total))" : "Revisar"
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Camada da memória", selection: $camada) {
                Text("Você").tag(Camada.voce)
                Text("Projetos").tag(Camada.projetos)
                Text("Diário").tag(Camada.diario)
                Text("Hipóteses").tag(Camada.hipoteses)
                Text(rotuloRevisar).tag(Camada.revisar)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 4)

            switch camada {
            case .voce: voceView
            case .projetos: ProjetosView(painel: painel)
            case .diario: DiarioView(painel: painel)
            case .hipoteses: HipotesesView(painel: painel)
            case .revisar: RevisarView(painel: painel)
            }
        }
        .sheet(isPresented: $mostrandoProcedencias) {
            ProcedenciaDeTudoSheet(titulo: "Procedência do MEMORIA.md", fichas: painel.procedenciasDaMemoria)
        }
    }

    private var voceView: some View {
        Form {
            if let apresentacao {
                ApresentacaoView(apresentacao: apresentacao) {
                    self.apresentacao = nil
                    terminou = true
                }
            }
            Section {
                explicacao("""
                    O `MEMORIA.md` vai para as suas conversas com o Claude. Só as seções "Trabalho" e "Trabalho, das suas notas" \
                    vão para as tarefas do agente e para o índice, porque o PR pode ser público.
                    """)
                if let motivo = painel.aprendizadoDesligado {
                    Label("O aprendizado imediato no Mac está desligado: \(motivo). A memória ainda se atualiza depois das conversas pelo Claude.", systemImage: "brain")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    explicacao("Depois de cada resposta, o modelo da Apple anota fatos rápidos; quando a conversa fica parada, o Claude consolida a memória sem reescrever o que você editou.")
                }
                if let falha = painel.falhaDoConsolidador {
                    Label(falha, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }
            EditorDeArquivoMarkdownSection(
                titulo: "MEMORIA.md",
                documento: painel.documentoMemoria,
                caminho: painel.caderno.caminho,
                limiteDoPrompt: DocumentoMarkdown.maximoParaOAssistente,
                erro: painel.erroDaMemoria,
                recarregar: { painel.lerMemoria() },
                salvar: { texto, esperado in try await painel.salvarMemoria(texto, seAindaFor: esperado) },
                recriar: { painel.recriarMemoria() }
            )
            RegistrosRecentesSection(
                registros: painel.registrosDaMemoria,
                desfazer: { await painel.desfazerRegistroDaMemoria($0) }
            )
            Section {
                HStack {
                    explicacao("Fica em conhecimento/MEMORIA.md, que só você lê.")
                    Spacer()
                    Button("Ver a procedência de tudo") { mostrandoProcedencias = true }
                    if apresentacao == nil { Button("Refazer apresentação") { apresentacao = Apresentacao(painel: painel) } }
                    Button("Apagar memória…", role: .destructive) { apagando = true }
                }
            }
        }
        .formStyle(.grouped)
        // Sem tópicos ainda, abre a apresentação.
        .onChange(of: painel.memoriaLida && !painel.documentoMemoria.temTopicos, initial: true) { _, vazio in
            if vazio, apresentacao == nil, !terminou { apresentacao = Apresentacao(painel: painel) }
        }
        .confirmationDialog("Apagar a memória inteira?", isPresented: $apagando) {
            Button("Apagar", role: .destructive) { painel.apagarMemoria() }
        } message: {
            Text("O MEMORIA.md volta ao modelo inicial, as versões guardadas são apagadas e as leituras em memória são descartadas. As conversas guardadas continuam onde estão.")
        }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Editor compartilhado entre as abas Memória e Personalidade: trava de conflito, "Abrir no editor", aviso de teto e releitura ao voltar à frente.
struct EditorDeArquivoMarkdownSection: View {
    let titulo: String
    let documento: DocumentoMarkdown
    let caminho: URL?
    let limiteDoPrompt: Int
    let erro: String?
    let recarregar: () -> Void
    let salvar: (String, String?) async throws -> Void
    let recriar: () -> Void

    @State private var rascunho = ""
    @State private var base = ""
    @State private var salvando = false
    @State private var conflito = false
    @State private var iniciado = false

    private var temAlteracoes: Bool { rascunho != base }

    private var excedente: Int {
        let tamanho = DocumentoMarkdown(rascunho).limpoParaPrompt().count
        return max(0, tamanho - limiteDoPrompt)
    }

    var body: some View {
        Section(titulo) {
            if excedente > 0 {
                Label(
                    "Passou \(excedente) \(excedente == 1 ? "caractere" : "caracteres") do limite de \(limiteDoPrompt): o fim fica de fora das conversas.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
            if conflito {
                VStack(alignment: .leading, spacing: 6) {
                    Label("O arquivo mudou no disco desde que você abriu. Nada foi gravado.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    HStack {
                        Button("Recarregar") {
                            conflito = false
                            recarregar()
                            rascunho = documento.texto
                            base = documento.texto
                        }
                        Button("Sobrescrever", role: .destructive) { gravar(forcar: true) }
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
            if let erro {
                HStack(alignment: .top) {
                    Label(erro, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Recriar modelo") { recriar() }.controlSize(.small)
                }
            }
            TextEditor(text: $rascunho)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 260)
            HStack {
                if let caminho {
                    Button("Abrir no editor") { NSWorkspace.shared.open(caminho) }
                }
                Spacer()
                if temAlteracoes {
                    Button("Descartar alterações") {
                        rascunho = base
                        conflito = false
                    }
                }
                Button("Salvar") { gravar(forcar: false) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!temAlteracoes || salvando)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .controlSize(.small)
        }
        .onAppear {
            if !iniciado {
                rascunho = documento.texto
                base = documento.texto
                iniciado = true
            }
            if !temAlteracoes { recarregar() }
        }
        .onChange(of: documento.texto) { _, novo in
            if !temAlteracoes || !iniciado {
                rascunho = novo
                base = novo
                conflito = false
                iniciado = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if !temAlteracoes { recarregar() }
        }
    }

    private func gravar(forcar: Bool) {
        let texto = rascunho
        let esperado = forcar ? nil : base
        salvando = true
        Task {
            do {
                try await salvar(texto, esperado)
                base = texto
                conflito = false
            } catch is ConflitoDeArquivo {
                conflito = true
            } catch {
                // O erro já fica em `erro`.
            }
            salvando = false
        }
    }
}

/// Lista de mudanças registradas recentemente, com botão Desfazer e aviso quando algum tópico mudou depois.
struct RegistrosRecentesSection: View {
    let registros: [RegistroDeMudanca]
    let desfazer: (RegistroDeMudanca) async -> DocumentoMarkdown.ResultadoDoDesfazer?

    @State private var avisoDeDesfazer: String?

    var body: some View {
        if !registros.isEmpty {
            Section("Mudanças recentes") {
                if let avisoDeDesfazer {
                    Text(avisoDeDesfazer).font(.caption).foregroundStyle(.orange)
                }
                ForEach(registros.prefix(15)) { registro in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(registro.quem.rotulo).font(.callout.weight(.medium))
                            Text("·").foregroundStyle(.secondary)
                            Text(registro.quando, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if registro.desfeito {
                                Text("Desfeito").font(.caption).foregroundStyle(.tertiary)
                            } else if !registro.mudancas.isEmpty {
                                Button("Desfazer") {
                                    Task {
                                        if let resultado = await desfazer(registro), resultado.mantidos > 0 {
                                            avisoDeDesfazer = resultado.mantidos == 1
                                                ? "1 tópico mudou depois e ficou como está."
                                                : "\(resultado.mantidos) tópicos mudaram depois e ficaram como estão."
                                        } else {
                                            avisoDeDesfazer = nil
                                        }
                                    }
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }
                        }
                        if let resumo = registro.resumo, !resumo.isEmpty {
                            Text(resumo).font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(Array(registro.mudancas.prefix(6).enumerated()), id: \.offset) { _, mudanca in
                            Text(Self.descrever(mudanca)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        if registro.mudancas.count > 6 {
                            Text("…e mais \(registro.mudancas.count - 6)").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private static func descrever(_ mudanca: DocumentoMarkdown.ResultadoDaMudanca) -> String {
        switch (mudanca.antes, mudanca.depois) {
        case (nil, let depois?): "[\(mudanca.secao)] + \(depois)"
        case (let antes?, nil): "[\(mudanca.secao)] − \(antes)"
        case (let antes?, let depois?): "[\(mudanca.secao)] \(antes) → \(depois)"
        case (nil, nil): "[\(mudanca.secao)]"
        }
    }
}

private extension AutorDaMudanca {
    var rotulo: String {
        switch self {
        case .consolidador: "Consolidador"
        case .lapidador: "Lapidador"
        case .aprendiz: "Aprendiz"
        case .janela: "Editado na janela"
        case .apresentacao: "Apresentação"
        case .notas: "Das suas notas"
        case .desfazer: "Desfazer"
        case .versao: "Versão anterior"
        case .revisao: "Revisão"
        case .operacional: "Memória operacional"
        }
    }
}
#endif
