import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class ChatsDasHipoteses: ArquivoDeChats {
    let chats = Mutex<[Chat.ID: Chat]>([:])
    init(_ iniciais: [Chat] = []) { chats.withLock { mapa in iniciais.forEach { mapa[$0.id] = $0 } } }
    func listar() throws -> (chats: [Chat], ilegiveis: [String]) { (chats.withLock { Array($0.values) }, []) }
    func salvar(_ chat: Chat) throws { chats.withLock { $0[chat.id] = chat } }
    func apagar(_ id: Chat.ID) throws { chats.withLock { $0[id] = nil } }
    subscript(id: Chat.ID) -> Chat? { chats.withLock { $0[id] } }
}

/// A nota, o Desfazer e o Cartão de hipótese numa conversa.
struct HipotesesNoAtendenteTests {
    /// 21/09/2026, em UTC.
    private static let agora = Date(timeIntervalSince1970: 1_790_000_000)

    private let respostas = Caixa<[String]>([])
    private var anotacoes: [String] { respostas.valor.withLock { $0 } }

    private static func procedencia() -> Procedencia {
        Procedencia(origem: .conversa([UUID()]), registrado: agora - 86_400, confianca: .media)
    }

    /// H1, H2 e H3 abertas, com uma Pendência feita que serve de Evidência para as três.
    private static func tresHipoteses() -> Hipoteses {
        var hipoteses = Hipoteses()
        for texto in ["o índice sqlite está lento", "o índice sqlite ocupa muito disco", "o índice sqlite trava na busca"] {
            _ = try! hipoteses.registrar(
                texto: texto, comoConfirmar: "", projeto: nil, pessoas: [], pessoal: false, procedencia: procedencia(), em: agora - 86_400
            )
        }
        return hipoteses
    }

    private static func retrato(_ hipoteses: Hipoteses) -> RetratoDaMemoria {
        var retrato = RetratoDaMemoria(agora: agora, fuso: TimeZone(identifier: "UTC")!)
        retrato.hipoteses = hipoteses.itens
        retrato.pendencias = [Pendencia(
            tipo: .euDevo, titulo: "Medir o índice sqlite", desde: agora - 3 * 86_400, situacao: .feita, concluida: agora - 86_400,
            procedencia: procedencia()
        )]
        return retrato
    }

    private func atendente(
        _ motor: MotorDeConversaFalso, _ arquivo: ChatsDasHipoteses, caderno: CadernoDeHipoteses, retrato hipoteses: Hipoteses = Hipoteses()
    ) -> Atendente {
        let consultas = Consultas(buscador: BuscadorFixo(), estadoDoAgente: { Estado() })
        return Atendente(
            motor: motor, consultas: consultas, arquivo: arquivo, repositorios: [], pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in },
            investigador: Investigador(
                acervo: AcervoFixo(fixo: Self.retrato(hipoteses)), consultas: consultas, agora: { Self.agora }
            ),
            hipoteses: caderno, agora: { Self.agora }, fuso: { saoPaulo }
        )
    }

    private func anotar(_ chamada: () async throws -> String) async {
        let texto: String
        do { texto = try await chamada() } catch { texto = "\(error)" }
        respostas.valor.withLock { $0.append(texto) }
    }

    private func registrar(_ texto: String) -> MotorDeConversaFalso.Passo {
        { ferramentas, _ in await anotar { try await ferramentas.registrarHipotese(PedidoDeHipotese(texto: texto)) } }
    }

    private func validar(_ hipoteses: String...) -> MotorDeConversaFalso.Passo {
        { ferramentas, _ in
            for hipotese in hipoteses {
                await anotar { try await ferramentas.investigar(.validar(hipotese: hipotese, pessoais: false, limite: 10)) }
            }
        }
    }

    // MARK: Registrar

    @Test(arguments: [(false, false), (true, false), (false, true)])
    func aMarcaDoAssuntoDecidePessoalEConfianca(pessoal: Bool, suspeito: Bool) async throws {
        var antigo = Chat(criado: Self.agora - 600)
        antigo.mensagens = [Mensagem(autor: .voce, texto: "oi", quando: Self.agora - 600)]
        if pessoal { antigo.marcarPessoal() }
        if suspeito { antigo.marcarSuspeito() }
        let arquivo = ChatsDasHipoteses([antigo])
        let disco = HipotesesFalsas()
        let motor = MotorDeConversaFalso([registrar("o cache do build está frio")])
        await atendente(motor, arquivo, caderno: CadernoDeHipoteses(arquivo: disco, agora: { Self.agora }))
            .enviar("acho que o cache está frio", em: antigo.id)

        let guardada = try #require(disco.hipoteses.itens.first)
        #expect(guardada.pessoal == pessoal)
        #expect(guardada.procedencia.confianca == (pessoal || suspeito ? .baixa : .media))
        #expect(guardada.procedencia.origem == .conversa([antigo.id]))
        #expect(anotacoes == ["Anotei a hipótese H1. A pessoa vê a nota com Desfazer."])
        #expect(arquivo[antigo.id]?.mensagens.last?.hipoteses?.map(\.hipotese) == [guardada])
    }

    @Test func aRepetidaNaoGanhaNotaEODesfazerApagaSoEnquantoNadaMudou() async throws {
        let arquivo = ChatsDasHipoteses()
        let disco = HipotesesFalsas()
        let caderno = CadernoDeHipoteses(arquivo: disco, agora: { Self.agora })
        let motor = MotorDeConversaFalso([
            registrar("o cache do build está frio"), registrar("O cache do build está FRIO"), registrar("a fila do CI entope"),
        ])
        let atendente = atendente(motor, arquivo, caderno: caderno)
        let id = UUID()
        await atendente.enviar("um", em: id)
        await atendente.enviar("dois", em: id)
        await atendente.enviar("três", em: id)

        #expect(anotacoes[1] == "Já existe: H1 (aberta).")
        let notas = arquivo[id]?.mensagens.compactMap(\.hipoteses).joined().map { $0 } ?? []
        #expect(notas.map(\.hipotese.numero) == [1, 2])

        await atendente.desfazerHipotese(notas[0].id, em: id)
        #expect(disco.hipoteses.itens.map(\.numero) == [2])
        #expect(arquivo[id]?.mensagens.compactMap(\.hipoteses).joined().first?.desfeita == true)

        // A segunda mudou depois do registro: ela fica, e a nota diz que não deu.
        _ = try await caderno.concluir(notas[1].hipotese.id, como: .confirmada, evidencias: [])
        await atendente.desfazerHipotese(notas[1].id, em: id)
        #expect(disco.hipoteses.itens.map(\.numero) == [2])
        let segunda = arquivo[id]?.mensagens.compactMap(\.hipoteses).joined().last
        #expect(segunda?.desfeita == false && segunda?.naoDeuParaDesfazer == true)
    }

    // MARK: Cartão

    @Test func validarDeNovoTrocaOCartaoEOsBotoesMudamSoOQueEstaAberto() async throws {
        let hipoteses = Self.tresHipoteses()
        let arquivo = ChatsDasHipoteses()
        let disco = HipotesesFalsas(hipoteses)
        let caderno = CadernoDeHipoteses(arquivo: disco, agora: { Self.agora })
        let motor = MotorDeConversaFalso([validar("H1", "H1", "H2", "H3")])
        let atendente = atendente(motor, arquivo, caderno: caderno, retrato: hipoteses)
        let id = UUID()
        await atendente.enviar("confere as três", em: id)

        #expect(anotacoes.allSatisfy { $0.hasSuffix("Só a pessoa confirma ou refuta, no cartão.") })
        let cartoes = try #require(arquivo[id]?.mensagens.last?.cartoesDeHipotese)
        #expect(cartoes.map(\.numero) == [1, 2, 3])
        #expect(cartoes.allSatisfy { $0.situacao == .aguardando && !$0.evidencias.isEmpty })
        #expect(disco.gravacoes == 0)

        func situacoes() -> [CartaoDeHipotese.Situacao] { arquivo[id]?.mensagens.last?.cartoesDeHipotese?.map(\.situacao) ?? [] }

        await atendente.confirmarHipotese(cartoes[0].id, em: id)
        await atendente.refutarHipotese(cartoes[1].id, em: id)
        await atendente.manterHipoteseAberta(cartoes[2].id, em: id)
        #expect(situacoes() == [.confirmada, .refutada, .mantida])
        #expect(disco.hipoteses.itens.map(\.situacao) == [.confirmada, .refutada, .aberta])
        #expect(disco.hipoteses.itens[0].evidencias == cartoes[0].evidencias)
        #expect(disco.hipoteses.itens[0].concluida == Self.agora)

        // Um cartão já decidido não muda de novo.
        await atendente.refutarHipotese(cartoes[0].id, em: id)
        #expect(situacoes().first == .confirmada && disco.hipoteses.itens[0].situacao == .confirmada)
    }

    @Test(arguments: [false, true])
    func aHipoteseConcluidaPorForaApareceNoCartaoSemMudar(mantendo: Bool) async throws {
        let hipoteses = Self.tresHipoteses()
        let arquivo = ChatsDasHipoteses()
        let disco = HipotesesFalsas(hipoteses)
        let caderno = CadernoDeHipoteses(arquivo: disco, agora: { Self.agora })
        let atendente = atendente(
            MotorDeConversaFalso([validar("H1")]), arquivo, caderno: caderno, retrato: hipoteses
        )
        let id = UUID()
        await atendente.enviar("confere", em: id)
        let cartao = try #require(arquivo[id]?.mensagens.last?.cartoesDeHipotese?.first)
        _ = try await caderno.concluir(cartao.hipotese, como: .descartada, evidencias: [])

        if mantendo {
            await atendente.manterHipoteseAberta(cartao.id, em: id)
        } else {
            await atendente.confirmarHipotese(cartao.id, em: id)
        }
        let depois = arquivo[id]?.mensagens.last?.cartoesDeHipotese?.first
        #expect(depois?.situacao == .jaConcluida && depois?.situacaoEncontrada == .descartada)
        #expect(disco.hipoteses.itens[0].situacao == .descartada)
    }

    @Test func textoAvulsoNaoGravaNemGanhaCartao() async {
        let arquivo = ChatsDasHipoteses()
        let disco = HipotesesFalsas()
        let atendente = atendente(
            MotorDeConversaFalso([validar("o índice sqlite está lento")]), arquivo,
            caderno: CadernoDeHipoteses(arquivo: disco, agora: { Self.agora })
        )
        let id = UUID()
        await atendente.enviar("será?", em: id)

        #expect(disco.gravacoes == 0 && disco.hipoteses.itens.isEmpty)
        #expect(arquivo[id]?.mensagens.last?.cartoesDeHipotese == nil)
        #expect(anotacoes.first?.contains("não a dê como confirmada nem refutada") == true)
    }

    // MARK: Fora de uma conversa

    @Test func semConversaNaoHaCartao() async throws {
        let hipoteses = Self.tresHipoteses()
        let investigador = Investigador(
            acervo: AcervoFixo(fixo: Self.retrato(hipoteses)),
            consultas: Consultas(buscador: BuscadorFixo(), estadoDoAgente: { Estado() }), agora: { Self.agora }
        )
        for alcance in [
            AlcanceDaInvestigacao.daSessaoSozinha(pessoais: false, comPendencias: true),
            .daDelegacao(PermissoesEfetivas(ferramentas: [.investigar], projetos: []), pessoais: false),
        ] {
            let resultado = try await investigador.responder(.validar(hipotese: "H1", pessoais: false, limite: 10), alcance: alcance)
            #expect(resultado.cartao == nil)
            #expect(!resultado.texto(aPartirDe: 1).contains("no cartão"))
        }
    }

    // MARK: Caderno

    @Test func oCadernoComecaEmH1ENaoGravaPorCimaDeUmArquivoEstragado() async throws {
        let disco = HipotesesFalsas()
        let caderno = CadernoDeHipoteses(arquivo: disco, agora: { Self.agora })
        let primeira = try await caderno.registrar(
            PedidoDeHipotese(texto: "a primeira"), pessoal: false, procedencia: Self.procedencia()
        )
        guard case .nova(let nova) = primeira else { Issue.record("era para ser nova"); return }
        #expect(nova.codigo == "H1")

        let estragado = HipotesesFalsas()
        estragado.estado.withLock { $0.leituraQuebrada = true }
        let outro = CadernoDeHipoteses(arquivo: estragado, agora: { Self.agora })
        await #expect(throws: (any Error).self) {
            _ = try await outro.registrar(PedidoDeHipotese(texto: "x"), pessoal: false, procedencia: Self.procedencia())
        }
        #expect(estragado.gravacoes == 0)
    }
}
