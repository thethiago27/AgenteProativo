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

    /// Task 6.4 — Confiança por caminho, revisão (Confirmar, Corrigir, Esquecer, Aceitar, Recusar), interrupção e Desfazer (Req 14.3–14.9, 15.5–15.9).
    @Test func procedenciaPorCaminhoRevisaoInterrupcaoEDesfazer() async throws {
        let arquivo = DocumentoFalso(ModeloInicial.memoria)
        let historico = HistoricoFalso()
        let fichas = FichasFalsas()
        let caderno = Caderno(arquivo: arquivo, historico: historico, fichas: fichas, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })

        // Janela -> alta; Apresentação -> alta; Aprendiz -> média; Notas -> alta.
        _ = try await caderno.acrescentar("Mora em Cuiabá", em: .fatos, origem: .voce)
        _ = try await caderno.acrescentar("Gosta de corrida", em: .gostos, origem: .conversaInicial)
        _ = try await caderno.anotar([Perfil.Fato(categoria: .rotina, texto: "Acorda às 6h")], origem: .conversa(id: UUID()))
        try await caderno.trocarNotas(por: ["Usa SwiftPM"])

        let proc = try await caderno.procedencias()
        #expect(proc.first { $0.texto == "Mora em Cuiabá" }?.procedencia.confianca == .alta)
        #expect(proc.first { $0.texto == "Gosta de corrida" }?.procedencia.confianca == .alta)
        #expect(proc.first { $0.texto == "Acorda às 6h" }?.procedencia.confianca == .media)
        #expect(proc.first { $0.texto == "Usa SwiftPM" }?.procedencia.confianca == .alta)

        // Leitura querendo trocar Tópico de Confiança alta vira Sugestão guardada; em média entra normal.
        let leituraProc = Procedencia(origem: .leitura(deOnde: "um e-mail de Ana"), registrado: relogio.agora, confianca: .baixa)
        let resultado = try await caderno.aplicar([
            MudancaComProcedencia(
                mudanca: .trocar(secao: "Fatos", alvo: "Mora em Cuiabá", texto: "Mora em São Paulo. Isso veio de um e-mail de Ana, registrado em 28/12/2026."),
                procedencia: leituraProc
            ),
            MudancaComProcedencia(
                mudanca: .acrescentar(secao: "Compromissos", texto: "Reunião sexta. Isso veio de um e-mail de Ana, registrado em 28/12/2026."),
                procedencia: leituraProc
            ),
        ], de: .consolidador)
        #expect(resultado.sugestoes == 1 && resultado.aplicadas.count == 1)
        #expect(arquivo.documento.topicos(da: "Fatos").map(\.texto) == ["Mora em Cuiabá"])

        // Itens para revisar trazem o de Confiança baixa e o com Sugestão guardada.
        let revisar = try await caderno.paraRevisar(hoje: relogio.agora)
        #expect(revisar.contains { $0.texto == "Mora em Cuiabá" && $0.motivos.contains(.sugestaoGuardada) })
        #expect(revisar.contains { $0.texto.hasPrefix("Reunião sexta") && $0.motivos.contains(.confiancaBaixa) })

        // Confirmar sobe para alta e guarda confirmação.
        let itemBaixa = try #require(revisar.first { $0.texto.hasPrefix("Reunião sexta") })
        try await caderno.confirmar(ReferenciaDeTopico(itemBaixa))
        let aposConfirmar = try await caderno.procedencias().first { $0.texto == itemBaixa.texto }
        #expect(aposConfirmar?.procedencia.confianca == .alta && aposConfirmar?.procedencia.confirmado == relogio.agora)

        // Recusar descarta sugestão sem mudar o documento.
        let itemSugestao = try #require(revisar.first { $0.texto == "Mora em Cuiabá" })
        let idSugestao = try #require(itemSugestao.sugestoes.first?.id)
        try await caderno.recusar(idSugestao, em: ReferenciaDeTopico(itemSugestao))
        #expect(try await caderno.procedencias().first { $0.texto == "Mora em Cuiabá" }?.sugestoes.isEmpty == true)

        // Nova sugestão e Aceitar -> aplica com origem você e Confiança alta.
        _ = try await caderno.aplicar([
            MudancaComProcedencia(
                mudanca: .trocar(secao: "Fatos", alvo: "Mora em Cuiabá", texto: "Mora em Santos"),
                procedencia: leituraProc
            ),
        ], de: .consolidador)
        let sugestao2 = try #require(try await caderno.procedencias().first { $0.texto == "Mora em Cuiabá" }?.sugestoes.first)
        try await caderno.aceitar(sugestao2.id, em: ReferenciaDeTopico(secao: "Fatos", texto: "Mora em Cuiabá"))
        #expect(arquivo.documento.topicos(da: "Fatos").map(\.texto) == ["Mora em Santos"])
        #expect(try await caderno.procedencias().first { $0.texto == "Mora em Santos" }?.procedencia.origem == .voce)
        #expect(try await caderno.procedencias().first { $0.texto == "Mora em Santos" }?.procedencia.confianca == .alta)

        // Corrigir e Esquecer (com registro no histórico).
        try await caderno.corrigir(ReferenciaDeTopico(secao: "Fatos", texto: "Mora em Santos"), para: "Mora em Curitiba")
        #expect(arquivo.documento.topicos(da: "Fatos").map(\.texto) == ["Mora em Curitiba"])
        try await caderno.esquecer(ReferenciaDeTopico(secao: "Fatos", texto: "Mora em Curitiba"))
        #expect(arquivo.documento.topicos(da: "Fatos").isEmpty)
        let ultimoRegistro = try #require(await caderno.registrosRecentes().first)
        #expect(ultimoRegistro.quem == .revisao)

        // Desfazer volta o tópico com Confiança alta.
        _ = try await caderno.desfazer(registro: ultimoRegistro)
        #expect(arquivo.documento.topicos(da: "Fatos").map(\.texto) == ["Mora em Curitiba"])
        #expect(try await caderno.procedencias().first { $0.texto == "Mora em Curitiba" }?.procedencia.confianca == .alta)

        // Interrupção entre documento e Fichario final (falha na 2ª gravação do Fichario na escrita): reconciliar preserva origem verdadeira.
        let gravacoesAntes = fichas.gravacoes
        fichas.estado.withLock { $0.falharNaGravacao = gravacoesAntes + 2 }
        let procConversa = Procedencia(origem: .conversa([UUID()]), registrado: relogio.agora, confianca: .media)
        _ = try await caderno.aplicar([
            MudancaComProcedencia(mudanca: .acrescentar(secao: "Gostos", texto: "Prefere chá verde"), procedencia: procConversa),
        ], de: .consolidador)
        fichas.estado.withLock { $0.falharNaGravacao = nil }
        // A gravação do documento seguiu e a ficha unida já tinha a origem da conversa.
        let reconciliadas = try await caderno.procedencias()
        let cha = try #require(reconciliadas.first { $0.texto == "Prefere chá verde" })
        #expect(cha.procedencia.origem == procConversa.origem && cha.procedencia.confianca == .media)
    }

    /// Task 6.3 — Property 18: a Memória de projeto não passa do teto de 20.000 caracteres (Req 12.9).
    @Test func aMemoriaDeProjetoNaoPassaDoTeto() async throws {
        let repo = Repositorio("acme/api")!
        try await verificarPropriedadeAsync("Property 18: Memória de projeto não passa de 20.000") { g in
            let falsos = ProjetosFalsos()
            var inicial = DocumentoMarkdown(ModeloInicial.projeto(repo))
            let preenchimento = g.inteiro(em: 18_500...19_900)
            var i = 0
            while inicial.texto.count < preenchimento {
                _ = inicial.aplicar(.acrescentar(secao: "Decisões", texto: "Decisão \(i): " + String(repeating: "d", count: 250)))
                i += 1
            }
            try falsos.documentoFalso(de: repo).salvar(inicial)
            let antes = inicial.texto
            let caderno = CadernoDeProjetos(arquivos: falsos, conhecidos: { [repo] }, agora: { [relogio] in relogio.agora })

            let proc = Procedencia(origem: .conversa([]), registrado: relogio.agora, confianca: .media)
            let propostas = (0..<g.inteiro(em: 1...8)).map { k in
                MudancaComProcedencia(
                    mudanca: .acrescentar(secao: g.escolher(ModeloInicial.secoesDoProjeto), texto: "Nova \(k): " + String(repeating: "z", count: g.inteiro(em: 100...450))),
                    procedencia: proc
                )
            }
            _ = try await caderno.aplicar(propostas, em: repo, de: .consolidador)
            let depois = falsos.documentoFalso(de: repo).documento.texto
            #expect(depois.count <= CadernoDeProjetos.maximoDoArquivo || depois == antes, "semente \(g.semente)")
            if depois.count > CadernoDeProjetos.maximoDoArquivo {
                Issue.record("semente \(g.semente): passou de 20.000 (\(depois.count))")
            }
        }
    }
}
