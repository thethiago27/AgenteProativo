import Aplicacao
import Dominio
import Foundation
import Testing

@Suite("Nível da Trilha")
struct NivelDaTrilhaTests {
    @Test("Property 1: o Nível manda no que é gravado")
    func nivelMandaNoQueEGravado() async {
        await verificarPropriedadeAsync("o Nível manda no que é gravado", iteracoes: 100) { g in
            let arquivos = ArquivosDaTrilhaEmMemoria()
            let fuso = TimeZone(secondsFromGMT: 0)!
            var nivelAtual = g.escolher(NivelDaTrilha.allCases)
            var protocoloAtual = g.logico()
            let trilha = Trilha(
                arquivos: arquivos,
                ajustes: AjustesDaTrilha(nivel: nivelAtual, protocolo: protocoloAtual),
                agora: { Date(timeIntervalSince1970: 1_767_100_000) },
                fuso: { fuso }
            )

            struct Esperado {
                let id: UUID
                let nivel: NivelDaTrilha
                let limpo: PassoDaTrilha
            }
            var esperadosComum: [Esperado] = []
            var esperadosProto: [Esperado] = []

            for _ in 0..<g.inteiro(em: 5...25) {
                if g.logico(chance: 0.3) {
                    nivelAtual = g.escolher(NivelDaTrilha.allCases)
                    protocoloAtual = g.logico()
                    trilha.mudar(AjustesDaTrilha(nivel: nivelAtual, protocolo: protocoloAtual))
                }
                let tipo: TipoDePasso = g.logico(chance: 0.2) ? .protocolo : g.escolher(TipoDePasso.allCases)
                var passo = g.passoDaTrilha(tipo: tipo, maxTexto: 60)
                if passo.rastro == .app { passo.rastro = Rastro(origem: .tarefa, tarefa: "t-1") }
                trilha.anotar(passo)

                if nivelAtual == .desligada { continue }
                if tipo == .protocolo {
                    guard protocoloAtual && nivelAtual == .completa else { continue }
                    esperadosProto.append(Esperado(id: passo.id, nivel: nivelAtual, limpo: LimpezaDaTrilha.preparar(passo)))
                } else {
                    let base = nivelAtual == .completa ? passo : LimpezaDaTrilha.semConteudo(passo)
                    esperadosComum.append(Esperado(id: passo.id, nivel: nivelAtual, limpo: LimpezaDaTrilha.preparar(base)))
                }
            }

            await trilha.encerrar(prazo: .seconds(5))

            let gravadosComum = arquivos.todosOsPassos(protocolo: false).sorted { $0.ordem < $1.ordem }
            let gravadosProto = arquivos.todosOsPassos(protocolo: true).sorted { $0.ordem < $1.ordem }

            #expect(gravadosComum.count == esperadosComum.count)
            for (gravado, esp) in zip(gravadosComum, esperadosComum) {
                #expect(gravado.id == esp.id)
                #expect(gravado.descricao == esp.limpo.descricao)
                #expect(gravado.campos == esp.limpo.campos)
                if esp.nivel == .resumo {
                    #expect(gravado.conteudo.isEmpty)
                } else {
                    #expect(gravado.conteudo == esp.limpo.conteudo)
                }
            }

            #expect(gravadosProto.count == esperadosProto.count)
            for (gravado, esp) in zip(gravadosProto, esperadosProto) {
                #expect(gravado.id == esp.id)
                #expect(gravado.tipo == .protocolo)
                #expect(gravado.conteudo == esp.limpo.conteudo)
            }
        }
    }
}
