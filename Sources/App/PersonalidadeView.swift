#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

/// A aba Personalidade: edita o `SOUL.md`, mostra as mudanças recentes com Desfazer e permite voltar a uma versão anterior.
struct PersonalidadeView: View {
    let painel: Painel
    @State private var voltandoPara: VersaoGuardada?

    var body: some View {
        Form {
            Section {
                Text("""
                    O `SOUL.md` diz como o assistente responde, se porta e age nas conversas, rotinas e iniciativa. Nunca vai \
                    para as tarefas de repositório. A seção "Fixo" só você muda; as regras de segurança do app sempre valem mais.
                    """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            EditorDeArquivoMarkdownSection(
                titulo: "SOUL.md",
                documento: painel.documentoAlma,
                caminho: painel.personalidade.caminho,
                limiteDoPrompt: DocumentoMarkdown.maximoDaAlma,
                erro: painel.erroDaAlma,
                recarregar: { painel.lerAlma() },
                salvar: { texto, esperado in try await painel.salvarAlma(texto, seAindaFor: esperado) },
                recriar: { painel.recriarAlma() }
            )
            RegistrosRecentesSection(
                registros: painel.registrosDaAlma,
                desfazer: { await painel.desfazerRegistroDaAlma($0) }
            )
            if !painel.versoesDaAlma.isEmpty {
                Section("Versões anteriores") {
                    ForEach(painel.versoesDaAlma.prefix(15)) { versao in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(versao.quando.formatted(date: .abbreviated, time: .shortened)).font(.callout)
                                Text("\(versao.texto.count) caracteres").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Voltar a esta versão") { voltandoPara = versao }.controlSize(.small)
                        }
                    }
                }
            }
            Section {
                Text("Fica em conhecimento/SOUL.md, que só você lê. Até 30 versões anteriores ficam em conhecimento/historico/SOUL.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Voltar a esta versão do SOUL.md?",
            isPresented: Binding { voltandoPara != nil } set: { if !$0 { voltandoPara = nil } },
            presenting: voltandoPara
        ) { versao in
            Button("Voltar a esta versão") { painel.voltarAlmaPara(versao) }
        } message: { versao in
            Text("A versão atual será guardada no histórico antes de gravar a de \(versao.quando.formatted(date: .abbreviated, time: .shortened)).")
        }
    }
}
#endif
