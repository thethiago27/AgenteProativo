import Foundation
import Testing
@testable import Dominio

@Suite struct PerfilTests {
    private let antes = Date(timeIntervalSince1970: 1_000)
    private let depois = Date(timeIntervalSince1970: 2_000)

    private func item(_ categoria: Perfil.Categoria, _ texto: String, em data: Date? = nil) -> Perfil.Item {
        Perfil.Item(categoria: categoria, texto: texto, origem: .voce, criado: data ?? antes)
    }

    @Test func aTarefaSoRecebeOTrabalhoEOAssistenteRecebeTudo() {
        let perfil = Perfil(itens: [
            item(.pessoas, "A Ana é a sócia"), item(.trabalho, "Prefere mudanças pequenas"), item(.gostos, "Café sem açúcar"),
            item(.trabalho, "Testa antes de\n  publicar"),
        ])
        #expect(perfil.texto(para: .tarefa) == "- Prefere mudanças pequenas\n- Testa antes de publicar")
        #expect(perfil.texto(para: .assistente) == """
            Gostos:
            - Café sem açúcar

            Pessoas importantes:
            - A Ana é a sócia

            Trabalho:
            - Prefere mudanças pequenas
            - Testa antes de publicar
            """)
        #expect(Perfil().texto(para: .assistente).isEmpty && Perfil().texto(para: .tarefa).isEmpty)
    }

    @Test func oTetoNaoDeixaUmaCategoriaCalarAsOutras() {
        let muitos = (1...200).map { item(.trabalho, "regra \($0) " + String(repeating: "x", count: 80), em: Date(timeIntervalSince1970: Double($0))) }
        let perfil = Perfil(itens: muitos + [item(.irritacoes, "Reunião sem pauta", em: Date(timeIntervalSince1970: 0))])

        let assistente = perfil.texto(para: .assistente)
        #expect(assistente.count <= Perfil.maximoParaOAssistente)
        #expect(assistente.contains("O que irrita:\n- Reunião sem pauta"))
        // Os mais novos ficam.
        #expect(assistente.contains("regra 200 ") && !assistente.contains("regra 1 "))

        let tarefa = perfil.texto(para: .tarefa)
        #expect(tarefa.count <= Perfil.maximoParaTarefa)
        #expect(tarefa.hasPrefix("- regra 1 "))
    }

    @Test func importaOsTopicosSemFontesNemTitulos() {
        let markdown = """
            # Perfil de trabalho

            ## Ferramentas
            - Usa SwiftPM e Swift Testing [3][17]
            * Prefere scripts em bash
              curtos, com set -euo pipefail [2]
            1. Revisa o diff antes do commit

            Escreve commits em português. [5]

            ## Fontes

            [2] /Users/eu/.claude/CLAUDE.md
            [3] /Users/eu/notas.md
            """
        let itens = Perfil.importar(markdown, em: antes)
        #expect(itens.map(\.texto) == [
            "Usa SwiftPM e Swift Testing", "Prefere scripts em bash curtos, com set -euo pipefail", "Revisa o diff antes do commit",
            "Escreve commits em português.",
        ])
        #expect(itens.allSatisfy { $0.categoria == .trabalho && $0.origem == .destilado && $0.criado == antes })
    }

    @Test func aPropostaNovaTrocaSoODestilado() {
        var perfil = Perfil(itens: Perfil.importar("- antigo", em: antes) + [item(.trabalho, "meu"), item(.gostos, "chá")])
        perfil.trocarDestilados(por: Perfil.importar("- novo", em: depois))
        #expect(perfil.itens.map(\.texto) == ["meu", "chá", "novo"])
    }

    @Test func editarDeixaOItemSeuEOcultaSegredos() throws {
        var perfil = Perfil(itens: Perfil.importar("- Usa Swift Testing", em: antes))
        let id = perfil.itens[0].id

        // Sem mudança, o item continua de onde veio.
        try perfil.editar(id, texto: "  Usa Swift   Testing ", quando: depois)
        #expect(perfil.itens[0].origem == .destilado && perfil.itens[0].atualizado == nil)

        try perfil.editar(id, texto: "Usa Swift Testing com a chave ghp_\(String(repeating: "a1B2c3D4", count: 6))", quando: depois)
        #expect(perfil.itens[0].texto == "Usa Swift Testing com a chave [segredo]")
        #expect(perfil.itens[0].origem == .voce && perfil.itens[0].atualizado == depois && perfil.itens[0].criado == antes)

        try perfil.editar(id, texto: "Usa Swift Testing", categoria: .gostos, quando: depois)
        #expect(perfil.itens(de: .gostos).map(\.texto) == ["Usa Swift Testing"])

        // Texto vazio apaga.
        try perfil.editar(id, texto: " \n ", quando: depois)
        #expect(perfil.itens.isEmpty)
    }

    @Test func acrescentarRespeitaOTetoENaoRepete() throws {
        var perfil = Perfil()
        #expect(try perfil.acrescentar("Café sem açúcar", em: .gostos, origem: .voce, quando: antes) != nil)
        #expect(try perfil.acrescentar("café sem acucar.", em: .gostos, origem: .voce, quando: depois) == nil)
        #expect(try perfil.acrescentar("café sem acucar.", em: .rotina, origem: .voce, quando: depois) != nil)
        #expect(try perfil.acrescentar("   ", em: .gostos, origem: .voce, quando: depois) == nil)
        #expect(throws: Perfil.ItemGrande.self) {
            try perfil.acrescentar(String(repeating: "a", count: Perfil.maximoDoItem + 1), em: .gostos, origem: .voce, quando: depois)
        }
        let id = perfil.itens[0].id
        #expect(throws: Perfil.ItemGrande.self) { try perfil.editar(id, texto: String(repeating: "b", count: 600), quando: depois) }
        #expect(perfil.itens.map(\.texto) == ["Café sem açúcar", "café sem acucar."])
    }

    @Test func anotarNuncaApagaNemRepeteEDesfazerRespeitaOQueVoceMudou() throws {
        var perfil = Perfil(itens: [item(.gostos, "Prefere café")])
        let cafe = perfil.itens[0]
        let conversa = Perfil.Origem.conversa(id: UUID())
        let feitas = perfil.anotar([
            Perfil.Fato(categoria: .gostos, texto: "Agora prefere chá", substitui: cafe.id),
            Perfil.Fato(categoria: .rotina, texto: "prefere chá"),
            Perfil.Fato(categoria: .pessoas, texto: "A senha do banco é ghp_\(String(repeating: "a1B2c3D4", count: 6))"),
            Perfil.Fato(categoria: .pessoas, texto: "   "),
            Perfil.Fato(categoria: .objetivos, texto: "Correr 10 km", substitui: UUID()),
        ] + (1...10).map { Perfil.Fato(categoria: .gostos, texto: "extra \($0)") }, origem: conversa, quando: depois)

        // Até cinco fatos por fala. O vazio e o repetido ficam de fora, e o id que não existe vira item novo.
        #expect(perfil.itens.map(\.texto) == ["Agora prefere chá", "prefere chá", "A senha do banco é [segredo]", "Correr 10 km"])
        #expect(feitas.map(\.antes) == [cafe, nil, nil, nil])
        #expect(perfil.itens[0].origem == conversa && perfil.itens[0].atualizado == depois)

        let voltou = perfil.desfazer(feitas[0])
        #expect(voltou && perfil.itens[0] == cafe)
        // Você mexeu depois: o item é seu.
        try perfil.editar(feitas[1].item.id, texto: "Prefere chá verde", quando: depois)
        let voltouDeNovo = perfil.desfazer(feitas[1])
        #expect(!voltouDeNovo)
        #expect(perfil.itens.map(\.texto).contains("Prefere chá verde"))
    }

    @Test func abreUmPerfilSoComOsCamposObrigatorios() throws {
        let json = #"""
            {"itens":[
              {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","categoria":"rotina","texto":"Acorda às 6h","origem":{"conversaInicial":{}},"criado":0},
              {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","categoria":"pessoas","texto":"Bia","origem":{"conversa":{"id":"8F9619FF-8B86-D011-B42D-00C04FC964FF"}},"criado":0},
              {"id":"9F9619FF-8B86-D011-B42D-00C04FC964FF","categoria":"gostos","texto":"Jazz","origem":{"doMac":{"fonte":"agenda"}},"criado":0}
            ]}
            """#
        let perfil = try JSONDecoder().decode(Perfil.self, from: Data(json.utf8))
        #expect(perfil.itens.map(\.texto) == ["Acorda às 6h", "Bia", "Jazz"])
        #expect(perfil.itens.map(\.origem) == [.conversaInicial, .conversa(id: UUID(uuidString: "8F9619FF-8B86-D011-B42D-00C04FC964FF")!), .doMac(fonte: "agenda")])
        #expect(perfil.itens.allSatisfy { $0.atualizado == nil })
    }
}
