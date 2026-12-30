#if os(macOS)
import Dominio
import SwiftUI

/// Liga e desliga as visitas do assistente ao Espaço e diz quando elas acontecem.
struct EspacoAjustesView: View {
    let painel: Painel

    private var mundo: Mundo { painel.mundo }

    var body: some View {
        Form {
            Section {
                Toggle("Deixar o assistente visitar o Espaço sozinho", isOn: Binding(get: { mundo.ligado }, set: { painel.ligarEspaco($0) }))
                    .disabled(!painel.temAssistente || painel.erroDoMundo != nil)
                if painel.temAssistente {
                    if let ajustes = painel.ajustesDoEspaco {
                        explicacao("""
                            \(horario(ajustes)), ele entra no Espaço, na janela principal, e imagina algo: constrói, muda ou tira. Cada visita usa o seu plano do \
                            Claude. Ele recebe o mundo como está, o nome e o estado dos seus projetos, a personalidade e a memória dele, e pode procurar nas \
                            suas notas de trabalho. Não vê e-mails, agenda, pendências nem a internet.
                            """)
                    }
                } else {
                    explicacao("As visitas precisam do assistente, que está desligado em Conexões. O Espaço continua na janela principal.")
                }
                Toggle("Avisar quando houver novidade", isOn: Binding(get: { mundo.avisar }, set: { painel.avisarDoEspaco($0) }))
                    .disabled(painel.erroDoMundo != nil)
            }

            Section("Quando") {
                TimelineView(.everyMinute) { tempo in
                    VStack(alignment: .leading, spacing: 6) { situacao(tempo.date) }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    explicacao("Visitar agora não tira a próxima vez. O horário muda em assistente.espaco, no config.json.")
                    Spacer()
                    Button("Visitar agora") { painel.visitarEspacoAgora() }.controlSize(.small).disabled(!painel.podeVisitarEspaco)
                }
            }

            Section("O mundo") {
                explicacao("""
                    Há \(mundo.imaginadas) de \(Mundo.maximoDeCriacoes) criações. O que sai fica guardado por \(Mundo.diasDasGuardadas) dias. Tudo está em mundo.json, só neste \
                    Mac. Numa conversa, você pode pedir algo para o Espaço mesmo com as visitas desligadas.
                    """)
            }

            if painel.erroDoMundo != nil || painel.erroDoHorarioDoEspaco != nil {
                Section {
                    ForEach([painel.erroDoMundo, painel.erroDoHorarioDoEspaco].compactMap(\.self), id: \.self) { erro in
                        Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { painel.lerMundo() }
    }

    @ViewBuilder private func situacao(_ agora: Date) -> some View {
        if painel.visitandoEspaco {
            Label("Ele está lá agora", systemImage: "wand.and.sparkles").font(.caption).foregroundStyle(.secondary)
        }
        if let ultima = mundo.ultimaVisita {
            explicacao("Última visita: \(Rotina.quando(ultima, agora: agora)).")
        } else if !painel.visitandoEspaco {
            explicacao("Ele ainda não fez nenhuma visita.")
        }
        if let motivo = mundo.motivo { explicacao(motivo) }
        if let falha = mundo.falha {
            Label(falha, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
        }
        if let proxima = painel.proximaVisita(em: agora) { explicacao(proxima) }
    }

    private func horario(_ ajustes: AjustesDoEspaco) -> String {
        let descricao = ajustes.horario.descricao
        return descricao.prefix(1).uppercased() + descricao.dropFirst()
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
}
#endif
