import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class ChatsDasAtividades: ArquivoDeChats {
    let chats = Mutex<[Chat.ID: Chat]>([:])
    func listar() throws -> (chats: [Chat], ilegiveis: [String]) { (chats.withLock { Array($0.values) }, []) }
    func salvar(_ chat: Chat) throws { chats.withLock { $0[chat.id] = chat } }
    func apagar(_ id: Chat.ID) throws { chats.withLock { $0[id] = nil } }
}

/// O que cada tipo de Sessão lê sobre as Ferramentas de raciocínio, e o que a janela mostra enquanto elas rodam.
struct InstrucoesDoRaciocinioTests {
    private static let investigacao = [
        "consultar_decisoes", "validar_hipotese", "detectar_contradicoes", "mapear_relacoes", "estimar_esforco",
        "avaliar_resultado", "retomar_trabalho", "identificar_bloqueios",
    ]

    private func conversa(investigar: Bool, hipoteses: Bool, simular: Bool) -> [String] {
        [
            Instrucoes.doChat(repositorios: [], comRaciocinio: investigar, comHipoteses: hipoteses, comSimular: simular),
            Instrucoes.doAssistente(
                repositorios: [], perfil: nil, casa: "/Users/voce", comRaciocinio: investigar, comHipoteses: hipoteses,
                comSimular: simular
            ),
        ]
    }

    @Test(arguments: [false, true], [false, true]) func cadaParteSoEntraComASuaFerramenta(hipoteses: Bool, simular: Bool) {
        for texto in conversa(investigar: true, hipoteses: hipoteses, simular: simular) {
            #expect(Self.investigacao.allSatisfy { texto.contains("`\($0)`") })
            #expect(texto.contains("`registrar_hipotese`") == hipoteses)
            #expect(texto.contains("`simular_acao`") == simular)
        }
        // Sem a investigação, o bloco das oito sai. A linha das hipóteses ainda cita `validar_hipotese`.
        for texto in conversa(investigar: false, hipoteses: hipoteses, simular: simular) {
            #expect(Self.investigacao.filter { $0 != "validar_hipotese" }.allSatisfy { !texto.contains("`\($0)`") })
        }
    }

    @Test(arguments: [false, true]) func oPesquisadorEOConferenteSoLeemAsLinhasComAPermissao(comInvestigar: Bool) async throws {
        let instrucoes = Caixa<[String]>([])
        let repo = Repositorio("dono/app")!
        let ferramentas: Set<FerramentaDeLeitura> = comInvestigar ? [.memoria, .investigar] : [.memoria]
        let perfil = PerfilDeEspecialista(nome: "analista", objetivo: "olhar", ferramentas: ferramentas, projetos: [repo],
            orcamento: OrcamentoDeEspecialista(pesquisas: 1, paginas: 1, minutos: 1)
        )
        let delegador = Delegador(
            especialistas: Especialistas(arquivo: PerfisFixos([perfil])),
            agendador: Agendador(arquivo: RotinasFalsas(), notificar: { _, _ in true }),
            rodarSessao: { papel, texto, _, _, _ in
                instrucoes.valor.withLock { $0.append(texto) }
                return papel == "Pesquisador" ? #"{"afirmacoes":[]}"# : #"{"divergencias":[]}"#
            }
        )
        let autorizado = PermissoesEfetivas(ferramentas: Set(FerramentaDeLeitura.allCases), projetos: [repo])
        let pedido = PedidoDeDelegacao(especialista: "analista", pergunta: "como está?", ferramentas: [])
        let previa = try await delegador.preparar(pedido, autorizacaoDaPessoa: autorizado)
        _ = try await delegador.executar(pedido, permissoesConfirmadas: previa.permissoes, autorizacaoAtual: autorizado)

        let lidas = instrucoes.valor.withLock { $0 }
        #expect(lidas.count == 2)
        #expect(lidas.allSatisfy { $0.contains("`consultar_decisoes`") == comInvestigar })
        #expect(lidas.allSatisfy { !$0.contains("`registrar_hipotese`") && !$0.contains("`simular_acao`") })
    }

    @Test(.timeLimit(.minutes(1))) func aJanelaDizQueEstaConsultandoESimulando() async {
        let janela = Caixa<AsyncStream<Atendente.Retrato>?>(nil)
        let vistas = Caixa<[String]>([])
        /// Espera o Retrato mostrar a atividade, para a próxima ferramenta não passar por cima dela.
        let esperar: @Sendable (Atendente.Atividade) async -> Void = { atividade in
            guard let mudancas = janela.valor.withLock({ $0 }) else { return }
            for await retrato in mudancas where retrato.atividade == atividade {
                vistas.valor.withLock { $0.append("\(atividade)") }
                return
            }
        }
        let motor = MotorDeConversaFalso([{ _, falar in
            for nome in Self.investigacao + ["registrar_hipotese"] {
                falar(.ferramenta(nome))
                await esperar(.investigando)
                falar(.texto("."))
                await esperar(.escrevendo)
            }
            falar(.ferramenta("simular_acao"))
            await esperar(.simulando)
        }])
        let atendente = Atendente(
            motor: motor, consultas: Consultas(buscador: BuscadorFixo(), estadoDoAgente: { Estado() }),
            arquivo: ChatsDasAtividades(), repositorios: [], pasta: URL(fileURLWithPath: "/tmp"), criarTarefa: { _ in }
        )
        janela.valor.withLock { $0 = atendente.mudancas }
        await atendente.enviar("o que houve?", em: UUID())

        let lidas = vistas.valor.withLock { $0 }
        #expect(lidas.count { $0 == "investigando" } == 9)
        #expect(lidas.last == "simulando")
    }
}

private final class PerfisFixos: ArquivoDeEspecialistas {
    let lista: Mutex<[PerfilDeEspecialista]>
    init(_ iniciais: [PerfilDeEspecialista]) { lista = Mutex(iniciais) }
    func carregar() throws -> [PerfilDeEspecialista] { lista.withLock { $0 } }
    func salvar(_ perfis: [PerfilDeEspecialista]) throws { lista.withLock { $0 = perfis } }
}
