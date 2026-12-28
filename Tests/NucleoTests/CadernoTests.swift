import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct CadernoTests {
    let relogio = Relogio()

    @Test func cadaMudancaEGravadaEAvisada() async throws {
        let arquivo = PerfilFalso()
        let caderno = Caderno(arquivo: arquivo, agora: { [relogio] in relogio.agora })
        var mudancas = caderno.mudancas.makeAsyncIterator()

        let item = try #require(try await caderno.acrescentar("Café", em: .gostos))
        #expect(await mudancas.next()?.itens.map(\.texto) == ["Café"])
        #expect(try arquivo.carregar().itens.first?.criado == relogio.agora)

        try await caderno.editar(item.id, texto: "Chá")
        #expect(await mudancas.next()?.itens.map(\.texto) == ["Chá"])
        #expect(await caderno.texto(para: .assistente) == "Gostos:\n- Chá")
        #expect(await caderno.texto(para: .tarefa) == nil)

        try await caderno.apagarTudo()
        #expect(await mudancas.next()?.itens.isEmpty == true)
        #expect(try arquivo.carregar().itens.isEmpty)
    }

    @Test func oQueNaoGravaNaoAparece() async throws {
        let arquivo = PerfilFalso()
        let caderno = Caderno(arquivo: arquivo)
        arquivo.quebrado.withLock { $0 = true }
        await #expect(throws: CocoaError.self) { try await caderno.acrescentar("Café", em: .gostos) }
        #expect(try arquivo.carregar().itens.isEmpty)
    }

    @Test func relêOQueMudouForaDoApp() async throws {
        let arquivo = PerfilFalso()
        let caderno = Caderno(arquivo: arquivo)
        try await caderno.acrescentar("Café", em: .gostos)
        // O `memoria perfil aceitar` gravou com o app aberto.
        try arquivo.salvar(Perfil(itens: try arquivo.carregar().itens + Perfil.importar("- Usa SwiftPM", em: .now)))
        try await caderno.acrescentar("Jazz", em: .gostos)
        #expect(try arquivo.carregar().itens.map(\.texto) == ["Café", "Usa SwiftPM", "Jazz"])
    }
}
