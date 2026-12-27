#if os(macOS)
import Aplicacao
import Dominio
import Foundation
import Infra
import Observation
import SwiftUI

/// Uma pergunta à memória. A busca é local; o Claude só é chamado quando você pede.
@MainActor @Observable
final class Pergunta {
    enum Passo { case parado, procurando, respondendo }

    var texto = ""
    var onde = Conversa.Onde.trabalho {
        // Os trechos na tela são do outro lugar: não podem ir junto com a próxima resposta.
        didSet { if onde != oldValue { trocarDeLugar() } }
    }
    private(set) var achados: [Achado]?
    private(set) var resposta: String?
    private(set) var erro: String?
    private(set) var passo = Passo.parado
    /// A pergunta que trouxe os trechos: é ela que vai com eles, não o que estiver no campo.
    private var perguntada = ""
    private var tarefa: Task<Void, Never>?

    private func trocarDeLugar() {
        tarefa?.cancel()
        (achados, resposta, erro, passo) = (nil, nil, nil, .parado)
        procurar()
    }

    func procurar() {
        let pergunta = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pergunta.isEmpty else { return }
        let onde = onde
        perguntada = pergunta
        achados = nil
        comecar(.procurando) {
            let excluidas = try Configuracao.carregar().conhecimento?.pastasExcluidas ?? []
            let achados = try await Conversa(buscador: BuscaSobDemanda(pastasExcluidas: excluidas)).procurar(pergunta, onde: onde)
            return { self.achados = achados }
        }
    }

    func responder() {
        guard let achados, !achados.isEmpty else { return }
        let pergunta = perguntada
        comecar(.respondendo) {
            // Motor próprio: não disputa a conexão com uma tarefa do agente.
            let resposta = try await Configuracao.carregar().comMotorAvulso { motor, pasta in
                try await Conversa.responder(pergunta, com: achados, motor: motor, em: pasta)
            }
            return { self.resposta = resposta }
        }
    }

    /// Uma coisa por vez: o que uma operação abandonada devolver é ignorado.
    private func comecar(_ novo: Passo, _ operacao: @escaping @MainActor () async throws -> () -> Void) {
        tarefa?.cancel()
        resposta = nil
        erro = nil
        passo = novo
        tarefa = Task {
            do {
                let aplicar = try await operacao()
                guard !Task.isCancelled else { return }
                aplicar()
            } catch {
                guard !Task.isCancelled else { return }
                erro = "\(error)"
            }
            passo = .parado
        }
    }
}

struct PerguntarView: View {
    @Bindable var pergunta: Pergunta
    @FocusState private var digitando: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("O que você quer lembrar?", text: $pergunta.texto)
                    .textFieldStyle(.roundedBorder)
                    .focused($digitando)
                    .onSubmit { pergunta.procurar() }
                Button("Procurar") { pergunta.procurar() }
            }
            Picker("Onde procurar", selection: $pergunta.onde) {
                Text("Trabalho").tag(Conversa.Onde.trabalho)
                Text("E-mail e agenda").tag(Conversa.Onde.pessoal)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if let erro = pergunta.erro {
                Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { resultado }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .frame(minWidth: 480, minHeight: 420)
        .onAppear { digitando = true }
    }

    @ViewBuilder private var resultado: some View {
        if pergunta.passo == .procurando {
            ProgressView("Procurando")
        } else if let achados = pergunta.achados {
            if achados.isEmpty {
                Text(pergunta.onde == .trabalho
                    ? "Nada encontrado na memória."
                    : "Nada na agenda nem nos e-mails. Se a pergunta cita um dia, só vale o que é dele. Confira em Fontes… o que está ligado.")
                    .foregroundStyle(.secondary)
            } else {
                resposta(sobre: achados.count)
                ForEach(Array(achados.enumerated()), id: \.offset) { posicao, achado in
                    TrechoView(numero: posicao + 1, trecho: achado.trecho)
                }
            }
        } else if pergunta.erro == nil {
            Text("A busca acontece só no seu Mac.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func resposta(sobre quantos: Int) -> some View {
        if let resposta = pergunta.resposta {
            Text(Self.formatada(resposta, comLinks: pergunta.onde == .trabalho))
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.tint.opacity(0.1), in: .rect(cornerRadius: 8))
        } else if pergunta.passo == .respondendo {
            ProgressView("O Claude está lendo os trechos")
        } else {
            HStack {
                Button("Responder com o Claude") { pergunta.responder() }.buttonStyle(.borderedProminent)
                Text("Envia a pergunta e os \(quantos) trechos abaixo. Usa o seu plano.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Um e-mail mal-intencionado poderia fazer a resposta trazer um link que leva dados no endereço.
    private static func formatada(_ texto: String, comLinks: Bool) -> AttributedString {
        let opcoes = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var formatada = (try? AttributedString(markdown: texto, options: opcoes)) ?? AttributedString(texto)
        if !comLinks { formatada.link = nil }
        return formatada
    }
}

private struct TrechoView: View {
    let numero: Int
    let trecho: Trecho
    @State private var inteiro = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("[\(numero)] \(trecho.tipo.rawValue) · \(trecho.escopo) · \(trecho.data.formatted(date: .numeric, time: .omitted))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(trecho.titulo).font(.callout.weight(.medium)).lineLimit(2)
            Text(trecho.texto).font(.callout).lineLimit(inteiro ? nil : 4).textSelection(.enabled)
            HStack {
                if trecho.texto.count > 280 || trecho.texto.filter(\.isNewline).count > 3 {
                    Button(inteiro ? "Ver menos" : "Ver tudo") { inteiro.toggle() }.buttonStyle(.link)
                }
                Text(trecho.origem).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
            .font(.caption)
        }
    }
}
#endif
