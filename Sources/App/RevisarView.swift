#if os(macOS)
import Dominio
import SwiftUI

/// Sub-aba Memória › Revisar: tópicos vencidos, com Confiança baixa ou com Sugestões guardadas,
/// e acesso à procedência de tudo.
struct RevisarView: View {
    let painel: Painel
    @State private var corrigindo: ItemDeRevisaoNaTela?
    @State private var mostrandoProcedencias = false

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("""
                        Tópicos vencidos pela data de revisão, vindos de leitura (confiança baixa) ou com sugestões que \
                        não sobrescreveram um tópico confirmado aparecem aqui para você decidir.
                        """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Ver a procedência de tudo") { mostrandoProcedencias = true }
                        .controlSize(.small)
                }
            }

            if painel.itensParaRevisar.isEmpty {
                Section {
                    Text("Nada para revisar agora.").foregroundStyle(.secondary)
                }
            } else {
                Section("Para revisar (\(painel.itensParaRevisar.count))") {
                    ForEach(painel.itensParaRevisar) { entrada in
                        cartao(entrada)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .task { await painel.atualizarRevisaoEProcedencias() }
        .sheet(item: $corrigindo) { entrada in
            CorrigirTopicoSheet(entrada: entrada) { novoTexto in
                painel.corrigirItem(entrada, para: novoTexto)
            }
        }
        .sheet(isPresented: $mostrandoProcedencias) {
            ProcedenciaDeTudoSheet(titulo: "Procedência do MEMORIA.md", fichas: painel.procedenciasDaMemoria)
        }
    }

    private func cartao(_ entrada: ItemDeRevisaoNaTela) -> some View {
        let item = entrada.item
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(entrada.onde.rotulo) · \(item.secao)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(item.motivos.map(\.rotulo).joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Text(item.texto).font(.callout).textSelection(.enabled)
            Text(item.procedencia.resumo)
                .font(.caption2)
                .foregroundStyle(.secondary)
            HStack {
                Button("Confirmar") { painel.confirmarItem(entrada) }.buttonStyle(.borderedProminent)
                Button("Corrigir") { corrigindo = entrada }
                Button("Esquecer", role: .destructive) { painel.esquecerItem(entrada) }
            }
            .controlSize(.small)

            if !item.sugestoes.isEmpty {
                Divider()
                ForEach(item.sugestoes) { sugestao in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sugestao.acao == .apagar
                             ? "Sugestão para apagar (de \(sugestao.deOnde), \(sugestao.quando.formatted(date: .numeric, time: .omitted)))"
                             : "Sugestão de troca (de \(sugestao.deOnde), \(sugestao.quando.formatted(date: .numeric, time: .omitted)))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        if let texto = sugestao.texto {
                            Text(texto).font(.caption).textSelection(.enabled)
                        }
                        HStack {
                            Button("Aceitar") { painel.aceitarSugestao(sugestao.id, em: entrada) }
                            Button("Recusar") { painel.recusarSugestao(sugestao.id, em: entrada) }
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 6))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Folha "Ver a procedência de tudo", usada nas abas Você, Projetos e Revisar.
struct ProcedenciaDeTudoSheet: View {
    let titulo: String
    let fichas: [FichaDeTopico]
    @Environment(\.dismiss) private var fechar

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(titulo).font(.headline)
                Spacer()
                Button("Fechar") { fechar() }.keyboardShortcut(.cancelAction)
            }
            .padding()
            Divider()
            if fichas.isEmpty {
                ContentUnavailableView("Sem tópicos registrados", systemImage: "doc.text")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(Array(fichas.enumerated()), id: \.offset) { _, ficha in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ficha.secao).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        Text(ficha.texto).font(.callout).textSelection(.enabled)
                        Text(ficha.procedencia.resumo).font(.caption2).foregroundStyle(.secondary)
                        if !ficha.sugestoes.isEmpty {
                            Text("\(ficha.sugestoes.count) \(ficha.sugestoes.count == 1 ? "sugestão guardada" : "sugestões guardadas")")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(minWidth: 540, minHeight: 420)
    }
}

private struct CorrigirTopicoSheet: View {
    let entrada: ItemDeRevisaoNaTela
    let salvar: (String) -> Void
    @Environment(\.dismiss) private var fechar
    @State private var texto: String

    init(entrada: ItemDeRevisaoNaTela, salvar: @escaping (String) -> Void) {
        self.entrada = entrada
        self.salvar = salvar
        _texto = State(initialValue: entrada.item.texto)
    }

    var body: some View {
        Form {
            Text("\(entrada.onde.rotulo) · \(entrada.item.secao)").font(.caption).foregroundStyle(.secondary)
            TextField("Tópico", text: $texto, axis: .vertical).lineLimit(2...8)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar") {
                    salvar(texto)
                    fechar()
                }
                .buttonStyle(.borderedProminent)
                .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }
}

// MARK: Rótulos de Procedência compartilhados nas telas do App

extension Confianca {
    var rotulo: String {
        switch self {
        case .baixa: "baixa"
        case .media: "média"
        case .alta: "alta"
        }
    }
}

extension OrigemDaInformacao {
    var rotulo: String {
        switch self {
        case .voce: "você"
        case .conversa: "conversa"
        case .leitura(let deOnde): "leitura (\(deOnde))"
        case .agente: "agente"
        case .vigia: "Vigia"
        case .momento(let momento): momento.rotulo
        case .semRegistro: "sem registro"
        }
    }
}

extension Momento {
    var rotulo: String {
        switch self {
        case .livre: "Chamada livre"
        case .manha: "Resumo da manhã"
        case .reuniao: "Preparação de reunião"
        case .fimDoDia: "Fechamento do dia"
        case .semana: "Revisão da semana"
        }
    }
}

extension Procedencia {
    var resumo: String {
        var partes = [
            "Origem: \(origem.rotulo)",
            "Confiança: \(confianca.rotulo)",
            "Registrado em \(registrado.formatted(date: .numeric, time: .omitted))",
        ]
        if let mudado { partes.append("Mudado em \(mudado.formatted(date: .numeric, time: .omitted))") }
        if let confirmado { partes.append("Confirmado em \(confirmado.formatted(date: .numeric, time: .omitted))") }
        if let reverEm { partes.append("Rever em \(reverEm.formatted(date: .numeric, time: .omitted))") }
        return partes.joined(separator: " · ")
    }
}

private extension ItemParaRevisar.Motivo {
    var rotulo: String {
        switch self {
        case .vencido: "Vencido"
        case .confiancaBaixa: "Confiança baixa"
        case .sugestaoGuardada: "Sugestão guardada"
        }
    }
}
#endif
