import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class EspecialistasEmMemoria: ArquivoDeEspecialistas, @unchecked Sendable {
    private let lista = Mutex<[PerfilDeEspecialista]>([])
    init(_ iniciais: [PerfilDeEspecialista] = []) { lista.withLock { $0 = iniciais } }
    func carregar() throws -> [PerfilDeEspecialista] { lista.withLock { $0 } }
    func salvar(_ perfis: [PerfilDeEspecialista]) throws { lista.withLock { $0 = perfis } }
}

private final class RotinasVazias: ArquivoDeRotinas, @unchecked Sendable {
    private let lista = Mutex<[Rotina]>([])
    func carregar() throws -> [Rotina] { lista.withLock { $0 } }
    func salvar(_ rotinas: [Rotina]) throws { lista.withLock { $0 = rotinas } }
}

@Suite("DelegadorTests")
struct DelegadorTests {
    private let repoAutorizado = Repositorio("dono/alfa")!
    private let repoProibido = Repositorio("dono/beta")!

    @Test func delegacaoMantemProjetoNaoAutorizadoForaDeConsultaContextoMemoriaERelatorio() async throws {
        let perfil = PerfilDeEspecialista(
            nome: "Revisor de Arquitetura",
            objetivo: "Avaliar dependências e riscos",
            ferramentas: [.memoria, .agente],
            projetos: [repoAutorizado, repoProibido],
            orcamento: OrcamentoDeEspecialista(pesquisas: 3, paginas: 5, minutos: 5)
        )
        let especialistas = Especialistas(arquivo: EspecialistasEmMemoria([perfil]))
        let agendador = Agendador(arquivo: RotinasVazias(), notificar: { _, _ in true })

        let projetosConsultadosNaMemoria = Mutex<[Set<Repositorio>]>([])
        let projetosConsultadosNasLicoes = Mutex<[Repositorio]>([])
        let promptsEnviados = Mutex<[String]>([])
        let assuntoEntregue = Mutex<String?>(nil)

        let consultas = ConsultasDeDelegacao(
            buscarMemoria: { _, projetos, _ in
                projetosConsultadosNaMemoria.withLock { $0.append(projetos) }
                return "Trecho de \(projetos.map(\.description).sorted().joined(separator: ","))"
            }
        )

        let idPermitida = UUID()
        let idProibida = UUID()

        let delegador = Delegador(
            especialistas: especialistas,
            agendador: agendador,
            consultas: consultas,
            rodarSessao: { papel, instrucoes, pedido, ferramentas, _ in
                promptsEnviados.withLock { $0.append(instrucoes + "\n" + pedido) }
                // Tenta consultar explicitamente o projeto proibido e o projeto permitido.
                let respProibido = try await ferramentas.buscarMemoria("segredo", projeto: "dono/beta", limite: 3)
                #expect(respProibido.contains("fora do escopo"))
                _ = try await ferramentas.buscarMemoria("arquitetura", projeto: nil, limite: 3)

                if papel == "Pesquisador" {
                    // Mesmo se o modelo tentar vazar uma afirmação do projeto proibido, o Delegador filtra!
                    return """
                    {"afirmacoes":[
                      {"id":"\(idPermitida.uuidString)","texto":"Alfa usa actors","fonte":"memoria","projeto":"dono/alfa"},
                      {"id":"\(idProibida.uuidString)","texto":"Beta tem chave secreta","fonte":"memoria","projeto":"dono/beta"}
                    ]}
                    """
                } else {
                    #expect(pedido.contains("<parecer>"))
                    #expect(!pedido.contains("dono/beta"))
                    return """
                    {"divergencias":[
                      {"afirmacao":"\(idPermitida.uuidString)","motivo":"Faltou citar o arquivo"},
                      {"afirmacao":"\(idProibida.uuidString)","motivo":"Fora do escopo"}
                    ]}
                    """
                }
            },
            selecionarLicoes: { repo, _ in
                projetosConsultadosNasLicoes.withLock { $0.append(repo) }
                return [LicaoEscolhida(
                    identidade: IdentidadeDaLicao(id: UUID(), revisao: 1),
                    texto: "Licao de \(repo)", motivo: "permanente", incluida: true
                )]
            },
            entregarRelatorio: { titulo, _, _, _ in
                assuntoEntregue.withLock { $0 = titulo }
                return (UUID(), UUID())
            }
        )

        let pedido = PedidoDeDelegacao(
            especialista: "Revisor de Arquitetura",
            pergunta: "Como está a concorrência?",
            ferramentas: [.memoria, .agente],
            projetos: [repoAutorizado, repoProibido]
        )
        let autorizacao = PermissoesEfetivas(ferramentas: [.memoria, .agente], projetos: [repoAutorizado])

        let previa = try await delegador.preparar(pedido, autorizacaoDaPessoa: autorizacao)
        #expect(previa.permissoes.projetos == [repoAutorizado])
        #expect(previa.projetosExcluidos == [repoProibido])
        #expect(previa.custoEmSessoes == 2)

        let resultado = try await delegador.executar(
            pedido, permissoesConfirmadas: previa.permissoes, autorizacaoAtual: autorizacao
        )

        // Projeto proibido fora das consultas, das Lições, dos prompts e do Relatório!
        #expect(projetosConsultadosNaMemoria.withLock { $0 }.allSatisfy { $0 == [repoAutorizado] })
        #expect(projetosConsultadosNasLicoes.withLock { $0 } == [repoAutorizado])
        #expect(promptsEnviados.withLock { $0 }.allSatisfy { !$0.contains("dono/beta") })
        #expect(resultado.relatorio.parecer.afirmacoes.map(\.id) == [idPermitida])
        #expect(resultado.relatorio.divergencias.map(\.afirmacao) == [idPermitida])
        #expect(!resultado.textoFormatado.contains("dono/beta"))
        #expect(assuntoEntregue.withLock { $0 } == "Especialista: Revisor de Arquitetura")
        // Duas sessões contadas no consumo global de 24h (Req 25.15).
        #expect(await agendador.consumoAtual() == 2)
    }

    @Test func escopoVazioRecusaEMudancaDeEscopoPedeNovaConfirmacao() async throws {
        let perfil = PerfilDeEspecialista(
            nome: "Pesquisa",
            objetivo: "Checar docs",
            ferramentas: [.memoria],
            projetos: [repoAutorizado],
            orcamento: OrcamentoDeEspecialista(pesquisas: 2, paginas: 2, minutos: 3)
        )
        let especialistas = Especialistas(arquivo: EspecialistasEmMemoria([perfil]))
        let agendador = Agendador(arquivo: RotinasVazias(), notificar: { _, _ in true })
        let chamadas = Mutex(0)
        let delegador = Delegador(
            especialistas: especialistas, agendador: agendador,
            rodarSessao: { _, _, _, _, _ in
                chamadas.withLock { $0 += 1 }
                return "{}"
            }
        )

        // Escopo vazio: pedido cita projeto não autorizado.
        let pedidoVazio = PedidoDeDelegacao(
            especialista: "Pesquisa", pergunta: "oi",
            ferramentas: [.memoria], projetos: [repoProibido]
        )
        let autorizacao = PermissoesEfetivas(ferramentas: [.memoria], projetos: [repoAutorizado])
        do {
            _ = try await delegador.preparar(pedidoVazio, autorizacaoDaPessoa: autorizacao)
            Issue.record("Deveria recusar escopo vazio")
        } catch let erro as ErroDeDelegacao {
            #expect(erro == .escopoVazio)
            #expect(erro.description == "escopo vazio")
        }

        // Escopo mudou entre o cartão e a confirmação -> pede nova confirmação sem rodar nada!
        let pedido = PedidoDeDelegacao(
            especialista: "Pesquisa", pergunta: "oi",
            ferramentas: [.memoria], projetos: [repoAutorizado]
        )
        let previa = try await delegador.preparar(pedido, autorizacaoDaPessoa: autorizacao)
        let autorizacaoAlterada = PermissoesEfetivas(ferramentas: [.memoria, .paginas], projetos: [repoAutorizado])
        // Simula que o perfil ganhou outra ferramenta ou a confirmação divergiu:
        let confirmadaAntiga = PermissoesEfetivas(ferramentas: [.memoria, .agente], projetos: [repoAutorizado])
        do {
            _ = try await delegador.executar(
                pedido, permissoesConfirmadas: confirmadaAntiga, autorizacaoAtual: autorizacaoAlterada
            )
            Issue.record("Deveria exigir nova confirmação")
        } catch let ErroDeDelegacao.escopoMudou(novaPrevia) {
            #expect(novaPrevia.permissoes == previa.permissoes)
        }
        #expect(chamadas.withLock { $0 } == 0)
    }

    // MARK: Escopo das consultas do app

    /// Req 25.8: um especialista sem projeto não vê os projetos. Vazio não quer dizer todos.
    @Test func semProjetoNoEscopoNadaDeProjetoAparece() async throws {
        let buscador = BuscadorDoChat()
        var estado = Estado()
        estado.historico = [repoAutorizado, repoProibido].map { repo in
            Registro(
                quando: .now, evento: Evento(
                    id: "\(repo)", assunto: "a", repositorio: repo, tipo: .pedido, titulo: "Tarefa de \(repo.nome)", detalhe: "", url: "", autorConfiavel: true
                ),
                situacao: .publicado, detalhe: ""
            )
        }
        func pendencia(_ titulo: String, _ projeto: String? = nil, pessoal: Bool = false) -> Pendencia {
            Pendencia(
                tipo: .euDevo, titulo: titulo, projeto: projeto, desde: .now, pessoal: pessoal,
                procedencia: Procedencia(origem: .vigia(chave: titulo), registrado: .now)
            )
        }
        let pendencias = [
            pendencia("de alfa", "dono/alfa"), pendencia("de beta", "dono/beta"), pendencia("solta"), pendencia("do e-mail", pessoal: true),
        ]
        let consultas = ConsultasDeDelegacao.doApp(
            consultas: Consultas(buscador: buscador, estadoDoAgente: { Estado() }), estado: { [estado] in estado }, pendencias: { pendencias },
            pesquisar: { _ in "" }, abrirPagina: { _ in "" }
        )
        func titulos(_ pessoais: Bool, _ projetos: Set<Repositorio>) async throws -> [String] {
            let texto = try await consultas.verPendencias(pessoais, projetos)
            return pendencias.map(\.titulo).filter { texto.contains($0) }
        }

        #expect(try await consultas.buscarMemoria("chave", [], nil) == Consultas.nadaNaMemoria)
        #expect(buscador.filtros.valor.withLock { $0.isEmpty })
        #expect(try await consultas.verAgente([]) == "Sem tarefas no escopo.")
        #expect(try await titulos(false, []) == [])
        #expect(try await titulos(true, []) == ["solta", "do e-mail"])

        #expect(try await consultas.buscarMemoria("chave", [repoAutorizado], nil).contains("chave a"))
        let tarefas = try await consultas.verAgente([repoAutorizado])
        #expect(tarefas.contains("Tarefa de alfa") && !tarefas.contains("beta"))
        #expect(try await titulos(false, [repoAutorizado]) == ["de alfa"])
        #expect(try await titulos(true, [repoAutorizado]) == ["de alfa", "solta", "do e-mail"])
    }

    // MARK: Relatório

    private func relatorio(
        conferente: String, perguntaPessoal: Bool = false, lerPessoal: Bool = false, verPendencias: Bool? = nil
    ) async throws -> (resultado: ResultadoDaDelegacao, leuPessoal: Bool?) {
        let ferramentas: Set<FerramentaDeLeitura> = [.memoria, .pessoal, .pendencias]
        let perfil = PerfilDeEspecialista(
            nome: "Auditor", objetivo: "Auditar", ferramentas: ferramentas, projetos: [repoAutorizado],
            orcamento: OrcamentoDeEspecialista(pesquisas: 1, paginas: 1, minutos: 1)
        )
        let entregue = Mutex<Bool?>(nil)
        let delegador = Delegador(
            especialistas: Especialistas(arquivo: EspecialistasEmMemoria([perfil])),
            agendador: Agendador(arquivo: RotinasVazias(), notificar: { _, _ in true }),
            rodarSessao: { papel, _, _, ferramentas, _ in
                if papel == "Pesquisador" {
                    if lerPessoal { _ = try await ferramentas.buscarPessoal("contrato", periodo: nil, limite: nil) }
                    if let verPendencias { _ = try await ferramentas.verPendencias(pessoais: verPendencias) }
                    return #"{"afirmacoes":[{"id":"11111111-1111-1111-1111-111111111111","texto":"Usa actors","fonte":"memoria"}]}"#
                }
                return conferente
            },
            entregarRelatorio: { _, _, _, leuPessoal in
                entregue.withLock { $0 = leuPessoal }
                return (UUID(), UUID())
            }
        )
        let permissoes = PermissoesEfetivas(ferramentas: ferramentas, projetos: [repoAutorizado])
        let pedido = PedidoDeDelegacao(especialista: "Auditor", pergunta: "?", ferramentas: ferramentas, projetos: [])
        let previa = try await delegador.preparar(pedido, autorizacaoDaPessoa: permissoes)
        let resultado = try await delegador.executar(
            pedido, permissoesConfirmadas: previa.permissoes, autorizacaoAtual: permissoes, perguntaPessoal: perguntaPessoal
        )
        return (resultado, entregue.withLock { $0 })
    }

    @Test func conferenteIlegivelNaoConfirmaNada() async throws {
        for resposta in ["Não consegui verificar.", #"{"divergencias":[{"afirmacao":"1","motivo":"x"}]}"#, #"{"erro":"sem acesso"}"#, ""] {
            let resultado = try await relatorio(conferente: resposta).resultado
            #expect(resultado.relatorio.naoConferido == true, "\(resposta)")
            #expect(resultado.textoFormatado.contains("não conferida") && !resultado.textoFormatado.contains("confirmada pelo"), "\(resposta)")
        }
        let divergencia = #"{"afirmacao":"11111111-1111-1111-1111-111111111111","motivo":"x"}"#
        for (resposta, quantas) in [(#"Pronto: {"divergencias":[]}"#, 0), ("[]", 0), ("[\(divergencia)]", 1), ("{\"divergencias\":[\(divergencia)]}", 1)] {
            let resultado = try await relatorio(conferente: resposta).resultado
            #expect(resultado.relatorio.naoConferido == nil, "\(resposta)")
            #expect(resultado.relatorio.divergencias.count == quantas, "\(resposta)")
            #expect(resultado.textoFormatado.contains("confirmada pelo Conferente") == (quantas == 0))
        }
        // Os relatórios já guardados não têm o campo.
        let antigo = try JSONDecoder().decode(Relatorio.self, from: Data(#"{"parecer":{"afirmacoes":[]},"divergencias":[]}"#.utf8))
        #expect(antigo.naoConferido == nil)
    }

    /// O que a sessão leu pode aparecer no relatório: a conversa dele segue as regras das que leram e-mail ou agenda.
    @Test func relatorioDizSeASessaoLeuAlgoPessoal() async throws {
        let ok = #"{"divergencias":[]}"#
        #expect(try await relatorio(conferente: ok).leuPessoal == false)
        #expect(try await relatorio(conferente: ok, verPendencias: false).leuPessoal == false)
        #expect(try await relatorio(conferente: ok, lerPessoal: true).leuPessoal == true)
        #expect(try await relatorio(conferente: ok, verPendencias: true).leuPessoal == true)
        #expect(try await relatorio(conferente: ok, perguntaPessoal: true).leuPessoal == true)
    }

    // MARK: Sessões

    private func preparador(_ motor: MotorDeConversaFalso) -> Preparador {
        Preparador(
            motor: motor, consultas: Consultas(buscador: BuscadorDoChat(), estadoDoAgente: { Estado() }), navegador: nil,
            porteiro: Porteiro(
                politica: PoliticaDoAssistente(casa: "/Users/voce", protegidas: []), aprovador: AprovadorQueAnota(.aprovado), revisor: RevisorFalso()
            ),
            pasta: URL(fileURLWithPath: "/tmp")
        )
    }

    /// Encerrar o motor de uma delegação não pode derrubar a outra, nem a rotina que estiver rodando.
    @Test func cadaSessaoTemOMotorDela() async throws {
        let motores = Mutex<[MotorDeConversaFalso]>([])
        let (podeAcabar, liberar) = AsyncStream<Void>.makeStream()
        let sessao = Delegador.sessoes { [self] in
            let motor = MotorDeConversaFalso([{ _, falar in
                // Só a primeira espera.
                if motores.withLock({ $0.count }) == 1 { _ = await podeAcabar.first { true } }
                falar(.texto("ok"))
            }])
            motores.withLock { $0.append(motor) }
            return preparador(motor)
        }
        let consultas = ConsultasDeDelegacao()
        let orcamento = OrcamentoDeEspecialista(pesquisas: 1, paginas: 1, minutos: 1)
        let ferramentas = FerramentasDaDelegacao(
            permissoes: PermissoesEfetivas(ferramentas: [.memoria], projetos: []), orcamento: orcamento, consultas: consultas
        )
        let primeira = Task { try await sessao("Pesquisador", "i", "p", ferramentas, orcamento) }
        while motores.withLock({ $0.first?.recebidas.isEmpty ?? true }) { await Task.yield() }
        #expect(try await sessao("Conferente", "i", "p", ferramentas, orcamento) == "ok")
        #expect(motores.withLock { $0.map(\.encerradas) } == [0, 1])
        liberar.yield()
        #expect(try await primeira.value == "ok")
        #expect(motores.withLock { $0.map(\.encerradas) } == [1, 1])
    }

    /// Req 25.14: o prazo do Perfil vale para a sessão inteira.
    @Test func analiseParaNoPrazoPedido() async throws {
        let preso = MotorDeConversaFalso([{ _, _ in try await Task.sleep(for: .seconds(60)) }])
        let comeco = ContinuousClock.now
        await #expect(throws: ErroDoMotor.falhou("Demorou demais, e eu parei.")) {
            _ = try await preparador(preso).analisar(instrucoes: "i", pedido: "p", prazo: .milliseconds(100))
        }
        #expect(ContinuousClock.now - comeco < .seconds(10))
        #expect(preso.encerradas >= 1)
    }
}
