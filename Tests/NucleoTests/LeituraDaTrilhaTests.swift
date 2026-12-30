import Dominio
import Foundation
import Testing

@Suite("Leitura da Trilha: filtro, Fios e páginas")
struct LeituraDaTrilhaTests {
    @Test("Property 13: filtro, Fios e páginas mostram o que devem")
    func filtroFiosEPaginas() {
        verificarPropriedade("filtro, Fios e páginas mostram o que devem", iteracoes: 100) { g in
            let qtd = g.inteiro(em: 0...60)
            let passos = (0..<qtd).map { i -> PassoDaTrilha in
                var p = g.passoDaTrilha(maxTexto: 40)
                p.ordem = i + 1
                return p
            }

            let fios = Fios.agrupar(passos)

            // Soma de quantos dos Fios é o total de Passos
            #expect(fios.reduce(0) { $0 + $1.quantos } == passos.count)

            // Cada Passo cai em exatamente um Fio, pela ordem Assunto > tarefa > Plano > Rotina > Origem
            let chavesDosFios = Set(fios.map(\.chave))
            #expect(chavesDosFios.count == fios.count)
            for p in passos {
                let esperada: ChaveDoFio
                if let c = p.rastro.conversa { esperada = .assunto(c) }
                else if let t = p.rastro.tarefa { esperada = .tarefa(t) }
                else if let pl = p.rastro.plano { esperada = .plano(pl) }
                else if let r = p.rastro.rotina { esperada = .rotina(r) }
                else { esperada = .origem(p.rastro.origem) }
                #expect(ChaveDoFio(p.rastro) == esperada)
                #expect(chavesDosFios.contains(esperada))
            }

            // Fios ordenados do mais recente para o mais antigo
            for i in 0..<max(0, fios.count - 1) {
                #expect(fios[i].ultimo >= fios[i + 1].ultimo)
            }

            // Gera um filtro arbitrário
            var filtro = FiltroDaTrilha()
            if g.logico(chance: 0.4) {
                filtro.categorias = Set((0..<g.inteiro(em: 1...3)).map { _ in g.escolher(CategoriaDoPasso.allCases) })
            }
            if g.logico(chance: 0.4) {
                filtro.origens = Set((0..<g.inteiro(em: 1...3)).map { _ in g.escolher(OrigemNaTrilha.allCases) })
            }
            filtro.soFalhas = g.logico(chance: 0.3)
            if g.logico(chance: 0.4) {
                filtro.busca = g.escolher(["CAFÉ", "acao", "emoji", "aspas", "nadaqueexiste123"])
            }
            if !fios.isEmpty, g.logico(chance: 0.35) {
                filtro.fio = g.escolher(fios).chave
            }
            if g.logico(chance: 0.3) {
                filtro.tipo = g.escolher(["modelo.", "ferramenta.", "decisao", "app."])
            }
            if !passos.isEmpty, g.logico(chance: 0.25) {
                let alvo = g.escolher(passos)
                let id = alvo.rastro.conversa?.uuidString
                    ?? alvo.rastro.tarefa
                    ?? alvo.rastro.sessao
                    ?? alvo.rastro.turno?.uuidString
                    ?? alvo.rastro.chamada
                if let id, id.count >= 8 {
                    filtro.identificador = String(id.prefix(8)).lowercased()
                }
            }

            // Verifica correção e completude do filtro contra verificação independente
            func modeloAceita(_ p: PassoDaTrilha) -> Bool {
                if !filtro.categorias.isEmpty && !filtro.categorias.contains(p.categoria) { return false }
                if !filtro.origens.isEmpty && !filtro.origens.contains(p.rastro.origem) { return false }
                if filtro.soFalhas && !p.falhou { return false }
                if let f = filtro.fio, ChaveDoFio(p.rastro) != f { return false }
                if let t = filtro.tipo, !t.isEmpty, !p.tipo.rawValue.hasPrefix(t) { return false }
                if let id = filtro.identificador, !id.isEmpty {
                    let ids = [
                        p.rastro.conversa?.uuidString, p.rastro.tarefa, p.rastro.plano?.uuidString,
                        p.rastro.rotina?.uuidString, p.rastro.sessao, p.rastro.turno?.uuidString, p.rastro.chamada,
                    ].compactMap { $0 }
                    if !ids.contains(where: { $0.lowercased().hasPrefix(id.lowercased()) }) { return false }
                }
                let q = filtro.busca.trimmingCharacters(in: .whitespacesAndNewlines)
                    .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                if !q.isEmpty {
                    let textos = [p.descricao] + Array(p.campos.keys) + Array(p.campos.values) + Array(p.conteudo.keys) + Array(p.conteudo.values)
                    if !textos.contains(where: { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(q) }) {
                        return false
                    }
                }
                return true
            }

            for p in passos {
                #expect(filtro.aceita(p) == modeloAceita(p))
            }

            // Ordem preservada
            let aceitos = passos.filter { filtro.aceita($0) }
            for i in 0..<max(0, aceitos.count - 1) {
                #expect(aceitos[i].ordem < aceitos[i + 1].ordem)
            }
        }
    }

    @Test("Property 13 (páginas): páginas de 500 sem buraco nem repetição e temMais")
    func paginasDe500() {
        verificarPropriedade("páginas de 500 sem buraco nem repetição", iteracoes: 50) { g in
            let total = g.inteiro(em: 0...1_350)
            let passos = (0..<total).map { i in
                PassoDaTrilha(ordem: i + 1, tipo: .abriu, rastro: .app, descricao: "p \(i)")
            }

            var paginas = 1
            var ultimoInicio = total
            while true {
                let (slice, temMais) = PaginaDaTrilha.mostrar(passos, paginas: paginas)
                let esperadoQtd = min(total, paginas * 500)
                #expect(slice.count == esperadoQtd)
                #expect(temMais == (total > paginas * 500))

                // Verifica que os elementos são exatamente o sufixo sem buraco nem repetição
                #expect(Array(slice) == Array(passos.suffix(esperadoQtd)))
                #expect(slice.startIndex <= ultimoInicio)
                ultimoInicio = slice.startIndex

                if !temMais { break }
                paginas += 1
            }
        }
    }
}
