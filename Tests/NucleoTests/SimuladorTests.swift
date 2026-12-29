import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private let pasta = URL(fileURLWithPath: "/Users/voce/projeto")
private let instante = Date(timeIntervalSince1970: 1_800_000_000)
private let fuso = TimeZone(identifier: "America/Sao_Paulo")!
private let repo = Repositorio("thiago/agente")!
private let trechoPessoal = "a senha do cofre da Ana fica na gaveta azul"

struct SimuladorTests {
    private let conversa = UUID()

    private var politica: PoliticaDoAssistente { PoliticaDoAssistente(casa: "/Users/voce", protegidas: ["~/.ssh"]) }

    private func porteiro(
        _ aprovacoes: [Aprovacao] = [], aprovador: AprovadorQueAnota = AprovadorQueAnota(.aprovado),
        revisor: RevisorFalso? = RevisorFalso()
    ) -> Porteiro {
        Porteiro(
            politica: politica, aprovador: aprovador, memoria: AprovacoesFalsas(aprovacoes), revisor: revisor, agora: { instante }
        )
    }

    private func contexto(
        _ capacidades: Set<CapacidadeDoChat> = Set(CapacidadeDoChat.allCases), vestigios: Vestigios = Vestigios(),
        desconfianca: String? = nil, intencao: [String] = [], pendencias: [String: Pendencia.ID] = [:]
    ) -> ContextoDaSimulacao {
        ContextoDaSimulacao(
            conversa: conversa,
            porteiro: Porteiro.Contexto(
                conversa: conversa, leuPessoal: false, vestigios: vestigios, desconfianca: desconfianca, intencao: intencao
            ),
            pasta: pasta, capacidades: capacidades, pendencias: pendencias, suas: intencao.first ?? ""
        )
    }

    private let sandbox = SandboxDaSessao(gravaveis: ["~", "/opt/homebrew"], dominios: ["formulae.brew.sh", "*.pythonhosted.org"])

    private func recusa(_ simulador: Simulador, _ pedido: PedidoDeSimulacao, _ contexto: ContextoDaSimulacao) async -> String {
        do {
            _ = try await simulador.simular(pedido, em: contexto)
            return "não recusou"
        } catch {
            return "\(error)"
        }
    }

    @Test func aFichaTemTodasAsPartesEOComandoMostraDominiosEVolta() async throws {
        let revisor = RevisorFalso()
        let aprovador = AprovadorQueAnota(.aprovado)
        let simulador = simuladorDeTeste(porteiro: porteiro(aprovador: aprovador, revisor: revisor), sandbox: sandbox)
        let texto = try await simulador.simular(
            .comando("curl https://exemplo.com/x https://files.pythonhosted.org/y"), em: contexto()
        )
        #expect(texto.hasPrefix("Simulação: nada foi feito.\n"))
        #expect(texto.hasSuffix("O que eu não prevejo: a decisão do Revisor, a saída do comando e o conteúdo da página."))
        for parte in ["Ação: ", "Encaminhamento: ", "Motivo: ", "Molde: ", "Volta atrás: ", "Alcança: ", "Pode custar: "] {
            #expect(texto.contains("\n" + parte), "falta \(parte)")
        }
        #expect(texto.contains("Volta atrás: não volta: `curl`"))
        #expect(texto.contains("Domínios que o sandbox não libera, e cada um pede um cartão: exemplo.com."))
        #expect(texto.contains("e em ~, /opt/homebrew"))
        #expect(revisor.revisoes.isEmpty && aprovador.pedidos.isEmpty)

        let apagar = try await simulador.simular(.comando("rm -rf build"), em: contexto())
        #expect(apagar.contains("Volta atrás: não volta: `rm` apaga sem passar pela Lixeira."))
        #expect(apagar.contains("pergunta sempre, num cartão: aprovar não libera as próximas."))
    }

    @Test func semACapacidadeOuSemCamposElaRecusaDizendoPorQue() async {
        let cheio = simuladorDeTeste(
            porteiro: porteiro(), sandbox: sandbox, agenda: AgendaDoAssistente(agenda: AgendaFalsa()),
            livro: Livro(arquivo: PendenciasFalsas()),
            agendador: Agendador(arquivo: RotinasFalsas(), notificar: { _, _ in true })
        )
        let nove: [PedidoDeSimulacao] = [
            .comando("ls"), .editar(["a"]), .lixeira(["a"]), .pagina("swift.org"), .navegar("swift.org"),
            .evento(.apagar, codigo: "E1", daquiEmDiante: false), .pendencia(.concluir, codigo: "P1"),
            .rotina(PedidoDeRotina(titulo: "x", objetivo: "", cron: "0 9 * * *", umaVez: false)),
            .tarefa(repositorio: "thiago/agente", titulo: nil),
        ]
        for pedido in nove {
            #expect(await recusa(cheio, pedido, contexto([])) == "Esta conversa não faz essa ação.", "\(pedido)")
        }
        #expect(await recusa(cheio, .comando("  "), contexto()) == "O tipo `comando` pede o `comando`.")
        #expect(await recusa(cheio, .editar([" "]), contexto()) == "O tipo `editar` pede os `caminhos`.")
        #expect(await recusa(cheio, .lixeira([]), contexto()) == "O tipo `lixeira` pede os `caminhos`.")
        #expect(await recusa(cheio, .pagina(""), contexto()) == "O tipo `pagina` pede o `endereco`.")
        #expect(
            await recusa(cheio, .evento(.mudar, codigo: nil, daquiEmDiante: false), contexto())
                == "O tipo `evento` com `mudar` pede o `codigo` (E…)."
        )
        #expect(await recusa(cheio, .pendencia(.adiar, codigo: ""), contexto()) == "O tipo `pendencia` com `adiar` pede o `codigo` (P…).")
        #expect(await recusa(cheio, .tarefa(repositorio: " ", titulo: nil), contexto()) == "O tipo `tarefa` pede o `repositorio`.")
    }

    @Test func oMoldeAprovadoApareceComADataEOsUsosEORevisorNaoEhChamado() async throws {
        let molde = try #require(Molde.de(.comando("brew install jq"), politica: politica, pasta: pasta))
        let revisor = RevisorFalso()
        let comMolde = simuladorDeTeste(
            porteiro: porteiro([Aprovacao(molde: molde, desde: instante - 86_400, usos: 2)], revisor: revisor), sandbox: sandbox
        )
        let coberto = try await comMolde.simular(.comando("brew install wget"), em: contexto())
        #expect(coberto.contains("passa sem perguntar, pelo que você já aprovou."))
        #expect(coberto.contains("Molde: \"brew install\", aprovado em "))
        #expect(coberto.contains("já passou 2 vezes."))

        let semMolde = simuladorDeTeste(porteiro: porteiro(revisor: revisor), sandbox: sandbox)
        let novo = try await semMolde.simular(.comando("brew install wget"), em: contexto())
        #expect(novo.contains("o Revisor decide na hora; se ele não liberar, aparece um cartão."))
        #expect(novo.contains("se a pessoa aprovar no cartão, nasce \"brew install\"."))
        #expect(revisor.revisoes.isEmpty)

        let proibido = try await semMolde.simular(.comando("cat ~/.ssh/id_rsa"), em: contexto())
        #expect(proibido.contains("seria recusada em código, sem cartão."))
        #expect(proibido.contains("Motivo: Pasta protegida"))
    }

    @Test func editarNaoGuardaCopiaALixeiraVoltaECaminhosDiferentesVemUmPorLinha() async throws {
        let simulador = simuladorDeTeste(porteiro: porteiro(), sandbox: sandbox)
        let editar = try await simulador.simular(.editar(["/Users/voce/projeto/a.txt"]), em: contexto())
        #expect(editar.contains("Volta atrás: não pelo app: ele não guarda cópia do arquivo antes da edição."))
        #expect(editar.contains("Ação: editar: ~/projeto/a.txt"))
        let lixeira = try await simulador.simular(
            .lixeira(["/Users/voce/projeto/a.txt", "/Users/voce/.ssh/id_rsa"]), em: contexto()
        )
        #expect(lixeira.contains("Volta atrás: sim, pela Lixeira do Mac."))
        #expect(lixeira.contains("muda conforme o caminho, abaixo."))
        #expect(lixeira.contains("- ~/.ssh/id_rsa: seria recusada em código"))
        #expect(lixeira.contains("- ~/projeto/a.txt: "))
    }

    @Test func oEnderecoPassaPelasTravasEOQueLevaDadoPessoalPerguntaSempre() async throws {
        let simulador = simuladorDeTeste(porteiro: porteiro(), sandbox: sandbox)
        let local = try await simulador.simular(.pagina("http://192.168.0.1/admin"), em: contexto())
        #expect(local.contains("seria recusada em código, sem cartão."))
        #expect(local.contains("Travas: o endereço é recusado."))
        #expect(local.contains("Alcança: nada: o endereço não seria aberto."))

        let limpa = try await simulador.simular(
            .pagina("swift.org/blog"), em: contexto(intencao: ["abre https://swift.org/blog pra mim"])
        )
        #expect(limpa.contains("Ação: abrir a página https://swift.org/blog"))
        #expect(limpa.contains("num endereço que você escreveu."))
        #expect(limpa.contains("sem cookies nem login."))
        #expect(limpa.contains("Travas: passa pelas de rede local"))

        var vestigios = Vestigios()
        vestigios.guardar(trechoPessoal)
        let vazando = try await simulador.simular(
            .pagina("https://exemplo.com/q?t=senha-do-cofre-da-Ana-fica-na-gaveta-azul"), em: contexto(vestigios: vestigios)
        )
        #expect(vazando.contains("perguntaria sempre, sem Molde."))
        #expect(vazando.contains("pergunta sempre, num cartão"))
    }

    @Test func navegarDizSeOSiteEhNovoEOQueOSiteRecebe() async throws {
        let piloto = Piloto(
            chrome: ChromeFalso(), logins: LoginsFalsos(), revisor: RevisorFalso(),
            navegador: Navegador(busca: nil, leitor: LeitorFalso([:]), revisor: RevisorFalso()),
            resolver: { _ in ["93.184.216.34"] }
        )
        let simulador = simuladorDeTeste(porteiro: porteiro(), piloto: piloto)
        let novo = try await simulador.simular(.navegar("swift.org"), em: contexto())
        #expect(novo.contains("É um site que ainda não foi liberado nesta conversa."))
        #expect(novo.contains("cookies do perfil próprio do Chrome do assistente."))
        #expect(novo.contains("o Revisor decide na hora"))

        _ = try await piloto.navegar(
            "https://swift.org", em: conversa, juiz: Juiz(suas: [], autorizar: { acoes, _ in acoes.map { _ in true } }, aprovadoEmCartao: { false })
        )
        let liberado = try await simulador.simular(.navegar("https://swift.org/blog"), em: contexto())
        #expect(liberado.contains("O site já foi liberado nesta conversa."))
        #expect(liberado.contains("passa sozinha, sem perguntar."))
    }

    @Test func oEventoMostraCodigoConvidadosERepeticaoSemOTituloENadaMudaNaAgenda() async throws {
        let inicio = instante + 86_400
        let agenda = AgendaFalsa([
            EventoNaAgenda(
                id: "a", compromisso: Compromisso(titulo: "Consulta sigilosa", inicio: inicio, fim: inicio + 3_600, calendario: "Casa", repete: true),
                comOutros: true
            ),
            EventoNaAgenda(
                id: "b", compromisso: Compromisso(titulo: "Convite alheio", inicio: inicio + 7_200, fim: inicio + 9_000, calendario: "Casa"),
                editavel: false
            ),
        ])
        let assistente = AgendaDoAssistente(agenda: agenda, fuso: { fuso })
        _ = try await assistente.ver(DateInterval(start: instante, duration: 5 * 86_400), em: conversa)
        let simulador = simuladorDeTeste(porteiro: porteiro(), agenda: assistente)

        let serie = try await simulador.simular(.evento(.apagar, codigo: "e1", daquiEmDiante: true), em: contexto())
        #expect(serie.contains("Ação: apagar o evento E1"))
        #expect(serie.contains("Convidados: tem. A ação pergunta sempre, e eles podem receber aviso."))
        #expect(serie.contains("vale desta vez em diante."))
        #expect(serie.contains("pergunta sempre, num cartão"))
        #expect(serie.contains("use o app Calendário."))
        #expect(!serie.contains("sigilosa"))

        let soEsta = try await simulador.simular(.evento(.mudar, codigo: "E1", daquiEmDiante: false), em: contexto())
        #expect(soEsta.contains("vale só esta vez."))
        let alheio = try await simulador.simular(.evento(.mudar, codigo: "E2", daquiEmDiante: false), em: contexto())
        #expect(alheio.contains("seria recusada em código"))
        #expect(alheio.contains("Convidados: não tem."))
        let novo = try await simulador.simular(.evento(.criar, codigo: nil, daquiEmDiante: false), em: contexto())
        #expect(novo.contains("um evento novo no Calendário deste Mac, sem convidados."))

        #expect(
            await recusa(simulador, .evento(.apagar, codigo: "E9", daquiEmDiante: false), contexto())
                == "Não achei o evento \"E9\" nesta conversa. Veja a agenda antes, com `ver_agenda`."
        )
        #expect(await agenda.criados.isEmpty)
        #expect(await agenda.mudados.isEmpty)
        #expect(await agenda.apagados.isEmpty)
    }

    @Test func aPendenciaTemDesfazerEADoVigiaNuncaReabreSemGravarNada() async throws {
        let procedencia = Procedencia(origem: .conversa([conversa]), registrado: instante, confianca: .media)
        let comum = Pendencia(tipo: .euDevo, titulo: "Assunto delicado", desde: instante, procedencia: procedencia)
        let doVigia = Pendencia(
            tipo: .euDevo, titulo: "Responder o cliente", desde: instante, chave: "email:42", pessoal: true, procedencia: procedencia
        )
        var colecao = Pendencias()
        colecao.itens = [comum, doVigia]
        let arquivo = PendenciasFalsas(colecao)
        let simulador = simuladorDeTeste(livro: Livro(arquivo: arquivo))
        let codigos = contexto(pendencias: ["P1": comum.id, "P2": doVigia.id])

        let concluir = try await simulador.simular(.pendencia(.concluir, codigo: "p1"), em: codigos)
        #expect(concluir.contains("Volta atrás: sim, com Desfazer na conversa."))
        #expect(concluir.contains("Situação hoje: aberta."))
        #expect(!concluir.contains("delicado"))
        #expect(!concluir.contains("nunca reabre"))
        let descartar = try await simulador.simular(.pendencia(.descartar, codigo: "P2"), em: codigos)
        #expect(descartar.contains("a mesma origem nunca reabre a pendência."))
        #expect(!descartar.contains("cliente"))
        let abrir = try await simulador.simular(.pendencia(.abrir, codigo: ""), em: codigos)
        #expect(abrir.contains("Ação: anotar uma pendência nova"))
        #expect(
            await recusa(simulador, .pendencia(.concluir, codigo: "P9"), codigos)
                == "Não achei a pendência \"P9\" nesta conversa. Use `ver_pendencias` antes."
        )
        #expect(arquivo.gravacoes == 0)
    }

    @Test func aRotinaDizOTextoFixoEComDesconfiancaPedeCartao() async throws {
        let arquivo = RotinasFalsas()
        let agendador = Agendador(arquivo: arquivo, notificar: { _, _ in true }, agora: { instante }, fuso: { fuso })
        let simulador = simuladorDeTeste(agendador: agendador, agora: instante)
        let pedido = PedidoDeSimulacao.rotina(PedidoDeRotina(tipo: .pesquisa, titulo: "Novidades do Swift", objetivo: "versões novas", cron: "0 9 * * *", umaVez: false))
        let texto = try await simulador.simular(pedido, em: contexto())
        #expect(texto.contains("se a pessoa pediu, a Rotina fica criada na hora, com Desfazer"))
        #expect(texto.contains("usa o plano do Claude a cada vez."))
        #expect(texto.contains("o prazo padrão de 30 dias."))
        let desconfiado = try await simulador.simular(pedido, em: contexto(desconfianca: "A conversa leu um texto suspeito"))
        #expect(desconfiado.contains("Encaminhamento: aparece um cartão para a pessoa confirmar."))
        #expect(desconfiado.contains("Motivo: A conversa leu um texto suspeito."))
        #expect(arquivo.rotinas.isEmpty)
    }

    @Test func aTarefaMostraORepositorioACotaORascunhoEAsLicoes() async throws {
        let projetos = ProjetosFalsos()
        let documento = projetos.documentoFalso(de: repo)
        let comFalhas = documento.documento.texto
            .replacingOccurrences(of: "## Falhou\n", with: "## Falhou\n\n- O cache do build quebrou o deploy\n- Outra coisa sem relação\n")
        try documento.salvar(DocumentoMarkdown(comFalhas))
        var estado = Estado()
        estado.inicios = [instante - 3_600, instante - 7_200, instante - 3 * 86_400]
        let antes = estado
        let simulador = simuladorDeTeste(
            estado: estado, repositorios: [repo],
            projetos: CadernoDeProjetos(arquivos: projetos, conhecidos: { [repo] }), agora: instante
        )
        let texto = try await simulador.simular(.tarefa(repositorio: "Thiago/Agente", titulo: "Acelerar o cache do build"), em: contexto())
        #expect(texto.contains("Ação: propor ao agente uma tarefa em thiago/agente: Acelerar o cache do build"))
        #expect(texto.contains("Tarefas começadas nas últimas 24 horas: 2 de 6."))
        #expect(texto.contains("o PR sai em rascunho, e nada entra no branch principal sem o seu merge."))
        #expect(texto.contains("- [Falhou] O cache do build quebrou o deploy"))
        #expect(!texto.contains("sem relação"))
        #expect(estado == antes)

        let fora = try await simulador.simular(.tarefa(repositorio: "outro/repo", titulo: nil), em: contexto())
        #expect(fora.contains("seria recusada em código, sem cartão."))
        #expect(fora.contains("o agente só trabalha em: thiago/agente."))
    }
}
