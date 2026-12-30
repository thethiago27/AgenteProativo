#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import SwiftUI

/// Liga e desliga o olhar sobre a tela, mostra tudo o que ele anotou e aprendeu e deixa tirar qualquer parte.
struct TelaView: View {
    let painel: Painel
    @State private var apagandoTudo = false

    private var retrato: Observador.Retrato { painel.tela }
    private var diario: DiarioDaTela { retrato.diario }

    var body: some View {
        Form {
            Section {
                Toggle("Aprender com a minha tela", isOn: Binding(get: { diario.ligado }, set: { painel.ligarTela($0) }))
                    .disabled(painel.erroDaTela != nil || (retrato.impedimento != nil && !diario.ligado))
                explicacao("""
                    A cada \(painel.intervaloDaTela == 1 ? "minuto" : "\(painel.intervaloDaTela) minutos"), o app captura só a janela da frente, o modelo da \
                    Apple neste Mac descreve o que você está fazendo e a imagem é descartada: ela não vai para o disco nem para a internet. O que ele não \
                    consegue garantir é que o resumo nunca cite algo que estava na janela. Feche aqui os apps que você não quer que ele olhe.
                    """)
                if diario.ligado {
                    TimelineView(.everyMinute) { tempo in situacao(tempo.date).frame(maxWidth: .infinity, alignment: .leading) }
                } else if let impedimento = retrato.impedimento {
                    aviso(impedimento, icone: "exclamationmark.triangle")
                }
            }

            if diario.ligado || !diario.blocos.isEmpty {
                Section("Hoje") {
                    if retrato.resumo.hoje.isEmpty { explicacao("Ainda não há nada anotado hoje.") }
                    ForEach(retrato.resumo.hoje, id: \.self) { uso in
                        LabeledContent(uso.descricao) { Text(ResumoDaTela.tempo(uso.minutos)).monospacedDigit() }
                    }
                    if !diario.blocos.isEmpty {
                        DisclosureGroup("Tudo o que ele anotou, de ontem para cá") {
                            ForEach(diario.blocos.reversed().prefix(200)) { bloco in linha(bloco) }
                        }
                    }
                }

                Section("A sua rotina") {
                    if retrato.resumo.habitos.isEmpty {
                        explicacao("Um hábito aparece aqui depois de 3 dias com o mesmo app no mesmo horário.")
                    }
                    ForEach(retrato.resumo.habitos, id: \.self) { habito in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(habito.texto).textSelection(.enabled)
                                Text("Percebido em \(habito.vezes) dias").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if painel.jaSabe(habito) {
                                Text("Na memória").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button("Guardar na memória") { painel.guardarNaMemoria(habito) }
                                    .help("Entra na seção Rotina do MEMORIA.md, que vai ao Claude em todas as conversas")
                            }
                            Button("Esquecer") { painel.esquecer(habito) }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("O que ele não olha") {
                explicacao("""
                    Este app, gerenciadores de senha, as Chaves do Mac, a tela bloqueada e o Mac parado há 3 minutos ficam sempre de fora. Janelas anônimas também, quando o \
                    navegador as identifica no título, o que nem todos fazem: para ter certeza, pause ou tire o navegador.
                    """)
                ForEach(diario.naoOlhar.sorted { $0.value < $1.value }, id: \.key) { pacote, app in
                    LabeledContent(app) { Button("Voltar a olhar") { painel.voltarAOlhar(pacote) }.controlSize(.small) }
                }
                Menu("Não olhar um app…") {
                    ForEach(abertos, id: \.pacote) { app in
                        Button(app.nome) { painel.naoOlhar(app.pacote, app: app.nome) }
                    }
                }
                .help("O que ele já anotou desse app sai junto")
                .disabled(painel.erroDaTela != nil)
            }

            Section("O que vai para fora") {
                explicacao("""
                    Ao Claude vão só os resumos de hoje e a sua rotina, na Chamada livre, se você a ligou em Iniciativa. O uso comum da tela não abre o Claude: só um \
                    problema parado na tela há \(ResumoDaTela.minutosTravada) minutos ou um hábito novo. Os resumos não vão para o Gemini. O Claude é instruído a não pôr isto numa \
                    pesquisa, e o app recusa os endereços que levem um trecho.
                    """)
                HStack {
                    explicacao("Os resumos somem em \(DiarioDaTela.diasDeBlocos) dias. A conta de horas por app fica \(DiarioDaTela.diasDeHoras).")
                    Spacer()
                    Button("Apagar tudo…", role: .destructive) { apagandoTudo = true }
                        .controlSize(.small)
                        .disabled(diario.blocos.isEmpty && diario.horas.isEmpty && diario.esquecidos.isEmpty)
                }
            }

            if let erro = painel.erroDaTela {
                Section { aviso(erro, icone: "exclamationmark.triangle") }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Apagar tudo o que ele viu e aprendeu?", isPresented: $apagandoTudo) {
            Button("Apagar tudo", role: .destructive) { painel.apagarTela() }
        } message: {
            Text("Saem os resumos, a conta de horas e a rotina. O que você guardou na memória continua lá.")
        }
    }

    @ViewBuilder private func situacao(_ agora: Date) -> some View {
        if let impedimento = retrato.impedimento {
            aviso(impedimento, icone: "exclamationmark.triangle")
        } else if retrato.semPermissao {
            HStack {
                aviso("Falta a permissão de gravar a tela. Depois de liberar, reabra o app.", icone: "lock")
                Spacer()
                Button("Abrir Ajustes do Sistema") { painel.abrirPermissaoDaTela() }.controlSize(.small)
            }
        } else if let ate = diario.pausadoAte, ate > agora {
            HStack {
                explicacao("Em pausa. Volta \(Rotina.quando(ate, agora: agora)).")
                Spacer()
                Button("Voltar agora") { painel.pausarTela(ate: nil) }.controlSize(.small)
            }
        } else {
            HStack {
                if let falha = retrato.falha {
                    aviso("Da última vez não consegui olhar: \(falha)", icone: "exclamationmark.triangle")
                } else if let motivo = retrato.motivo {
                    explicacao("Não está olhando agora. \(motivo)")
                } else if let atual = retrato.resumo.atual {
                    explicacao("Agora: \(atual.descricao). \(atual.resumo)")
                } else {
                    explicacao("Esperando a próxima olhada.")
                }
                Spacer()
                Button("Pausar 1 hora") { painel.pausarTela(ate: .now.addingTimeInterval(3_600)) }.controlSize(.small)
            }
        }
    }

    private func linha(_ bloco: BlocoDeTela) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(Rotina.quando(bloco.inicio, agora: .now)), \(ResumoDaTela.tempo(max(1, Int((bloco.duracao / 60).rounded())))): \(bloco.descricao)")
            Text(bloco.resumo).foregroundStyle(.secondary)
        }
        .font(.caption)
        .textSelection(.enabled)
    }

    /// Os apps com janela, menos os que já estão fechados.
    private var abertos: [(pacote: String, nome: String)] {
        let fechados = Set(diario.naoOlhar.keys)
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .filter { !DiscricaoDaTela.fechado($0.0, fechados) }
            .sorted { $0.1 < $1.1 }
    }

    private func explicacao(_ texto: String) -> some View {
        Text(texto).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }

    private func aviso(_ texto: String, icone: String) -> some View {
        Label(texto, systemImage: icone).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
    }
}
#endif
