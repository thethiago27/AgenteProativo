#if os(macOS)
import Dominio
import SwiftUI

/// Liga e desliga a iniciativa, e mostra as vezes em que o assistente te chamou.
struct IniciativaView: View {
    let painel: Painel
    @Environment(\.openWindow) private var abrirJanela

    private var memoria: MemoriaDaIniciativa { painel.iniciativa.memoria }

    var body: some View {
        Form {
            Section {
                Toggle("O assistente pode me chamar", isOn: Binding(get: { memoria.ligada }, set: { painel.ligarIniciativa($0) }))
                    .disabled(!painel.temIniciativa)
                if let ajustes = painel.ajustesDaIniciativa {
                    Text("""
                        A cada \(Int(ajustes.intervalo / 60)) minutos, \(ajustes.horario), ele olha o que mudou: a agenda das próximas 12 horas, os \
                        e-mails novos, o que o agente fez e o nome dos arquivos novos em Downloads e na Mesa. Se houver novidade, isso vai para \
                        o Claude, que usa o seu plano, não muda nada e só te chama com algo pronto, até \(ajustes.chamadasPorDia) vezes por dia.
                        """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else if painel.erroDaIniciativa == nil {
                    Text("A iniciativa não está disponível: falta o bloco `assistente` no config.json.").foregroundStyle(.secondary)
                }
                if memoria.ligada { situacao }
            }
            if !memoria.chamadas.isEmpty {
                Section("Quando ele te chamou") {
                    ForEach(memoria.chamadas.reversed()) { chamada in linha(chamada) }
                }
            }
            if let erro = painel.erroDaIniciativa {
                Section { Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var situacao: some View {
        if painel.iniciativa.pensando {
            Label("Pensando agora", systemImage: "gearshape.2").font(.caption).foregroundStyle(.secondary)
        } else if let falha = memoria.falha {
            Label(falha, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
        } else if let ultima = memoria.ultima {
            TimelineView(.everyMinute) { tempo in
                Text("Última vez: \(Rotina.quando(ultima, agora: tempo.date))" + (memoria.motivo.map { ", sem te chamar. \($0)" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private func linha(_ chamada: Chamada) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(chamada.titulo).textSelection(.enabled)
                Text(Rotina.quando(chamada.quando, agora: .now)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if painel.conversas.retrato.chats.contains(where: { $0.id == chamada.conversa }) {
                Button("Abrir") {
                    painel.conversas.escolhida = chamada.conversa
                    abrirJanela(id: Janela.principal)
                }
            }
            if chamada.dispensada {
                Text("Dispensada").foregroundStyle(.secondary)
            } else {
                Button("Agora não") { painel.dispensar(chamada.conversa) }.help("Ele não sugere isto de novo")
            }
        }
        .controlSize(.small)
    }
}
#endif
