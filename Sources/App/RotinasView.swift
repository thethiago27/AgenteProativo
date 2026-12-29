#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

/// O que o app faz sozinho num horário. As rotinas nascem nas conversas; aqui você muda, para e apaga.
struct RotinasView: View {
    let painel: Painel
    @State private var editando: Rotina?
    @State private var apagando: Rotina?
    @State private var historicoDe: Rotina?

    var body: some View {
        Form {
            Section {
                Text("""
                    Peça numa conversa: "me lembre amanhã às 9h de pagar o boleto", "acompanhe dono/repo#42 até ficar pronto" ou "me avise \
                    quando sair o Swift 7". Um lembrete só notifica. Um acompanhamento confere a fonte em código neste Mac sem gastar o plano \
                    a cada verificação. Um alerta e uma pesquisa usam o seu plano do Claude a cada vez.
                    """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Section("Rotinas") {
                if !painel.temRotinas {
                    Text("Elas precisam do assistente, que está desligado em Conexões.").foregroundStyle(.secondary)
                } else if painel.rotinas.isEmpty {
                    Text("Nenhuma ainda.").foregroundStyle(.secondary)
                }
                ForEach(painel.rotinas) { rotina in
                    RotinaView(
                        painel: painel,
                        rotina: rotina,
                        retrato: painel.retratosDeAcompanhamento[rotina.id],
                        previa: painel.previaDeTeste[rotina.id],
                        editar: { editando = rotina },
                        apagar: { apagando = rotina },
                        verHistorico: { historicoDe = rotina }
                    )
                }
            }
            if let erro = painel.erroDasRotinas {
                Section { Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editando) { EditarRotinaView(painel: painel, rotina: $0, retrato: painel.retratosDeAcompanhamento[$0.id]) }
        .sheet(item: $historicoDe) { rotina in
            HistoricoDeAcompanhamentoView(rotina: rotina, retrato: painel.retratosDeAcompanhamento[rotina.id])
        }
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
        case .acompanhamento: "dot.radiowaves.left.and.right"
        }
    }
}

private struct RotinaView: View {
    let painel: Painel
    let rotina: Rotina
    let retrato: RetratoDoAcompanhamento?
    let previa: PreviaDaVerificacao?
    let editar: () -> Void
    let apagar: () -> Void
    let verHistorico: () -> Void

    private var concluidoOuEncerrado: Bool {
        if case .concluido = retrato?.estado { return true }
        return false
    }

    var body: some View {
        TimelineView(.everyMinute) { tempo in
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Label(rotina.titulo, systemImage: rotina.tipo.icone).font(.callout.weight(.medium)).textSelection(.enabled)
                    Spacer()
                    if rotina.tipo == .acompanhamento {
                        botoesDeAcompanhamento(tempo.date)
                    } else {
                        botoesPadrao(tempo.date)
                    }
                }
                .controlSize(.small)

                if rotina.tipo == .acompanhamento, let retrato {
                    detalhesDeAcompanhamento(retrato, agora: tempo.date)
                } else {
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
    }

    @ViewBuilder
    private func botoesPadrao(_ agora: Date) -> some View {
        if podeRenovar(agora) { Button("Renovar") { painel.renovar(rotina) } }
        if rotina.pausada {
            Button("Retomar") { painel.retomar(rotina) }
        } else if !rotina.encerrada {
            Button("Pausar") { painel.pausar(rotina) }
        }
        Button("Editar", action: editar)
        Button("Apagar", action: apagar)
    }

    @ViewBuilder
    private func botoesDeAcompanhamento(_ agora: Date) -> some View {
        // Req 10.10: concluído ou encerrado pelo PR oferece só Histórico e Apagar.
        if concluidoOuEncerrado {
            Button("Histórico", action: verHistorico)
            Button("Apagar", action: apagar)
        } else {
            if case let .parado(motivo) = retrato?.estado {
                if motivo == .contaMudou || motivo == .limiteDeChaves {
                    Button("Recomeçar") { painel.recomecarAcompanhamento(rotina) }
                } else {
                    Button("Tentar de novo") { painel.tentarAcompanhamentoDeNovo(rotina) }
                }
            } else {
                Button("Testar") { painel.testarAcompanhamento(rotina) }
                Button("Executar agora") { painel.executarAcompanhamentoAgora(rotina) }
            }
            Button("Histórico", action: verHistorico)
            if rotina.pausada {
                Button("Retomar") { painel.retomar(rotina) }
            } else if !rotina.encerrada {
                Button("Pausar") { painel.pausar(rotina) }
            }
            Button("Editar", action: editar)
            Button("Apagar", action: apagar)
        }
    }

    @ViewBuilder
    private func detalhesDeAcompanhamento(_ retrato: RetratoDoAcompanhamento, agora: Date) -> some View {
        Text("Alvo: \(retrato.alvo.descricao) · Critério: \(descricaoCriterio(retrato.criterio))")
            .font(.caption).textSelection(.enabled)
        Text("\(estadoTexto(retrato)) · \(situacao(agora))")
            .font(.caption).foregroundStyle(.secondary)
        HStack(spacing: 12) {
            if let leitura = retrato.ultimaLeituraCompleta {
                Text("Última leitura: \(Rotina.quando(leitura, agora: agora))")
            }
            if let mudanca = retrato.ultimaMudanca {
                Text("Última mudança: \(Rotina.quando(mudanca, agora: agora))")
            }
        }
        .font(.caption2).foregroundStyle(.secondary)
        if let silencio = retrato.motivoDoSilencio, !silencio.isEmpty {
            Text("Silêncio: \(silencio)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        if !retrato.condicoesAbertas.isEmpty {
            Text("Condições abertas (\(retrato.condicoesAbertas.count)): " + retrato.condicoesAbertas.map { "\($0.chave.valor) (#\($0.ocorrencia))" }.joined(separator: ", "))
                .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
        }
        if let falhaGravacao = retrato.falhaAoGravar {
            Label(falhaGravacao, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
        }
        let c = retrato.contadores
        Text("Verificações: \(c.verificacoes) · 304: \(c.respostas304) · Mudanças: \(c.mudancas) · Entregas: \(c.entregas) · Análises: \(c.analisesIniciadas)/\(c.analisesConcluidas)")
            .font(.caption2).foregroundStyle(.tertiary)
        if let previa {
            Text("Teste: \(previa.motivo) (abriria \(previa.abriu.count), resolveria \(previa.resolveu.count))")
                .font(.caption2).foregroundStyle(.blue).textSelection(.enabled)
        }
    }

    private func descricaoCriterio(_ criterio: Criterio) -> String {
        switch criterio {
        case .prontoParaRevisao: "Pronto para revisão"
        case .release: "Nova versão estável"
        case .rss: "Itens novos"
        case .pagina(let titulo): "Trecho \"\(titulo)\""
        case .preco(let centavos): "Abaixo de \(centavos) centavos"
        case .email(let participante, _): "Resposta de \(participante)"
        case .reuniao: "Horário ou cancelamento"
        }
    }

    private func estadoTexto(_ retrato: RetratoDoAcompanhamento) -> String {
        if retrato.esperandoCota { return "Esperando cota" }
        if retrato.analisesEsgotadas { return "Análises esgotadas" }
        switch retrato.estado {
        case .ativo: return "Ativo"
        case .pausado: return "Pausado"
        case .esperaDaFonte(_, let m): return "Espera da Fonte (\(m))"
        case .erroPassageiro(let m, _): return "Erro passageiro (\(m))"
        case .parado(.contaMudou): return "Parado: conta mudou"
        case .parado(.semAcesso(let m)): return "Parado: sem acesso (\(m))"
        case .parado(.errosNoMaximo(let m)): return "Parado: erros no máximo (\(m))"
        case .parado(.limiteDeChaves): return "Parado: limite de 10.000 chaves"
        case .parado(.arquivoIlegivel(let arq, let m)): return "Parado: erro ao ler \(arq) (\(m))"
        case .expirado: return "Expirado"
        case .concluido(.prontoParaRevisao), .concluido(.respondido), .concluido(.iniciada): return "Concluído"
        case .concluido(.integrado), .concluido(.fechado): return "Encerrado pelo PR"
        case .concluido(.cancelado): return "Encerrado (cancelado)"
        }
    }

    private var expira: Date? { rotina.expira(painel.limitesDasRotinas) }

    private func podeRenovar(_ agora: Date) -> Bool {
        // Com uma reunião, quem diz quando acaba é ela.
        guard !rotina.umaVez, rotina.acabaEm == nil, !concluidoOuEncerrado else { return false }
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

private struct HistoricoDeAcompanhamentoView: View {
    let rotina: Rotina
    let retrato: RetratoDoAcompanhamento?
    @Environment(\.dismiss) private var fechar

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Histórico — \(rotina.titulo)").font(.headline)
                Spacer()
                Button("Fechar") { fechar() }
            }
            if let execucoes = retrato?.historico, !execucoes.isEmpty {
                List(execucoes.reversed()) { exec in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(exec.origem.rawValue.capitalized) · \(exec.resultado.rawValue)")
                                .font(.callout.weight(.medium))
                            Spacer()
                            Text(exec.fim.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(exec.motivo).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if exec.pedidosAFonte > 0 || exec.respostas304 > 0 || exec.sessoesDoClaude > 0 {
                            Text("Pedidos: \(exec.pedidosAFonte) · 304: \(exec.respostas304) · Claude: \(exec.sessoesDoClaude)" + (exec.consumoDesconhecido ? " (consumo desconhecido)" : exec.consumo.map { " (\($0) tokens)" } ?? ""))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text("Nenhuma execução registrada.").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding()
        .frame(width: 520, height: 400)
    }
}

private struct EditarRotinaView: View {
    let painel: Painel
    let rotina: Rotina
    let retrato: RetratoDoAcompanhamento?
    @Environment(\.dismiss) private var fechar
    @State private var titulo: String
    @State private var objetivo: String
    @State private var data: Date
    @State private var cron: String
    @State private var temFim: Bool
    @State private var fim: Date
    @State private var pedeAnalise: Bool
    @State private var erro: String?

    init(painel: Painel, rotina: Rotina, retrato: RetratoDoAcompanhamento?) {
        self.painel = painel
        self.rotina = rotina
        self.retrato = retrato
        titulo = rotina.titulo
        objetivo = rotina.objetivo
        let proxima = rotina.encerrada ? nil : rotina.cron.proxima(depoisDe: rotina.desde)
        data = max(proxima ?? .now, .now.addingTimeInterval(60))
        cron = rotina.cron.texto
        temFim = rotina.fim != nil
        fim = rotina.fim.map { $0.addingTimeInterval(-1) } ?? .now.addingTimeInterval(30 * 86_400)
        pedeAnalise = retrato?.pedeAnalise ?? false
    }

    var body: some View {
        Form {
            TextField("Título", text: $titulo)
            // Req 10.9: edição de Acompanhamento não muda Alvo nem Critério.
            if rotina.tipo != .acompanhamento {
                TextField(rotina.tipo.usaOClaude ? "O que procurar" : "Texto", text: $objetivo, axis: .vertical).lineLimit(1...8)
            } else {
                Toggle("Pedir análise do Claude quando houver mudança", isOn: $pedeAnalise)
            }
            if rotina.umaVez {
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
        let ate = temFim ? Calendar.current.dateInterval(of: .day, for: fim)?.end : nil
        Task {
            erro = await painel.editar(
                rotina, titulo: titulo, objetivo: objetivo, cron: horario, fim: ate,
                pedeAnalise: rotina.tipo == .acompanhamento ? pedeAnalise : nil
            )
            if erro == nil { fechar() }
        }
    }
}
#endif
