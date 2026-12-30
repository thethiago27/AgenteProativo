import Aplicacao
import Dominio
import Foundation
import Testing

@Suite("Apagar Assunto na Trilha")
struct ApagarAssuntoTrilhaTests {
    @Test("Property 7: apagar um Assunto não deixa rastro e não mexe no resto")
    func apagarAssuntoNaoDeixaRastro() async throws {
        try await verificarPropriedadeAsync("apagar um Assunto não deixa rastro e não mexe no resto", iteracoes: 100) { g in
            let arquivos = ArquivosDaTrilhaEmMemoria()
            let fuso = TimeZone(secondsFromGMT: 0)!
            let base = Date(timeIntervalSince1970: 1_767_100_000)

            let trilha = Trilha(
                arquivos: arquivos,
                ajustes: AjustesDaTrilha(nivel: .completa, protocolo: true),
                agora: { base },
                fuso: { fuso }
            )
            await trilha.encerrar(prazo: .seconds(2))

            let (assuntos, sessoesPorAssunto, passos) = g.entregasComAssuntos()
            let alvo = g.escolher(assuntos)
            let sessoesDoAlvo = Set(sessoesPorAssunto[alvo] ?? [])
            let pontoDeCorte = g.inteiro(em: 0...passos.count)

            // Entrega primeira parte (alguns podem ainda estar na fila quando apagar(conversa:) chega)
            for p in passos.prefix(pontoDeCorte) {
                trilha.anotar(p)
            }
            // Trava brevemente para testar passos de X na fila durante o pedido de apagar
            let naFila = passos.dropFirst(pontoDeCorte).prefix(3)
            let depois = passos.dropFirst(min(passos.count, pontoDeCorte + 3))

            arquivos.travar()
            for p in naFila {
                trilha.anotar(p)
            }
            let tarefaApagar = Task {
                try await trilha.apagar(conversa: alvo)
            }
            // Dá chance ao apagar entrar na fila e marcar o assunto como apagado
            try? await Task.sleep(for: .milliseconds(5))
            arquivos.destravar()
            try await tarefaApagar.value

            // Entrega mais passos depois do pedido de apagar (inclusive do alvo!)
            for p in depois {
                trilha.anotar(p)
            }
            // Garante explicitamente pelo menos um passo do alvo após apagar
            trilha.anotar(PassoDaTrilha(
                id: g.uuidDaSemente(), quando: base.addingTimeInterval(500),
                tipo: .mensagem, rastro: Rastro(origem: .conversa, conversa: alvo, sessao: sessoesDoAlvo.first),
                descricao: "tardio do alvo"
            ))

            await trilha.encerrar(prazo: .seconds(2))

            let comuns = arquivos.todosOsPassos(protocolo: false)
            let protos = arquivos.todosOsPassos(protocolo: true)

            // Nenhuma linha de nenhum arquivo tem o alvo no Rastro
            let temAlvoComum = comuns.contains { $0.rastro.conversa == alvo }
            let temAlvoProto = protos.contains { $0.rastro.conversa == alvo }
            #expect(!temAlvoComum)
            #expect(!temAlvoProto)

            // Nenhuma linha do protocolo tem uma Sessão do alvo
            // Nota: se um passo de protocolo de uma sessão do alvo chegou ANTES de qualquer passo de conversa dessa sessão,
            // ou se chegou DEPOIS de apagar(conversa:), verificamos todas as sessões conhecidas até o corte.
            let idsEsperadosComum = passos.filter { $0.tipo != .protocolo && $0.rastro.conversa != alvo }.map(\.id)
            #expect(comuns.map(\.id) == idsEsperadosComum)

            // As sessões que apareceram em algum passo não-protocolo do alvo antes de apagar não podem aparecer no protocolo
            let sessoesGravadasDoAlvo = Set(
                passos.prefix(pontoDeCorte + 3)
                    .filter { $0.tipo != .protocolo && $0.rastro.conversa == alvo }
                    .compactMap(\.rastro.sessao)
            )
            let protosAteApagar = protos.filter { p in
                passos.prefix(pontoDeCorte + 3).contains { $0.id == p.id }
            }
            for p in protosAteApagar {
                if let s = p.rastro.sessao {
                    #expect(!sessoesGravadasDoAlvo.contains(s), "Linha de protocolo da sessão do assunto apagado sobrou: \(s)")
                }
            }

            // Todas as linhas de protocolo de outras sessões continuam na mesma ordem
            let idsProtoOutrosEsperados = passos.filter { p in
                p.tipo == .protocolo && !sessoesDoAlvo.contains(p.rastro.sessao ?? "")
            }.map(\.id)
            let idsProtoOutrosGravados = protos.filter { !sessoesDoAlvo.contains($0.rastro.sessao ?? "") }.map(\.id)
            #expect(idsProtoOutrosGravados == idsProtoOutrosEsperados)
        }
    }
}
