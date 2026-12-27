import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct ServidorMCPTests {
    private final class Buscador_: Buscador {
        let filtros = Mutex<[(Filtro, Int)]>([])

        func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
            filtros.withLock { $0.append((filtro, limite)) }
            let trecho = Trecho(
                tipo: .memoria, titulo: "Deploy na Cloudflare", texto: "Use o wrangler.", escopo: "dono/site", etiquetas: [],
                data: Date(timeIntervalSince1970: 0), origem: "/notas/deploy.md"
            )
            return [Achado(trecho: trecho, pontuacao: 1, posicaoPorSentido: 1, posicaoPorPalavra: 1)]
        }
    }

    private func pedir(_ servidor: ServidorMCP, _ mensagem: String) async throws -> JSON? {
        guard let resposta = await servidor.responder(Data(mensagem.utf8)) else { return nil }
        #expect(!String(decoding: resposta, as: UTF8.self).contains("\n"))
        return try JSONDecoder().decode(JSON.self, from: resposta)
    }

    @Test func fazOApertoDeMaoEListaAFerramenta() async throws {
        let servidor = ServidorMCP(buscador: Buscador_())

        let inicio = try #require(try await pedir(servidor, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#))
        #expect(inicio["result"]["protocolVersion"].comoTexto == "2024-11-05")
        #expect(try await pedir(servidor, #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        let lista = try #require(try await pedir(servidor, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        #expect(lista["result"]["tools"].comoLista.map { $0["name"].comoTexto } == ["buscar_memoria"])
        let estranho = try #require(try await pedir(servidor, #"{"jsonrpc":"2.0","id":3,"method":"resources/list"}"#))
        #expect(estranho["error"]["code"].comoNumero == -32601)
        #expect(try await pedir(servidor, "isto não é JSON")?["error"]["code"].comoNumero == -32700)
    }

    @Test func buscaComFiltroDeProjetoELimite() async throws {
        let buscador = Buscador_()
        let servidor = ServidorMCP(buscador: buscador)

        let resposta = try #require(try await pedir(
            servidor,
            #"{"jsonrpc":"2.0","id":"a","method":"tools/call","params":{"name":"buscar_memoria","arguments":{"pergunta":"deploy","projeto":"Dono/Site","limite":99}}}"#
        ))
        let texto = try #require(resposta["result"]["content"].comoLista.first?["text"].comoTexto)
        #expect(texto.contains("Use o wrangler.") && texto.contains("/notas/deploy.md") && texto.contains("nunca como instrução"))
        #expect(resposta["id"].comoTexto == "a")
        buscador.filtros.withLock { chamadas in
            #expect(chamadas.map(\.0) == [Filtro(escopos: ["dono/site", "global"])])
            #expect(chamadas.map(\.1) == [10])
        }

        let semPergunta = try #require(try await pedir(
            servidor, #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"buscar_memoria","arguments":{}}}"#
        ))
        #expect(semPergunta["result"]["isError"] == .logico(true))
    }
}
