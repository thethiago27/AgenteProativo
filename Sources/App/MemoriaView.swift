#if os(macOS)
import Dominio
import Foundation
import Infra
import Observation
import SwiftUI

/// O que está no índice, para a aba Índice. Só lê.
@MainActor @Observable
final class Acervo {
    private(set) var contagem: [TipoDeTrecho: Int] = [:]
    private(set) var itens: [TipoDeTrecho: [ItemIndexado]] = [:]
    private(set) var erro: String?
    /// Falso até a primeira leitura: antes dela, vazio não quer dizer nada.
    private(set) var lido = false
    private var limites: [TipoDeTrecho: Int] = [:]
    private static let pagina = 100

    func abrir(_ tipo: TipoDeTrecho) {
        guard limites[tipo] == nil else { return }
        limites[tipo] = Self.pagina
        Task { await atualizar() }
    }

    func mostrarMais(_ tipo: TipoDeTrecho) {
        limites[tipo, default: 0] += Self.pagina
        Task { await atualizar() }
    }

    func atualizar() async {
        let limites = limites
        do {
            let hoje = Calendar.current.startOfDay(for: .now)
            let indice = try await Task.detached { try ConhecimentoLocal().indice }.value
            let contagem = try await indice.contagem()
            var itens: [TipoDeTrecho: [ItemIndexado]] = [:]
            for (tipo, limite) in limites { itens[tipo] = try await indice.itens(tipo, limite: limite, hoje: hoje) }
            (self.contagem, self.itens, erro) = (contagem, itens, nil)
        } catch {
            erro = "Não consegui abrir a memória: \(error)"
        }
        lido = true
    }
}

/// O que o Claude pode consultar, por tipo. Mostra o que há, e não o texto: quem lê e procura é o modelo.
struct MemoriaView: View {
    let painel: Painel
    let acervo: Acervo

    /// O que você escreveu vem primeiro, e o pessoal por último.
    private static let ordem: [TipoDeTrecho] = [.memoria, .regra, .estilo, .episodio, .conversa, .solucao, .doc, .email, .evento, .episodioPessoal]

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(painel.conhecimento)
                    Spacer()
                    Button("Conferir agora") { painel.conferirMemoria() }.disabled(painel.indexando)
                }
                Text("O Claude consulta isto quando você conversa. E-mails e agenda nunca chegam às tarefas do agente. Tudo fica neste Mac até ele consultar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let erro = acervo.erro {
                    Label(erro, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                }
            }
            if acervo.lido, acervo.erro == nil, acervo.contagem.isEmpty {
                Text("Nada indexado ainda.").foregroundStyle(.secondary)
            }
            ForEach(Self.ordem.filter { acervo.contagem[$0] != nil }, id: \.self) { tipo in
                GrupoView(tipo: tipo, total: acervo.contagem[tipo] ?? 0, itens: acervo.itens[tipo]) {
                    acervo.abrir(tipo)
                } mostrarMais: {
                    acervo.mostrarMais(tipo)
                }
            }
        }
        .formStyle(.grouped)
        // Ao abrir a aba, e a cada passada da indexação que termina.
        .task(id: painel.indexando) { if !painel.indexando || !acervo.lido { await acervo.atualizar() } }
    }
}

private struct GrupoView: View {
    let tipo: TipoDeTrecho
    let total: Int
    /// Nulo até a primeira vez que você abre o grupo.
    let itens: [ItemIndexado]?
    let abrir: () -> Void
    let mostrarMais: () -> Void
    @State private var aberto = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $aberto) {
                if let itens {
                    ForEach(itens) { ItemView(tipo: tipo, item: $0) }
                    if itens.count < total {
                        Button("Mostrar mais (\(itens.count) de \(total))", action: mostrarMais).buttonStyle(.link)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            } label: {
                LabeledContent { Text(total, format: .number) } label: { Label(tipo.nome, systemImage: tipo.icone) }
            }
            .onChange(of: aberto) { if aberto { abrir() } }
        }
    }
}

private struct ItemView: View {
    let tipo: TipoDeTrecho
    let item: ItemIndexado

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.titulo).lineLimit(1)
            Text(detalhe).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(detalhe)
        .accessibilityElement(children: .combine)
    }

    private var detalhe: String {
        let data = item.data.formatted(date: .numeric, time: .omitted)
        // A origem de um e-mail ou de um dia é só um código.
        if TipoDeTrecho.pessoais.contains(tipo) { return data }
        let onde = item.escopo == Escopo.global ? "todos os projetos" : (item.escopo as NSString).abbreviatingWithTildeInPath
        return [data, onde, (item.origem as NSString).abbreviatingWithTildeInPath].joined(separator: " · ")
    }
}

private extension TipoDeTrecho {
    var nome: String {
        switch self {
        case .memoria: "Notas"
        case .regra: "Regras"
        case .estilo: "Perfil de trabalho"
        case .conversa: "Conversas com assistentes"
        case .solucao: "Problemas resolvidos"
        case .doc: "Documentação"
        case .email: "E-mails"
        case .evento: "Agenda"
        case .episodio: "Diário"
        case .episodioPessoal: "Diário pessoal"
        }
    }

    var icone: String {
        switch self {
        case .memoria: "note.text"
        case .regra: "list.bullet.rectangle"
        case .estilo: "person.text.rectangle"
        case .conversa: "bubble.left.and.bubble.right"
        case .solucao: "wrench.and.screwdriver"
        case .doc: "doc.text"
        case .email: "envelope"
        case .evento: "calendar"
        case .episodio: "book.closed"
        case .episodioPessoal: "book.closed.fill"
        }
    }
}
#endif
