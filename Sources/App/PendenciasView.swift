#if os(macOS)
import Dominio
import SwiftUI

/// A aba Pendências: acompanhamento de compromissos, cobranças, prazos e revisões pelo Vigia e pelas conversas.
struct PendenciasView: View {
    let painel: Painel
    @State private var editando: Pendencia?
    @State private var adiando: Pendencia?

    var body: some View {
        TimelineView(.everyMinute) { tempo in
            let grupos = painel.pendencias.grupos(em: tempo.date)
            Form {
                Section {
                    HStack {
                        Toggle("Acompanhar pendências", isOn: Binding(
                            get: { painel.pendencias.acompanhar },
                            set: { painel.acompanharPendencias($0) }
                        ))
                        .disabled(painel.erroDasPendencias != nil)
                        Spacer()
                        if painel.conferindoPendencias {
                            ProgressView().controlSize(.small)
                        }
                        Button("Conferir agora") { painel.conferirPendenciasAgora() }
                            .disabled(!painel.temVigia || painel.conferindoPendencias || !painel.pendencias.acompanhar)
                    }
                    Text("""
                        O Vigia confere e-mails, agenda e GitHub a cada 30 minutos usando só regras em código neste Mac, \
                        sem nenhum motor de IA. Ele só roda com o assistente ligado em Conexões.
                        """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    if !painel.temVigia {
                        Text("O acompanhamento automático precisa do assistente ligado em Conexões.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let erro = painel.erroDasPendencias {
                        Label(erro, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                    ForEach(painel.falhasDoVigia.sorted(by: { $0.key < $1.key }), id: \.key) { fonte, falha in
                        Label("\(fonte.capitalized): \(falha)", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                }

                if grupos.vazio {
                    Section {
                        Text("Nenhuma pendência por aqui.").foregroundStyle(.secondary)
                    }
                } else {
                    grupo("Para confirmar", grupos.paraConfirmar, agora: tempo.date)
                    grupo("Atrasadas", grupos.atrasadas, agora: tempo.date)
                    grupo("Hoje", grupos.hoje, agora: tempo.date)
                    grupo("Esperando resposta", grupos.esperandoResposta, agora: tempo.date)
                    grupo("Próximas", grupos.proximas, agora: tempo.date)
                    grupo("Feitas nos últimos 7 dias", grupos.feitasRecentes, agora: tempo.date)
                }
            }
            .formStyle(.grouped)
        }
        .sheet(item: $editando) { pendencia in
            EditarPendenciaSheet(pendencia: pendencia) { titulo, detalhe, prazo in
                painel.aplicarAcaoNaPendencia(.editar(titulo: titulo, detalhe: detalhe, prazo: prazo), em: pendencia.id)
            }
        }
        .sheet(item: $adiando) { pendencia in
            AdiarPendenciaSheet(pendencia: pendencia) { data in
                painel.aplicarAcaoNaPendencia(.adiar(ate: data), em: pendencia.id)
            }
        }
    }

    @ViewBuilder
    private func grupo(_ titulo: String, _ itens: [Pendencia], agora: Date) -> some View {
        if !itens.isEmpty {
            Section("\(titulo) (\(itens.count))") {
                ForEach(itens) { item in
                    linha(item, agora: agora)
                }
            }
        }
    }

    private func linha(_ item: Pendencia, agora: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Label(item.titulo, systemImage: item.tipo.icone)
                    .font(.callout.weight(.medium))
                    .strikethrough(item.situacao == .feita)
                    .textSelection(.enabled)
                if item.pessoal {
                    Image(systemName: "lock").font(.caption2).foregroundStyle(.secondary).help("Pessoal")
                }
                Spacer()
                acoes(item, agora: agora)
            }
            if !item.detalhe.isEmpty {
                Text(item.detalhe).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text(metadados(item, agora: agora))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if let motivo = item.motivo, !motivo.isEmpty {
                Text(motivo).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func acoes(_ item: Pendencia, agora: Date) -> some View {
        HStack(spacing: 6) {
            switch item.situacao {
            case .sugerida:
                Button("Confirmar") { painel.aplicarAcaoNaPendencia(.confirmar, em: item.id) }
                    .buttonStyle(.borderedProminent)
                Button("Editar") { editando = item }
                Button("Descartar") { painel.aplicarAcaoNaPendencia(.descartar(motivo: nil), em: item.id) }
            case .aberta:
                Button("Feita") { painel.aplicarAcaoNaPendencia(.concluir(motivo: nil), em: item.id) }
                Menu("Adiar") {
                    Button("Amanhã") {
                        if let amanha = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: agora)) {
                            painel.aplicarAcaoNaPendencia(.adiar(ate: amanha), em: item.id)
                        }
                    }
                    Button("Em 3 dias") {
                        if let tres = Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.startOfDay(for: agora)) {
                            painel.aplicarAcaoNaPendencia(.adiar(ate: tres), em: item.id)
                        }
                    }
                    Button("Na próxima semana") {
                        if let semana = Calendar.current.date(byAdding: .day, value: 7, to: Calendar.current.startOfDay(for: agora)) {
                            painel.aplicarAcaoNaPendencia(.adiar(ate: semana), em: item.id)
                        }
                    }
                    Divider()
                    Button("Escolher data…") { adiando = item }
                }
                Button("Editar") { editando = item }
                Button("Descartar") { painel.aplicarAcaoNaPendencia(.descartar(motivo: nil), em: item.id) }
            case .feita:
                Button("Reabrir") { painel.aplicarAcaoNaPendencia(.reabrir, em: item.id) }
            case .descartada:
                EmptyView()
            }
        }
        .controlSize(.small)
    }

    private func metadados(_ item: Pendencia, agora: Date) -> String {
        var partes: [String] = [item.tipo.titulo]
        if !item.pessoas.isEmpty { partes.append("com \(item.pessoas.joined(separator: ", "))") }
        if let projeto = item.projeto { partes.append(projeto) }
        if let prazo = item.prazo {
            partes.append("prazo \(prazo.formatted(date: .numeric, time: .omitted))")
        }
        if item.tipo == .meDevem, item.situacao == .aberta {
            let dias = painel.pendencias.diasDeEspera(item, em: agora)
            partes.append(dias == 1 ? "esperando há 1 dia útil" : "esperando há \(dias) dias úteis")
        }
        if let ate = item.esperarAte, ate > agora {
            partes.append("adiada até \(ate.formatted(date: .numeric, time: .omitted))")
        }
        partes.append("desde \(item.desde.formatted(date: .numeric, time: .omitted))")
        partes.append(item.procedencia.origem.rotulo)
        return partes.joined(separator: " · ")
    }
}

private extension GruposDePendencias {
    var vazio: Bool {
        paraConfirmar.isEmpty && atrasadas.isEmpty && hoje.isEmpty
            && esperandoResposta.isEmpty && proximas.isEmpty && feitasRecentes.isEmpty
    }
}

private extension Pendencia.Tipo {
    var icone: String {
        switch self {
        case .euDevo: "checkmark.circle"
        case .meDevem: "hourglass"
        case .prazo: "calendar.badge.clock"
        case .revisao: "eye"
        }
    }
}

private struct EditarPendenciaSheet: View {
    let pendencia: Pendencia
    let salvar: (String, String, Date?) -> Void
    @Environment(\.dismiss) private var fechar
    @State private var titulo: String
    @State private var detalhe: String
    @State private var temPrazo: Bool
    @State private var prazo: Date

    init(pendencia: Pendencia, salvar: @escaping (String, String, Date?) -> Void) {
        self.pendencia = pendencia
        self.salvar = salvar
        _titulo = State(initialValue: pendencia.titulo)
        _detalhe = State(initialValue: pendencia.detalhe)
        _temPrazo = State(initialValue: pendencia.prazo != nil)
        _prazo = State(initialValue: pendencia.prazo ?? .now)
    }

    var body: some View {
        Form {
            TextField("Título", text: $titulo)
            TextField("Detalhe", text: $detalhe, axis: .vertical).lineLimit(2...6)
            Toggle("Tem prazo", isOn: $temPrazo)
            if temPrazo {
                DatePicker("Prazo", selection: $prazo, displayedComponents: .date)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar") {
                    salvar(titulo, detalhe, temPrazo ? prazo : nil)
                    fechar()
                }
                .buttonStyle(.borderedProminent)
                .disabled(titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
    }
}

private struct AdiarPendenciaSheet: View {
    let pendencia: Pendencia
    let salvar: (Date) -> Void
    @Environment(\.dismiss) private var fechar
    @State private var ate: Date

    init(pendencia: Pendencia, salvar: @escaping (Date) -> Void) {
        self.pendencia = pendencia
        self.salvar = salvar
        let amanha = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now.addingTimeInterval(86_400)
        _ate = State(initialValue: pendencia.esperarAte ?? amanha)
    }

    var body: some View {
        Form {
            Text("Adiar \"\(pendencia.titulo)\"").font(.headline)
            DatePicker("Esperar até", selection: $ate, in: Date.now..., displayedComponents: .date)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Adiar") {
                    salvar(ate)
                    fechar()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
    }
}
#endif
