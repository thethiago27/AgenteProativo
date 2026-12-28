#if os(macOS)
import Aplicacao
import Dominio
import Observation
import SwiftUI

/// A apresentação: as perguntas do app, uma de cada vez, e as sugestões do Mac para marcar.
@MainActor @Observable
final class Apresentacao {
    enum Origem { case agenda, notas }

    /// Nulo depois da última pergunta.
    private(set) var passo: Int? = 0
    var resposta = ""
    /// O que entrou no perfil durante a apresentação.
    private(set) var anotado: [String] = []
    private(set) var sugestoes: [Sugestao] = []
    var marcadas: Set<Sugestao.ID> = []
    private(set) var carregando: Origem?
    private(set) var respondendo = false
    private(set) var erro: String?
    private(set) var aceitas: Int?

    private let painel: Painel

    init(painel: Painel) { self.painel = painel }

    var pergunta: ConversaInicial.Pergunta? { passo.map { ConversaInicial.perguntas[$0] } }

    func responder() {
        guard let pergunta, !respondendo else { return }
        let texto = resposta
        respondendo = true
        Task {
            do {
                let anotacoes = try await painel.conversaInicial.responder(pergunta, com: texto)
                anotado += anotacoes.map(\.texto)
                erro = nil
                avancar()
            } catch {
                erro = "\(error)"
            }
            respondendo = false
        }
    }

    func pular() { avancar() }

    private func avancar() {
        resposta = ""
        guard let atual = passo else { return }
        passo = atual + 1 < ConversaInicial.perguntas.count ? atual + 1 : nil
    }

    func sugerir(_ origem: Origem) {
        guard carregando == nil else { return }
        carregando = origem
        erro = nil
        Task {
            do {
                let novas = try await origem == .agenda ? painel.sugerirPelaAgenda() : painel.sugerirPelasNotas()
                let conhecidas = Set(sugestoes.map(\.id))
                sugestoes += novas.filter { !conhecidas.contains($0.id) }
                if novas.isEmpty { erro = origem == .agenda ? "Nada se repete na agenda dos últimos 90 dias." : "As notas não trouxeram nada." }
            } catch {
                erro = "\(error)"
            }
            carregando = nil
        }
    }

    func aceitar() {
        let escolhidas = sugestoes.filter { marcadas.contains($0.id) }
        Task {
            do {
                aceitas = try await painel.conversaInicial.aceitar(escolhidas)
                sugestoes.removeAll { marcadas.contains($0.id) }
                marcadas = []
            } catch {
                erro = "\(error)"
            }
        }
    }
}

struct ApresentacaoView: View {
    @Bindable var apresentacao: Apresentacao
    let fechar: () -> Void
    @FocusState private var digitando: Bool

    var body: some View {
        Section("Apresentação") {
            if let pergunta = apresentacao.pergunta {
                Text(pergunta.texto).font(.headline)
                TextField("Sua resposta", text: $apresentacao.resposta, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($digitando)
                    .onSubmit { apresentacao.responder() }
                HStack {
                    Text("\((apresentacao.passo ?? 0) + 1) de \(ConversaInicial.perguntas.count)").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if apresentacao.respondendo { ProgressView().controlSize(.small) }
                    Button("Pular") { apresentacao.pular() }
                    Button("Responder") { apresentacao.responder() }
                        .buttonStyle(.borderedProminent)
                        .disabled(apresentacao.resposta.allSatisfy(\.isWhitespace) || apresentacao.respondendo)
                }
                .controlSize(.small)
            } else {
                Text("Agora, o que o Mac já sabe. Só entra o que você marcar.").font(.headline)
                HStack {
                    Button("Sugerir pela agenda") { apresentacao.sugerir(.agenda) }
                    Button("Sugerir pelas notas…") { apresentacao.sugerir(.notas) }
                        .help("Envia as suas notas e pedidos ao Claude Code para o Claude, como o memoria perfil. Usa o seu plano.")
                    if apresentacao.carregando != nil { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Terminar", action: fechar)
                }
                .controlSize(.small)
                .disabled(apresentacao.carregando != nil)
                Text("A agenda fica no Mac. As notas vão para a Anthropic e usam o seu plano. Confira os textos: convites são escritos por outras pessoas.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(apresentacao.sugestoes) { sugestao in
                    Toggle(isOn: Binding {
                        apresentacao.marcadas.contains(sugestao.id)
                    } set: { marcada in
                        if marcada { apresentacao.marcadas.insert(sugestao.id) } else { apresentacao.marcadas.remove(sugestao.id) }
                    }) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sugestao.texto)
                            Text("\(sugestao.categoria.titulo) · \(sugestao.fonte == "agenda" ? "da agenda" : "das notas")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                if !apresentacao.sugestoes.isEmpty {
                    HStack {
                        Spacer()
                        Button("Acrescentar \(apresentacao.marcadas.count) marcadas") { apresentacao.aceitar() }
                            .disabled(apresentacao.marcadas.isEmpty)
                    }
                    .controlSize(.small)
                }
                if let aceitas = apresentacao.aceitas {
                    Text(aceitas == 1 ? "1 tópico entrou na memória." : "\(aceitas) tópicos entraram na memória.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !apresentacao.anotado.isEmpty {
                Text("Anotei: " + apresentacao.anotado.joined(separator: "; ")).font(.caption).foregroundStyle(.secondary)
            }
            if let erro = apresentacao.erro {
                Label(erro, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
        }
        .onAppear { digitando = true }
    }
}
#endif
