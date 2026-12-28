#if os(macOS)
import Dominio
import SwiftUI

/// O que o app faz sozinho num horário. As rotinas nascem nas conversas; aqui você muda, para e apaga.
struct RotinasView: View {
    let painel: Painel
    @State private var editando: Rotina?
    @State private var apagando: Rotina?

    var body: some View {
        Form {
            Section {
                Text("""
                    Peça numa conversa: "me lembre amanhã às 9h de pagar o boleto" ou "me avise quando sair o Swift 7; olhe duas vezes por \
                    dia". Um lembrete só notifica. Um alerta e uma pesquisa usam o seu plano do Claude a cada vez, não mudam nada e só \
                    te chamam quando há algo novo. Com o app fechado ou o Mac dormindo, rodam quando voltarem.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section("Rotinas") {
                if !painel.temRotinas {
                    Text("As rotinas estão desligadas: falta o bloco `assistente` no config.json.").foregroundStyle(.secondary)
                } else if painel.rotinas.isEmpty {
                    Text("Nenhuma ainda.").foregroundStyle(.secondary)
                }
                ForEach(painel.rotinas) { rotina in
                    RotinaView(painel: painel, rotina: rotina) { editando = rotina } apagar: { apagando = rotina }
                }
            }
            if let erro = painel.erroDasRotinas {
                Section { Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editando) { EditarRotinaView(painel: painel, rotina: $0) }
        .confirmationDialog("Apagar esta rotina?", isPresented: Binding { apagando != nil } set: { if !$0 { apagando = nil } }, presenting: apagando) { rotina in
            Button("Apagar", role: .destructive) { painel.apagar(rotina) }
        } message: { rotina in
            Text("\"\(rotina.titulo)\" não roda mais.")
        }
    }
}

extension Rotina.Tipo {
    var icone: String {
        switch self {
        case .lembrete: "bell.badge"
        case .alerta: "eye"
        case .pesquisa: "magnifyingglass"
        }
    }
}

private struct RotinaView: View {
    let painel: Painel
    let rotina: Rotina
    let editar: () -> Void
    let apagar: () -> Void

    var body: some View {
        // O relógio anda: "amanhã" vira "hoje" com a janela aberta.
        TimelineView(.everyMinute) { tempo in
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Label(rotina.titulo, systemImage: rotina.tipo.icone).font(.callout.weight(.medium)).textSelection(.enabled)
                    Spacer()
                    if podeRenovar(tempo.date) { Button("Renovar") { painel.renovar(rotina) } }
                    if rotina.pausada {
                        Button("Retomar") { painel.retomar(rotina) }
                    } else if !rotina.encerrada {
                        Button("Pausar") { painel.pausar(rotina) }
                    }
                    Button("Editar", action: editar)
                    Button("Apagar", action: apagar)
                }
                .controlSize(.small)
                if !rotina.objetivo.isEmpty { Text(rotina.objetivo).font(.caption).textSelection(.enabled) }
                Text(situacao(tempo.date)).font(.caption).foregroundStyle(.secondary)
                if painel.rodando == rotina.id {
                    Label("Rodando agora", systemImage: "gearshape.2").font(.caption).foregroundStyle(.secondary)
                } else if let falha = rotina.falha {
                    Label(falha, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                } else if let ultima = rotina.ultimaExecucao {
                    Text("Última vez: \(Rotina.quando(ultima, agora: tempo.date))" + (rotina.ultimoMotivo.map { ", sem aviso. \($0)" } ?? ""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var expira: Date? { rotina.expira(painel.limitesDasRotinas) }

    /// Só quando falta pouco, para o botão não ficar à toa.
    private func podeRenovar(_ agora: Date) -> Bool {
        guard !rotina.umaVez else { return false }
        return rotina.encerrada || expira.map { $0.timeIntervalSince(agora) < 7 * 86_400 } == true
    }

    private func situacao(_ agora: Date) -> String {
        let horario = rotina.horario(agora: agora)
        var partes = [horario.prefix(1).uppercased() + horario.dropFirst()]
        if rotina.encerrada {
            partes = rotina.umaVez ? [painel.rodando == rotina.id ? "Uma vez só" : "Já passou"] : [partes[0], "terminou"]
        } else if rotina.pausada {
            partes.append("pausada")
        } else if !rotina.umaVez {
            if let proxima = rotina.proxima(painel.limitesDasRotinas) { partes.append("próxima \(Rotina.quando(proxima, agora: agora))") }
            if let expira { partes.append("vale até \(expira.formatted(Date.FormatStyle(locale: Locale(identifier: "pt_BR")).day().month(.wide)))") }
        }
        return partes.joined(separator: " · ")
    }
}

private struct EditarRotinaView: View {
    let painel: Painel
    let rotina: Rotina
    @Environment(\.dismiss) private var fechar
    @State private var titulo: String
    @State private var objetivo: String
    /// O que roda uma vez só tem dia e hora. O que se repete tem o cron.
    @State private var data: Date
    @State private var cron: String
    @State private var temFim: Bool
    @State private var fim: Date
    @State private var erro: String?

    init(painel: Painel, rotina: Rotina) {
        self.painel = painel
        self.rotina = rotina
        titulo = rotina.titulo
        objetivo = rotina.objetivo
        let proxima = rotina.encerrada ? nil : rotina.cron.proxima(depoisDe: rotina.desde)
        data = max(proxima ?? .now, .now.addingTimeInterval(60))
        cron = rotina.cron.texto
        temFim = rotina.fim != nil
        fim = rotina.fim.map { $0.addingTimeInterval(-1) } ?? .now.addingTimeInterval(30 * 86_400)
    }

    var body: some View {
        Form {
            TextField("Título", text: $titulo)
            TextField(rotina.tipo.usaOClaude ? "O que procurar" : "Texto", text: $objetivo, axis: .vertical).lineLimit(1...8)
            if rotina.umaVez {
                // O cron não guarda o ano: além de um ano, a data cairia antes.
                DatePicker("Quando", selection: $data, in: Date.now...Date.now.addingTimeInterval(364 * 86_400))
            } else {
                TextField("Horário (cron)", text: $cron).font(.body.monospaced())
                Text(leitura).font(.caption).foregroundStyle(.secondary)
                Toggle("Tem data para acabar", isOn: $temFim)
                if temFim { DatePicker("Último dia", selection: $fim, in: Date.now..., displayedComponents: .date) }
            }
            if let erro { Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { fechar() }.keyboardShortcut(.cancelAction)
                Button("Salvar", action: salvar).keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
    }

    private var leitura: String {
        do { return try ExpressaoCron(cron).descricao } catch { return error.description }
    }

    private func salvar() {
        let horario: ExpressaoCron
        do { horario = try rotina.umaVez ? ExpressaoCron(em: data) : ExpressaoCron(cron) } catch { return erro = error.description }
        // O último dia vale inteiro.
        let ate = temFim ? Calendar.current.dateInterval(of: .day, for: fim)?.end : nil
        Task {
            erro = await painel.editar(rotina, titulo: titulo, objetivo: objetivo, cron: horario, fim: ate)
            if erro == nil { fechar() }
        }
    }
}
#endif
