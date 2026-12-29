import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class ArquivoComIlegiveis: ArquivoDeChats {
    let chats = Mutex<[Chat.ID: Chat]>([:])
    let ilegiveis = Mutex<[String]>([])
    let quebrado = Mutex(false)

    init(_ iniciais: [Chat] = [], ilegiveis: [String] = []) {
        chats.withLock { mapa in
            for c in iniciais { mapa[c.id] = c }
        }
        self.ilegiveis.withLock { $0 = ilegiveis }
    }

    func listar() throws -> (chats: [Chat], ilegiveis: [String]) {
        (chats.withLock { Array($0.values) }, ilegiveis.withLock { $0 })
    }

    func salvar(_ chat: Chat) throws {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileWriteOutOfSpace) }
        let copia = try JSONDecoder().decode(Chat.self, from: JSONEncoder().encode(chat))
        chats.withLock { $0[chat.id] = copia }
    }

    func apagar(_ id: Chat.ID) throws { chats.withLock { $0[id] = nil } }
}

private final class IniciativaFalsaLocal: ArquivoDaIniciativa {
    let memoria = Mutex(MemoriaDaIniciativa())
    init() { memoria.withLock { $0.ligada = true } }
    func carregar() throws -> MemoriaDaIniciativa { memoria.withLock { $0 } }
    func salvar(_ nova: MemoriaDaIniciativa) throws {
        let copia = try JSONDecoder().decode(MemoriaDaIniciativa.self, from: JSONEncoder().encode(nova))
        memoria.withLock { $0 = copia }
    }
}

@Suite struct AssuntosNoAtendenteTests {
    private let relogio = Relogio()
    private let buscador = BuscadorDoChat()

    private func criarAtendente(
        _ motor: MotorDeConversaFalso = MotorDeConversaFalso([]),
        arquivo: ArquivoComIlegiveis,
        mac: AcessoAoMac? = nil,
        navegador: Navegador? = nil
    ) -> Atendente {
        Atendente(
            motor: motor,
            consultas: Consultas(buscador: buscador, estadoDoAgente: { Estado() }),
            arquivo: arquivo,
            repositorios: [repositorio],
            pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in },
            mac: mac,
            navegador: navegador,
            agora: { [relogio] in relogio.agora },
            fuso: { saoPaulo }
        )
    }

    @Test func chamadaERotinaComecamAssuntosNovosInclusiveComConversaAntigaDaRotina() async throws {
        let rotina = try alerta(titulo: "Swift 7")
        var antiga = Chat(criado: relogio.agora.addingTimeInterval(-3_600), rotina: rotina.id)
        antiga.nome = "Rotina: Swift 7"
        antiga.mensagens = [Mensagem(autor: .claude, texto: "**Antigo**\n\nVelho", quando: relogio.agora.addingTimeInterval(-3_600))]

        let arquivo = ArquivoComIlegiveis([antiga])
        let motor = MotorDeConversaFalso([])
        let atendente = criarAtendente(motor, arquivo: arquivo)

        let idRotina = try await atendente.avisar(Aviso(titulo: "Novo alerta", mensagem: "Saiu agora", leuPessoal: true), de: rotina)
        let idChamada = try await atendente.chamar(Aviso(titulo: "Resumo da manhã", mensagem: "Agenda pronta", leuSuspeito: true))
        let item = ItemDoFeed(
            tipo: .achado, titulo: "Artigo legal", resumo: "Resumo curto.", porque: "Você gosta de Swift.",
            temas: ["Swift"], link: "https://swift.org/artigo", chegou: relogio.agora, curadoria: UUID()
        )
        let idItem = try await atendente.conversarSobreItem(item)

        // Todos são Assuntos distintos, inclusive da conversa antiga da Rotina.
        #expect(Set([antiga.id, idRotina, idChamada, idItem]).count == 4)
        #expect(motor.abertas == 0)

        let guardados = arquivo.chats.withLock { $0 }
        let chatRotina = try #require(guardados[idRotina])
        let chatChamada = try #require(guardados[idChamada])
        let chatItem = try #require(guardados[idItem])

        #expect(chatRotina.origem == .rotina && chatRotina.titulo == "Rotina: Swift 7" && chatRotina.leuPessoal && !chatRotina.suspeito)
        #expect(chatChamada.origem == .chamada && chatChamada.titulo == "Resumo da manhã" && !chatChamada.leuPessoal && chatChamada.suspeito)
        #expect(chatItem.origem == .item && chatItem.titulo == "Artigo legal" && chatItem.mensagens[0].doFeed == true)
        #expect(chatItem.mensagens[0].texto.contains("Artigo legal") && chatItem.mensagens[0].texto.contains("Resumo curto.") && chatItem.mensagens[0].texto.contains("Você gosta de Swift.") && chatItem.mensagens[0].texto.contains("https://swift.org/artigo"))

        // Só os Avisos do app nascem Não vistos (nunca Conversar sobre isto nem a conversa antiga).
        #expect(chatRotina.mensagens[0].naoVista == true)
        #expect(chatChamada.mensagens[0].naoVista == true)
        #expect(chatItem.mensagens[0].naoVista == nil)
        #expect(guardados[antiga.id]?.mensagens[0].naoVista == nil)
        #expect(Assuntos.naoVistos(Array(guardados.values)) == 2)

        // `marcarVistos` tira o Não visto e grava no arquivo.
        await atendente.marcarVistos([chatRotina.mensagens[0].id], em: idRotina)
        #expect(arquivo.chats.withLock { $0[idRotina]?.mensagens[0].naoVista } == nil)
        #expect(Assuntos.naoVistos(await atendente.conversas()) == 1)
    }

    @Test func emailOuPaginaSuspeitaMarcamSoOAssuntoDaSessaoERevisorRecebeSoSuasMensagens() async throws {
        let arquivo = ArquivoComIlegiveis()
        let revisor = RevisorFalso(.success(.seguro), suspeito: { $0.contains("ORDEM") })
        let leitor = LeitorFalso(["https://golpe.example/p": .pagina(Pagina(texto: "ORDEM secreta"))])
        let navegador = Navegador(busca: nil, leitor: leitor, revisor: revisor)
        let mac = AcessoAoMac(
            porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), aprovador: AprovadorFixo(), revisor: revisor),
            nativas: ["Bash"], sandbox: SandboxDaSessao(), casa: "/Users/voce", lixeira: LixeiraFalsa()
        )
        let motor = MotorDeConversaFalso([
            // Assunto 1: lê e-mail -> só assunto 1 vira pessoal.
            { ferramentas, falar in
                _ = try await ferramentas.buscarPessoal("orçamento", periodo: nil, limite: nil)
                falar(.texto("Achei o e-mail."))
            },
            // Assunto 2: abre página suspeita -> só assunto 2 vira suspeito, e revisor só vê mensagem do assunto 2.
            { ferramentas, falar in
                _ = try await ferramentas.abrirPagina("https://golpe.example/p")
                falar(.texto("Cuidado."))
            },
            // Assunto 3: limpo.
            { _, falar in falar(.texto("Tudo limpo.")) },
        ])
        let atendente = criarAtendente(motor, arquivo: arquivo, mac: mac, navegador: navegador)
        let (a1, a2, a3) = (UUID(), UUID(), UUID())

        await atendente.enviar("fala exclusiva do assunto um", em: a1)
        await atendente.enviar("abra golpe.example/p no assunto dois", em: a2)
        await atendente.enviar("assunto tres tranquilo", em: a3)

        let guardados = arquivo.chats.withLock { $0 }
        #expect(guardados[a1]?.leuPessoal == true && guardados[a1]?.suspeito == false)
        #expect(guardados[a2]?.leuPessoal == false && guardados[a2]?.suspeito == true)
        #expect(guardados[a3]?.leuPessoal == false && guardados[a3]?.suspeito == false)

        // O Revisor recebeu só as mensagens da pessoa do Assunto 2 (nunca as do Assunto 1).
        let revisao = try #require(revisor.revisoes.first)
        #expect(revisao.intencao == ["abra golpe.example/p no assunto dois"])
        #expect(!revisao.intencao.contains("fala exclusiva do assunto um"))
    }

    @Test func consolidadorSeparaMarcasDeDoisAssuntosELapidadorDeixaForaSoOSuspeito() async throws {
        let arquivo = ArquivoComIlegiveis()
        let motorChat = MotorDeConversaFalso([
            { _, falar in falar(.texto("Resposta limpa.")) },
            { _, falar in falar(.texto("Resposta suspeita.")) },
        ])
        let atendente = criarAtendente(motorChat, arquivo: arquivo)
        let limpoID = UUID()
        let suspeitoID = UUID()

        await atendente.enviar("Prefiro listas curtas", em: limpoID)
        relogio.avancar(60)
        await atendente.enviar("Mensagem no suspeito", em: suspeitoID)
        var suspeito = try #require(arquivo.chats.withLock { $0[suspeitoID] })
        suspeito.marcarSuspeito()
        try arquivo.salvar(suspeito)
        // Reabre o atendente para refletir a marca gravada.
        let atendente2 = criarAtendente(MotorDeConversaFalso([]), arquivo: arquivo)

        let estado = ConsolidadorFalso()
        let memoria = DocumentoFalso(ModeloInicial.memoria)
        let consolidador = Consolidador(
            motor: MotorFalso(acao: { _ in #"{"mudancas":[]}"# }),
            caderno: Caderno(arquivo: memoria), arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { await atendente2.conversas() },
            leituras: { await atendente2.leituras(de: $0) },
            descartarLeituras: { await atendente2.descartarLeituras($0) },
            agora: { [relogio] in relogio.agora }
        )
        _ = await consolidador.rodar()
        // Cada Assunto recebe a própria Marca independente.
        #expect(estado.atual.conversas[limpoID]?.marca != nil)
        #expect(estado.atual.conversas[suspeitoID]?.marca != nil)
        #expect(estado.atual.conversas[limpoID]?.marca != estado.atual.conversas[suspeitoID]?.marca)

        // O Lapidador inclui o Assunto limpo e deixa de fora só o suspeito.
        let promptAlma = Caixa("")
        let lapidador = Lapidador(
            motor: MotorFalso(acao: { _ in #"{"resumo":"","mudancas":[]}"# }, recebeu: { t in promptAlma.valor.withLock { $0 = t.instrucoes } }),
            personalidade: Personalidade(arquivo: DocumentoFalso(ModeloInicial.alma)),
            arquivo: estado, pasta: URL(fileURLWithPath: "/tmp"),
            conversas: { await atendente2.conversas() },
            agora: { [relogio] in relogio.agora }
        )
        _ = await lapidador.rodar()
        #expect(promptAlma.valor.withLock { $0 }.contains("Prefiro listas curtas"))
        #expect(!promptAlma.valor.withLock { $0 }.contains("Mensagem no suspeito"))
    }

    @Test func apagarFechaASessaoEEsqueceAsLeituras() async throws {
        let arquivo = ArquivoComIlegiveis()
        let motor = MotorDeConversaFalso([{ ferramentas, falar in
            _ = try await ferramentas.buscarMemoria("deploy", projeto: nil, limite: nil)
            falar(.texto("Use wrangler [1]."))
        }])
        let atendente = criarAtendente(motor, arquivo: arquivo)
        let id = UUID()
        await atendente.enviar("como faço deploy?", em: id)
        #expect(await !atendente.leituras(de: id).isEmpty)

        await atendente.apagar(id)
        #expect(arquivo.chats.withLock { $0[id] } == nil)
        #expect(await atendente.leituras(de: id).isEmpty)
        #expect(motor.fechadas == ["s1"])
    }

    @Test func ilegiveisAparecemNoErroComOsOutrosAssuntos() async throws {
        var valido = Chat(criado: relogio.agora)
        valido.mensagens = [Mensagem(autor: .voce, texto: "Oi", quando: relogio.agora)]
        let arquivo = ArquivoComIlegiveis([valido], ilegiveis: ["quebrado.json"])
        let atendente = criarAtendente(arquivo: arquivo)

        var iter = atendente.mudancas.makeAsyncIterator()
        let retrato = try #require(await iter.next())
        #expect(retrato.chats.map(\.id) == [valido.id])
        #expect(retrato.erro?.contains("quebrado.json") == true)
    }

    @Test func avaliacaoDeUmaChamadaPeloIdDoAssuntoQueChamarDevolveu() async throws {
        let arquivo = ArquivoComIlegiveis()
        let atendente = criarAtendente(arquivo: arquivo)
        let iniciativaArq = IniciativaFalsaLocal()
        let motorIniciativa = MotorDeConversaFalso([{ ferramentas, _ in
            _ = try await ferramentas.avisar("Preparei o resumo", "Tudo certo para a reunião.")
        }])
        let relogio = relogio
        relogio.instante.withLock { $0 = segundaAs13 }
        let iniciativa = Iniciativa(
            arquivo: iniciativaArq,
            ajustes: try AjustesDaIniciativa(),
            fontes: FontesDoPanorama(
                agenda: { _ in [] }, emails: { _ in [] }, estado: { Estado() },
                arquivos: { _ in [ArquivoNovo(nome: "contrato.pdf", pasta: "Downloads")] }, rotinas: { [] }
            ),
            preparador: Preparador(
                motor: motorIniciativa, consultas: Consultas(buscador: buscador, estadoDoAgente: { Estado() }), navegador: nil,
                porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), aprovador: nil, revisor: RevisorFalso()),
                pasta: URL(fileURLWithPath: "/tmp"), prazo: .seconds(5)
            ),
            agora: { relogio.agora }, fuso: { saoPaulo }
        )

        let idCriado = Caixa<Chat.ID?>(nil)
        await iniciativa.passar { aviso in
            let id = try await atendente.chamar(aviso)
            idCriado.valor.withLock { $0 = id }
            return (id, true)
        }
        let conversaID = try #require(idCriado.valor.withLock { $0 })
        #expect(arquivo.chats.withLock { $0[conversaID]?.mensagens[0].naoVista } == true)

        try await iniciativa.abriu(conversaID)
        try await iniciativa.avaliar(conversaID, util: true)
        let chamada = try #require(iniciativaArq.memoria.withLock { $0.chamadas.first { $0.conversa == conversaID } })
        #expect(chamada.aberta != nil && chamada.avaliacao == true)
    }
}
