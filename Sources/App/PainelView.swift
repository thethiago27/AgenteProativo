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
            ForEach(painel.pedidos) { pedido in PedidoView(pedido: pedido) { painel.responder(pedido, $0) } }
            Divider()
            historico
            Divider()
            HStack {
                Text(painel.conhecimento)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
                Button("Fontes…") { abrir("fontes") }.controlSize(.small)
                Button("Perguntar…") { abrir("perguntar") }.controlSize(.small)
            }
            rodape
        }
        .padding(14)
        .frame(width: 400)
    }

    private func abrir(_ janela: String) {
        abrirJanela(id: janela)
        // Sem ícone no Dock, a janela nasceria atrás das outras.
        NSApplication.shared.activate()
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
            Toggle("Abrir no login", isOn: Binding(get: { painel.abreNoLogin }, set: { painel.abrirNoLogin($0) }))
                .toggleStyle(.checkbox)
            Spacer()
            Button("Rodar agora") { painel.rodarAgora() }
            Button("Sair") { painel.sair() }
        }
        .controlSize(.small)
    }
}

private struct PedidoView: View {
    let pedido: Pedido
    let responder: (Resposta) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(pedido.tarefa).font(.caption).foregroundStyle(.secondary)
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
