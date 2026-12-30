import Aplicacao
import Dominio
import Foundation
import Testing

@Suite("Ordem e perdas da Trilha")
struct OrdemDaTrilhaTests {
    @Test("Property 5: a ordem é a de chegada, e nada some sem ser contado")
    func ordemEPerdas() async {
        await verificarPropriedadeAsync("a ordem é a de chegada, e nada some sem ser contado", iteracoes: 100) { g in
            let arquivos = ArquivosDaTrilhaEmMemoria()
            let limite = g.inteiro(em: 2...8)
            let fuso = TimeZone(secondsFromGMT: 0)!
            let base = Date(timeIntervalSince1970: 1_767_100_000)

            let trilha = Trilha(
                arquivos: arquivos,
                ajustes: AjustesDaTrilha(nivel: .resumo),
                agora: { base },
                fuso: { fuso },
                limiteDaFila: limite
            )
            // Garante que limparAoAbrir já rodou antes de travar
            await trilha.encerrar(prazo: .seconds(2))

            var idsEntregues: [UUID] = []
            let blocos = g.inteiro(em: 2...4)
            for b in 0..<blocos {
                arquivos.travar()
                let qtdNoBloco = g.inteiro(em: (limite + 1)...(limite + 6))
                for k in 0..<qtdNoBloco {
                    let id = g.uuidDaSemente()
                    idsEntregues.append(id)
                    let p = PassoDaTrilha(
                        id: id,
                        quando: base.addingTimeInterval(Double(b * 100 + k)),
                        tipo: .abriu,
                        rastro: Rastro(origem: .tarefa, tarefa: "t-\(b)"),
                        descricao: "bloco \(b) item \(k)"
                    )
                    trilha.anotar(p)
                }
                arquivos.destravar()
                await trilha.encerrar(prazo: .seconds(2))
            }

            // Mais um passo garantido após o último bloco para fechar eventuais perdas pendentes
            let idFinal = g.uuidDaSemente()
            idsEntregues.append(idFinal)
            trilha.anotar(PassoDaTrilha(
                id: idFinal, quando: base.addingTimeInterval(999),
                tipo: .abriu, rastro: Rastro(origem: .tarefa, tarefa: "final"), descricao: "final"
            ))
            await trilha.encerrar(prazo: .seconds(2))

            let todos = arquivos.todosOsPassos(protocolo: false)
            let comuns = todos.filter { $0.tipo != .perdas }
            let perdas = todos.filter { $0.tipo == .perdas }

            // Ordem estritamente crescente para todos os gravados
            for i in 0..<max(0, todos.count - 1) {
                #expect(todos[i].ordem < todos[i + 1].ordem)
            }

            // Ordem dos gravados comuns é subsequência da ordem de entrega
            var indiceEntrega = 0
            var indicesGravados: [Int] = []
            for gravado in comuns {
                while indiceEntrega < idsEntregues.count && idsEntregues[indiceEntrega] != gravado.id {
                    indiceEntrega += 1
                }
                #expect(indiceEntrega < idsEntregues.count, "Passo gravado fora da ordem de entrega")
                indicesGravados.append(indiceEntrega)
                indiceEntrega += 1
            }

            // gravados + deixados de fora == entregues
            let totalPerdidos = trilha.situacao.perdidos
            #expect(comuns.count + totalPerdidos == idsEntregues.count)

            // Soma dos trilha.perdas == totalPerdidos (pois o último passo sempre entrou)
            let somaPerdas = perdas.compactMap { Int($0.campos["perdidos"] ?? "") }.reduce(0, +)
            #expect(somaPerdas == totalPerdidos)

            // Cada trilha.perdas vem logo antes do primeiro Passo gravado depois da lacuna, com o número exato de pulados
            var anteriorIndiceEntrega = -1
            var perdasPendentesLidas = 0
            for p in todos {
                if p.tipo == .perdas {
                    #expect(perdasPendentesLidas == 0, "Dois trilha.perdas seguidos sem passo entre eles")
                    perdasPendentesLidas = Int(p.campos["perdidos"] ?? "0") ?? 0
                } else {
                    let pos = idsEntregues.firstIndex(of: p.id)!
                    let pulados = pos - anteriorIndiceEntrega - 1
                    #expect(perdasPendentesLidas == pulados)
                    perdasPendentesLidas = 0
                    anteriorIndiceEntrega = pos
                }
            }
        }
    }
}
