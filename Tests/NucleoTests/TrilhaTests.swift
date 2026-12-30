import Aplicacao
import Dominio
import Foundation
import Testing

@Suite("Exemplos da Trilha")
struct TrilhaTests {
    @Test("anotar volta na hora mesmo com o arquivo travado")
    func anotarVoltaComArquivoTravado() async {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let trilha = Trilha(arquivos: arquivos, ajustes: AjustesDaTrilha(nivel: .resumo))
        await trilha.encerrar(prazo: .seconds(2))

        arquivos.travar()
        let inicio = ContinuousClock.now
        for i in 0..<20 {
            trilha.anotar(.abriu, "passo \(i)")
        }
        let decorrido = ContinuousClock.now - inicio
        #expect(decorrido < .milliseconds(500))

        arquivos.destravar()
        await trilha.encerrar(prazo: .seconds(2))
        #expect(arquivos.todosOsPassos(protocolo: false).count == 20)
    }

    @Test("Falha do arquivo vira situacao.falha e o Passo seguinte é gravado")
    func falhaDeDiscoESeguimento() async {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let trilha = Trilha(arquivos: arquivos, ajustes: AjustesDaTrilha(nivel: .resumo))
        await trilha.encerrar(prazo: .seconds(2))

        arquivos.falharNaProxima("disco cheio")
        trilha.anotar(.abriu, "primeiro falha")
        trilha.anotar(.abriu, "segundo grava")
        await trilha.encerrar(prazo: .seconds(2))

        #expect(trilha.situacao.falha == "disco cheio")
        let gravados = arquivos.todosOsPassos(protocolo: false)
        #expect(gravados.count == 1)
        #expect(gravados[0].descricao == "segundo grava")
    }

    @Test("Limite pequeno deixa o resto do dia sem Conteúdo com um único trilha.cheia")
    func diaCheioSemConteudo() async {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let hoje = Date(timeIntervalSince1970: 1_767_100_000)
        let trilha = Trilha(
            arquivos: arquivos,
            ajustes: AjustesDaTrilha(nivel: .completa, maximoEmBytes: 300),
            agora: { hoje },
            fuso: { TimeZone(secondsFromGMT: 0)! }
        )
        await trilha.encerrar(prazo: .seconds(2))

        trilha.anotar(PassoDaTrilha(
            quando: hoje, tipo: .texto, rastro: .app, descricao: "grande",
            conteudo: ["texto": String(repeating: "a", count: 500)]
        ))
        await trilha.encerrar(prazo: .seconds(2))

        // Depois de encher, querConteudo fica falso e próximos passos vão sem conteúdo
        #expect(trilha.querConteudo == false)
        trilha.anotar(PassoDaTrilha(
            quando: hoje.addingTimeInterval(1), tipo: .texto, rastro: .app, descricao: "depois 1",
            conteudo: ["texto": "não deve aparecer"]
        ))
        trilha.anotar(PassoDaTrilha(
            quando: hoje.addingTimeInterval(2), tipo: .texto, rastro: .app, descricao: "depois 2",
            conteudo: ["texto": "também não"]
        ))
        await trilha.encerrar(prazo: .seconds(2))

        let gravados = arquivos.todosOsPassos(protocolo: false)
        let cheias = gravados.filter { $0.tipo == .cheia }
        #expect(cheias.count == 1)
        let depois1 = gravados.first { $0.descricao == "depois 1" }
        let depois2 = gravados.first { $0.descricao == "depois 2" }
        #expect(depois1?.conteudo.isEmpty == true)
        #expect(depois2?.conteudo.isEmpty == true)
    }

    @Test("apagarTudo descarta Passos na fila e grava trilha.apagada como primeira linha")
    func apagarTudoComPassosNaFila() async throws {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let hoje = Date(timeIntervalSince1970: 1_767_100_000)
        let trilha = Trilha(
            arquivos: arquivos,
            ajustes: AjustesDaTrilha(nivel: .completa),
            agora: { hoje },
            fuso: { TimeZone(secondsFromGMT: 0)! }
        )
        await trilha.encerrar(prazo: .seconds(2))

        trilha.anotar(PassoDaTrilha(quando: hoje, tipo: .abriu, rastro: .app, descricao: "antigo"))
        await trilha.encerrar(prazo: .seconds(2))

        arquivos.travar()
        trilha.anotar(PassoDaTrilha(quando: hoje.addingTimeInterval(1), tipo: .abriu, rastro: .app, descricao: "na fila"))
        let tarefaApagar = Task { try await trilha.apagarTudo() }
        try? await Task.sleep(for: .milliseconds(5))
        arquivos.destravar()
        try await tarefaApagar.value

        trilha.anotar(PassoDaTrilha(quando: hoje.addingTimeInterval(2), tipo: .abriu, rastro: .app, descricao: "novo"))
        await trilha.encerrar(prazo: .seconds(2))

        let gravados = arquivos.todosOsPassos(protocolo: false)
        #expect(gravados.count == 2)
        #expect(gravados[0].tipo == .apagada)
        #expect(gravados[1].descricao == "novo")
    }

    @Test("Rastro vazio é completado pelo ContextoDaTrilha e, fora dele, Origem app")
    func rastroCompletadoPeloContexto() async {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let trilha = Trilha(arquivos: arquivos, ajustes: AjustesDaTrilha(nivel: .resumo))
        let rastroTarefa = Rastro(origem: .tarefa, tarefa: "dono/repo#99")

        ContextoDaTrilha.$rastro.withValue(rastroTarefa) {
            trilha.anotar(PassoDaTrilha(tipo: .decisao, rastro: .app, descricao: "dentro"))
        }
        trilha.anotar(PassoDaTrilha(tipo: .decisao, rastro: .app, descricao: "fora"))
        await trilha.encerrar(prazo: .seconds(2))

        let gravados = arquivos.todosOsPassos(protocolo: false)
        #expect(gravados.count == 2)
        #expect(gravados[0].rastro == rastroTarefa)
        #expect(gravados[1].rastro == .app)
    }

    @Test("encerrar respeita o prazo quando o arquivo está travado")
    func encerrarRespeitaPrazo() async {
        let arquivos = ArquivosDaTrilhaEmMemoria()
        let trilha = Trilha(arquivos: arquivos, ajustes: AjustesDaTrilha(nivel: .resumo))
        await trilha.encerrar(prazo: .seconds(2))

        arquivos.travar()
        trilha.anotar(.abriu, "preso")
        let inicio = ContinuousClock.now
        await trilha.encerrar(prazo: .milliseconds(80))
        let decorrido = ContinuousClock.now - inicio
        #expect(decorrido >= .milliseconds(60))
        #expect(decorrido < .seconds(2))
        arquivos.destravar()
    }
}
