import Foundation
import Testing
@testable import Dominio

@Suite struct ObjetivosTests {
    private static let agora = segundaAs13

    /// Task 4.9 — Property 12: objetivos se ligam por palavras em comum (Req 9.2).
    @Test func objetivosSeLigamPorPalavrasEmComum() {
        verificarPropriedade("Property 12: objetivos se ligam por palavras em comum") { g in
            let objetivos = (0..<g.inteiro(em: 1...6)).map { _ in
                Objetivo(texto: g.frase(palavras: 3...7), projeto: g.logico(chance: 0.4) ? "acme/api" : nil)
            }
            let pendencias = (0..<g.inteiro(em: 0...12)).map { _ in g.pendenciaGerada(agora: Self.agora) }
            let episodios = (0..<g.inteiro(em: 0...12)).map { _ in g.episodioGerado(agora: Self.agora) }

            let resultado = Acompanhamento.acompanhar(objetivos, pendencias: pendencias, episodios: episodios, registros: [], agora: Self.agora)
            let embaralhado = Acompanhamento.acompanhar(
                objetivos, pendencias: pendencias.shuffled(using: &g.rng),
                episodios: episodios.shuffled(using: &g.rng), registros: [], agora: Self.agora
            )
            #expect(resultado == embaralhado, "semente \(g.semente): embaralhar mudou as ligações")

            for item in resultado {
                let termosObj = Set(Termos.de(item.objetivo.texto, maximo: .max))
                let pEsperadas = Set(pendencias.filter {
                    termosObj.intersection(Set(Termos.de(Acompanhamento.texto(de: $0), maximo: .max))).count >= 2
                }.map(\.id))
                let eEsperados = Set(episodios.filter {
                    termosObj.intersection(Set(Termos.de(Acompanhamento.texto(de: $0), maximo: .max))).count >= 2
                }.map(\.id))
                #expect(Set(item.pendencias) == pEsperadas, "semente \(g.semente)")
                #expect(Set(item.episodios) == eEsperados, "semente \(g.semente)")
            }
        }
    }

    /// Task 4.10 — Property 13: as horas por título somam o total (Req 9.4).
    @Test func asHorasPorTituloSomamOTotal() {
        verificarPropriedade("Property 13: horas por título somam o total") { g in
            let semana = DateInterval(start: Self.agora.addingTimeInterval(-7 * 86_400), end: Self.agora)
            let compromissos = g.compromissosGerados(base: Self.agora.addingTimeInterval(-5 * 86_400), fuso: saoPaulo, quantidade: 0...20)
            let resumo = Acompanhamento.horasPorTitulo(compromissos, semana: semana)

            let somaObtida = resumo.reduce(0.0) { $0 + $1.horas }
            let somaEsperada = compromissos.filter { !$0.diaInteiro }.reduce(0.0) { total, c in
                let inicio = max(c.inicio, semana.start)
                let fim = min(c.fim, semana.end)
                return total + max(0, fim.timeIntervalSince(inicio)) / 3_600.0
            }
            #expect(abs(somaObtida - somaEsperada) < 1e-9, "semente \(g.semente): \(somaObtida) != \(somaEsperada)")
        }
    }

    /// Parte da Task 4.12 — Objetivo parado sem atividade nos últimos 14 dias (Req 9.3).
    @Test func objetivoParadoEm14Dias() {
        let objParado = Objetivo(texto: "Migrar banco legado para SQLite", projeto: "acme/api")
        let objAtivo = Objetivo(texto: "Publicar relatório financeiro mensal", projeto: nil)

        let antiga = Pendencia(
            tipo: .euDevo, titulo: "Migrar banco legado", desde: Self.agora.addingTimeInterval(-30 * 86_400),
            situacao: .feita, concluida: Self.agora.addingTimeInterval(-20 * 86_400),
            procedencia: Procedencia(origem: .voce, registrado: Self.agora.addingTimeInterval(-30 * 86_400))
        )
        let epRecente = Episodio(
            tipo: .decisao, quando: Self.agora.addingTimeInterval(-5 * 86_400),
            titulo: "Relatório financeiro mensal aprovado", resumo: "Fechamos o formato.",
            procedencia: Procedencia(origem: .conversa([]), registrado: Self.agora.addingTimeInterval(-5 * 86_400))
        )
        let acompanhamento = Acompanhamento.acompanhar(
            [objParado, objAtivo], pendencias: [antiga], episodios: [epRecente], registros: [], agora: Self.agora
        )
        #expect(acompanhamento[0].parado == true)
        #expect(acompanhamento[1].parado == false)

        // Uma tarefa recente no repositório destrava o objetivo do projeto.
        let tarefa = Registro(
            quando: Self.agora.addingTimeInterval(-2 * 86_400),
            evento: Evento(id: "e1", assunto: "a1", repositorio: Repositorio("acme/api")!, tipo: .pedido, titulo: "Ajuste", detalhe: "", url: "", autorConfiavel: true),
            situacao: .publicado, detalhe: "Feito"
        )
        let comTarefa = Acompanhamento.acompanhar(
            [objParado], pendencias: [antiga], episodios: [], registros: [tarefa], agora: Self.agora
        )
        #expect(comTarefa[0].parado == false && comTarefa[0].tarefas == 1)
    }
}
