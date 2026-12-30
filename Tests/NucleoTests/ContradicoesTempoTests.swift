import Foundation
import Testing
@testable import Dominio

struct ContradicoesTempoTests {
    /// Req 10.14: 2.000 Episódios, 50 Memórias de projeto de 20.000 caracteres e 300 Hipóteses em menos de 3 segundos.
    @Test func detectarContradicoesRespondeEmMenosDeTresSegundos() {
        var g = Gerador(semente: 10_14)
        var retrato = RetratoDaMemoria(agora: Gerador.instanteDoAcervo, fuso: .gmt)
        // Um vocabulário maior que o das propriedades: com 15 palavras, todo texto divide Termos com todo texto.
        let palavras = Gerador.vocabulario.flatMap { palavra in (0..<40).map { "\(palavra)\($0)" } }
        func texto(_ quantas: ClosedRange<Int>) -> String {
            (0..<g.inteiro(em: quantas)).map { _ in g.escolher(palavras) }.joined(separator: " ")
        }

        retrato.episodios = (0..<2_000).map { _ in
            var episodio = g.episodioDoAcervo(sujo: false)
            episodio.decisoes = [texto(4...10), texto(4...10)]
            return episodio
        }
        let secoes = ModeloInicial.secoesDoProjeto + ModeloInicial.secoesOperacionais
        for numero in 0..<50 {
            let repositorio = Repositorio("time/projeto\(numero)")!
            var caracteres = 0
            while caracteres < 20_000 {
                var topico = g.topicoDoAcervo(documento: .projeto(repositorio), secao: g.escolher(secoes), sujo: false)
                topico = TopicoDoAcervo(
                    documento: topico.documento, secao: topico.secao, texto: texto(6...14), procedencia: topico.procedencia
                )
                caracteres += topico.texto.count
                retrato.topicos.append(topico)
            }
        }
        retrato.hipoteses = (0..<300).map { numero in g.hipoteseDoAcervo(numero: numero + 1, sujo: false) }

        // O tempo de CPU desta thread: a suíte roda em paralelo, e o relógio da parede contaria a espera pelos outros testes.
        let antes = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let total = Contradicoes.detectar(em: retrato, projeto: nil, tema: nil, limite: 8).total
        let levou = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - antes))
        #expect(total > 0)
        #expect(levou < .seconds(3), "levou \(levou)")
    }
}
