#if os(macOS)
import Dominio
import SwiftUI

/// Liga e desliga os Momentos e a Chamada livre, mostra o que o assistente aprendeu pelas suas reações e lista as chamadas.
struct IniciativaView: View {
    let painel: Painel
    @Environment(\.openWindow) private var abrirJanela

    private var memoria: MemoriaDaIniciativa { painel.iniciativa.memoria }
    private var preferencias: Preferencias { painel.iniciativa.preferencias }

    private static let momentos: [Momento] = [.manha, .reuniao, .fimDoDia, .semana]

    var body: some View {
        Form {
            Section("Momentos") {
                if !painel.temIniciativa, painel.erroDaIniciativa == nil {
                    Text("Os momentos precisam do assistente, que está desligado em Conexões.").foregroundStyle(.secondary)
                }
                ForEach(Self.momentos, id: \.self) { momento in
                    linhaMomento(momento)
                }
            }

            Section("Chamada livre") {
                Toggle("O assistente pode me chamar", isOn: Binding(get: { memoria.ligada }, set: { painel.ligarIniciativa($0) }))
                    .disabled(!painel.temIniciativa)
                if let ajustes = painel.ajustesDaIniciativa {
                    let limiteAtual = preferencias.limiteDoDia(base: ajustes.chamadasPorDia)
                    Text("""
                        A cada \(Int(ajustes.intervalo / 60)) minutos, \(ajustes.horario), ele olha o que mudou: a agenda das próximas 12 horas, os \
                        e-mails novos, as pendências e seguimentos do Vigia, o que o agente fez e o nome dos arquivos novos em Downloads e na Mesa\
                        \(painel.tela.diario.ligado ? ", com os resumos do que você fez na tela hoje e a sua rotina" : ""). \
                        Se houver novidade, isso vai para o Claude, que usa o seu plano, não muda nada e só te chama com algo pronto, até \
                        \(limiteAtual) \(limiteAtual == 1 ? "vez" : "vezes") por dia.
                        """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else if painel.erroDaIniciativa == nil {
                    Text("Ela precisa do assistente, que está desligado em Conexões.").foregroundStyle(.secondary)
                }
                if memoria.ligada { situacao }
            }

            Section("O que ele aprendeu") {
                if preferencias.motivos.isEmpty {
                    Text("Ainda não há reações suficientes para ajustar assuntos, horários ou volume.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(preferencias.motivos, id: \.self) { motivo in
                        Label(motivo, systemImage: "sparkles")
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                HStack {
                    Text("As preferências saem só das suas reações (abrir, responder, Útil, Não ajudou e Agora não).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Esquecer o que aprendeu") { painel.esquecerAprendizado() }
                        .controlSize(.small)
                        .disabled(!painel.temIniciativa)
                }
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

    private func linhaMomento(_ momento: Momento) -> some View {
        let estado = memoria.momentos[momento] ?? EstadoDoMomento()
        let recusas = preferencias.recusasSeguidas(momento)
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(momento.rotulo, isOn: Binding(
                get: { estado.ligado },
                set: { painel.ligarMomento(momento, $0) }
            ))
            .disabled(!painel.temIniciativa)

            if let horario = horario(de: momento) {
                Text(horario).font(.caption).foregroundStyle(.secondary)
            }
            if let falha = estado.falha {
                Label(falha, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            } else if let motivo = estado.motivo {
                Text(motivo).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if estado.ligado, recusas >= 5 {
                HStack {
                    Label("Você recusou \(recusas) vezes seguidas. Quer desligar este momento?", systemImage: "hand.thumbsdown")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Desligar") { painel.ligarMomento(momento, false) }
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func horario(de momento: Momento) -> String? {
        guard let ajustes = painel.ajustesDosMomentos else { return nil }
        switch momento {
        case .manha:
            let d = ajustes.manha.descricao
            return d.prefix(1).uppercased() + d.dropFirst()
        case .reuniao:
            let min = Int(ajustes.antecedencia / 60)
            return "Até \(min) minutos antes de reuniões com participantes (até \(ajustes.preparacoesPorDia) por dia)"
        case .fimDoDia:
            let d = ajustes.fimDoDia.descricao
            return d.prefix(1).uppercased() + d.dropFirst()
        case .semana:
            let d = ajustes.semana.descricao
            return d.prefix(1).uppercased() + d.dropFirst()
        case .livre:
            return nil
        }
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
            VStack(alignment: .leading, spacing: 2) {
                Text(chamada.titulo).textSelection(.enabled)
                Text(detalhe(chamada)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if painel.conversas.retrato.chats.contains(where: { $0.id == chamada.conversa }) {
                Button("Abrir") {
                    painel.conversas.responder(chamada.conversa)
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

    private func detalhe(_ chamada: Chamada) -> String {
        var partes = [Rotina.quando(chamada.quando, agora: .now), (chamada.momento ?? .livre).rotulo]
        if let assunto = chamada.assunto { partes.append(assunto.titulo) }
        if let avaliacao = chamada.avaliacao {
            partes.append(avaliacao ? "Útil" : "Não ajudou")
        }
        return partes.joined(separator: " · ")
    }
}
#endif
