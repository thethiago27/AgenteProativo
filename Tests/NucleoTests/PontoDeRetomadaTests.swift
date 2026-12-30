import Foundation
import Testing
@testable import Dominio

struct PontoDeRetomadaTests {
    private func termos(_ texto: String) -> Set<String> { Set(Termos.de(texto, maximo: .max)) }

    private struct Filtros {
        let projeto: Repositorio?
        let consulta: Set<String>?

        func cabe(_ repositorio: Repositorio?, _ texto: String) -> Bool {
            if let projeto, repositorio != projeto { return false }
            guard let consulta else { return true }
            return !consulta.isEmpty && consulta.intersection(Termos.de(texto, maximo: .max)).count >= min(consulta.count, 2)
        }
    }

    /// Property 15: o Ponto de retomada fica no período e começa pelo mais novo.
    @Test func propriedade15OPontoDeRetomadaFicaNoPeriodoEComecaPeloMaisNovo() {
        var cheias = 0
        var passos: Set<String> = []
        verificarPropriedade("Property 15: o Ponto de retomada fica no período e começa pelo mais novo") { g in
            let retrato = g.retratoDaMemoria()
            let trechos = g.trechos()
            let descricao: String? = g.logico(chance: 0.35) ? g.escolher(Gerador.vocabulario) : nil
            let projeto = g.logico(chance: 0.25) ? g.repositorioDoAcervo() : nil
            let dias = g.inteiro(em: 1...30)
            let filtros = Filtros(projeto: projeto, consulta: descricao.map(termos))
            let inicio = retrato.agora.addingTimeInterval(-TimeInterval(dias * 86_400))

            var cabem: [(id: String, data: Date)] = []
            func juntar(_ referencia: ReferenciaDeItem, _ data: Date?, _ texto: String) {
                guard let data, data >= inicio, data <= retrato.agora, filtros.cabe(referencia.projeto, texto) else { return }
                cabem.append((referencia.id, data))
            }
            for e in retrato.episodios { juntar(e.referencia, e.quando, ([e.titulo, e.resumo] + e.decisoes).joined(separator: " ")) }
            for r in retrato.registros {
                juntar(r.referencia, r.quando, r.evento.autorConfiavel ? "\(r.evento.titulo) \(r.detalhe.prefix(400))" : "")
            }
            for p in retrato.pendencias { juntar(p.referencia, p.concluida ?? p.desde, "\(p.titulo) \(p.detalhe)") }
            for plano in retrato.planos {
                for e in plano.etapas {
                    juntar(plano.referencia(da: e), e.evidencias.map(\.verificadaEm).max(), "\(e.resultadoEsperado) \(e.motivo ?? "")")
                }
            }
            for h in retrato.hipoteses { juntar(h.referencia, h.concluida ?? h.criada, "\(h.texto) \(h.comoConfirmar)") }
            for t in retrato.topicos where t.projeto != nil {
                juntar(t.referencia, t.procedencia.map { $0.mudado ?? $0.registrado }, t.texto)
            }
            for a in trechos { juntar(a.trecho.referencia, a.trecho.data, "\(a.trecho.titulo) \(a.trecho.texto)") }
            cabem.sort { $0.data != $1.data ? $0.data > $1.data : $0.id < $1.id }

            let ponto = Retomadas.montar(descricao: descricao, projeto: projeto, dias: dias, trechos: trechos, em: retrato)
            let semente: Comment = "semente \(g.semente)"
            #expect(ponto.periodo == DateInterval(start: inicio, end: retrato.agora), semente)
            #expect(ponto.linhaDoTempo.map(\.referencia.id) == cabem.prefix(15).map(\.id), semente)
            #expect(ponto.linhaDoTempo.map(\.data) == cabem.prefix(15).map(\.data), semente)
            #expect(ponto.linhaDoTempo.allSatisfy { !$0.linha.contains("\n") && $0.linha.count <= 200 }, semente)
            if cabem.count > 15 { cheias += 1 }

            // O que está em aberto não olha o período.
            var abertos: Set<String> = []
            if let agente = retrato.agente {
                for evento in (agente.emAndamento.map { [$0] } ?? []) + agente.fila
                where filtros.cabe(evento.repositorio, evento.autorConfiavel ? "\(evento.titulo) \(evento.detalhe.prefix(400))" : "") {
                    abertos.insert(evento.id)
                }
            }
            let pendencias = retrato.pendencias.filter { $0.situacao == .aberta && filtros.cabe($0.referencia.projeto, "\($0.titulo) \($0.detalhe)") }
            abertos.formUnion(pendencias.map { $0.id.uuidString })
            let planos = retrato.planos.filter { $0.situacao == .ativo || $0.situacao == .pausado }
                .sorted { $0.criadoEm != $1.criadoEm ? $0.criadoEm < $1.criadoEm : $0.id.uuidString < $1.id.uuidString }
            let etapas = planos.flatMap(\.etapas).filter {
                $0.veredito != .aprovado && $0.estado != .aprovada && filtros.cabe($0.repositorio, "\($0.resultadoEsperado) \($0.motivo ?? "")")
            }
            abertos.formUnion(etapas.map { $0.id.uuidString })
            for h in retrato.hipoteses
            where h.situacao == .aberta && filtros.cabe(h.referencia.projeto, "\(h.texto) \(h.comoConfirmar)") {
                abertos.insert(h.id.uuidString)
            }
            #expect(Set(ponto.emAberto.map(\.id)) == abertos, semente)

            // O próximo passo: a Etapa mais antiga que tem um, senão o prazo mais próximo.
            let daEtapa = etapas.compactMap { $0.proximoEvento }.first { !$0.isEmpty }
            let comPrazo = pendencias.filter { $0.prazo != nil }
                .sorted { $0.prazo! != $1.prazo! ? $0.prazo! < $1.prazo! : $0.id.uuidString < $1.id.uuidString }.first
            if let daEtapa {
                passos.insert("etapa")
                #expect(ponto.proximoPasso == daEtapa.split(whereSeparator: \.isWhitespace).joined(separator: " "), semente)
            } else if let comPrazo {
                passos.insert("pendência")
                #expect(ponto.proximoPasso?.hasSuffix("prazo \(retrato.dia(comPrazo.prazo!))") == true, semente)
                #expect(ponto.proximoPasso?.hasPrefix(comPrazo.titulo.split(separator: " ").first.map(String.init) ?? "") == true, semente)
            } else {
                passos.insert("nenhum")
                #expect(ponto.proximoPasso == nil, semente)
            }
        }
        #expect(cheias > 10)
        #expect(passos == ["etapa", "pendência", "nenhum"])
    }
}
