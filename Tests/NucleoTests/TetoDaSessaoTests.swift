import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class ChatsEmMemoria: ArquivoDeChats {
    let mapa = Mutex<[Chat.ID: Chat]>([:])
    init(_ iniciais: [Chat] = []) {
        mapa.withLock { m in for c in iniciais { m[c.id] = c } }
    }
    func listar() throws -> (chats: [Chat], ilegiveis: [String]) { (mapa.withLock { Array($0.values) }, []) }
    func salvar(_ chat: Chat) throws { mapa.withLock { $0[chat.id] = chat } }
    func apagar(_ id: Chat.ID) throws { mapa.withLock { $0[id] = nil } }
}

@Suite struct TetoDaSessaoTests {
    private let relogio = Relogio()
    private let buscador = BuscadorDoChat()

    private func atendente(
        _ motor: MotorDeConversaFalso,
        arquivo: ChatsEmMemoria,
        conversa: AjustesDaConversa = .padrao,
        mac: AcessoAoMac? = nil,
        navegador: Navegador? = nil,
        livro: Livro? = nil
    ) -> Atendente {
        Atendente(
            motor: motor,
            consultas: Consultas(buscador: buscador, estadoDoAgente: { Estado() }),
            arquivo: arquivo,
            repositorios: [repositorio],
            pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in },
            livro: livro,
            mac: mac,
            navegador: navegador,
            conversa: conversa,
            agora: { [relogio] in relogio.agora },
            fuso: { saoPaulo }
        )
    }

    @Test func retomadaTemSoOAssuntoEIndiceEPromptDeSistemaEIgualEntreSessoes() async throws {
        var outro = Chat(criado: relogio.agora.addingTimeInterval(-3_600))
        outro.mensagens = [
            Mensagem(autor: .voce, texto: "Planejar a viagem de janeiro", quando: relogio.agora.addingTimeInterval(-3_600)),
            Mensagem(autor: .claude, texto: "SEGREDO_CORPO_OUTRO_ASSUNTO", quando: relogio.agora.addingTimeInterval(-3_500)),
        ]
        var atual = Chat(criado: relogio.agora.addingTimeInterval(-600))
        atual.mensagens = [
            Mensagem(autor: .voce, texto: "Fala anterior deste assunto", quando: relogio.agora.addingTimeInterval(-600)),
            Mensagem(autor: .claude, texto: "Resposta anterior deste assunto", quando: relogio.agora.addingTimeInterval(-500)),
        ]

        let arquivo = ChatsEmMemoria([outro, atual])
        let motor = MotorDeConversaFalso([])
        let at = atendente(motor, arquivo: arquivo)

        await at.enviar("continuando aqui", em: atual.id)
        await at.enviar("novo assunto aqui", em: UUID())

        // A Retomada da primeira mensagem tem o texto deste Assunto, o Índice do outro, e NÃO tem o corpo do outro.
        let primeira = try #require(motor.recebidas.first)
        #expect(primeira.contains("Fala anterior deste assunto"))
        #expect(primeira.contains("<assuntos>"))
        #expect(primeira.contains("[A1]") && primeira.contains("Planejar a viagem de janeiro"))
        #expect(!primeira.contains("SEGREDO_CORPO_OUTRO_ASSUNTO"))

        // O prompt de sistema tem o trecho dos Assuntos e é idêntico entre duas Sessões.
        #expect(motor.instrucoes.count == 2)
        #expect(motor.instrucoes[0].contains("ver_assunto") && motor.instrucoes[0].contains("<assuntos>"))
        #expect(motor.instrucoes[0] == motor.instrucoes[1])
    }

    @Test func trocaPeloContextoDoMotorLevaRetomadaRecadosVestigiosEPendencias() async throws {
        let arquivo = ChatsEmMemoria()
        let aprovador = AprovadorQueAnota(.recusado)
        let revisor = RevisorFalso(.success(.seguro))
        let leitor = LeitorFalso(["https://exemplo.com/SegredoSessaoAntiga": .pagina(Pagina(texto: "ok"))])
        let nav = Navegador(busca: nil, leitor: leitor, revisor: revisor)
        let mac = AcessoAoMac(
            porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), aprovador: aprovador, revisor: revisor),
            nativas: [], sandbox: SandboxDaSessao(), casa: "/Users/voce", lixeira: LixeiraFalsa()
        )
        let livro = Livro(arquivo: PendenciasFalsas(), agora: { [relogio] in relogio.agora })
        _ = try await livro.abrir(Pendencia(
            tipo: .euDevo, titulo: "Enviar relatório", desde: relogio.agora,
            procedencia: Procedencia(origem: .voce, registrado: relogio.agora)
        ))

        let motor = MotorDeConversaFalso([])
        motor.roteiro([
            // Resposta 1 (s1): lê pendências (cria P1), lê pessoal (gera vestígio) e propõe tarefa.
            { [motor] ferramentas, falar in
                _ = try await ferramentas.verPendencias(pessoais: false)
                _ = try await ferramentas.buscarPessoal("SegredoSessaoAntiga", periodo: nil, limite: nil)
                _ = try await ferramentas.proporTarefa(repositorio: "dono/projeto", titulo: "Tarefa X", instrucoes: "fazer")
                falar(.texto("Entendido SegredoSessaoAntiga."))
                motor.definirContexto(10_000, em: "s1")
            },
            // Resposta 2 (ainda s1): contexto cresce além do teto (20_000) e de inicial + teto/4 (15_000).
            { [motor] _, falar in
                falar(.texto("Segunda resposta."))
                motor.definirContexto(25_000, em: "s1")
            },
            // Resposta 3 (deve ser s2!): testa que Vestígios e P1 vieram da s1!
            { ferramentas, falar in
                _ = try? await ferramentas.abrirPagina("https://exemplo.com/SegredoSessaoAntiga")
                _ = try await ferramentas.mudarPendencia(PedidoDePendencia(acao: .concluir, id: "P1"))
                falar(.texto("Terceira resposta na sessão nova."))
            },
        ])

        let ajustes = AjustesDaConversa(tokensPorSessao: 20_000)
        let at = atendente(motor, arquivo: arquivo, conversa: ajustes, mac: mac, navegador: nav, livro: livro)
        let id = UUID()

        await at.enviar("primeira mensagem", em: id)
        await at.enviar("segunda mensagem", em: id)
        // Descarta a proposta antes da terceira mensagem -> vira recado na s1 que precisa ir para a s2!
        let proposta = try #require(arquivo.mapa.withLock { $0[id]?.mensagens.flatMap(\.propostas).first })
        await at.descartar(proposta.id, em: id)

        await at.enviar("terceira mensagem", em: id)

        #expect(motor.abertas == 2)
        // A terceira mensagem abriu s2 com a Retomada e com o recado do descarte.
        let terceira = try #require(motor.recebidas.last)
        #expect(terceira.contains("<conversa>") && terceira.contains("primeira mensagem") && terceira.contains("segunda mensagem"))
        #expect(terceira.contains("descartou a tarefa \"Tarefa X\""))
        // Os Vestígios passaram para s2 (o endereço com o trecho pessoal perguntou ao aprovador).
        #expect(!aprovador.pedidos.isEmpty)
        // O código P1 de pendências continuou valendo na s2.
        #expect(try await livro.ler().itens.first?.situacao == .feita)
    }

    @Test func segundaMensagemNaoTrocaMesmoComContextoAltoECrescimentoPequenoNaoTroca() async throws {
        let arquivo = ChatsEmMemoria()
        let motor = MotorDeConversaFalso([])
        motor.roteiro([
            // Resposta 1: já começa em 40_000 (acima do teto 20_000!).
            { [motor] _, falar in
                falar(.texto("Um."))
                motor.definirContexto(40_000, em: "s1")
            },
            // Resposta 2: cresce só 4_000 (< 20_000 / 4 = 5_000).
            { [motor] _, falar in
                falar(.texto("Dois."))
                motor.definirContexto(44_000, em: "s1")
            },
            // Resposta 3: cresce mais 2_000 (agora 46_000 - 40_000 = 6_000 >= 5_000).
            { [motor] _, falar in
                falar(.texto("Três."))
                motor.definirContexto(46_000, em: "s1")
            },
            // Resposta 4: agora sim deve trocar!
            { _, falar in falar(.texto("Quatro.")) },
        ])

        let at = atendente(motor, arquivo: arquivo, conversa: AjustesDaConversa(tokensPorSessao: 20_000))
        let id = UUID()

        await at.enviar("m1", em: id)
        #expect(motor.abertas == 1)
        // Segunda mensagem NÃO troca mesmo com contexto 40_000 >= 20_000.
        await at.enviar("m2", em: id)
        #expect(motor.abertas == 1)
        // Terceira mensagem NÃO troca porque crescimento (4_000) < 5_000.
        await at.enviar("m3", em: id)
        #expect(motor.abertas == 1)
        // Quarta mensagem TROCA porque 46_000 >= 20_000 e 46_000 - 40_000 = 6_000 >= 5_000.
        await at.enviar("m4", em: id)
        #expect(motor.abertas == 2)
    }

    @Test func semContextoDoMotorAEstimativaTrocaUmaSessaoLonga() async throws {
        let arquivo = ChatsEmMemoria()
        let textoEnorme = String(repeating: "a", count: 65_000) // ~21_667 tokens só de texto
        let motor = MotorDeConversaFalso([
            // Resposta 1: curta -> contexto inicial baixo (via Estimativa).
            { _, falar in falar(.texto("curta")) },
            // Resposta 2: enorme -> Estimativa ultrapassa teto (20_000) e crescimento >= 5_000.
            { ferramentas, falar in
                await ferramentas.entregou(30_000)
                falar(.texto(textoEnorme))
            },
            // Resposta 3: deve abrir s2!
            { _, falar in falar(.texto("na sessão nova")) },
        ])

        let at = atendente(motor, arquivo: arquivo, conversa: AjustesDaConversa(tokensPorSessao: 20_000))
        let id = UUID()

        await at.enviar("m1", em: id)
        await at.enviar("m2", em: id)
        #expect(motor.abertas == 1)
        await at.enviar("m3", em: id)
        #expect(motor.abertas == 2)
        #expect(motor.recebidas.last?.contains("<conversa>") == true)
    }
}
