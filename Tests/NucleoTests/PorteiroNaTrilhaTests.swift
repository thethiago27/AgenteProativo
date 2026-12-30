import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite("Porteiro na Trilha")
struct PorteiroNaTrilhaTests {
    private let casa = "/Users/voce"
    private let pasta = URL(fileURLWithPath: "/Users/voce/projeto")
    private let trechoPessoal = "a senha do cofre da Ana fica na gaveta azul"

    @Test("Property 11: o Porteiro grava o caminho que percorreu")
    func porteiroGravaOCaminho() async {
        let politica = PoliticaDoAssistente(casa: casa, protegidas: ["~/.ssh"])
        let instante = Date(timeIntervalSince1970: 1_800_000_000)

        await verificarPropriedadeAsync("o Porteiro grava o caminho que percorreu", iteracoes: 100) { g in
            let anotador = AnotadorEmMemoria(querConteudo: true)
            let qtd = g.inteiro(em: 1...4)
            let acoes = (0..<qtd).map { _ in g.acaoDoPorteiro() }

            var vestigios = Vestigios()
            if g.logico(chance: 0.35) { vestigios.guardar(trechoPessoal) }
            let conversa: UUID? = g.logico(chance: 0.85) ? g.uuidDaSemente() : nil
            let contexto = Porteiro.Contexto(
                conversa: conversa, titulo: "Teste", leuPessoal: g.logico(), vestigios: vestigios,
                desconfianca: g.logico(chance: 0.2) ? "Texto suspeito" : nil
            )

            var aprovacoes: [Aprovacao] = []
            for acao in acoes where g.logico(chance: 0.25) {
                if let molde = Molde.de(acao, politica: politica, pasta: pasta), !aprovacoes.contains(where: { $0.molde == molde }) {
                    aprovacoes.append(Aprovacao(molde: molde, desde: instante))
                }
            }
            let respostaAprovador: Resposta = g.escolher([.aprovado, .recusado, .semResposta])
            let aprovador: AprovadorQueAnota? = g.logico(chance: 0.85) ? AprovadorQueAnota(respostaAprovador) : nil
            let resultadoRevisor: Result<Revisao.Resultado, RevisorQuebrado>?
            switch g.inteiro(em: 0...3) {
            case 0: resultadoRevisor = nil
            case 1: resultadoRevisor = .success(.seguro)
            case 2: resultadoRevisor = .success(.perguntar("precisa confirmar"))
            default: resultadoRevisor = .failure(RevisorQuebrado())
            }
            let revisor = resultadoRevisor.map { RevisorFalso($0) }

            let porteiro = Porteiro(
                politica: politica, aprovador: aprovador, memoria: AprovacoesFalsas(aprovacoes),
                revisor: revisor, agora: { instante }, anotador: anotador
            )

            let resultado1 = await porteiro.autorizar(acoes, resumo: "lote 1", pasta: pasta, contexto: contexto)
            let passos1 = anotador.passos.filter { $0.tipo == .decisao && $0.campos["ponto"] == PontoDeDecisao.porteiro.rawValue }

            // Exatamente um decisao porteiro por ação, com resultado igual ao Bool devolvido
            #expect(passos1.count == acoes.count)
            for i in 0..<acoes.count {
                #expect(passos1[i].campos["resultado"] == (resultado1[i] ? "liberada" : "recusada"))
                #expect(passos1[i].campos["acao"] == acoes[i].descricao)
                #expect(!(passos1[i].campos["caminho"] ?? "").isEmpty)
            }

            // Verifica modelo de referência do caminho para cada ação
            var esperadosNoPedido: [Int] = []
            for (i, acao) in acoes.enumerated() {
                var caminhoEsp = CaminhoDaDecisao()
                let desconf = contexto.desconfianca ?? Porteiro.desconfianca(de: acao, vestigios: contexto.vestigios)
                var pendente = false
                var sempre = false
                var molde: Molde?

                switch politica.avaliar(acao, pasta: pasta) {
                case .livre:
                    caminhoEsp.passar(.politica(veredito: "livre", motivo: nil))
                case .livreSemDesconfianca(let m):
                    caminhoEsp.passar(.politica(veredito: "livreSemDesconfianca", motivo: m))
                    if let desconf {
                        caminhoEsp.passar(.desconfianca(desconf))
                        pendente = true; sempre = true
                    }
                case .negar(let m):
                    caminhoEsp.passar(.politica(veredito: "negar", motivo: m))
                case .revisar(let m):
                    caminhoEsp.passar(.politica(veredito: "revisar", motivo: m))
                    pendente = true
                    if let desconf {
                        caminhoEsp.passar(.desconfianca(desconf)); sempre = true
                    } else {
                        molde = Molde.de(acao, politica: politica, pasta: pasta)
                    }
                case .perguntarUmaVez(let m):
                    caminhoEsp.passar(.politica(veredito: "perguntarUmaVez", motivo: m))
                    pendente = true; sempre = true
                    if let desconf {
                        caminhoEsp.passar(.desconfianca(desconf))
                    } else {
                        molde = Molde.de(acao, politica: politica, pasta: pasta)
                    }
                case .perguntar(let m):
                    caminhoEsp.passar(.politica(veredito: "perguntar", motivo: m))
                    pendente = true; sempre = true
                }

                if pendente {
                    if contexto.conversa == nil {
                        if case .pagina = acao {} else {
                            caminhoEsp.passar(.semConversa)
                            pendente = false
                        }
                    } else if aprovador == nil {
                        caminhoEsp.passar(.semAprovador)
                        pendente = false
                    }
                }
                if pendente, let molde {
                    if aprovacoes.contains(where: { $0.molde == molde }) {
                        caminhoEsp.passar(.molde(aprovado: true))
                        pendente = false
                    } else {
                        caminhoEsp.passar(.molde(aprovado: false))
                    }
                }
                if pendente, contexto.conversa != nil, case .rede = acao {
                    caminhoEsp.passar(.endereco(liberado: false))
                }
                if pendente, !sempre, let resultadoRevisor {
                    switch resultadoRevisor {
                    case .success(.seguro):
                        caminhoEsp.passar(.revisor(seguro: true, motivo: nil))
                        pendente = false
                    case .success(.perguntar(let m)):
                        caminhoEsp.passar(.revisor(seguro: false, motivo: m))
                    case .failure(let e):
                        caminhoEsp.passar(.revisorFalhou("\(e)"))
                    }
                }
                if pendente {
                    if contexto.conversa == nil {
                        caminhoEsp.passar(.semConversa)
                    } else if aprovador == nil {
                        caminhoEsp.passar(.semAprovador)
                    } else {
                        let respTexto: String = switch respostaAprovador {
                        case .aprovado: "aprovado"
                        case .recusado: "recusado"
                        case .semResposta: "semResposta"
                        }
                        caminhoEsp.passar(.pedido(resposta: respTexto))
                        esperadosNoPedido.append(i)
                    }
                }
                #expect(passos1[i].campos["caminho"] == caminhoEsp.texto)
            }

            // Ações decididas num mesmo Pedido de permissão (quando > 1) dividem o mesmo grupo
            let grupos1 = Set(esperadosNoPedido.compactMap { passos1[$0].campos["grupo"] })
            if esperadosNoPedido.count > 1 {
                #expect(grupos1.count == 1)
                for idx in esperadosNoPedido {
                    #expect(passos1[idx].campos["grupo"] != nil)
                }
            } else {
                #expect(grupos1.isEmpty)
            }

            // Uma segunda chamada nunca divide o mesmo grupo com a primeira
            if esperadosNoPedido.count > 1 {
                anotador.limpar()
                _ = await porteiro.autorizar(acoes, resumo: "lote 2", pasta: pasta, contexto: contexto)
                let grupos2 = Set(anotador.passos.compactMap { $0.campos["grupo"] })
                #expect(grupos1.isDisjoint(with: grupos2))
            }
        }
    }
}
