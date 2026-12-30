#if os(macOS)
import Aplicacao
import Dominio
import SwiftUI

struct PainelView: View {
    let painel: Painel
    @Environment(\.openWindow) private var abrirJanela

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            cabecalho
            if let aviso = painel.erro ?? painel.estado.pausa {
                Label(aviso, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }
            if let equipe = painel.estado.equipe, !equipe.isEmpty { EquipeView(equipe: equipe) }
            ForEach(painel.pedidos) { pedido in PedidoView(pedido: pedido) { painel.responder(pedido, $0) } }
            Divider()
            historico
            Divider()
            HStack {
                Button("Conversar") { abrir(Janela.principal) }.buttonStyle(.borderedProminent)
                Spacer()
                Button("Ajustes…") { abrir(Janela.ajustes) }
            }
            .controlSize(.small)
            if painel.tela.diario.ligado { olhandoATela }
            Text(painel.conhecimento)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            rodape
        }
        .padding(14)
        .frame(width: 400)
    }

    /// Enquanto ele olha a tela, isto fica à vista, com a pausa a um clique.
    private var olhandoATela: some View {
        TimelineView(.everyMinute) { tempo in
            let ate = painel.tela.diario.pausadoAte.flatMap { $0 > tempo.date ? $0 : nil }
            HStack {
                Label(
                    ate.map { "Tela em pausa até \(Rotina.quando($0, agora: tempo.date))" }
                        ?? (painel.tela.semPermissao ? "Falta a permissão de gravar a tela" : "Aprendendo com a tela"),
                    systemImage: ate == nil && !painel.tela.semPermissao ? "eye" : "eye.slash"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer()
                Button(ate == nil ? "Pausar 1 hora" : "Voltar a olhar") { painel.pausarTela(ate: ate == nil ? .now.addingTimeInterval(3_600) : nil) }
                    .controlSize(.small)
            }
        }
    }

    private func abrir(_ janela: String) {
        abrirJanela(id: janela)
        // Uma janela que já estava aberta não aparece de novo: precisa vir para a frente.
        NSApplication.shared.virParaFrente()
    }

    private var cabecalho: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(situacao).font(.headline).lineLimit(2)
                Text("\(painel.estado.fila.count) na fila, \(painel.estado.inicios.count) tarefas em 24h")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(painel.estado.pausa == nil ? "Pausar" : "Retomar") { painel.alternarPausa() }
        }
    }

    private var situacao: String {
        if let evento = painel.estado.emAndamento { return evento.titulo }
        if let data = painel.estado.adiadoAte { return "Plano no teto. Volto \(data.formatted(.relative(presentation: .named)))" }
        return painel.estado.pausa == nil ? "De olho" : "Parado"
    }

    @ViewBuilder private var historico: some View {
        if painel.estado.historico.isEmpty {
            Text("Nada por aqui ainda.").foregroundStyle(.secondary)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(painel.estado.historico.prefix(50)) { registro in
                        RegistroView(registro: registro) { painel.desfazer(registro) }
                    }
                }
            }
            .frame(height: 320)
        }
    }

    private var rodape: some View {
        HStack {
            Button("Rodar agora") { painel.rodarAgora() }
            Spacer()
            Button("Sair") { painel.sair() }
        }
        .controlSize(.small)
    }
}

private struct EquipeView: View {
    let equipe: [Subagente]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(equipe) { subagente in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: subagente.simbolo).foregroundStyle(subagente.etapa == .falhou ? .red : .secondary).frame(width: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(subagente.resumo).font(.caption).lineLimit(1)
                        Text(subagente.situacao).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .help([subagente.resumo, subagente.motivo].compactMap(\.self).joined(separator: "\n"))
                .accessibilityElement(children: .combine)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }
}

private extension Subagente {
    var situacao: String { [papel.rawValue, modelo, estado].compactMap(\.self).joined(separator: ", ") }
    var linha: String { "\(rotulo): \(resumo) (\(estado))\(motivo.map { ". " + $0 } ?? "")" }

    private var estado: String {
        switch etapa {
        case .naFila: "na fila"
        case .escolhendo: "escolhendo o modelo"
        case .trabalhando: "trabalhando"
        case .concluido: "terminou"
        case .falhou: "falhou"
        case .cancelado: "interrompido"
        }
    }

    var simbolo: String {
        switch etapa {
        case .naFila: "clock"
        case .escolhendo: "questionmark.circle"
        case .trabalhando: "gearshape.2"
        case .concluido: "checkmark.circle"
        case .falhou: "xmark.circle"
        case .cancelado: "stop.circle"
        }
    }
}

private struct PedidoView: View {
    let pedido: Pedido
    let responder: (Resposta) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text([pedido.repositorio?.description ?? (pedido.conversa == nil ? nil : "Conversa"), pedido.tarefa].compactMap(\.self).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let quem = pedido.quem { Text("Subagente \(quem)").font(.caption.weight(.medium)) }
            Text(pedido.acao).font(.callout.monospaced()).textSelection(.enabled)
            Text(pedido.motivo).font(.caption)
            HStack {
                Button("Permitir uma vez") { responder(.aprovado) }.buttonStyle(.borderedProminent)
                Button("Recusar") { responder(.recusado) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
    }
}

private struct RegistroView: View {
    let registro: Registro
    let desfazer: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: simbolo.nome).foregroundStyle(simbolo.cor).frame(width: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(registro.evento.titulo).font(.callout.weight(.medium)).lineLimit(2)
                Text(registro.detalhe).font(.caption).foregroundStyle(.secondary).lineLimit(4).textSelection(.enabled)
                HStack {
                    Text(registro.quando, format: .relative(presentation: .named)).foregroundStyle(.tertiary)
                    if let url = URL(string: registro.pullRequest?.url ?? registro.evento.url) {
                        Link(registro.pullRequest.map { "PR #\($0.numero)" } ?? "Abrir", destination: url)
                    }
                    if let equipe = registro.subagentes, !equipe.isEmpty {
                        Text(equipe.count == 1 ? "1 subagente" : "\(equipe.count) subagentes")
                            .foregroundStyle(.secondary)
                            .help(equipe.map(\.linha).joined(separator: "\n"))
                    }
                    if registro.situacao == .publicado { Button("Desfazer", action: desfazer).buttonStyle(.link) }
                }
                .font(.caption)
            }
        }
    }

    private var simbolo: (nome: String, cor: Color) {
        switch registro.situacao {
        case .publicado: ("checkmark.circle.fill", .green)
        case .avisado: ("bell.fill", .orange)
        case .falhou: ("xmark.circle.fill", .red)
        case .semMudanca: ("magnifyingglass.circle", .secondary)
        case .ignorado: ("minus.circle", .secondary)
        case .desfeito: ("arrow.uturn.backward.circle", .secondary)
        }
    }
}
#endif
