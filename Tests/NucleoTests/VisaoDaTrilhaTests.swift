import Dominio
import Foundation
import Testing

@Suite("Visão da Trilha, TextoDoPasso e PedidoDoComando")
struct VisaoDaTrilhaTests {
    @Test("TextoDoPasso formata linha, detalhe e duração")
    func textoDoPasso() {
        let fuso = TimeZone(secondsFromGMT: -3 * 3600)!
        let passo = PassoDaTrilha(
            quando: Date(timeIntervalSince1970: 1_767_114_202.118), // 2025-12-30T17:03:22.118Z -> 14:03:22.118 -03:00
            tipo: .ferramentaFim,
            rastro: Rastro(origem: .tarefa, tarefa: "dono/repo#1"),
            descricao: "Bash: npm test, concluída",
            campos: ["nome": "Bash", "situacao": "concluida"],
            duracao: 12.31,
            falhou: false,
            conteudo: ["saida": "linha 1\nlinha 2"],
            cortados: ["saida": 42]
        )

        let linha = TextoDoPasso.linha(passo, fuso: fuso)
        #expect(linha.contains("14:03:22.118"))
        #expect(linha.contains("tarefa"))
        #expect(linha.contains("ferramenta.fim"))
        #expect(linha.contains("Bash: npm test, concluída"))
        #expect(linha.contains("12,3 s"))

        let detalhe = TextoDoPasso.detalhe(passo)
        #expect(detalhe.contains("  nome: Bash"))
        #expect(detalhe.contains("  situacao: concluida"))
        #expect(detalhe.contains("  [saida] (+42 cortados)"))
        #expect(detalhe.contains("    linha 1"))
        #expect(detalhe.contains("    linha 2"))

        #expect(TextoDoPasso.duracao(0.25) == "250 ms")
        #expect(TextoDoPasso.duracao(12.34) == "12,3 s")
        #expect(TextoDoPasso.duracao(125) == "2m 5s")
    }

    @Test("VisaoDaTrilha abre no Fio Tudo, recebe ao vivo só no dia mostrado e distingue telas vazias")
    func visaoDaTrilha() {
        var visao = VisaoDaTrilha(dia: "2026-12-30")
        #expect(visao.filtro.fio == nil)
        #expect(visao.vazia == .diaSemPassos)

        let p1 = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "abriu")
        visao.receber(p1, hoje: "2026-12-29") // outro dia -> ignorado
        #expect(visao.todos.isEmpty)

        visao.receber(p1, hoje: "2026-12-30") // mesmo dia -> entra
        #expect(visao.todos.count == 1)
        #expect(visao.vazia == nil)

        visao.filtro.soFalhas = true
        #expect(visao.mostrados.isEmpty)
        #expect(visao.vazia == .filtrosEsconderam)

        visao.carregar([], dia: "2026-12-29")
        #expect(visao.dia == "2026-12-29")
        #expect(visao.vazia == .diaSemPassos)
    }

    @Test("PedidoDoComando lê comandos, opções e rejeita identificador curto e opção inválida")
    func pedidoDoComando() {
        // seguir com todas as opções
        let r1 = PedidoDoComando.ler(["seguir", "--origem", "tarefa", "--tipo", "ferramenta.", "--falhas", "--completa", "--protocolo"])
        if case .success(.seguir(let filtro, let completa, let protocolo)) = r1 {
            #expect(filtro.origens == [.tarefa])
            #expect(filtro.tipo == "ferramenta.")
            #expect(filtro.soFalhas == true)
            #expect(completa == true)
            #expect(protocolo == true)
        } else {
            Issue.record("Esperava .seguir, veio \(r1)")
        }

        // ver válido
        #expect(PedidoDoComando.ler(["ver", "12345678", "--protocolo"]) == .success(.ver("12345678", protocolo: true)))
        #expect(PedidoDoComando.ler(["ver", "12345678"]) == .success(.ver("12345678", protocolo: false)))

        // ver com 7 caracteres -> identificadorCurto
        #expect(PedidoDoComando.ler(["ver", "1234567"]) == .failure(.identificadorCurto))

        // dias
        #expect(PedidoDoComando.ler(["dias"]) == .success(.dias))

        // inválidos -> uso
        if case .failure(.uso) = PedidoDoComando.ler([]) {} else { Issue.record("Esperava .uso") }
        if case .failure(.uso) = PedidoDoComando.ler(["desconhecido"]) {} else { Issue.record("Esperava .uso") }
        if case .failure(.uso) = PedidoDoComando.ler(["seguir", "--invalida"]) {} else { Issue.record("Esperava .uso") }
        if case .failure(.uso) = PedidoDoComando.ler(["seguir", "--origem", "naoexiste"]) {} else { Issue.record("Esperava .uso") }
        if case .failure(.uso) = PedidoDoComando.ler(["dias", "--extra"]) {} else { Issue.record("Esperava .uso") }
    }
}
