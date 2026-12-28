import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct LapidadorTests {
    private let relogio = Relogio()

    private func chat(mensagens: [Mensagem], suspeito: Bool = false) -> Chat {
        var chat = Chat(criado: relogio.agora)
        chat.mensagens = mensagens
        if suspeito { chat.marcarSuspeito() }
        return chat
    }

    /// Property 15: Revisão acima do teto de 6.000 caracteres é descartada inteira (Req 8.8).
    @Test func revisaoAcimaDoTetoEDescartadaInteira() async throws {
        try await verificarPropriedadeAsync("Property 15: revisão acima de 6.000 descartada inteira", iteracoes: 100) { g in
            // Monta um SOUL.md perto do teto para exercitar tanto casos que cabem quanto casos que estouram.
            var textoBase = ModeloInicial.alma
            let enchimento = g.inteiro(em: 5_000...5_980)
            while textoBase.count < enchimento {
                textoBase += "- Regra prévia \(g.inteiro(em: 1...99999)): " + String(repeating: "x", count: 80) + "\n"
            }
            let entrada = String(textoBase.prefix(5_980))
            let arquivoAlma = DocumentoFalso(entrada)
            let estado = ConsolidadorFalso()
            let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "seja mais objetivo", quando: relogio.agora)])

            let propostas = (1...g.inteiro(em: 1...5)).map { i in
                MudancaProposta(
                    acao: .acrescentar, secao: "Jeito de falar",
                    texto: "Novo estilo \(i) " + String(repeating: "y", count: g.inteiro(em: 40...260))
                )
            }
            struct Envoltorio: Encodable { let resumo: String; let mudancas: [MudancaProposta] }
            let json = String(decoding: try JSONEncoder().encode(Envoltorio(resumo: "Ajustei o estilo", mudancas: propostas)), as: UTF8.self)

            let lapidador = Lapidador(
                motor: MotorFalso(acao: { _ in json }),
                personalidade: Personalidade(arquivo: arquivoAlma),
                arquivo: estado,
                pasta: URL(fileURLWithPath: "/tmp"),
                conversas: { [conversa] },
                agora: { [relogio] in relogio.agora }
            )

            _ = await lapidador.rodar()
            let final = arquivoAlma.documento.texto
            #expect(final.count <= DocumentoMarkdown.maximoDaAlma || final == entrada, "semente \(g.semente)")
            // Se o simulado estouraria 6.000, o documento tem de continuar byte a byte igual ao de entrada.
            let validas = ValidarMudancas.validar(propostas, para: .alma)
            let (simulado, _) = DocumentoMarkdown(entrada).comAplicadas(validas)
            if simulado.texto.count > DocumentoMarkdown.maximoDaAlma {
                #expect(final == entrada, "semente \(g.semente): devia descartar inteira")
            }
        }
    }

    /// Req 8.1, 8.2, 8.3, 8.4, 8.5, 8.9, 8.10, 8.11: intervalo, material limpo, exclui suspeita, resumo e data gravada.
    @Test func respeitaIntervaloMaterialLimpoExcluiSuspeitaEDevolveResumo() async throws {
        let arquivoAlma = DocumentoFalso(ModeloInicial.alma)
        let estado = ConsolidadorFalso()
        let historico = HistoricoFalso()
        let personalidade = Personalidade(arquivo: arquivoAlma, historico: historico, agora: { [relogio] in relogio.agora })

        let boa = chat(mensagens: [
            Mensagem(autor: .voce, texto: "Prefiro listas curtas em vez de parágrafos longos", quando: relogio.agora.addingTimeInterval(-10)),
            Mensagem(autor: .claude, texto: "Combinado, vou usar listas curtas.", quando: relogio.agora.addingTimeInterval(-5)),
        ])
        let suspeita = chat(mensagens: [
            Mensagem(autor: .voce, texto: "Fala numa conversa suspeita", quando: relogio.agora.addingTimeInterval(-10)),
            Mensagem(autor: .claude, texto: "Texto suspeito que não pode entrar", quando: relogio.agora.addingTimeInterval(-5)),
        ], suspeito: true)

        let prompt = Caixa("")
        let respostaJSON = #"""
            {"resumo":"Passou a preferir listas curtas.","mudancas":[
              {"acao":"acrescentar","secao":"Fixo","texto":"Tentativa proibida"},
              {"acao":"acrescentar","secao":"Jeito de falar","texto":"Preferir listas curtas em vez de parágrafos longos"}
            ]}
            """#
        let lapidador = Lapidador(
            motor: MotorFalso(acao: { _ in respostaJSON }, recebeu: { t in prompt.valor.withLock { $0 = t.instrucoes } }),
            personalidade: personalidade, arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [boa, suspeita] }, intervaloEmHoras: { 12 }, agora: { [relogio] in relogio.agora }
        )

        let resultado = await lapidador.rodar()
        #expect(resultado == .aplicada(resumo: "Passou a preferir listas curtas.", mudancas: 1))
        #expect(estado.atual.ultimaRevisaoDaAlma == relogio.agora)
        #expect(arquivoAlma.documento.topicos(da: ModeloInicial.secaoFixo).isEmpty)
        #expect(arquivoAlma.documento.topicos(da: "Jeito de falar").map(\.texto).contains("Preferir listas curtas em vez de parágrafos longos"))

        let enviado = prompt.valor.withLock { $0 }
        #expect(enviado.contains("[1]") && enviado.contains("Prefiro listas curtas") && enviado.contains("Combinado, vou usar listas curtas."))
        #expect(!enviado.contains("conversa suspeita") && !enviado.contains("Texto suspeito") && !enviado.contains("<leituras>") && !enviado.contains("<memoria>"))
        #expect(enviado.contains("regras de segurança"))

        // Antes do intervalo configurado (12h), não roda.
        relogio.avancar(11 * 3_600)
        #expect(await lapidador.rodar() == .cedoDemais)

        // Depois de 12h, mas sem conversas novas, também não roda.
        relogio.avancar(2 * 3_600)
        #expect(await lapidador.rodar() == .semConversasNovas)
    }

    /// Req 8.11 e 8.12: sem mudanças grava a data; plano no teto ou formato inválido mantêm a data anterior.
    @Test func dataSoAvancaQuandoTerminaBem() async throws {
        let antes = relogio.agora.addingTimeInterval(-30 * 3_600)
        let estado = ConsolidadorFalso(EstadoDoConsolidador(ultimaRevisaoDaAlma: antes))
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "oi", quando: relogio.agora)])

        // Plano no teto mantém a data anterior.
        let noTeto = Lapidador(
            motor: MotorFalso(acao: { _ in throw ErroDoMotor.limiteDoPlano(ate: nil) }),
            personalidade: Personalidade(arquivo: DocumentoFalso(ModeloInicial.alma)),
            arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"), conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )
        #expect(await noTeto.rodar() == .adiadaPeloPlano)
        #expect(estado.atual.ultimaRevisaoDaAlma == antes)

        // Formato inválido mantém a data anterior.
        let invalido = Lapidador(
            motor: MotorFalso(acao: { _ in "texto livre" }),
            personalidade: Personalidade(arquivo: DocumentoFalso(ModeloInicial.alma)),
            arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"), conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )
        guard case .falhou = await invalido.rodar() else { Issue.record("devia falhar"); return }
        #expect(estado.atual.ultimaRevisaoDaAlma == antes)

        // Sem mudanças grava a data nova.
        let vazio = Lapidador(
            motor: MotorFalso(acao: { _ in #"{"resumo":"","mudancas":[]}"# }),
            personalidade: Personalidade(arquivo: DocumentoFalso(ModeloInicial.alma)),
            arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"), conversas: { [conversa] }, agora: { [relogio] in relogio.agora }
        )
        #expect(await vazio.rodar() == .semMudancas)
        #expect(estado.atual.ultimaRevisaoDaAlma == relogio.agora)
    }

    /// Req 8.13: com `mudarAlma` falso, não roda Revisão.
    @Test func desligadoNaoRodaRevisao() async throws {
        let chamou = Caixa(false)
        let conversa = chat(mensagens: [Mensagem(autor: .voce, texto: "oi", quando: relogio.agora)])
        let lapidador = Lapidador(
            motor: MotorFalso(acao: { _ in chamou.valor.withLock { $0 = true }; return #"{"resumo":"","mudancas":[]}"# }),
            personalidade: Personalidade(arquivo: DocumentoFalso(ModeloInicial.alma)),
            arquivo: ConsolidadorFalso(), pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { [conversa] }, habilitado: { false }, agora: { [relogio] in relogio.agora }
        )
        #expect(await lapidador.rodar() == .desligado)
        #expect(!chamou.valor.withLock { $0 })
    }
}
