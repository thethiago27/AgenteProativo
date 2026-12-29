import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

/// Um Item simples, com o que cada teste precisa mudar.
func itemDeTeste(
    _ titulo: String = "Swift 7 saiu", tipo: TipoDeItem = .noticia, temas: [String] = ["Swift"], link: String? = nil, chegou: Date = segundaAs13,
    reacao: Reacao? = nil
) -> ItemDoFeed {
    ItemDoFeed(
        tipo: tipo, titulo: titulo, resumo: "O que mudou.", porque: "Você programa em Swift.", temas: temas,
        link: link ?? "https://swift.org/blog/\(titulo.lowercased().replacingOccurrences(of: " ", with: "-"))", chegou: chegou, curadoria: UUID(),
        reacao: reacao, reagiuEm: reacao.map { _ in chegou }
    )
}

@Suite struct MuralTests {
    private let relogio = Relogio()
    private func mural(_ arquivo: FeedFalso) -> Mural { Mural(arquivo: arquivo, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }) }
    private func item(_ titulo: String, diasAtras: Double = 0, reacao: Reacao? = nil) -> ItemDoFeed {
        itemDeTeste(titulo, chegou: relogio.agora.addingTimeInterval(-diasAtras * 86_400), reacao: reacao)
    }

    @Test func reacoesVistosAbertoEConversaFicamGravados() async throws {
        let (a, b) = (item("a"), item("b"))
        let arquivo = FeedFalso(Feed(ligado: true, itens: [a, b]))
        let mural = mural(arquivo)
        try await mural.verVistos([a.id, b.id])
        try await mural.reagir(.interessa, em: a.id)
        relogio.avancar(60)
        try await mural.reagir(.naoInteressa, em: b.id)
        try await mural.abriu(a.id)
        let conversa = UUID()
        try await mural.ligarConversa(a.id, a: conversa)

        // Quem abre o app depois lê do disco.
        let lido = try await self.mural(arquivo).ler()
        #expect(lido.novos == 0)
        let de = Dictionary(uniqueKeysWithValues: lido.itens.map { ($0.titulo, $0) })
        #expect(de["a"]?.reacao == .interessa && de["a"]?.abertoEm == relogio.agora && de["a"]?.conversa == conversa && de["a"]?.conversaEm == relogio.agora)
        #expect(de["b"]?.reacao == .naoInteressa && de["b"]?.reagiuEm == relogio.agora && de["b"]?.abertoEm == nil)

        // Tocar de novo tira, e tirar o que não há não grava nada.
        try await mural.reagir(.interessa, em: a.id)
        try await mural.tirarReacao(de: b.id)
        #expect(arquivo.atual.itens.allSatisfy { $0.reacao == nil && $0.reagiuEm == nil })
        let gravacoes = arquivo.gravacoes
        try await mural.tirarReacao(de: b.id)
        try await mural.verVistos([a.id])
        #expect(arquivo.gravacoes == gravacoes)
    }

    @Test func umaCuradoriaEntraDeUmaVezComOHorarioDela() async throws {
        var feed = Feed(ligado: true, itens: [item("antigo", diasAtras: 1)], ligadoEm: relogio.agora.addingTimeInterval(-86_400))
        feed.pedirAgora = true
        feed.tentativas = 1
        feed.falha = "caiu"
        let arquivo = FeedFalso(feed)
        let mural = mural(arquivo)
        let ocorrencia = relogio.agora.addingTimeInterval(-600)
        // Aceitos em momentos diferentes, chegam juntos e na ordem.
        try await mural.guardarCuradoria([item("um", diasAtras: 0.02), item("dois", diasAtras: 0.01)], suspeito: true, ocorrencia: ocorrencia)
        let atual = arquivo.atual
        #expect(arquivo.gravacoes == 1)
        #expect(atual.visiveis().map(\.titulo) == ["um", "dois", "antigo"] && atual.novos == 3)
        #expect(atual.itens.suffix(2).allSatisfy { $0.chegou == relogio.agora && $0.visto == nil })
        #expect(atual.ultimaCuradoria == relogio.agora && atual.trouxe == 2 && atual.leuSuspeito && atual.falha == nil && atual.motivo == nil)
        #expect(atual.ultimaOcorrencia == ocorrencia && atual.tentativas == 0 && !atual.pedirAgora)
    }

    @Test func ligarSemItensPedeUmaCuradoriaEDesligarGuardaTudo() async throws {
        let arquivo = FeedFalso()
        let mural = mural(arquivo)
        // Desligado, pedir não faz nada.
        try await mural.pedirAgora()
        #expect(!arquivo.atual.pedirAgora)
        try await mural.ligar(true)
        #expect(arquivo.atual.ligado && arquivo.atual.pedirAgora && arquivo.atual.ligadoEm == relogio.agora)
        try await mural.guardarCuradoria([item("a")], suspeito: false)
        try await mural.reagir(.interessa, em: arquivo.atual.itens[0].id)
        try await mural.avisarItens(false)
        try await mural.ligar(false)
        #expect(!arquivo.atual.ligado && !arquivo.atual.avisar && arquivo.atual.itens.map(\.reacao) == [.interessa])
        try await mural.ligar(true)
        #expect(!arquivo.atual.pedirAgora)
        try await mural.pedirAgora()
        #expect(arquivo.atual.pedirAgora)
    }

    @Test func esquecerRecomecaOAprendizadoEGuardaOsItens() async throws {
        let arquivo = FeedFalso(Feed(ligado: true, itens: (0..<3).map { item("a\($0)", diasAtras: 1, reacao: .interessa) }))
        let mural = mural(arquivo)
        #expect(try await mural.interesses().interesse(tema: "swift") > 0.5)
        try await mural.esquecerAprendizado()
        // Meio é o neutro: ele não sabe nada do tema.
        #expect(try await mural.interesses().interesse(tema: "swift") == 0.5)
        #expect(arquivo.atual.itens.count == 3 && arquivo.atual.itens.allSatisfy { $0.reacao == .interessa })
        #expect(arquivo.atual.aprendizadoDesde == relogio.agora)
    }

    @Test func cadaGravacaoPoda() async throws {
        let velho = item("velho", diasAtras: 91)
        let arquivo = FeedFalso(Feed(itens: [velho, item("curtido", diasAtras: 91, reacao: .interessa), item("novo")]))
        // Só ler não muda o disco.
        let mural = mural(arquivo)
        #expect(try await mural.ler().itens.count == 3)
        #expect(arquivo.gravacoes == 0)
        try await mural.avisarItens(false)
        #expect(arquivo.atual.itens.map(\.titulo) == ["curtido", "novo"] && arquivo.atual.removidos[velho.chaveDoLink] == relogio.agora)
    }

    @Test func oArquivoEstragadoNuncaEhSobrescrito() async throws {
        let arquivo = FeedFalso(Feed(itens: [item("a")]), estragado: true)
        let mural = mural(arquivo)
        await #expect(throws: CocoaError.self) { try await mural.ler() }
        await #expect(throws: CocoaError.self) { try await mural.ligar(true) }
        await #expect(throws: CocoaError.self) { try await mural.guardarCuradoria([item("b")], suspeito: false) }
        await mural.registrar { feed, _ in feed.falha = "x" }
        #expect(arquivo.gravacoes == 0 && arquivo.atual.itens.map(\.titulo) == ["a"])
        // Consertado o arquivo, ele volta sem reabrir o app.
        arquivo.estado.withLock { $0.estragado = false }
        try await mural.ligar(true)
        #expect(arquivo.atual.ligado && arquivo.atual.itens.count == 1)
    }

    @Test func semGravarAMudancaNaoApareceENadaSePerde() async throws {
        let arquivo = FeedFalso(Feed(ligado: true, itens: [item("a")]))
        let mural = mural(arquivo)
        arquivo.semEspaco(true)
        await #expect(throws: CocoaError.self) { try await mural.reagir(.interessa, em: arquivo.atual.itens[0].id) }
        #expect(try await mural.ler().itens[0].reacao == nil)
        // O que o Curador anota vale na memória, com o motivo.
        await mural.registrar { feed, _ in feed.tentativas = 2 }
        let feed = try await mural.ler()
        #expect(feed.tentativas == 2 && feed.falha?.hasPrefix("Não consegui gravar feed.json") == true && arquivo.gravacoes == 0)
    }

    @Test func aTelaRecebeCadaMudanca() async throws {
        let mural = mural(FeedFalso())
        var mudancas = mural.mudancas.makeAsyncIterator()
        try await mural.ler()
        #expect(await mudancas.next()?.ligado == false)
        try await mural.ligar(true)
        #expect(await mudancas.next()?.ligado == true)
    }
}
