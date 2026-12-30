import Dominio
import Foundation
import Testing

@Suite("Coletor do turno")
struct ColetorDoTurnoTests {
    @Test("Property 8: o Coletor conserva o texto e pareia as ferramentas")
    func coletorConservaTextoEPareiaFerramentas() {
        verificarPropriedade("o Coletor conserva o texto e pareia as ferramentas", iteracoes: 100) { g in
            let rastro = Rastro(
                origem: .conversa, conversa: g.uuidDaSemente(),
                sessao: "sess-1", turno: g.uuidDaSemente(), motor: "claude"
            )
            let inicio = Date(timeIntervalSince1970: 1_767_100_000)
            let novidades = g.novidadesDoTurno()
            let comConteudo = g.logico(chance: 0.75)

            var coletor = ColetorDoTurno(rastro: rastro, comeco: inicio, comConteudo: comConteudo)
            var passos: [PassoDaTrilha] = []

            var textoEsperado = ""
            var pensamentoEsperado = ""
            var avisosEsperados: [String: Int] = [:]
            var idsVistos: Set<String> = []
            var encerrados: Set<String> = []
            var ultimaEntrada: [String: String] = [:]
            var ultimaSaida: [String: String] = [:]
            var situacaoFinal: [String: ColetorDoTurno.Situacao] = [:]
            var ultimoUso: (Int, Int?)?

            // Rastrea pedaços pendentes antes de cada inicio de ferramenta
            var textoAntesDaPrimeiraFerramenta: [String: Int] = [:]
            var pensamentoAntesDaPrimeiraFerramenta: [String: Int] = [:]
            var jaIniciou: Set<String> = []

            for (i, nov) in novidades.enumerated() {
                let t = inicio.addingTimeInterval(Double(i + 1) * 0.1)
                switch nov {
                case .texto(let s):
                    textoEsperado += s
                case .pensamento(let s):
                    pensamentoEsperado += s
                case .ferramentaComecou(let id, _, _, _, _, let ent):
                    if !encerrados.contains(id) {
                        if !jaIniciou.contains(id) {
                            jaIniciou.insert(id)
                            textoAntesDaPrimeiraFerramenta[id] = textoEsperado.count
                            pensamentoAntesDaPrimeiraFerramenta[id] = pensamentoEsperado.count
                        }
                        idsVistos.insert(id)
                        if let ent { ultimaEntrada[id] = ent }
                    }
                case .ferramentaMudou(let id, _, let ent, let sai, let sit, _):
                    if !encerrados.contains(id) {
                        if !jaIniciou.contains(id) {
                            jaIniciou.insert(id)
                            textoAntesDaPrimeiraFerramenta[id] = textoEsperado.count
                            pensamentoAntesDaPrimeiraFerramenta[id] = pensamentoEsperado.count
                        }
                        idsVistos.insert(id)
                        if let ent { ultimaEntrada[id] = ent }
                        if let sai { ultimaSaida[id] = sai }
                        if let sit, sit == .concluida || sit == .falhou || sit == .recusada {
                            encerrados.insert(id)
                            situacaoFinal[id] = sit
                        }
                    }
                case .plano:
                    break
                case .uso(let u, let tam):
                    ultimoUso = (u, tam)
                case .aviso(let tipo):
                    avisosEsperados[tipo, default: 0] += 1
                }
                passos.append(contentsOf: coletor.receber(nov, em: t))
            }

            let fim = inicio.addingTimeInterval(Double(novidades.count + 2) * 0.1)
            passos.append(contentsOf: coletor.terminar(motivo: "end_turn", falhou: false, em: fim))

            // 1. Texto e pensamento conservados
            let textosEmitidos = passos.filter { $0.tipo == .texto }
            let pensamentosEmitidos = passos.filter { $0.tipo == .pensamento }
            if comConteudo {
                #expect(textosEmitidos.compactMap { $0.conteudo["texto"] }.joined() == textoEsperado)
                #expect(pensamentosEmitidos.compactMap { $0.conteudo["pensamento"] }.joined() == pensamentoEsperado)
            } else {
                #expect(passos.allSatisfy { $0.conteudo.isEmpty })
                #expect(textosEmitidos.compactMap { Int($0.campos["caracteres"] ?? "") }.reduce(0, +) == textoEsperado.count)
                #expect(pensamentosEmitidos.compactMap { Int($0.campos["caracteres"] ?? "") }.reduce(0, +) == pensamentoEsperado.count)
            }

            // 2. Nenhum pedaço chegado antes de um ferramenta.inicio sai depois dele
            var textoAcum = 0
            var pensAcum = 0
            for p in passos {
                if p.tipo == .texto {
                    textoAcum += Int(p.campos["caracteres"] ?? "0") ?? 0
                } else if p.tipo == .pensamento {
                    pensAcum += Int(p.campos["caracteres"] ?? "0") ?? 0
                } else if p.tipo == .ferramentaInicio, let id = p.rastro.chamada {
                    #expect(textoAcum == textoAntesDaPrimeiraFerramenta[id])
                    #expect(pensAcum == pensamentoAntesDaPrimeiraFerramenta[id])
                }
            }

            // 3. Exatamente um ferramenta.inicio antes de exatamente um ferramenta.fim por id
            for id in idsVistos {
                let inicios = passos.enumerated().filter { $0.element.tipo == .ferramentaInicio && $0.element.rastro.chamada == id }
                let fins = passos.enumerated().filter { $0.element.tipo == .ferramentaFim && $0.element.rastro.chamada == id }
                #expect(inicios.count == 1)
                #expect(fins.count == 1)
                if let iIdx = inicios.first?.offset, let fIdx = fins.first?.offset {
                    #expect(iIdx < fIdx)
                }
                if let fimPasso = fins.first?.element {
                    if let sit = situacaoFinal[id] {
                        #expect(fimPasso.campos["situacao"] == sit.rawValue)
                    } else {
                        #expect(fimPasso.campos["situacao"] == "interrompida")
                        #expect(fimPasso.falhou == true)
                    }
                    if comConteudo {
                        #expect(fimPasso.conteudo["entrada"] == ultimaEntrada[id])
                        #expect(fimPasso.conteudo["saida"] == ultimaSaida[id])
                    }
                }
            }

            // 4. Um adaptador.aviso por tipo com a contagem certa
            let avisosEmitidos = passos.filter { $0.tipo == .avisoDoAdaptador }
            #expect(avisosEmitidos.count == avisosEsperados.count)
            for (tipo, vezes) in avisosEsperados {
                let achado = avisosEmitidos.first { $0.campos["tipo"] == tipo }
                #expect(achado?.campos["vezes"] == "\(vezes)")
            }

            // 5. modelo.fim no final com as contas e o último uso
            let ultimo = passos.last
            #expect(ultimo?.tipo == .fimDoTurno)
            #expect(ultimo?.campos["caracteresDeTexto"] == "\(textoEsperado.count)")
            #expect(ultimo?.campos["caracteresDePensamento"] == "\(pensamentoEsperado.count)")
            #expect(ultimo?.campos["ferramentas"] == "\(idsVistos.count)")
            if let u = ultimoUso {
                #expect(ultimo?.campos["contexto"] == "\(u.0)")
                #expect(ultimo?.campos["tamanhoDoContexto"] == u.1.map(String.init))
            }

            // 6. Todo Passo leva o Rastro do Turno, com chamada nos de ferramenta
            for p in passos {
                #expect(p.rastro.origem == rastro.origem)
                #expect(p.rastro.conversa == rastro.conversa)
                #expect(p.rastro.sessao == rastro.sessao)
                #expect(p.rastro.turno == rastro.turno)
                if p.tipo == .ferramentaInicio || p.tipo == .ferramentaFim {
                    #expect(p.rastro.chamada != nil)
                } else {
                    #expect(p.rastro.chamada == nil)
                }
            }
        }
    }
}
