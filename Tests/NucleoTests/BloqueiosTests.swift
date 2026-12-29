import Foundation
import Testing
@testable import Dominio

struct BloqueiosTests {
    private func termos(_ texto: String) -> Set<String> { Set(Termos.de(texto, maximo: .max)) }

    private struct Objetivo {
        let texto: String
        let deOnde: ExameDoObjetivo.DeOnde
        let repositorios: Set<Repositorio>
        let projeto: Repositorio?
    }

    private func objetivos(_ retrato: RetratoDaMemoria, filtro: String?, projeto: Repositorio?) -> [Objetivo] {
        var objetivos: [Objetivo] = []
        for t in retrato.topicos where t.secao == "Objetivos" && (projeto == nil || t.projeto == projeto) {
            objetivos.append(Objetivo(
                texto: t.texto, deOnde: t.projeto.map(ExameDoObjetivo.DeOnde.projeto) ?? .memoria,
                repositorios: Set(t.projeto.map { [$0] } ?? []), projeto: t.projeto
            ))
        }
        for plano in retrato.planos where plano.situacao == .ativo || plano.situacao == .pausado {
            let repositorios = Set(plano.etapas.map(\.repositorio))
            if let projeto, !repositorios.contains(projeto) { continue }
            objetivos.append(Objetivo(
                texto: plano.objetivo, deOnde: .plano(plano.id), repositorios: repositorios,
                projeto: repositorios.count == 1 ? repositorios.first : nil
            ))
        }
        if let filtro {
            let consulta = termos(filtro)
            objetivos = objetivos.filter {
                !consulta.isEmpty && consulta.intersection(termos($0.texto)).count >= min(consulta.count, 2)
            }
        }
        return objetivos
    }

    private func parado(_ objetivo: Objetivo, _ retrato: RetratoDaMemoria) -> Bool {
        let revisao = Acompanhamento.acompanhar(
            [Dominio.Objetivo(texto: objetivo.texto, projeto: objetivo.projeto?.description)], pendencias: retrato.pendencias,
            episodios: retrato.episodios, registros: retrato.registros, agora: retrato.agora
        )[0].parado
        guard case .plano(let id) = objetivo.deOnde else { return revisao }
        let limite = retrato.agora.addingTimeInterval(-14 * 86_400)
        let aprovouHaPouco = retrato.planos.first { $0.id == id }!.etapas
            .filter { $0.veredito == .aprovado || $0.estado == .aprovada }
            .contains { etapa in etapa.evidencias.map(\.verificadaEm).max().map { $0 >= limite && $0 <= retrato.agora } ?? false }
        return revisao && !aprovouHaPouco
    }

    /// Cada regra da tabela do design sobre cada Item ligado, como "categoria item".
    private func esperados(_ objetivo: Objetivo, _ retrato: RetratoDaMemoria) -> [String] {
        let doTexto = termos(objetivo.texto)
        func ligado(_ texto: String, _ repositorio: Repositorio?) -> Bool {
            doTexto.intersection(termos(texto)).count >= 2 || repositorio.map { objetivo.repositorios.contains($0) } == true
        }
        func ha(dias: Int) -> Date { retrato.agora.addingTimeInterval(-TimeInterval(dias * 86_400)) }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = retrato.fuso
        var saida: [String] = []
        func gerar(_ categoria: CategoriaDoBloqueio, _ id: String) { saida.append("\(categoria.rawValue) \(id)") }

        for plano in retrato.planos where plano.situacao == .ativo || plano.situacao == .pausado {
            let doObjetivo = objetivo.deOnde == .plano(plano.id)
            let repositorios = Set(plano.etapas.map(\.repositorio))
            if plano.situacao == .pausado,
               doObjetivo || ligado(plano.objetivo, repositorios.count == 1 ? repositorios.first : nil) {
                gerar(.voce, plano.id.uuidString)
            }
            for etapa in plano.etapas where etapa.veredito != .aprovado && etapa.estado != .aprovada {
                guard doObjetivo || ligado("\(etapa.resultadoEsperado) \(etapa.motivo ?? "")", etapa.repositorio) else { continue }
                let id = etapa.id.uuidString
                if etapa.criterios.contains(.decisaoHumana),
                   !plano.aprovacoes.contains(where: { $0.etapaId == etapa.id && $0.versaoDoPlano == plano.versao }) {
                    gerar(.voce, id)
                }
                if etapa.tentativas >= etapa.orcamentoDeTentativas { gerar(.voce, id) }
                if etapa.estado == .bloqueada { gerar(.agente, id) }
                if etapa.estado == .aguardandoVerificacao && etapa.veredito == .pendente { gerar(.fonteExterna, id) }
            }
        }
        for p in retrato.pendencias where p.situacao == .aberta && ligado("\(p.titulo) \(p.detalhe)", p.referencia.projeto) {
            if (p.tipo == .euDevo || p.tipo == .prazo), let prazo = p.prazo, prazo < calendario.startOfDay(for: retrato.agora) {
                gerar(.voce, p.id.uuidString)
            }
            if p.tipo == .revisao { gerar(.voce, p.id.uuidString) }
            if p.tipo == .meDevem { gerar(.outraPessoa, p.id.uuidString) }
        }
        for pr in retrato.prsDoAgente where pr.situacao == .aberto {
            let registros = retrato.registros.filter { $0.evento.repositorio == pr.repositorio && $0.pullRequest?.numero == pr.numero }
            let texto = registros.map { $0.evento.autorConfiavel ? "\($0.evento.titulo) \($0.detalhe.prefix(400))" : "" }
                .joined(separator: " ")
            guard ligado(texto, pr.repositorio) else { continue }
            if (registros.map(\.quando).min() ?? pr.atualizadoEm) < ha(dias: 3) { gerar(.voce, pr.referencia.id) }
        }
        let doProjeto = objetivo.deOnde != .memoria
        if let agente = retrato.agente {
            for e in agente.fila where ligado(e.autorConfiavel ? "\(e.titulo) \(e.detalhe.prefix(400))" : "", e.repositorio) {
                gerar(.agente, e.id)
            }
            if doProjeto, agente.pausa != nil { gerar(.voce, "agente") }
            if doProjeto, let adiado = agente.adiadoAte, adiado > retrato.agora { gerar(.cota, "agente") }
        }
        for r in retrato.registros
        where r.situacao == .falhou && r.quando >= ha(dias: 14)
            && ligado(r.evento.autorConfiavel ? "\(r.evento.titulo) \(r.detalhe.prefix(400))" : "", r.evento.repositorio) {
            gerar(.agente, r.id.uuidString)
        }
        for a in retrato.acompanhamentos where ligado(a.titulo, a.projeto) {
            switch a.estado {
            case .esperaDaFonte, .erroPassageiro, .parado: gerar(.fonteExterna, a.id.uuidString)
            default: break
            }
        }
        for t in retrato.topicos where t.secao == "Precisou de você" && ligado(t.texto, t.projeto) {
            if let registrado = t.procedencia?.registrado, registrado >= ha(dias: 30) { gerar(.voce, t.referencia.id) }
        }
        for h in retrato.hipoteses where h.situacao == .aberta && ligado("\(h.texto) \(h.comoConfirmar)", h.referencia.projeto) {
            gerar(.duvida, h.id.uuidString)
        }
        return saida.sorted()
    }

    /// Property 16: os Bloqueios seguem as regras, e o parado é o da Revisão da semana.
    @Test func propriedade16OsBloqueiosSeguemAsRegrasEOParadoEhODaRevisaoDaSemana() {
        var categoriasVistas: Set<CategoriaDoBloqueio> = []
        verificarPropriedade("Property 16: os Bloqueios seguem as regras, e o parado é o da Revisão da semana") { g in
            categoriasVistas.formUnion(verificar(&g))
        }
        #expect(categoriasVistas == Set(CategoriaDoBloqueio.allCases))
    }

    /// Fica fora do closure pelo mesmo motivo do teste das Relações: o compilador aborta com um corpo deste tamanho dentro.
    private func verificar(_ g: inout Gerador) -> Set<CategoriaDoBloqueio> {
        var retrato = g.retratoDaMemoria()
        // Poucos Itens recentes, para haver Objetivo parado sem nenhum outro Bloqueio.
        if g.logico(chance: 0.2) {
            retrato.pendencias = []
            retrato.registros = []
            retrato.episodios = []
            retrato.hipoteses = []
            retrato.acompanhamentos = []
            retrato.agente = nil
        }
        let filtro: String? = g.logico(chance: 0.25) ? g.escolher(Gerador.vocabulario) : nil
        let projeto = g.logico(chance: 0.25) ? g.repositorioDoAcervo() : nil
        let semente: Comment = "semente \(g.semente)"

        let todos = objetivos(retrato, filtro: filtro, projeto: projeto)
        let exames = Bloqueios.examinar(objetivo: filtro, projeto: projeto, em: retrato)
        #expect(exames.count == min(10, todos.count), semente)
        let parados = todos.filter { parado($0, retrato) }.count
        #expect(exames.filter(\.parado).count == min(10, parados), semente)
        #expect(exames.map(\.parado) == exames.map(\.parado).sorted { $0 && !$1 }, semente)

        var vistas: Set<CategoriaDoBloqueio> = []
        for exame in exames {
            guard let objetivo = todos.first(where: { $0.texto == exame.texto && $0.deOnde == exame.deOnde }) else {
                Issue.record(semente)
                continue
            }
            #expect(exame.parado == parado(objetivo, retrato), semente)
            var achados = exame.bloqueios.map { bloqueio in
                "\(bloqueio.categoria.rawValue) \(bloqueio.origem?.id ?? "agente")"
            }.sorted()
            let regras = esperados(objetivo, retrato)
            if exame.parado && regras.isEmpty {
                #expect(achados == ["semAtividade agente"], semente)
                achados = []
            }
            #expect(achados == regras, semente)
            #expect(!exame.bloqueios.contains { $0.oQue.isEmpty }, semente)
            let ordem = exame.bloqueios.map { CategoriaDoBloqueio.allCases.firstIndex(of: $0.categoria)! }
            #expect(ordem == ordem.sorted(), semente)
            vistas.formUnion(exame.bloqueios.map(\.categoria))
        }
        return vistas
    }
}
