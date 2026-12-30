import Foundation
import Testing
@testable import Dominio

struct EstimativaDeEsforcoTests {
    private func termos(_ texto: String) -> Set<String> { Set(Termos.de(texto, maximo: .max)) }

    /// O modelo: ordena e conta por posição.
    private func modelo(_ valores: [Double]) -> ResumoNumerico? {
        let v = valores.sorted()
        guard !v.isEmpty else { return nil }
        func meio(_ parte: [Double]) -> Double {
            parte.count % 2 == 1 ? parte[(parte.count - 1) / 2] : (parte[parte.count / 2 - 1] + parte[parte.count / 2]) / 2
        }
        let metade = v.count / 2
        return ResumoNumerico(
            n: v.count, minimo: v[0], maximo: v[v.count - 1], mediana: meio(v),
            primeiroQuartil: v.count >= 4 ? meio(Array(v[0..<metade])) : nil,
            terceiroQuartil: v.count >= 4 ? meio(Array(v[(v.count - metade)...])) : nil
        )
    }

    private func dias(_ inicio: Date, _ fim: Date, _ fuso: TimeZone) -> Int {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        var dia = calendario.startOfDay(for: inicio)
        let ultimo = calendario.startOfDay(for: fim)
        var quantos = 0
        while dia < ultimo {
            dia = calendario.startOfDay(for: dia.addingTimeInterval(36 * 3_600))
            quantos += 1
        }
        return quantos
    }

    /// Property 13: a estimativa é a conta das Amostras.
    @Test func propriedade13AEstimativaEhAContaDasAmostras() {
        var basesVistas: Set<BaseDaEstimativa> = []
        verificarPropriedade("Property 13: a estimativa é a conta das Amostras") { g in
            let retrato = g.retratoDaMemoria()
            let descricao = g.logico(chance: 0.6) ? g.escolher(Gerador.vocabulario) : g.termosDoAcervo(2...4)
            let projeto = g.logico(chance: 0.25) ? g.repositorioDoAcervo() : nil
            let limite = g.inteiro(em: 1...20)
            let consulta = termos(descricao)

            var amostras: [(referencia: ReferenciaDeItem, medida: Amostra.Medida, comuns: Int)] = []
            func juntar(_ referencia: ReferenciaDeItem, _ texto: String, _ medida: Amostra.Medida) {
                let comuns = consulta.intersection(termos(texto)).count
                guard !consulta.isEmpty, comuns >= min(consulta.count, 2), projeto == nil || referencia.projeto == projeto else { return }
                amostras.append((referencia, medida, comuns))
            }
            for pendencia in retrato.pendencias where pendencia.situacao == .feita {
                juntar(pendencia.referencia, "\(pendencia.titulo) \(pendencia.detalhe)",
                       .pendencia(dias: dias(pendencia.desde, pendencia.concluida!, retrato.fuso)))
            }
            let tarefas = retrato.registros.filter { $0.situacao != .ignorado && $0.situacao != .avisado }
            for registro in tarefas {
                var minutos: Int?
                if let inicio = registro.iniciado, registro.quando >= inicio {
                    minutos = Int((registro.quando.timeIntervalSince(inicio) / 60).rounded())
                }
                juntar(
                    registro.referencia, registro.evento.autorConfiavel ? "\(registro.evento.titulo) \(registro.detalhe.prefix(400))" : "",
                    .registro(
                        minutos: minutos, tentativas: tarefas.filter { $0.evento.assunto == registro.evento.assunto }.count,
                        situacao: registro.situacao
                    )
                )
            }
            for plano in retrato.planos {
                for etapa in plano.etapas where etapa.estado == .aprovada || etapa.veredito == .aprovado {
                    let aprovada = etapa.evidencias.filter { $0.veredito == .aprovado }.map(\.verificadaEm).sorted().first
                    var levou: Int?
                    if plano.criadoEm != .distantPast, let aprovada { levou = dias(plano.criadoEm, aprovada, retrato.fuso) }
                    juntar(plano.referencia(da: etapa), "\(etapa.resultadoEsperado) \(etapa.motivo ?? "")",
                           .etapa(tentativas: etapa.tentativas, orcamento: etapa.orcamentoDeTentativas, dias: levou))
                }
            }

            let resultado = Estimativas.estimar(descricao, projeto: projeto, em: retrato, limite: limite)
            let semente: Comment = "semente \(g.semente)"
            let listadas = amostras.sorted { um, outro in
                um.comuns != outro.comuns ? um.comuns > outro.comuns : ReferenciaDeItem.antes(um.referencia, outro.referencia)
            }.prefix(limite)
            #expect(resultado.total == amostras.count, semente)
            #expect(resultado.listadas.map(\.referencia.id) == listadas.map(\.referencia.id), semente)
            #expect(resultado.listadas.map(\.medida) == listadas.map(\.medida), semente)

            let medidas = amostras.map(\.medida)
            let daPendencia = medidas.compactMap { if case .pendencia(let d) = $0 { Double(d) } else { nil } }
            let dosMinutos = medidas.compactMap { if case .registro(let m?, _, _) = $0 { Double(m) } else { nil } }
            let dasTentativas = medidas.compactMap { if case .etapa(let t, _, _) = $0 { Double(t) } else { nil } }
            let dosDias = medidas.compactMap { if case .etapa(_, _, let d?) = $0 { Double(d) } else { nil } }
            #expect(resultado.diasDasPendencias == modelo(daPendencia), semente)
            #expect(resultado.minutosDasTarefas == modelo(dosMinutos), semente)
            #expect(resultado.tentativasDasEtapas == modelo(dasTentativas), semente)
            #expect(resultado.diasDasEtapas == modelo(dosDias), semente)
            for resumo in [resultado.diasDasPendencias, resultado.minutosDasTarefas, resultado.tentativasDasEtapas, resultado.diasDasEtapas] {
                guard let resumo else { continue }
                #expect((resumo.primeiroQuartil != nil) == (resumo.n >= 4), semente)
                if let q1 = resumo.primeiroQuartil, let q3 = resumo.terceiroQuartil {
                    #expect(resumo.minimo <= q1 && q1 <= resumo.mediana && resumo.mediana <= q3 && q3 <= resumo.maximo, semente)
                }
            }

            let situacoes = medidas.compactMap { if case .registro(_, _, let s) = $0 { s } else { nil } }
            #expect(
                resultado.publicadas == (situacoes.isEmpty ? nil : Parte(deram: situacoes.filter { $0 == .publicado }.count, de: situacoes.count)),
                semente
            )
            #expect(
                resultado.naPrimeiraTentativa
                    == (dasTentativas.isEmpty ? nil : Parte(deram: dasTentativas.filter { $0 <= 1 }.count, de: dasTentativas.count)),
                semente
            )
            let base: BaseDaEstimativa = amostras.count < 3 ? .fraca : amostras.count <= 9 ? .razoavel : .boa
            basesVistas.insert(base)
            #expect(resultado.base == base, semente)
        }
        #expect(basesVistas == [.fraca, .razoavel, .boa])
    }

    @Test func osQuartisSaoAsMedianasDasMetades() {
        #expect(Estimativas.resumo([]) == nil)
        #expect(Estimativas.resumo([3, 1, 2])?.primeiroQuartil == nil)
        let cinco = Estimativas.resumo([5, 1, 4, 2, 3])
        #expect(cinco?.mediana == 3)
        #expect(cinco?.primeiroQuartil == 1.5)
        #expect(cinco?.terceiroQuartil == 4.5)
        #expect(Estimativas.resumo([1, 2, 3, 4])?.mediana == 2.5)
    }
}
