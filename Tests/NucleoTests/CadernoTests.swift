import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct CadernoTests {
    let relogio = Relogio()

    @Test func anotarViraTopicoEDesfazerVoltaOuMantemQuandoEditadoDepois() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let historico = HistoricoFalso()
        let caderno = Caderno(arquivo: arquivo, historico: historico, agora: { [relogio] in relogio.agora })
        var mudancas = caderno.mudancas.makeAsyncIterator()

        // Req 6.1: anotar vira tópico na seção da categoria.
        let feitas = try await caderno.anotar([
            Perfil.Fato(categoria: .gostos, texto: "Café sem açúcar"),
            Perfil.Fato(categoria: .rotina, texto: "Acorda às 6h"),
        ], origem: .conversa(id: UUID()))
        #expect(feitas.count == 2)
        let doc = try #require(await mudancas.next())
        #expect(doc.topicos(da: "Gostos").map(\.texto) == ["Café sem açúcar"])
        #expect(doc.topicos(da: "Rotina").map(\.texto) == ["Acorda às 6h"])
        #expect(await caderno.texto(para: .tarefa) == nil)
        #expect(await caderno.texto(para: .assistente)?.contains("Café sem açúcar") == true)

        // Req 6.3: Desfazer volta o tópico (remove o novo).
        #expect(try await caderno.desfazer(feitas[0]) == true)
        #expect(arquivo.documento.topicos(da: "Gostos").isEmpty)

        // Req 6.4: se a pessoa mudou o tópico depois, Desfazer mantém como está e devolve falso.
        _ = try await caderno.salvarTexto(arquivo.documento.texto.replacingOccurrences(of: "Acorda às 6h", with: "Acorda às 7h"))
        #expect(try await caderno.desfazer(feitas[1]) == false)
        #expect(arquivo.documento.topicos(da: "Rotina").map(\.texto) == ["Acorda às 7h"])
    }

    @Test func trocarNotasSoMexeNaSecaoDasNotas() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let caderno = Caderno(arquivo: arquivo)
        _ = try await caderno.acrescentar("Café", em: .gostos)
        _ = try await caderno.acrescentar("Meu jeito próprio", em: .trabalho)
        try await caderno.trocarNotas(por: ["Usa SwiftPM", "Testa antes"])
        #expect(arquivo.documento.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Usa SwiftPM", "Testa antes"])
        #expect(arquivo.documento.topicos(da: ModeloInicial.secaoTrabalho).map(\.texto) == ["Meu jeito próprio"])
        #expect(arquivo.documento.topicos(da: "Gostos").map(\.texto) == ["Café"])

        try await caderno.trocarNotas(por: ["Só Swift Testing"])
        #expect(arquivo.documento.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Só Swift Testing"])
        #expect(arquivo.documento.topicos(da: ModeloInicial.secaoTrabalho).map(\.texto) == ["Meu jeito próprio"])
    }

    @Test func apagarTudoRestauraModeloLimpaVersoesEDescartaLeituras() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let historico = HistoricoFalso()
        let descartou = Caixa(false)
        let caderno = Caderno(arquivo: arquivo, historico: historico, aoApagarTudo: { descartou.valor.withLock { $0 = true } })

        _ = try await caderno.acrescentar("Café", em: .gostos)
        #expect(try !historico.versoes(de: .memoria).isEmpty)

        try await caderno.apagarTudo()
        #expect(arquivo.documento.texto == ModeloInicial.memoria)
        #expect(try historico.versoes(de: .memoria).isEmpty)
        #expect(try historico.registros(de: .memoria, limite: 10).isEmpty)
        #expect(descartou.valor.withLock { $0 })
    }

    @Test func oQueNaoGravaNaoApareceEReleOQueMudouFora() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let caderno = Caderno(arquivo: arquivo)
        arquivo.quebrado.withLock { $0 = true }
        await #expect(throws: CocoaError.self) { try await caderno.acrescentar("Café", em: .gostos) }
        #expect(!arquivo.documento.temTopicos)

        arquivo.quebrado.withLock { $0 = false }
        _ = try await caderno.acrescentar("Café", em: .gostos)
        // Edição externa no disco.
        var externo = arquivo.documento
        _ = externo.aplicar(.acrescentar(secao: ModeloInicial.secaoNotas, texto: "Usa SwiftPM"))
        try arquivo.salvar(externo)

        _ = try await caderno.acrescentar("Jazz", em: .gostos)
        #expect(arquivo.documento.topicos(da: "Gostos").map(\.texto) == ["Café", "Jazz"])
        #expect(arquivo.documento.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Usa SwiftPM"])
    }

    @Test func personalidadeVoltaAVersaoGuardandoAAtual() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.alma)
        let historico = HistoricoFalso()
        let personalidade = Personalidade(arquivo: arquivo, historico: historico, agora: { [relogio] in relogio.agora })

        let original = arquivo.documento.texto
        _ = try await personalidade.aplicar([.acrescentar(secao: "Jeito de falar", texto: "Usa frases bem curtas")], de: .lapidador)
        let alterado = arquivo.documento.texto
        #expect(alterado != original)
        let versoesAntes = await personalidade.versoesGuardadas()
        #expect(versoesAntes.map(\.texto) == [original])

        relogio.avancar(60)
        try await personalidade.voltarA(versao: versoesAntes[0])
        #expect(arquivo.documento.texto == original)
        let versoesDepois = await personalidade.versoesGuardadas()
        #expect(versoesDepois.count == 2 && versoesDepois.first?.texto == alterado)
    }
}
