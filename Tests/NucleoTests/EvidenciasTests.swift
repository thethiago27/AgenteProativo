import Foundation
import Testing
@testable import Dominio

struct EvidenciasTests {
    /// Property 10: as Evidências são Ligadas, ordenadas e nunca a própria Hipótese.
    @Test func propriedade10AsEvidenciasSaoLigadasOrdenadasENuncaAPropriaHipotese() {
        var comResposta = 0
        verificarPropriedade("Property 10: as Evidências são Ligadas, ordenadas e nunca a própria Hipótese") { g in
            var retrato = g.retratoDaMemoria()
            let hipotese = retrato.hipoteses.first ?? g.hipoteseDoAcervo(numero: 1, sujo: false)
            if retrato.hipoteses.isEmpty { retrato.hipoteses = [hipotese] }
            let projeto = hipotese.projeto.flatMap { Repositorio($0) }
            let limite = g.inteiro(em: 1...15)
            let consulta = "\(hipotese.texto) \(hipotese.comoConfirmar)"
            let termos = Set(Termos.de(consulta, maximo: .max))

            var candidatos: [(referencia: ReferenciaDeItem, texto: String)] = []
            candidatos += retrato.episodios.map { ($0.referencia, ([$0.titulo, $0.resumo] + $0.decisoes).joined(separator: " ")) }
            candidatos += retrato.topicos.map { ($0.referencia, $0.texto) }
            candidatos += retrato.pendencias.map { ($0.referencia, "\($0.titulo) \($0.detalhe)") }
            candidatos += retrato.registros.filter(\.evento.autorConfiavel)
                .map { ($0.referencia, "\($0.evento.titulo) \($0.detalhe.prefix(400))") }
            for plano in retrato.planos {
                candidatos += plano.etapas.map { (plano.referencia(da: $0), "\($0.resultadoEsperado) \($0.motivo ?? "")") }
            }
            candidatos += retrato.hipoteses.filter { $0.id != hipotese.id }.map { ($0.referencia, "\($0.texto) \($0.comoConfirmar)") }

            let ligados = candidatos.compactMap { candidato -> (referencia: ReferenciaDeItem, comuns: Int, mesmo: Bool)? in
                let comuns = termos.intersection(Termos.de(candidato.texto, maximo: .max)).count
                guard !termos.isEmpty, comuns >= min(termos.count, 2) else { return nil }
                return (candidato.referencia, comuns, projeto != nil && candidato.referencia.projeto == projeto)
            }.sorted { um, outro in
                if um.mesmo != outro.mesmo { return um.mesmo }
                if um.comuns != outro.comuns { return um.comuns > outro.comuns }
                return ReferenciaDeItem.antes(um.referencia, outro.referencia)
            }

            let resultado = Evidencias.procurar(consulta, projeto: projeto, fora: hipotese.id, em: retrato, limite: limite)
            if !ligados.isEmpty { comResposta += 1 }
            let semente: Comment = "semente \(g.semente)"
            #expect(resultado.total == ligados.count, semente)
            #expect(resultado.evidencias.count == min(limite, ligados.count), semente)
            #expect(resultado.evidencias.map(\.referencia.id) == ligados.prefix(limite).map(\.referencia.id), semente)
            #expect(!resultado.evidencias.contains { $0.referencia.id == hipotese.id.uuidString }, semente)
        }
        #expect(comResposta > 30)
    }

    @Test func oSinalVemDoQueOItemJaTemEOAutorDeForaNuncaEhEvidencia() {
        var retrato = RetratoDaMemoria(agora: Date(timeIntervalSince1970: 1_800_000_000), fuso: .gmt)
        let repo = Repositorio("thiago/agente")!
        retrato.topicos = [TopicoDoAcervo(documento: .projeto(repo), secao: "Falhou", texto: "cache do build quebrou")]
        retrato.pendencias = [Pendencia(
            tipo: .euDevo, titulo: "limpar o cache do build", desde: retrato.agora, situacao: .feita,
            procedencia: Procedencia(origem: .voce, registrado: retrato.agora, confianca: .alta)
        )]
        let deFora = Evento(
            id: "e", assunto: "a", repositorio: repo, tipo: .issue, titulo: "cache do build", detalhe: "cache do build", url: "",
            autorConfiavel: false
        )
        retrato.registros = [Registro(id: UUID(), quando: retrato.agora, evento: deFora, situacao: .falhou, detalhe: "cache do build", pullRequest: nil)]
        let resultado = Evidencias.procurar("o cache deixa o build lento", projeto: repo, fora: nil, em: retrato, limite: 10)
        #expect(resultado.evidencias.map(\.sinal) == ["seção Falhou", "Pendência feita"])
        #expect(resultado.evidencias.map(\.mesmoProjeto) == [true, false])
    }
}
