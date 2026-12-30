import Aplicacao
import Dominio
import Foundation
import Testing

@Suite("Decoradores da Trilha")
struct DecoradoresDaTrilhaTests {
    private struct ErroTeste: Error, Equatable, LocalizedError, Sendable {
        let codigo: Int
        var errorDescription: String? { "erro-\(codigo)" }
    }

    private struct TriadorFalso: Triador {
        let resultado: Result<Triagem, ErroTeste>
        func triar(_ evento: Evento) async throws -> Triagem { try resultado.get() }
    }

    private struct AprendizFalso: Aprendiz {
        let resultado: Result<[Perfil.Fato], ErroTeste>
        func aprender(de falas: [String], pergunta: String?, memoria: DocumentoMarkdown) async throws -> [Perfil.Fato] {
            try resultado.get()
        }
    }

    private struct OlhoFalso: OlhoDaTela {
        let resultado: Result<VistoNaTela, ErroTeste>
        var impedimento: String? { nil }
        func temPermissao() -> Bool { true }
        func pedirPermissao() {}
        func frente() async -> JanelaDaFrente? { nil }
        func olhar(_ janela: JanelaDaFrente, sempre: Bool) async throws -> VistoNaTela { try resultado.get() }
    }

    private struct AprovadorFalso: Aprovador {
        let resposta: Resposta
        func pedir(_ pedido: Pedido) async -> Resposta { resposta }
    }

    @Test("Property 9: os decoradores não mudam nada e gravam o que passou")
    func decoradoresNaoMudamNada() async {
        await verificarPropriedadeAsync("os decoradores não mudam nada e gravam o que passou", iteracoes: 100) { g in
            // 1. TriadorNaTrilha
            let anotadorTri = AnotadorEmMemoria(querConteudo: g.logico())
            let evento = Evento(
                id: "ev-\(g.inteiro(em: 1...999))", assunto: "a",
                repositorio: Repositorio("d/r")!,
                tipo: g.escolher([.ciFalhou, .issue, .dependenciaVulneravel, .pedido]),
                titulo: g.frase(), detalhe: g.frase(), url: "https://example.com",
                autorConfiavel: true
            )
            let triRes: Result<Triagem, ErroTeste> = g.logico(chance: 0.7)
                ? .success(Triagem(motivo: g.frase(), decisao: g.escolher([.ignorar, .avisar, .agir])))
                : .failure(ErroTeste(codigo: g.inteiro(em: 1...99)))
            let triDecorado = TriadorNaTrilha(base: TriadorFalso(resultado: triRes), anotador: anotadorTri)
            do {
                let obtido = try await triDecorado.triar(evento)
                #expect(try triRes.get() == obtido)
                #expect(anotadorTri.passos.count == 1)
                let p = anotadorTri.passos[0]
                #expect(p.tipo == .chamada)
                #expect(p.rastro.motor == "apple")
                #expect(p.campos["uso"] == "triagem")
                #expect(p.campos["decisao"] == obtido.decisao.rawValue)
                #expect(p.falhou == false)
            } catch let erro as ErroTeste {
                if case .failure(let esperado) = triRes { #expect(erro == esperado) }
                else { Issue.record("Não devia ter falhado") }
                #expect(anotadorTri.passos.count == 1)
                #expect(anotadorTri.passos[0].falhou == true)
            } catch {
                Issue.record("Erro inesperado: \(error)")
            }

            // 2. AprendizNaTrilha
            let anotadorApr = AnotadorEmMemoria(querConteudo: g.logico())
            let fatos = (0..<g.inteiro(em: 0...3)).map { _ in
                Perfil.Fato(categoria: g.escolher(Perfil.Categoria.allCases), texto: g.frase())
            }
            let aprRes: Result<[Perfil.Fato], ErroTeste> = g.logico(chance: 0.7)
                ? .success(fatos)
                : .failure(ErroTeste(codigo: g.inteiro(em: 1...99)))
            let aprDecorado = AprendizNaTrilha(base: AprendizFalso(resultado: aprRes), anotador: anotadorApr)
            do {
                let obtido = try await aprDecorado.aprender(de: [g.frase()], pergunta: nil, memoria: DocumentoMarkdown(""))
                #expect(try aprRes.get() == obtido)
                #expect(anotadorApr.passos.count == 1)
                let p = anotadorApr.passos[0]
                #expect(p.tipo == .chamada)
                #expect(p.rastro.motor == "apple")
                #expect(p.campos["uso"] == "aprendiz")
                #expect(p.campos["fatos"] == "\(obtido.count)")
                #expect(p.falhou == false)
            } catch let erro as ErroTeste {
                if case .failure(let esperado) = aprRes { #expect(erro == esperado) }
                else { Issue.record("Não devia ter falhado") }
                #expect(anotadorApr.passos.count == 1)
                #expect(anotadorApr.passos[0].falhou == true)
            } catch {
                Issue.record("Erro inesperado: \(error)")
            }

            // 3. OlhoNaTrilha (privacidade: título, assunto e resumo nunca entram)
            let anotadorOlho = AnotadorEmMemoria(querConteudo: true)
            let tituloSecreto = "TITULO_SECRETO_\(g.cadeiaAleatoria(tamanho: 12))"
            let assuntoSecreto = "ASSUNTO_SECRETO_\(g.cadeiaAleatoria(tamanho: 10))"
            let resumoSecreto = "RESUMO_SECRETO_\(g.cadeiaAleatoria(tamanho: 12))"
            let janela = JanelaDaFrente(id: 42, app: "Xcode", pacote: "com.apple.dt.Xcode", titulo: tituloSecreto)
            let leitura = LeituraDaTela(
                atividade: g.escolher(AtividadeNaTela.allCases),
                assunto: assuntoSecreto, resumo: resumoSecreto, travada: g.logico()
            )
            let olhoRes: Result<VistoNaTela, ErroTeste>
            switch g.inteiro(em: 0...3) {
            case 0: olhoRes = .success(.igual)
            case 1: olhoRes = .success(.leitura(leitura))
            case 2: olhoRes = .success(.recusada)
            default: olhoRes = .failure(ErroTeste(codigo: g.inteiro(em: 1...99)))
            }
            let olhoDecorado = OlhoNaTrilha(base: OlhoFalso(resultado: olhoRes), anotador: anotadorOlho)
            do {
                let obtido = try await olhoDecorado.olhar(janela, sempre: false)
                #expect(try olhoRes.get() == obtido)
                if case .igual = obtido {
                    #expect(anotadorOlho.passos.isEmpty)
                } else {
                    #expect(anotadorOlho.passos.count == 1)
                    let p = anotadorOlho.passos[0]
                    #expect(p.tipo == .trabalhoFim)
                    #expect(p.rastro.origem == .tela)
                    #expect(p.conteudo.isEmpty)
                    if case .leitura(let l) = obtido {
                        #expect(p.campos["atividade"] == l.atividade.rawValue)
                    }
                    let json = String(decoding: LinhaDaTrilha.codificar(p), as: UTF8.self)
                    #expect(!json.contains(tituloSecreto))
                    #expect(!json.contains(assuntoSecreto))
                    #expect(!json.contains(resumoSecreto))
                }
            } catch let erro as ErroTeste {
                if case .failure(let esperado) = olhoRes { #expect(erro == esperado) }
                else { Issue.record("Não devia ter falhado") }
                #expect(anotadorOlho.passos.count == 1)
                #expect(anotadorOlho.passos[0].falhou == true)
                let json = String(decoding: LinhaDaTrilha.codificar(anotadorOlho.passos[0]), as: UTF8.self)
                #expect(!json.contains(tituloSecreto))
            } catch {
                Issue.record("Erro inesperado: \(error)")
            }

            // 4. AprovadorNaTrilha
            let anotadorAprv = AnotadorEmMemoria(querConteudo: true)
            let respostaEsperada: Resposta = g.escolher([.aprovado, .recusado, .semResposta])
            let pedido = Pedido(
                conversa: g.logico() ? g.uuidDaSemente() : nil,
                tarefa: g.frase(), acao: "rodar comando", motivo: "teste",
                tipo: g.logico() ? .permissao : .controle(site: "exemplo.com"),
                prazo: .seconds(300)
            )
            let aprvDecorado = AprovadorNaTrilha(base: AprovadorFalso(resposta: respostaEsperada), anotador: anotadorAprv)
            let respostaObtida = await aprvDecorado.pedir(pedido)
            #expect(String(describing: respostaObtida) == String(describing: respostaEsperada))
            #expect(anotadorAprv.passos.count == 2)
            #expect(anotadorAprv.passos[0].tipo == .pedidoDePermissao)
            #expect(anotadorAprv.passos[1].tipo == .resposta)
            #expect(anotadorAprv.passos[1].duracao != nil)
        }
    }
}
