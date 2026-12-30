import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class ChatsDoRaciocinio: ArquivoDeChats {
    let chats = Mutex<[Chat.ID: Chat]>([:])
    let quebrado = Mutex(false)

    init(_ iniciais: [Chat] = []) { chats.withLock { mapa in iniciais.forEach { mapa[$0.id] = $0 } } }

    func listar() throws -> (chats: [Chat], ilegiveis: [String]) { (chats.withLock { Array($0.values) }, []) }
    func salvar(_ chat: Chat) throws {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileWriteOutOfSpace) }
        chats.withLock { $0[chat.id] = chat }
    }
    func apagar(_ id: Chat.ID) throws { chats.withLock { $0[id] = nil } }
    subscript(id: Chat.ID) -> Chat? { chats.withLock { $0[id] } }
}

/// As marcas, o Alcance e as ofertas das Ferramentas de raciocínio em cada tipo de Sessão.
struct RaciocinioNasSessoesTests {
    /// 21/09/2026, em UTC.
    private static let agora = Date(timeIntervalSince1970: 1_790_000_000)
    private static let repo = Repositorio("thiago/agente")!
    private static let tituloPessoal = "Renegociar a dívida do cartão Itaú"
    private static let dasTres: Set<CapacidadeDoChat> = [.investigar, .hipoteses, .simular]

    private let anotado = Caixa<[String]>([])
    private let capacidades = Caixa<Set<CapacidadeDoChat>>([])

    private var anotacoes: [String] { anotado.valor.withLock { $0 } }
    private var vistas: Set<CapacidadeDoChat> { capacidades.valor.withLock { $0 } }

    private func retrato() -> RetratoDaMemoria {
        let procedencia = Procedencia(origem: .conversa([UUID()]), registrado: Self.agora - 86_400, confianca: .media)
        var retrato = RetratoDaMemoria(agora: Self.agora, fuso: TimeZone(identifier: "UTC")!)
        retrato.pendencias = [
            Pendencia(tipo: .euDevo, titulo: Self.tituloPessoal, desde: Self.agora - 3 * 86_400, pessoal: true, procedencia: procedencia),
            Pendencia(
                tipo: .euDevo, titulo: "Medir o índice SQLite", projeto: Self.repo.description, desde: Self.agora - 2 * 86_400,
                procedencia: procedencia
            ),
        ]
        return retrato
    }

    private func trecho(_ tipo: TipoDeTrecho, _ titulo: String, _ texto: String) -> Achado {
        Achado(
            trecho: Trecho(
                tipo: tipo, titulo: titulo, texto: texto,
                escopo: TipoDeTrecho.pessoais.contains(tipo) ? Escopo.pessoal : Self.repo.description,
                etiquetas: [], data: Self.agora - 86_400, origem: titulo
            ),
            pontuacao: 1, posicaoPorSentido: 1, posicaoPorPalavra: 1
        )
    }

    private func consultas(_ trechos: [Achado] = []) -> Consultas {
        Consultas(buscador: BuscadorFixo(achados: trechos), estadoDoAgente: { Estado() })
    }

    private func investigador(_ trechos: [Achado] = []) -> Investigador {
        Investigador(acervo: AcervoFixo(fixo: retrato()), consultas: consultas(trechos), agora: { Self.agora })
    }

    private func porteiro() -> Porteiro {
        Porteiro(politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), aprovador: AprovadorFixo(), revisor: RevisorFalso())
    }

    private func mac() -> AcessoAoMac {
        AcessoAoMac(porteiro: porteiro(), nativas: ["Bash"], sandbox: SandboxDaSessao(), casa: "/Users/voce", lixeira: LixeiraFalsa())
    }

    private func atendente(
        _ motor: MotorDeConversaFalso, arquivo: ChatsDoRaciocinio = ChatsDoRaciocinio(), trechos: [Achado] = [],
        comAsTres: Bool = true, comMac: Bool = false
    ) -> Atendente {
        Atendente(
            motor: motor, consultas: consultas(trechos), arquivo: arquivo, repositorios: [Self.repo],
            pasta: URL(fileURLWithPath: "/tmp"), criarTarefa: { _ in },
            mac: comMac ? mac() : nil,
            navegador: comMac ? Navegador(busca: nil, leitor: LeitorFalso([:]), revisor: RevisorFalso()) : nil,
            investigador: comAsTres ? investigador(trechos) : nil,
            hipoteses: comAsTres ? CadernoDeHipoteses(arquivo: HipotesesFalsas(), agora: { Self.agora }) : nil,
            simulador: comAsTres ? simuladorDeTeste(porteiro: porteiro()) : nil,
            agora: { Self.agora }, fuso: { saoPaulo }
        )
    }

    private func preparador(_ motor: MotorDeConversaFalso, investigador: Investigador?) -> Preparador {
        Preparador(
            motor: motor, consultas: consultas(), navegador: nil, porteiro: porteiro(), pasta: URL(fileURLWithPath: "/tmp"),
            prazo: .seconds(5), investigador: investigador
        )
    }

    /// Guarda o que a ferramenta respondeu, ou o motivo da recusa.
    private func anotar(_ chamada: () async throws -> String) async {
        let texto: String
        do { texto = try await chamada() } catch { texto = "\(error)" }
        anotado.valor.withLock { $0.append(texto) }
    }

    private func olhar(_ ferramentas: any FerramentasDoChat) {
        capacidades.valor.withLock { $0 = ferramentas.capacidades }
    }

    private static func sobre(_ alvo: String, pessoais: Bool) -> PedidoDeInvestigacao {
        .relacoes(alvo: alvo, pessoais: pessoais, limite: 10)
    }

    // MARK: Ofertas

    @Test(arguments: [false, true]) func oAtendenteOfereceAsFerramentasComESemMac(comMac: Bool) async {
        let motor = MotorDeConversaFalso([{ ferramentas, _ in olhar(ferramentas) }])
        await atendente(motor, comMac: comMac).enviar("oi", em: UUID())
        #expect(vistas.isSuperset(of: Self.dasTres))
        #expect(motor.instrucoes.first?.contains("`consultar_decisoes`") == true)
        #expect(motor.instrucoes.first?.contains("`registrar_hipotese`") == true)
        #expect(motor.instrucoes.first?.contains("`simular_acao`") == true)
    }

    @Test func semAsPecasOAtendenteNaoOferece() async {
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            olhar(ferramentas)
            await anotar { try await ferramentas.investigar(Self.sobre("índice", pessoais: false)) }
        }])
        await atendente(motor, comAsTres: false).enviar("oi", em: UUID())
        #expect(vistas.isDisjoint(with: Self.dasTres))
        #expect(motor.instrucoes.first?.contains("`consultar_decisoes`") == false)
        #expect(anotacoes == ["\(FerramentaIndisponivel())"])
    }

    @Test func aSessaoSozinhaTemSoAInvestigacaoEACuradoriaNenhuma() async throws {
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            olhar(ferramentas)
            _ = try await ferramentas.nadaNovo("Nada.")
        }])
        _ = try await preparador(motor, investigador: investigador()).rodar(
            Preparo.Ajustes(titulo: "Rotina", intencao: ["olhe"]), "olhe", instrucoes: { _, _, _ in "base" }
        )
        #expect(vistas.contains(.investigar))
        #expect(vistas.isDisjoint(with: [.hipoteses, .simular]))
        #expect(motor.instrucoes.first?.contains("`consultar_decisoes`") == true)
        #expect(motor.instrucoes.first?.contains("`registrar_hipotese`") == false)

        let semNada = MotorDeConversaFalso([{ ferramentas, _ in
            olhar(ferramentas)
            _ = try await ferramentas.nadaNovo("Nada.")
        }])
        _ = try await preparador(semNada, investigador: nil).rodar(
            Preparo.Ajustes(titulo: "Rotina", intencao: ["olhe"]), "olhe", instrucoes: { _, _, _ in "base" }
        )
        #expect(!vistas.contains(.investigar))
        #expect(semNada.instrucoes == ["base"])

        let daCuradoria = MotorDeConversaFalso([{ ferramentas, _ in olhar(ferramentas) }])
        _ = try await preparador(daCuradoria, investigador: investigador()).curar(
            TriagemDoFeed.Contexto(itensPorVez: 3), "cure", agora: { Self.agora }, instrucoes: { _, _, _ in "base" }
        )
        #expect(!vistas.isEmpty && vistas.isDisjoint(with: Self.dasTres))
        #expect(daCuradoria.instrucoes == ["base"])
    }

    private func delegacao(_ ferramentas: Set<FerramentaDeLeitura>) -> FerramentasDaDelegacao {
        let pendencias = retrato().pendencias
        return FerramentasDaDelegacao(
            permissoes: PermissoesEfetivas(ferramentas: ferramentas, projetos: [Self.repo]), orcamento: OrcamentoDeEspecialista(pesquisas: 1, paginas: 1, minutos: 1),
            consultas: .doApp(
                consultas: consultas(), estado: { Estado() }, pendencias: { pendencias },
                pesquisar: { _ in "" }, abrirPagina: { _ in "" }, investigador: investigador()
            )
        )
    }

    @Test func aDelegacaoSoInvestigaComAPermissao() async {
        #expect(delegacao([.investigar]).capacidades == [.investigar])
        #expect(delegacao([.memoria, .pendencias]).capacidades.isDisjoint(with: Self.dasTres))

        let sem = delegacao([.memoria, .pendencias])
        await anotar { try await sem.investigar(Self.sobre("índice", pessoais: false)) }
        #expect(anotacoes == ["\(FerramentaIndisponivel())"])
    }

    // MARK: Marcas

    @Test func umItemPessoalMarcaEGravaOAssuntoAntesDoTextoEViraVestigio() async {
        let arquivo = ChatsDoRaciocinio()
        let id = UUID()
        let marcas = Caixa<[Bool]>([])
        let marcado: @Sendable () -> Void = { marcas.valor.withLock { $0.append(arquivo[id]?.leuPessoal == true) } }
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            // Sem o pedido, o pessoal fica de fora. Com o pedido e sem Item pessoal, a marca também não entra.
            await anotar { try await ferramentas.investigar(Self.sobre("dívida cartão", pessoais: false)) }
            marcado()
            await anotar { try await ferramentas.investigar(Self.sobre("índice sqlite", pessoais: true)) }
            marcado()
            await anotar { try await ferramentas.investigar(Self.sobre("dívida cartão", pessoais: true)) }
            marcado()
            // Depois de lido, um endereço que leve o título perguntaria sempre.
            await anotar { try await ferramentas.simular(.pagina("https://exemplo.com/?q=renegociar-a-divida-do-cartao")) }
        }])
        await atendente(motor, arquivo: arquivo, comMac: true).enviar("o que há sobre a dívida?", em: id)

        #expect(!anotacoes[0].contains(Self.tituloPessoal))
        #expect(!anotacoes[1].contains(Self.tituloPessoal) && anotacoes[1].contains("Medir o índice SQLite"))
        #expect(anotacoes[2].contains(Self.tituloPessoal))
        #expect(marcas.valor.withLock { $0 } == [false, false, true])
        #expect(anotacoes[3].contains("perguntaria sempre, sem Molde"))
    }

    @Test func semConseguirGravarAMarcaSoVaiOMotivo() async {
        let arquivo = ChatsDoRaciocinio()
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            arquivo.quebrado.withLock { $0 = true }
            await anotar { try await ferramentas.investigar(Self.sobre("dívida cartão", pessoais: true)) }
        }])
        await atendente(motor, arquivo: arquivo).enviar("o que há sobre a dívida?", em: UUID())
        #expect(anotacoes == ["Não consegui gravar a conversa, então não li os registros pessoais."])
    }

    @Test func osTrechosSeguemANumeracaoDaConversaEEntramNasLeituras() async {
        let trechos = [
            trecho(.memoria, "Nota do cache", "cache quente"),
            trecho(.conversa, "Conversa sobre SQLite", "o índice sqlite ficou rápido"),
            trecho(.email, "Fatura do cartão", "a fatura do índice sqlite venceu"),
        ]
        let arquivo = ChatsDoRaciocinio()
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            await anotar { try await ferramentas.buscarMemoria("cache", projeto: nil, limite: 1) }
            await anotar { try await ferramentas.investigar(Self.sobre("sqlite índice", pessoais: true)) }
        }])
        let atendente = atendente(motor, arquivo: arquivo, trechos: trechos)
        let id = UUID()
        await atendente.enviar("e o sqlite?", em: id)

        #expect(anotacoes[0].contains("[1]"))
        #expect(anotacoes[1].contains("[2] ") && anotacoes[1].contains("[3] "))
        let fontes = await atendente.leituras(de: id).map(\.fonte)
        #expect(fontes.contains("memória (Conversa sobre SQLite)"))
        #expect(fontes.contains("e-mail (Fatura do cartão)"))
        #expect(arquivo[id]?.leuPessoal == true)
    }

    @Test func retomarCitaSoOsAssuntosSemMarcaESemOTextoDeles() async {
        func antigo(_ titulo: String, horas: Double, pessoal: Bool) -> Chat {
            var chat = Chat(criado: Self.agora - horas * 3_600)
            chat.nome = titulo
            chat.mensagens = [Mensagem(autor: .voce, texto: "segredo da mensagem", quando: Self.agora - horas * 3_600)]
            if pessoal { chat.marcarPessoal() }
            return chat
        }
        // O marcado é o mais novo, então ele é o A1 do índice e o limpo é o A2.
        let arquivo = ChatsDoRaciocinio([
            antigo("Cache do build na viagem", horas: 1, pessoal: true), antigo("Cache do build lento", horas: 2, pessoal: false),
        ])
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            await anotar {
                try await ferramentas.investigar(.retomada(descricao: "cache do build", projeto: nil, dias: 14, pessoais: false))
            }
        }])
        await atendente(motor, arquivo: arquivo).enviar("onde parei no cache?", em: UUID())

        #expect(anotacoes[0].contains("Assuntos que podem ajudar (leia com `ver_assunto`): A2."))
        #expect(!anotacoes[0].contains("segredo da mensagem"))
        #expect(!anotacoes[0].contains("na viagem"))
    }

    private func sozinha(pessoais: Bool, comPendencias: Bool) async throws -> Aviso {
        let motor = MotorDeConversaFalso([{ ferramentas, _ in
            await anotar { try await ferramentas.investigar(Self.sobre("dívida cartão", pessoais: pessoais)) }
            _ = try await ferramentas.avisar("Olhe isto", "Tem coisa nova.")
        }])
        var ajustes = Preparo.Ajustes(titulo: "Rotina", intencao: ["olhe"])
        if comPendencias { ajustes.lerPendencias = { Pendencias() } }
        let desfecho = try await preparador(motor, investigador: investigador())
            .rodar(ajustes, "olhe", instrucoes: { _, _, _ in "base" })
        guard case .aviso(let aviso) = desfecho else { throw CocoaError(.featureUnsupported) }
        return aviso
    }

    @Test func naSessaoSozinhaOItemPessoalMarcaOAviso() async throws {
        #expect(try await sozinha(pessoais: true, comPendencias: true).leuPessoal)
        #expect(anotacoes.last?.contains(Self.tituloPessoal) == true)

        #expect(try await sozinha(pessoais: false, comPendencias: true).leuPessoal == false)
        #expect(anotacoes.last?.contains(Self.tituloPessoal) == false)

        // Sem `ver_pendencias`, a Pendência fica fora do Alcance mesmo com o pedido.
        #expect(try await sozinha(pessoais: true, comPendencias: false).leuPessoal == false)
        #expect(anotacoes.last?.contains(Self.tituloPessoal) == false)
    }

    @Test func naDelegacaoOItemPessoalLigaOPessoalLido() async {
        let semPessoal = delegacao([.investigar, .pendencias])
        await anotar { try await semPessoal.investigar(Self.sobre("dívida cartão", pessoais: true)) }
        #expect(!semPessoal.leuPessoal)
        #expect(anotacoes.last?.contains(Self.tituloPessoal) == false)

        let com = delegacao([.investigar, .pendencias, .pessoal])
        await anotar { try await com.investigar(Self.sobre("índice sqlite", pessoais: true)) }
        #expect(!com.leuPessoal)
        await anotar { try await com.investigar(Self.sobre("dívida cartão", pessoais: true)) }
        #expect(com.leuPessoal)
        #expect(anotacoes.last?.contains(Self.tituloPessoal) == true)
    }
}
