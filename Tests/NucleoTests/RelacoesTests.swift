import Foundation
import Testing
@testable import Dominio

struct RelacoesTests {
    private struct Item {
        let referencia: ReferenciaDeItem
        let pessoas: [String]
        let texto: String
    }

    private func termos(_ texto: String) -> Set<String> { Set(Termos.de(texto, maximo: .max)) }

    private func normal(_ nome: String) -> String {
        nome.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func itens(_ retrato: RetratoDaMemoria) -> [Item] {
        var itens = Decisoes.encontrar(em: retrato, pergunta: nil, projeto: nil, periodo: nil, limite: .max).decisoes
            .map { Item(referencia: $0.referencia, pessoas: $0.pessoas, texto: "\($0.texto) \($0.justificativa ?? "")") }
        itens += retrato.episodios.filter { $0.tipo != .decisao }
            .map { Item(referencia: $0.referencia, pessoas: $0.pessoas, texto: ([$0.titulo, $0.resumo] + $0.decisoes).joined(separator: " ")) }
        itens += retrato.topicos.filter { $0.projeto == nil || $0.secao != "Decisões" }
            .map { Item(referencia: $0.referencia, pessoas: [], texto: $0.texto) }
        itens += retrato.pendencias.map { Item(referencia: $0.referencia, pessoas: $0.pessoas, texto: "\($0.titulo) \($0.detalhe)") }
        itens += retrato.registros.map {
            Item(referencia: $0.referencia, pessoas: [], texto: $0.evento.autorConfiavel ? "\($0.evento.titulo) \($0.detalhe.prefix(400))" : "")
        }
        for plano in retrato.planos {
            itens += plano.etapas.map {
                Item(referencia: plano.referencia(da: $0), pessoas: [], texto: "\($0.resultadoEsperado) \($0.motivo ?? "")")
            }
        }
        itens += retrato.hipoteses.map { Item(referencia: $0.referencia, pessoas: $0.pessoas, texto: "\($0.texto) \($0.comoConfirmar)") }
        return itens
    }

    private func ligado(_ texto: String, _ consulta: String) -> Bool {
        let procurados = termos(consulta)
        return !procurados.isEmpty && procurados.intersection(termos(texto)).count >= min(procurados.count, 2)
    }

    private func cabe(_ item: Item, em alvo: AlvoDaRelacao) -> Bool {
        switch alvo {
        case .pessoa(let nome): item.pessoas.contains { normal($0) == normal(nome) }
        case .projeto(let projeto): item.referencia.projeto == projeto
        case .tema(let tema): ligado(item.texto, tema)
        case .hipotese(let hipotese):
            item.referencia.id != hipotese.id.uuidString
                && (ligado(item.texto, "\(hipotese.texto) \(hipotese.comoConfirmar)")
                    || (hipotese.projeto != nil && item.referencia.projeto?.description == hipotese.projeto)
                    || item.pessoas.contains { nome in hipotese.pessoas.contains { normal($0) == normal(nome) } })
        }
    }

    private func motivoVale(_ motivo: String, _ item: Item, _ alvo: AlvoDaRelacao) -> Bool {
        if motivo.hasPrefix("cita ") {
            let nome = normal(String(motivo.dropFirst(5)))
            let procurados: [String] = switch alvo {
            case .pessoa(let pessoa): [pessoa]
            case .hipotese(let hipotese): hipotese.pessoas
            default: []
            }
            return item.pessoas.contains { normal($0) == nome } && procurados.contains { normal($0) == nome }
        }
        if motivo == "do projeto" {
            return switch alvo {
            case .projeto(let projeto): item.referencia.projeto == projeto
            case .hipotese(let hipotese): item.referencia.projeto?.description == hipotese.projeto
            default: false
            }
        }
        guard motivo.hasPrefix("palavras em comum: ") else { return false }
        let consulta: String
        switch alvo {
        case .tema(let tema): consulta = tema
        case .hipotese(let hipotese): consulta = "\(hipotese.texto) \(hipotese.comoConfirmar)"
        default: return false
        }
        let palavras = motivo.dropFirst("palavras em comum: ".count).components(separatedBy: ", ")
        return ligado(item.texto, consulta) && palavras.allSatisfy { termos(consulta).contains($0) && termos(item.texto).contains($0) }
    }

    /// Property 12: cada Relação tem o motivo que diz ter.
    @Test func propriedade12CadaRelacaoTemOMotivoQueDizTer() {
        var tiposVistos: Set<Int> = []
        verificarPropriedade("Property 12: cada Relação tem o motivo que diz ter") { g in
            tiposVistos.insert(verificar(&g))
        }
        #expect(tiposVistos == [0, 1, 2, 3])
    }

    /// Confere um caso e devolve a forma como o alvo foi interpretado. O corpo fica fora do closure porque o compilador
    /// aborta (passe SendNonSendable) com ele dentro.
    private func verificar(_ g: inout Gerador) -> Int {
        let retrato = g.retratoDaMemoria()
        let pedido: String = switch g.inteiro(em: 0...5) {
        case 0: "h\(g.inteiro(em: 1...9))"
        case 1: g.repositorioDoAcervo().description
        case 2: "  " + g.escolher(Gerador.pessoasDoAcervo).uppercased()
        case 3: "quem\(g.inteiro(em: 1...9))/nada"
        case 4: g.escolher(Gerador.vocabulario)
        default: g.termosDoAcervo(2...3)
        }
        let limite = g.inteiro(em: 1...40)
        let semente: Comment = "semente \(g.semente), alvo \(pedido)"
        let todos = itens(retrato)
        let alvo = Relacoes.interpretar(pedido, em: retrato)

        // A primeira forma que se aplica.
        let aparado = pedido.trimmingCharacters(in: .whitespacesAndNewlines)
        let hipotese = retrato.hipoteses.first { $0.codigo == aparado.uppercased() }
        let comItens = todos.contains { $0.referencia.projeto?.description.lowercased() == aparado.lowercased() }
            || retrato.prsDoAgente.contains { $0.repositorio.description == aparado }
            || retrato.acompanhamentos.contains { $0.projeto?.description == aparado }
        let citada = todos.contains { item in item.pessoas.contains { normal($0) == normal(aparado) } }
        let forma: Int
        switch alvo {
        case .hipotese(let achada):
            forma = 0
            #expect(achada.id == hipotese?.id, semente)
        case .projeto(let projeto):
            forma = 1
            #expect(hipotese == nil && comItens && projeto.description.lowercased() == aparado.lowercased(), semente)
        case .pessoa(let nome):
            forma = 2
            #expect(hipotese == nil && !comItens && citada && normal(nome) == normal(aparado), semente)
        case .tema(let tema):
            forma = 3
            #expect(hipotese == nil && !comItens && !citada && tema == aparado, semente)
        }

        let mapa = Relacoes.mapear(alvo, em: retrato, limite: limite)
        let cabem = todos.filter { cabe($0, em: alvo) }.sorted { ReferenciaDeItem.antes($0.referencia, $1.referencia) }
        #expect(mapa.total == cabem.count, semente)
        #expect(mapa.relacoes.map(\.referencia.id) == cabem.prefix(limite).map(\.referencia.id), semente)
        for (relacao, item) in zip(mapa.relacoes, cabem) {
            #expect(motivoVale(relacao.motivo, item, alvo), "semente \(g.semente), motivo \(relacao.motivo)")
        }

        var pessoas: [String: Int] = [:]
        var projetos: [Repositorio: Int] = [:]
        for item in cabem {
            for nome in Set(item.pessoas.map(normal)) { pessoas[nome, default: 0] += 1 }
            if let projeto = item.referencia.projeto { projetos[projeto, default: 0] += 1 }
        }
        if case .pessoa(let nome) = alvo { pessoas[normal(nome)] = nil }
        if case .projeto(let projeto) = alvo { projetos[projeto] = nil }
        #expect(
            mapa.pessoas.map { "\(normal($0.chave)) \($0.itens)" }
                == pessoas.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map { "\($0.key) \($0.value)" },
            semente
        )
        #expect(
            mapa.projetos.map { "\($0.chave) \($0.itens)" }
                == projetos.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.description < $1.key.description }
                .map { "\($0.key) \($0.value)" },
            semente
        )
        return forma
    }
}
