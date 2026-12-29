@testable import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing

// MARK: Falsos locais

private final class ChatsEmMemoria: ArquivoDeChats, @unchecked Sendable {
    let chats = Mutex<[Chat.ID: Chat]>([:])
    func listar() throws -> (chats: [Chat], ilegiveis: [String]) { (chats.withLock { Array($0.values) }, []) }
    func salvar(_ chat: Chat) throws { chats.withLock { $0[chat.id] = chat } }
    func apagar(_ id: Chat.ID) throws { chats.withLock { $0[id] = nil } }
}

private final class RotinasEmMemoria: ArquivoDeRotinas, @unchecked Sendable {
    let lista = Mutex<[Rotina]>([])
    func carregar() throws -> [Rotina] { lista.withLock { $0 } }
    func salvar(_ rotinas: [Rotina]) throws { lista.withLock { $0 = rotinas } }
}

private final class AcompanhamentosEmMemoria: ArquivosDeAcompanhamento, @unchecked Sendable {
    let mapa = Mutex<[UUID: Acompanhamento]>([:])
    func ids() throws -> [Rotina.ID] { mapa.withLock { Array($0.keys) } }
    func carregar(_ id: UUID) throws -> Acompanhamento? { mapa.withLock { $0[id] } }
    func salvar(_ acompanhamento: Acompanhamento, id: UUID) throws { mapa.withLock { $0[id] = acompanhamento } }
    func apagar(_ id: UUID) throws { mapa.withLock { $0[id] = nil } }
}

private final class PlanosEmMemoriaLocal: ArquivoDePlanos, @unchecked Sendable {
    let mapa = Mutex<[UUID: Plano]>([:])
    func listar() throws -> [Plano] { mapa.withLock { Array($0.values) } }
    func carregar(_ id: UUID) throws -> Plano? { mapa.withLock { $0[id] } }
    func salvar(_ plano: Plano) throws { mapa.withLock { $0[plano.id] = plano } }
    func apagar(_ id: UUID) throws { mapa.withLock { $0[id] = nil } }
}

private final class EspecialistasEmMemoriaLocal: ArquivoDeEspecialistas, @unchecked Sendable {
    let lista = Mutex<[PerfilDeEspecialista]>([])
    init(_ iniciais: [PerfilDeEspecialista] = []) { lista.withLock { $0 = iniciais } }
    func carregar() throws -> [PerfilDeEspecialista] { lista.withLock { $0 } }
    func salvar(_ perfis: [PerfilDeEspecialista]) throws { lista.withLock { $0 = perfis } }
}

private final class IniciativaEmMemoriaLocal: ArquivoDaIniciativa, @unchecked Sendable {
    let mem = Mutex(MemoriaDaIniciativa())
    func carregar() throws -> MemoriaDaIniciativa { mem.withLock { $0 } }
    func salvar(_ memoria: MemoriaDaIniciativa) throws { mem.withLock { $0 = memoria } }
}

private final class FontesCompletasFalsas: FontesDeAcompanhamento, @unchecked Sendable {
    let prPronto = Mutex(false)
    let chamadasPR = Mutex(0)

    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        chamadasPR.withLock { $0 += 1 }
        let pronto = prPronto.withLock { $0 }
        let checks = pronto ? [
            TentativaDoPR(commit: "c1", execucao: 1, tentativa: 1, check: CheckDoPR(trabalho: Trabalho(arquivo: "ci.yml", evento: "pr", nome: "test"), estado: .sucesso))
        ] : [
            TentativaDoPR(commit: "c1", execucao: 1, tentativa: 1, check: CheckDoPR(trabalho: Trabalho(arquivo: "ci.yml", evento: "pr", nome: "test"), estado: .emAndamento))
        ]
        return ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "octocat",
            facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
            campos: .pr(FatosDoPR(
                repo: repo, numero: numero, commit: "c1", autor: "dev", situacao: .aberto,
                rascunho: false, conflito: false, atrasado: false, workflowAtivo: true,
                tentativas: checks, interacoes: []
            ))
        ))
    }

    func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "publico", facetas: [.principal: .completa], campos: .release(FatosDeRelease(repo: repo, tag: "v1.0.0"))
        ))
    }

    func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "publico", facetas: [.principal: .completa], campos: .rss(FatosDeRSS(itens: ["item-1"]))
        ))
    }

    func lerPagina(url: String, titulo: String) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "publico", facetas: [.principal: .completa],
            campos: .pagina(FatosDaPagina(url: url, titulo: titulo, hashesDasLinhas: ["h1"]))
        ))
    }

    func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "publico", facetas: [.principal: .completa],
            campos: .preco(FatosDePreco(produto: produto, variante: variante, moeda: moeda, centavos: 500_00))
        ))
    }

    func lerEmail(conta: String, conversa: String, desde: Date) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: conta, facetas: [.principal: .completa],
            campos: .email(FatosDeEmail(conversa: conversa, mensagens: []))
        ))
    }

    func lerReuniao(calendario: String, evento: String, ocorrencia: Date, anterior: FatosDeReuniao?) async throws -> ResultadoDaFonte {
        ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "local", facetas: [.principal: .completa],
            campos: .reuniao(FatosDeReuniao(calendario: calendario, evento: evento, ocorrencia: ocorrencia, inicio: ocorrencia, cancelada: false))
        ))
    }

    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String {
        switch alvo {
        case .pr: "octocat"
        case .email(let c, _, _): c
        case .reuniao: "local"
        default: "publico"
        }
    }
}

private final class RevisorGravador: Revisor, @unchecked Sendable {
    let revisoes = Mutex<[Revisao]>([])
    let resultado = Mutex<Revisao.Resultado>(.seguro)
    func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado {
        revisoes.withLock { $0.append(revisao) }
        return resultado.withLock { $0 }
    }
    func inspecionar(_ texto: String) async throws -> Bool { false }
}

private final class MotorScriptado: MotorDeConversa, @unchecked Sendable {
    typealias Passo = @Sendable (any FerramentasDoChat, @Sendable (Novidade) -> Void) async throws -> Void
    private let passos = Mutex<[Passo]>([])
    let capacidadesVistas = Mutex<[Set<CapacidadeDoChat>]>([])

    init(_ passos: [Passo]) { self.passos.withLock { $0 = passos } }

    func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String {
        capacidadesVistas.withLock { $0.append(ferramentas.capacidades) }
        ultimaFerramenta.withLock { $0 = ferramentas }
        return UUID().uuidString
    }

    private let ultimaFerramenta = Mutex<(any FerramentasDoChat)?>(nil)

    func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {
        let passo = passos.withLock { list -> Passo? in list.isEmpty ? nil : list.removeFirst() }
        if let passo, let ferr = ultimaFerramenta.withLock({ $0 }) {
            try await passo(ferr, aoReceber)
        }
    }

    func fechar(_ sessao: String) async {}
    func encerrar() async {}
}

private final class ExecutorEtapaNulo: ExecutorDeEtapa, @unchecked Sendable {
    let pedidos = Mutex<[Evento]>([])
    func pedir(_ evento: Evento) async throws { pedidos.withLock { $0.append(evento) } }
    func retirar(_ ids: Set<Evento.ID>) async throws {}
    func estadoDoAgente() async -> Estado { Estado() }
}

private final class EvidenciasNulas: LeitorDeEvidencias, @unchecked Sendable {
    func buscarPRPorMarca(em repositorio: Repositorio, marca: String) async throws -> EstadoDoPRVerificado? { nil }
    func estadoDoPR(em repositorio: Repositorio, numero: Int) async throws -> EstadoDoPRVerificado {
        EstadoDoPRVerificado(repositorio: repositorio, numero: numero, url: "", branch: "agente/x", sha: "s1", aberto: true, rascunho: true, autor: "bot")
    }
    func ciDoPR(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> ResultadoDeCIVerificado {
        .pendente(motivo: "rodando", proximoEvento: "ci")
    }
    func evidenciasDeTestes(em repositorio: Repositorio, numero: Int, shaEsperado: String) async throws -> EvidenciaDeTestes {
        .pendente(motivo: "rodando", proximoEvento: "testes")
    }
}

private struct LixeiraNula: Lixeira {
    func mover(_ url: URL) throws {}
}

private struct BuscadorNulo: Buscador {
    func buscar(_ consulta: String, filtro: Filtro, limite: Int) async throws -> [Achado] { [] }
}

@Suite("FerramentasDoAtendenteTests")
struct FerramentasDoAtendenteTests {
    private let repo = Repositorio("dono/app")!
    private let repoFora = Repositorio("outro/privado")!

    private func montarAmbiente(
        passos: [MotorScriptado.Passo],
        perfis: [PerfilDeEspecialista] = [],
        revisor: RevisorGravador = RevisorGravador(),
        fontes: FontesCompletasFalsas = FontesCompletasFalsas()
    ) -> (
        atendente: Atendente, chats: ChatsEmMemoria, rotinas: RotinasEmMemoria,
        agendador: Agendador, acompanhador: Acompanhador, condutor: Condutor,
        executorEtapa: ExecutorEtapaNulo, especialistas: Especialistas,
        motor: MotorScriptado, revisor: RevisorGravador
    ) {
        let chats = ChatsEmMemoria()
        let rotinas = RotinasEmMemoria()
        let agendador = Agendador(arquivo: rotinas, notificar: { _, _ in true })
        let acompanhador = Acompanhador(arquivos: AcompanhamentosEmMemoria(), fontes: fontes)
        let executorEtapa = ExecutorEtapaNulo()
        let condutor = Condutor(arquivo: PlanosEmMemoriaLocal(), executor: executorEtapa, evidencias: EvidenciasNulas())
        let especialistas = Especialistas(arquivo: EspecialistasEmMemoriaLocal(perfis))
        let delegador = Delegador(
            especialistas: especialistas, agendador: agendador,
            rodarSessao: { papel, _, _, _, _ in
                if papel == "Pesquisador" {
                    return #"{"afirmacoes":[{"id":"11111111-1111-1111-1111-111111111111","texto":"Tudo seguro","fonte":"memoria","projeto":"dono/app"}]}"#
                }
                return #"{"divergencias":[{"afirmacao":"11111111-1111-1111-1111-111111111111","motivo":"Faltou checar testes"}]}"#
            }
        )
        let porteiro = Porteiro(politica: PoliticaDoAssistente(casa: "/tmp", protegidas: []), aprovador: nil, revisor: revisor)
        let mac = AcessoAoMac(porteiro: porteiro, nativas: ["Read", "Bash"], sandbox: SandboxDaSessao(), casa: "/tmp", lixeira: LixeiraNula())
        let motor = MotorScriptado(passos)
        let atendente = Atendente(
            motor: motor,
            consultas: Consultas(buscador: BuscadorNulo(), estadoDoAgente: { Estado() }),
            arquivo: chats,
            repositorios: [repo],
            pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in },
            mac: mac,
            agendador: agendador,
            acompanhador: acompanhador,
            condutor: condutor,
            delegador: delegador,
            especialistas: especialistas
        )
        return (atendente, chats, rotinas, agendador, acompanhador, condutor, executorEtapa, especialistas, motor, revisor)
    }

    @Test func acompanharAceitaSeteTiposRecusaRepoForaEMandaSoTipoEHorarioParaRevisorEmEmail() async throws {
        let fontes = FontesCompletasFalsas()
        let revisor = RevisorGravador()
        let erros = Mutex<[String]>([])
        let respostas = Mutex<[String]>([])
        let chatId = UUID()

        let env = montarAmbiente(passos: [{ ferr, falar in
            // 1. Repo fora dos marcados -> recusa SEM chamar a fonte!
            do {
                _ = try await ferr.acompanhar(PedidoDeAcompanhamento(tipo: "pr", alvo: "outro/privado#1"))
            } catch {
                erros.withLock { $0.append("\(error)") }
            }
            // 2. PR já pronto -> não cria
            fontes.prPronto.withLock { $0 = true }
            let jaPronto = try await ferr.acompanhar(PedidoDeAcompanhamento(tipo: "pr", alvo: "dono/app#2"))
            respostas.withLock { $0.append(jaPronto) }

            // 3. Release válido -> cria
            let rel = try await ferr.acompanhar(PedidoDeAcompanhamento(tipo: "release", alvo: "dono/app", cron: "0 * * * *"))
            respostas.withLock { $0.append(rel) }

            // 4. Email -> manda ao Revisor apenas tipo e horário (leuPessoal = true => sem texto/título)!
            let email = try await ferr.acompanhar(PedidoDeAcompanhamento(
                tipo: "email", alvo: "thread-segredo-123", titulo: "Assunto Secreto de E-mail",
                cron: "0 * * * *", conta: "eu@ex.com", participante: "maria@ex.com"
            ))
            respostas.withLock { $0.append(email) }

            // 5. Reunião -> cria com fim no início da reunião
            let inicio = Date().addingTimeInterval(7_200)
            let reuniao = try await ferr.acompanhar(PedidoDeAcompanhamento(
                tipo: "reuniao", alvo: "ev-99", cron: "0 * * * *",
                calendario: "Trabalho", ocorrencia: inicio
            ))
            respostas.withLock { $0.append(reuniao) }
            falar(.texto("Pronto."))
        }], revisor: revisor, fontes: fontes)

        await env.atendente.enviar("acompanhe tudo isso", em: chatId)

        #expect(erros.withLock { $0 }.first?.contains("não está entre os Repositórios marcados") == true)
        #expect(fontes.chamadasPR.withLock { $0 } == 1) // Só a do PR #2, zero para outro/privado#1
        #expect(respostas.withLock { $0 }[0].contains("Não criei"))
        #expect(env.rotinas.lista.withLock { $0 }.count == 3) // release, email, reuniao

        // Conferir que o Revisor NÃO recebeu o título/texto secreto do e-mail (Req 17.23)!
        let revEmail = revisor.revisoes.withLock { $0 }[1]
        #expect(revEmail.leuPessoal == true)
        #expect(revEmail.acoes.allSatisfy { !$0.contains("Assunto Secreto") && !$0.contains("thread-segredo-123") })
    }

    @Test func planejarMostraCartaoSemComecarRecusaCasosDeBordaEConfirmaIdempotente() async throws {
        let erros = Mutex<[String]>([])
        let chatId = UUID()

        let env = montarAmbiente(passos: [{ ferr, falar in
            // 1. Ciclo -> recusa
            do {
                _ = try await ferr.planejar(PedidoDePlano(objetivo: "Ciclo", etapas: [
                    PedidoDeEtapa(codigo: "E1", repositorio: "dono/app", resultadoEsperado: "A", criterios: [.prEmRascunho], dependeDe: ["E2"]),
                    PedidoDeEtapa(codigo: "E2", repositorio: "dono/app", resultadoEsperado: "B", criterios: [.prEmRascunho], dependeDe: ["E1"]),
                ]))
            } catch { erros.withLock { $0.append("\(error)") } }

            // 2. Sem critério -> recusa
            do {
                _ = try await ferr.planejar(PedidoDePlano(objetivo: "Sem critério", etapas: [
                    PedidoDeEtapa(codigo: "E1", repositorio: "dono/app", resultadoEsperado: "A", criterios: []),
                ]))
            } catch { erros.withLock { $0.append("\(error)") } }

            // 3. Repo fora dos marcados -> recusa
            do {
                _ = try await ferr.planejar(PedidoDePlano(objetivo: "Fora", etapas: [
                    PedidoDeEtapa(codigo: "E1", repositorio: "outro/privado", resultadoEsperado: "A", criterios: [.prEmRascunho]),
                ]))
            } catch { erros.withLock { $0.append("\(error)") } }

            // 4. Mais de 10 etapas -> recusa
            let onze = (1...11).map {
                PedidoDeEtapa(codigo: "E\($0)", repositorio: "dono/app", resultadoEsperado: "Passo \($0)", criterios: [.prEmRascunho])
            }
            do {
                _ = try await ferr.planejar(PedidoDePlano(objetivo: "Enorme", etapas: onze))
            } catch { erros.withLock { $0.append("\(error)") } }

            // 5. Plano válido -> mostra cartão sem começar nada!
            _ = try await ferr.planejar(PedidoDePlano(objetivo: "Refatorar módulo", etapas: [
                PedidoDeEtapa(codigo: "E1", repositorio: "dono/app", resultadoEsperado: "Criar testes", criterios: [.prEmRascunho, .ciAprovado]),
            ]))
            falar(.texto("Propus o plano."))
        }])

        await env.atendente.enviar("crie um plano", em: chatId)

        let listaErros = erros.withLock { $0 }
        #expect(listaErros.count == 4)
        #expect(listaErros[0].contains("ciclo"))
        #expect(listaErros[1].contains("Critério de aceite"))
        #expect(listaErros[2].contains("repositórios marcados"))
        #expect(listaErros[3].contains("máximo de 10"))

        // Nada começou antes da confirmação!
        #expect(try await env.condutor.listar().isEmpty)
        #expect(env.executorEtapa.pedidos.withLock { $0 }.isEmpty)

        let cartao = try #require(env.chats.chats.withLock { $0[chatId]?.mensagens.last?.planos?.first })
        #expect(cartao.situacao == .aguardando)

        // Confirmar duas vezes cria um único plano e entrega uma única etapa!
        await env.atendente.confirmarPlano(cartao.id, em: chatId)
        await env.atendente.confirmarPlano(cartao.id, em: chatId)
        #expect(try await env.condutor.listar().count == 1)
        #expect(env.executorEtapa.pedidos.withLock { $0 }.count == 1)
    }

    @Test func delegarSoApareceComEspecialistaRecusaEscopoVazioEEntregaRelatorioComResolucao() async throws {
        // Sem especialistas -> .delegar NÃO está nas capacidades (Req 25.1).
        let envSem = montarAmbiente(passos: [{ _, falar in falar(.texto("oi")) }], perfis: [])
        await envSem.atendente.enviar("oi", em: UUID())
        #expect(envSem.motor.capacidadesVistas.withLock { $0.first?.contains(.delegar) } == false)

        // Com especialista -> .delegar aparece, recusa escopo vazio, mostra cartão sem começar.
        let perfil = PerfilDeEspecialista(
            nome: "Auditor", objetivo: "Revisar código",
            ferramentas: [.memoria, .agente], projetos: [repo, repoFora],
            orcamento: OrcamentoDeEspecialista(pesquisas: 2, paginas: 2, minutos: 5)
        )
        let erros = Mutex<[String]>([])
        let chatId = UUID()
        let env = montarAmbiente(passos: [{ ferr, falar in
            // Escopo vazio (projeto não autorizado) -> recusa com "escopo vazio"
            do {
                _ = try await ferr.delegar(PedidoDeDelegacao(
                    especialista: "Auditor", pergunta: "analise",
                    ferramentas: [.memoria], projetos: [Repositorio("outro/privado")!]
                ))
            } catch { erros.withLock { $0.append("\(error)") } }

            // Pedido válido com 1 autorizado + 1 excluído -> mostra cartão sem começar
            _ = try await ferr.delegar(PedidoDeDelegacao(
                especialista: "Auditor", pergunta: "checar arquitetura",
                ferramentas: [.memoria], projetos: [Repositorio("dono/app")!, Repositorio("outro/privado")!]
            ))
            falar(.texto("Cartão exibido."))
        }], perfis: [perfil])

        await env.atendente.enviar("delegue para o Auditor", em: chatId)

        #expect(env.motor.capacidadesVistas.withLock { $0.first?.contains(.delegar) } == true)
        #expect(erros.withLock { $0 } == ["escopo vazio"])

        let cartao = try #require(env.chats.chats.withLock { $0[chatId]?.mensagens.last?.delegacoes?.first })
        #expect(cartao.situacao == .aguardando)
        #expect(cartao.custoEmSessoes == 2)
        #expect(cartao.projetos == [repo])
        #expect(cartao.projetosExcluidos == [repoFora])

        // Relatório entregue via avisarRelatorioDeEspecialista + resolução de divergência persistida (Req 25.11, 25.13).
        let idAfirmacao = UUID()
        let rel = Relatorio(
            parecer: ParecerDeEspecialista(afirmacoes: [Afirmacao(id: idAfirmacao, texto: "OK", fonte: "m", projeto: repo)]),
            divergencias: [Divergencia(afirmacao: idAfirmacao, motivo: "Faltou evidência")]
        )
        let (assuntoRel, msgRel) = try await env.atendente.avisarRelatorioDeEspecialista(
            nome: "Auditor", texto: "Resumo", relatorio: rel
        )
        let chatRel = try #require(env.chats.chats.withLock { $0[assuntoRel] })
        #expect(chatRel.nome == "Especialista: Auditor")
        #expect(!chatRel.leuPessoal)
        let (assuntoPessoal, _) = try await env.atendente.avisarRelatorioDeEspecialista(
            nome: "Auditor", texto: "Resumo", relatorio: rel, leuPessoal: true
        )
        #expect(env.chats.chats.withLock { $0[assuntoPessoal]?.leuPessoal } == true)
        await env.atendente.resolverDivergencia(idAfirmacao, escolha: "Manter parecer", naMensagem: msgRel, em: assuntoRel)
        let atualizado = try #require(env.chats.chats.withLock { $0[assuntoRel] })
        #expect(atualizado.mensagens.first?.resolucoesDeDivergencia?[idAfirmacao] == "Manter parecer")
    }

    @Test func entregaReusaAssuntoESugestaoEditavelDeConteudoDeForaExigeConfirmacao() async throws {
        let revisor = RevisorGravador()
        let iniciativa = Iniciativa(
            arquivo: IniciativaEmMemoriaLocal(),
            ajustes: try AjustesDaIniciativa(),
            fontes: FontesDoPanorama(
                agenda: { _ in [] }, emails: { _ in [] }, estado: { Estado() },
                arquivos: { _ in [] }, rotinas: { [] }
            ),
            preparador: Preparador(
                motor: MotorScriptado([]),
                consultas: Consultas(buscador: BuscadorNulo(), estadoDoAgente: { Estado() }),
                navegador: nil,
                porteiro: Porteiro(politica: PoliticaDoAssistente(casa: "/tmp", protegidas: []), aprovador: nil, revisor: nil),
                pasta: URL(fileURLWithPath: "/tmp")
            )
        )

        let chats = ChatsEmMemoria()
        let rotinas = RotinasEmMemoria()
        let agendador = Agendador(arquivo: rotinas, notificar: { _, _ in true })
        let porteiro = Porteiro(politica: PoliticaDoAssistente(casa: "/tmp", protegidas: []), aprovador: nil, revisor: revisor)
        let mac = AcessoAoMac(porteiro: porteiro, nativas: ["Read", "Bash"], sandbox: SandboxDaSessao(), casa: "/tmp", lixeira: LixeiraNula())
        let chatId = UUID()

        let motor = MotorScriptado([{ ferr, falar in
            _ = try await ferr.criarRotina(PedidoDeRotina(
                tipo: .lembrete, titulo: "Pagar boleto", objetivo: "Conferir", cron: "0 9 * * *", umaVez: false
            ))
            falar(.texto("Sugeri."))
        }])
        let atendente = Atendente(
            motor: motor,
            consultas: Consultas(buscador: BuscadorNulo(), estadoDoAgente: { Estado() }),
            arquivo: chats, repositorios: [repo], pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in }, mac: mac, agendador: agendador,
            aoDescartarPadrao: { chave in try? await iniciativa.recusarPadrao(chave) }
        )

        // 1. Entrega idempotente reusa o mesmo Assunto e marca pessoal em e-mail (Req 6.5, 6.11).
        let rotinaAcomp = try Rotina(
            tipo: .acompanhamento, titulo: "Resp", objetivo: "email",
            cron: ExpressaoCron("0 * * * *"), umaVez: false, origem: .pedido, criada: .now
        )
        let entrega = Entrega(
            geracao: UUID(), criadaEm: .now, estado: .pronta, analise: .dispensada,
            ocorrencias: ["o1"], textoEmCodigo: "Chegou resposta", pessoal: true
        )
        let a1 = try await atendente.avisar(entrega: entrega, de: rotinaAcomp)
        let a2 = try await atendente.avisar(entrega: entrega, de: rotinaAcomp)
        #expect(a1 == a2)
        #expect(chats.chats.withLock { $0[a1]?.leuPessoal } == true)

        // 2. Conversa marcada como suspeita -> sugestão de rotina (revisor viu que não foi pedida) exige confirmação e marca deConteudoDeFora (Req 22.7, 22.8).
        revisor.resultado.withLock { $0 = .perguntar("Você não pediu esta rotina") }
        var chatSuspeito = Chat(id: chatId, criado: .now)
        chatSuspeito.marcarSuspeito()
        try chats.salvar(chatSuspeito)
        let atendenteComSuspeito = Atendente(
            motor: motor,
            consultas: Consultas(buscador: BuscadorNulo(), estadoDoAgente: { Estado() }),
            arquivo: chats, repositorios: [repo], pasta: URL(fileURLWithPath: "/tmp"),
            criarTarefa: { _ in }, mac: mac, agendador: agendador,
            aoDescartarPadrao: { chave in try? await iniciativa.recusarPadrao(chave) }
        )
        await atendenteComSuspeito.enviar("veja essa pagina", em: chatId)
        #expect(rotinas.lista.withLock { $0 }.isEmpty) // Não criou sem confirmar!
        let cartao = try #require(chats.chats.withLock { $0[chatId]?.mensagens.last?.rotinas?.first })
        #expect(cartao.situacao == .aguardando)
        #expect(cartao.deConteudoDeFora == true)

        // 3. Edição inválida mantém cartão aguardando intacto; edição válida atualiza (Req 22.3, 22.4).
        let erroEdicao = await atendenteComSuspeito.editarCartaoDeRotina(
            cartao.id, em: chatId, titulo: "", objetivo: "x", cron: "invalido", fim: nil
        )
        #expect(erroEdicao != nil)
        #expect(chats.chats.withLock { $0[chatId]?.mensagens.last?.rotinas?.first?.rotina.titulo } == "Pagar boleto")

        let okEdicao = await atendenteComSuspeito.editarCartaoDeRotina(
            cartao.id, em: chatId, titulo: "Conferir fatura", objetivo: "Conferir fatura", cron: "0 10 * * *", fim: nil
        )
        #expect(okEdicao == nil)
        #expect(chats.chats.withLock { $0[chatId]?.mensagens.last?.rotinas?.first?.rotina.titulo } == "Conferir fatura")

        // 4. Confirmação dupla cria apenas UMA rotina (Req 22.6).
        await atendenteComSuspeito.confirmarRotina(cartao.id, em: chatId)
        await atendenteComSuspeito.confirmarRotina(cartao.id, em: chatId)
        #expect(rotinas.lista.withLock { $0 }.count == 1)

        // 5. Descartar cartão ligado a Padrão grava a recusa na Iniciativa (Req 22.5).
        let rotPadrao = try Rotina(
            tipo: .alerta, titulo: "Resumo PRs", objetivo: "checar prs",
            cron: ExpressaoCron("0 9 * * 1-5"), umaVez: false, origem: .sugestao, criada: .now
        )
        var avisoPadrao = Aviso(titulo: "Revisão da semana", mensagem: "Veja padrão")
        avisoPadrao.rotinas = [CartaoDeRotina(
            rotina: rotPadrao, motivo: "A ideia foi do assistente.", situacao: .aguardando,
            justificativa: "Você pediu 4 vezes em 4 dias.", fonteDaSugestao: "suas conversas",
            padraoChave: "resumo prs manha"
        )]
        let idSem = try await atendenteComSuspeito.chamar(avisoPadrao)
        await atendenteComSuspeito.descartarRotina(rotPadrao.id, em: idSem)
        #expect(try await iniciativa.ler().padroesSugeridos.contains("resumo prs manha"))
    }
}
