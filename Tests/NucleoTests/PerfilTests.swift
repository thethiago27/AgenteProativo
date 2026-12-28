import Foundation
import Testing
@testable import Dominio

@Suite struct PerfilTests {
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
        let topicos = Perfil.importarTopicos(markdown)
        #expect(topicos == [
            "Usa SwiftPM e Swift Testing", "Prefere scripts em bash curtos, com set -euo pipefail", "Revisa o diff antes do commit",
            "Escreve commits em português.",
        ])
    }

    @Test func normalizadoOcultaSegredosERespeitaOTeto() throws {
        #expect(try Perfil.normalizado("  Café \n  quente  ") == "Café quente")
        let segredo = "ghp_" + String(repeating: "a1B2c3D4", count: 6)
        #expect(try Perfil.normalizado("chave \(segredo)") == "chave [segredo]")
        #expect(throws: Perfil.ItemGrande.self) {
            try Perfil.normalizado(String(repeating: "a", count: Perfil.maximoDoItem + 1))
        }
    }

    @Test func abreUmPerfilLegadoSoComOsCamposObrigatorios() throws {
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

    @Test func anotacaoAbreFormatoNovoELegado() throws {
        let nova = Perfil.Anotacao(secao: "Gostos", texto: "Chá", antes: "Café")
        let reaberta = try JSONDecoder().decode(Perfil.Anotacao.self, from: JSONEncoder().encode(nova))
        #expect(reaberta == nova)

        let legadaJSON = #"""
            {"item":{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","categoria":"rotina","texto":"Prefere manhã","origem":{"conversaInicial":{}},"criado":0},"desfeita":false}
            """#
        let legada = try JSONDecoder().decode(Perfil.Anotacao.self, from: Data(legadaJSON.utf8))
        #expect(legada.secao == "Rotina" && legada.texto == "Prefere manhã" && legada.antes == nil && !legada.desfeita)
    }
}
