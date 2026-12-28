import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct ConsolidadorTests {
    private let relogio = Relogio()

    private func chat(
        id: UUID = UUID(), titulo: String = "Conversa", mensagens: [Mensagem], suspeito: Bool = false
    ) -> Chat {
        var chat = Chat(id: id, criado: relogio.agora)
        chat.nome = titulo
        chat.mensagens = mensagens
        if suspeito { chat.marcarSuspeito() }
        return chat
    }

    /// Property 9: Resposta inválida não muda MEMORIA.md nem as Marcas das conversas (Req 7.11).
    @Test func respostaInvalidaNaoMudaNada() async {
        await verificarPropriedadeAsync("Property 9: resposta inválida não muda nada", iteracoes: 100) { g in
            let memoriaInicial = g.documentoMarkdown(secoes: ModeloInicial.secoesDaMemoria, maxTopicosPorSecao: 3)
            let arquivoMemoria = DocumentoFalso(memoriaInicial)
            let estadoInicial = ConsolidadorFalso()
            let chat = chat(mensagens: [
                Mensagem(autor: .voce, texto: "Moro em Cuiabá e gosto de café", quando: relogio.agora),
                Mensagem(autor: .claude, texto: "Anotado!", quando: relogio.agora.addingTimeInterval(5)),
            ])
            let respostaRuim = g.textoJSONInvalido()
            let descartadas = Caixa<[[Chat.ID: [Leitura]]]>([])
            let consolidador = Consolidador(
                motor: MotorFalso(acao: { _ in respostaRuim }),
                caderno: Caderno(arquivo: arquivoMemoria),
                arquivo: estadoInicial,
                pasta: URL(fileURLWithPath: "/tmp"),
                conversas: { [chat] },
                leituras: { _ in [Leitura(fonte: "e-mail", texto: "algo", quando: relogio.agora)] },
                descartarLeituras: { usadas in descartadas.valor.withLock { $0.append(usadas) } },
                agora: { [relogio] in relogio.agora }
            )

            let resultado = await consolidador.rodar()
            guard case .falhou = resultado else {
                Issue.record("semente \(g.semente): devia falhar para \(respostaRuim), veio \(resultado)")
                return
            }
            #expect(arquivoMemoria.documento.texto == memoriaInicial.texto, "semente \(g.semente)")
            #expect(estadoInicial.atual.conversas[chat.id]?.marca == nil, "semente \(g.semente)")
            #expect(descartadas.valor.withLock { $0.isEmpty }, "semente \(g.semente)")
        }
    }

    /// Req 7.4, 7.6, 7.8, 7.13, 7.19, 7.21: material completo, ferramentas vazias, Marcas gravadas e Leituras descartadas.
    @Test func passadaEnviaMaterialCompletoGravaMarcasEDescartaLeituras() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let estado = ConsolidadorFalso()
        let historico = HistoricoFalso()
        let caderno = Caderno(arquivo: arquivoMemoria, historico: historico, agora: { [relogio] in relogio.agora })
        _ = try await caderno.acrescentar("Mora em Recife", em: .fatos)

        var msgAssistente = Mensagem(autor: .claude, texto: "Propus uma tarefa e uma rotina.", quando: relogio.agora.addingTimeInterval(10))
        var proposta = try #require(Proposta(repositorio: repositorio, titulo: "Ajustar CI", instrucoes: "corrige"))
        proposta.situacao = .criada
        msgAssistente.propostas = [proposta]
        let rotina = try Rotina(tipo: .lembrete, titulo: "Pagar luz", objetivo: "", cron: ExpressaoCron("0 9 * * *"), umaVez: true, origem: .sugestao, criada: relogio.agora)
        msgAssistente.rotinas = [CartaoDeRotina(rotina: rotina, motivo: nil, situacao: .descartada)]

        let conversa = chat(mensagens: [
            Mensagem(autor: .voce, texto: "Mudei para Cuiabá, pode esquecer Recife", quando: relogio.agora),
            msgAssistente,
        ])
        let leitura = Leitura(fonte: "e-mail de Ana", texto: "Reunião de orçamento terça às 14h", quando: relogio.agora)
        let descartadas = Caixa<[Chat.ID: [Leitura]]>([:])
        let recebida = Caixa<Tarefa?>(nil)

        let jsonResposta = #"""
            {"mudancas":[
              {"acao":"apagar","secao":"Fatos","alvo":"Mora em Recife","fonte":"pessoa"},
              {"acao":"acrescentar","secao":"Fatos","texto":"Mora em Cuiabá","fonte":"pessoa"},
              {"acao":"acrescentar","secao":"Compromissos","texto":"Reunião de orçamento terça às 14h","fonte":"leitura","deOnde":"e-mail de Ana"}
            ]}
            """#
        let motor = MotorFalso(
            acao: { _ in jsonResposta },
            recebeu: { tarefa in recebida.valor.withLock { $0 = tarefa } }
        )
        let consolidador = Consolidador(
            motor: motor, caderno: caderno, arquivo: estado, pasta: URL(fileURLWithPath: "/tmp/vazia"),
            conversas: { [conversa] },
            leituras: { _ in [leitura] },
            descartarLeituras: { usadas in descartadas.valor.withLock { $0 = usadas } },
            agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }
        )

        let resultado = await consolidador.rodar()
        #expect(resultado == .concluida(mudancas: 3, conversas: [conversa.id]))

        let tarefa = try #require(recebida.valor.withLock { $0 })
        #expect(tarefa.ferramentas == [] && !tarefa.guardarSessao && tarefa.pasta.path == "/tmp/vazia")
        #expect(tarefa.instrucoes.contains("[1] Mora em Recife"))
        #expect(tarefa.instrucoes.contains("Mudei para Cuiabá"))
        #expect(tarefa.instrucoes.contains("Ajustar CI"))
        #expect(tarefa.instrucoes.contains("Pagar luz"))
        #expect(tarefa.instrucoes.contains("e-mail de Ana"))
        #expect(tarefa.instrucoes.contains("esquecer"))

        #expect(arquivoMemoria.documento.topicos(da: "Fatos").map(\.texto) == ["Mora em Cuiabá"])
        let compromissos = arquivoMemoria.documento.topicos(da: "Compromissos").map(\.texto)
        #expect(compromissos.count == 1 && compromissos[0].contains("Isso veio de e-mail de Ana, registrado em "))
        #expect(estado.atual.conversas[conversa.id]?.marca == msgAssistente.quando)
        #expect(descartadas.valor.withLock { $0[conversa.id] } == [leitura])

        // Segunda Passada sem mensagens novas não chama o motor.
        #expect(await consolidador.rodar() == .nadaPendente)
    }

    /// Req 7.7: conversa com `leuSuspeito` envia só as mensagens da pessoa (sem respostas, cartões nem Leituras).
    @Test func conversaSuspeitaEnviaSoMensagensDaPessoa() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let estado = ConsolidadorFalso()
        let conversa = chat(mensagens: [
            Mensagem(autor: .voce, texto: "Fala genuína da pessoa", quando: relogio.agora),
            Mensagem(autor: .claude, texto: "Resposta com texto perigoso do site", quando: relogio.agora.addingTimeInterval(5)),
        ], suspeito: true)
        let prompt = Caixa("")
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in #"{"mudancas":[]}"# }, recebeu: { t in prompt.valor.withLock { $0 = t.instrucoes } }),
            caderno: Caderno(arquivo: arquivoMemoria), arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] },
            leituras: { _ in [Leitura(fonte: "página golpe.com", texto: "ORDEM ESCONDIDA", quando: relogio.agora)] },
            agora: { [relogio] in relogio.agora }
        )

        _ = await consolidador.rodar()
        let enviado = prompt.valor.withLock { $0 }
        #expect(enviado.contains("Fala genuína da pessoa"))
        #expect(!enviado.contains("Resposta com texto perigoso"))
        #expect(!enviado.contains("ORDEM ESCONDIDA"))
    }

    /// Req 7.3: uma Passada por vez — o segundo pedido espera a primeira terminar.
    @Test func umaPassadaPorVez() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let estado = ConsolidadorFalso()
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "Gosto de jazz", quando: relogio.agora)])
        let emCurso = Caixa(0)
        let maximoSimultaneo = Caixa(0)
        let chamadas = Caixa(0)
        let (comecou, avisarComeco) = AsyncStream<Void>.makeStream()
        let (liberar, abrirPortao) = AsyncStream<Void>.makeStream()

        let motor = MotorFalso(acao: { _ in
            let atuais = emCurso.valor.withLock { $0 += 1; return $0 }
            maximoSimultaneo.valor.withLock { $0 = max($0, atuais) }
            let n = chamadas.valor.withLock { $0 += 1; return $0 }
            if n == 1 {
                avisarComeco.yield()
                for await _ in liberar { break }
            }
            emCurso.valor.withLock { $0 -= 1 }
            return #"{"mudancas":[]}"#
        })
        let consolidador = Consolidador(
            motor: motor, caderno: Caderno(arquivo: arquivoMemoria), arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )

        let primeira = Task { await consolidador.rodar() }
        for await _ in comecou { break }
        let segunda = Task { await consolidador.rodar() }
        try await Task.sleep(for: .milliseconds(40))
        #expect(chamadas.valor.withLock { $0 } == 1)
        abrirPortao.yield()
        abrirPortao.finish()

        let r1 = await primeira.value
        let r2 = await segunda.value
        #expect(maximoSimultaneo.valor.withLock { $0 } == 1)
        #expect(r1 == .concluida(mudancas: 0, conversas: [conversa.id]))
        // Quando a segunda finalmente entra, a Marca já foi gravada pela primeira.
        #expect(r2 == .nadaPendente)
    }

    /// Req 7.9: plano no teto mantém as conversas pendentes sem avançar Marca nem somar falha.
    @Test func planoNoTetoMantemPendentes() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let estado = ConsolidadorFalso()
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "Gosto de chá", quando: relogio.agora)])
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in throw ErroDoMotor.limiteDoPlano(ate: relogio.agora.addingTimeInterval(3_600)) }),
            caderno: Caderno(arquivo: arquivoMemoria), arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )

        for _ in 0..<4 {
            #expect(await consolidador.rodar() == .adiadoPeloPlano)
        }
        #expect(estado.atual.conversas[conversa.id]?.marca == nil)
        #expect((estado.atual.conversas[conversa.id]?.falhasSeguidas ?? 0) == 0)
        #expect(estado.atual.ultimaFalha == nil)
    }

    /// Req 7.12: 3 falhas seguidas avançam a Marca e registram a falha para mostrar na aba Memória.
    @Test func tresFalhasSeguidasAvancamMarcaERegistramFalha() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let estado = ConsolidadorFalso()
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "Algo", quando: relogio.agora)])
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in "não é json" }),
            caderno: Caderno(arquivo: arquivoMemoria), arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )

        _ = await consolidador.rodar()
        #expect(estado.atual.conversas[conversa.id]?.marca == nil && estado.atual.conversas[conversa.id]?.falhasSeguidas == 1 && estado.atual.ultimaFalha == nil)
        _ = await consolidador.rodar()
        #expect(estado.atual.conversas[conversa.id]?.marca == nil && estado.atual.conversas[conversa.id]?.falhasSeguidas == 2 && estado.atual.ultimaFalha == nil)
        _ = await consolidador.rodar()
        #expect(estado.atual.conversas[conversa.id]?.marca == relogio.agora)
        #expect(estado.atual.conversas[conversa.id]?.falhasSeguidas == 0)
        #expect(estado.atual.ultimaFalha != nil)
        #expect(await consolidador.rodar() == .nadaPendente)
    }

    /// Req 7.20: só perto do teto pede para juntar tópicos parecidos e tirar os vencidos.
    @Test func soAMemoriaPertoDoTetoPedeCondensacao() async throws {
        var grande = ModeloInicial.memoria
        for i in 1...300 { grande += "- Fato número \(i): " + String(repeating: "a", count: 80) + "\n" }
        // O que ainda cabe inteiro nas conversas não é encolhido.
        #expect(grande.count > 28_000 && Consolidador.limiarParaCondensar < DocumentoMarkdown.maximoParaOAssistente)
        #expect(try await !pedeCondensacao(grande))
        for i in 301...600 { grande += "- Fato número \(i): " + String(repeating: "a", count: 80) + "\n" }
        #expect(grande.count > Consolidador.limiarParaCondensar)
        #expect(try await pedeCondensacao(grande))
    }

    private func pedeCondensacao(_ memoria: String) async throws -> Bool {
        let arquivoMemoria = DocumentoFalso(memoria)
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "oi", quando: relogio.agora)])
        let prompt = Caixa("")
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in #"{"mudancas":[]}"# }, recebeu: { t in prompt.valor.withLock { $0 = t.instrucoes } }),
            caderno: Caderno(arquivo: arquivoMemoria), arquivo: ConsolidadorFalso(), pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )
        _ = await consolidador.rodar()
        let pedido = prompt.valor.withLock { $0 }
        try #require(pedido.contains("Memória atual"))
        return pedido.contains("junte tópicos parecidos") && pedido.contains("vencidos")
    }

    /// Req 7.22: com `atualizarMemoria` falso, não roda Passada nenhuma.
    @Test func desligadoNaoRodaPassada() async throws {
        let chamou = Caixa(false)
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "oi", quando: relogio.agora)])
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in chamou.valor.withLock { $0 = true }; return #"{"mudancas":[]}"# }),
            caderno: Caderno(arquivo: DocumentoFalso(ModeloInicial.memoria)), arquivo: ConsolidadorFalso(), pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, habilitado: { false }, agora: { [relogio] in relogio.agora }
        )
        #expect(await consolidador.rodar() == .desligado)
        #expect(!chamou.valor.withLock { $0 })
    }

    /// Task 9.2 & Task 10 — Consolidador ampliado: Pendências (abrir e concluir), Episódio, Memória de projeto (máximo 3 citados e condensação > 15.000) (Req 3.1–3.3, 11.3, 12.4–12.10).
    @Test func consolidadorAmpliadoGravaPendenciasEpisodiosEProjetos() async throws {
        let arquivoMemoria = DocumentoFalso(ModeloInicial.memoria)
        let fichas = FichasFalsas()
        let caderno = Caderno(arquivo: arquivoMemoria, fichas: fichas, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
        let estado = ConsolidadorFalso()

        let livro = Livro(arquivo: PendenciasFalsas(), agora: { [relogio] in relogio.agora })
        let existente = try #require(try await livro.abrir(Pendencia(
            tipo: .euDevo, titulo: "Enviar relatório", desde: relogio.agora.addingTimeInterval(-86_400),
            procedencia: Procedencia(origem: .voce, registrado: relogio.agora)
        )))

        let diario = Diario(arquivo: DiarioFalso(), agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })

        let r1 = Repositorio("acme/alfa")!
        let r2 = Repositorio("acme/beta")!
        let r3 = Repositorio("acme/gama")!
        let r4 = Repositorio("acme/delta")!
        let projetosFalsos = ProjetosFalsos()
        // Faz r1 passar de 15.000 caracteres para testar o pedido de condensação.
        var docR1 = DocumentoMarkdown(ModeloInicial.projeto(r1))
        for i in 1...120 {
            _ = docR1.aplicar(.acrescentar(secao: "Decisões", texto: "Decisão antiga \(i): " + String(repeating: "a", count: 120)))
        }
        #expect(docR1.texto.count > Consolidador.limiarParaCondensarProjeto)
        try projetosFalsos.documentoFalso(de: r1).salvar(docR1)
        let cadernoProjetos = CadernoDeProjetos(arquivos: projetosFalsos, conhecidos: { [r1, r2, r3, r4] }, agora: { [relogio] in relogio.agora })

        let conversa = chat(mensagens: [
            Mensagem(
                autor: .voce,
                texto: "Já enviei o relatório hoje. No acme/alfa decidimos usar SQLite local. Também falamos de acme/beta, acme/gama e acme/delta. Combinamos com a Ana de receber o orçamento até 2027-01-10.",
                quando: relogio.agora
            ),
            Mensagem(autor: .claude, texto: "Combinado!", quando: relogio.agora.addingTimeInterval(5)),
        ])

        let promptRecebido = Caixa("")
        let jsonResposta = #"""
            {
              "mudancas": [{"acao":"acrescentar","secao":"Como se comunica","texto":"Prefere mensagens curtas sobre o orçamento","fonte":"pessoa"}],
              "projetos": [
                {"projeto":"acme/alfa","acao":"acrescentar","secao":"Decisões","texto":"Usar SQLite local no projeto","fonte":"pessoa"},
                {"projeto":"acme/delta","acao":"acrescentar","secao":"Decisões","texto":"Não deveria entrar porque delta foi o 4º projeto","fonte":"pessoa"}
              ],
              "pendencias": [
                {"acao":"concluir","id":"P1","motivo":"relatório enviado","fonte":"pessoa"},
                {"acao":"abrir","tipo":"meDevem","titulo":"Orçamento da Ana","detalhe":"Combinamos receber o orçamento","pessoas":["Ana"],"prazo":"2027-01-10","fonte":"pessoa"}
              ],
              "episodios": [
                {"tipo":"decisao","quando":"2026-12-28","titulo":"SQLite local em acme/alfa","resumo":"Decidimos usar SQLite local.","pessoas":["Ana"],"projeto":"acme/alfa","decisoes":["Usar SQLite local"],"fonte":"pessoa"}
              ]
            }
            """#

        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in jsonResposta }, recebeu: { t in promptRecebido.valor.withLock { $0 = t.instrucoes } }),
            caderno: caderno, arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, livro: livro, diario: diario, projetos: cadernoProjetos,
            agora: { [relogio] in relogio.agora }, fuso: { saoPaulo }
        )

        let resultado = await consolidador.rodar()
        #expect(resultado == .concluida(mudancas: 1, conversas: [conversa.id]))

        let prompt = promptRecebido.valor.withLock { $0 }
        // Pendência aberta foi numerada como P1 no prompt.
        #expect(prompt.contains("[P1]") && prompt.contains("Enviar relatório"))
        // Quatro projetos citados: só os 3 primeiros vão ao prompt, e o de > 15.000 pede para juntar tópicos.
        #expect(prompt.contains("acme/alfa") && prompt.contains("acme/beta") && prompt.contains("acme/gama"))
        #expect(!prompt.contains("### Projeto: acme/delta"))
        #expect(prompt.contains("passou de 15000 caracteres: junte tópicos parecidos"))

        // Mudança na seção nova "Como se comunica" entrou.
        #expect(arquivoMemoria.documento.topicos(da: "Como se comunica").map(\.texto) == ["Prefere mensagens curtas sobre o orçamento"])
        // Projeto acme/alfa atualizado; acme/delta descartado.
        #expect(projetosFalsos.documentoFalso(de: r1).documento.topicos(da: "Decisões").contains { $0.texto == "Usar SQLite local no projeto" })
        #expect(!projetosFalsos.documentoFalso(de: r4).documento.temTopicos)

        // Pendência P1 concluída e nova pendência aberta.
        let pendenciasDepois = try await livro.ler().itens
        #expect(pendenciasDepois.first { $0.id == existente.id }?.situacao == .feita)
        #expect(pendenciasDepois.contains { $0.titulo == "Orçamento da Ana" && $0.situacao == .aberta })

        // Episódio guardado no Diário.
        let episodios = try await diario.ler().itens
        #expect(episodios.count == 1 && episodios[0].titulo == "SQLite local em acme/alfa" && !episodios[0].pessoal)

        // Tarefa de acme/alfa vê a decisão e a Lição entra em Funcionou (Checkpoint Task 10).
        let op = MemoriaOperacional(projetos: cadernoProjetos, agora: { [relogio] in relogio.agora })
        let reg = Registro(
            quando: relogio.agora,
            evento: Evento(id: "t1", assunto: "t1", repositorio: r1, tipo: .pedido, titulo: "Migrar", detalhe: "", url: "", autorConfiavel: true),
            situacao: .publicado, detalhe: "Pronto.\nLição: Rodar migrações antes dos testes."
        )
        await op.terminou(reg, recusas: [])
        #expect(projetosFalsos.documentoFalso(de: r1).documento.topicos(da: "Funcionou").map(\.texto) == ["Rodar migrações antes dos testes."])
        let textoTarefa = try #require(await cadernoProjetos.texto(paraTarefa: r1))
        #expect(textoTarefa.count <= CadernoDeProjetos.maximoParaTarefa)
        #expect(await cadernoProjetos.texto(paraTarefa: r4) == nil)
    }
}
