import Foundation
import Testing
@testable import Dominio

@Test func fonteReleaseComparaApenasRepoETag() {
    let repo = Repositorio("swiftlang/swift")!
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(conta: "octocat", alvo: .release(repo), criterio: .release)

    func leitura(_ tag: String) -> Acompanhamento.Leitura {
        .init(conta: "octocat", facetas: [.principal: .completa], campos: .release(.init(repo: repo, tag: tag)))
    }

    // Referência inicial com v1.0.0.
    #expect(monitor.aplicar(leitura: leitura("v1.0.0"), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // Mesma tag -> silêncio (downloads/notas não fazem parte dos fatos).
    #expect(monitor.aplicar(leitura: leitura("v1.0.0"), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60)).entrega == nil)
    // Nova tag -> 1 entrega.
    #expect(monitor.aplicar(leitura: leitura("v1.1.0"), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120)).entrega != nil)
    // Voltar para v1.0.0 já vista na geração -> novidade não reabre.
    #expect(monitor.aplicar(leitura: leitura("v1.0.0"), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(180)).entrega == nil)
}

@Test func fonteRSSIgnoraOrdemENaoRepeteItem() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(conta: "publico", alvo: .rss(url: "https://exemplo.org/rss"), criterio: .rss)
    func leitura(_ itens: [String]) -> Acompanhamento.Leitura {
        .init(conta: "publico", facetas: [.principal: .completa], campos: .rss(.init(itens: itens)))
    }
    #expect(monitor.aplicar(leitura: leitura(["a", "b"]), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // Reordenação não dispara.
    #expect(monitor.aplicar(leitura: leitura(["b", "a"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60)).entrega == nil)
    // Item novo dispara 1 entrega.
    #expect(monitor.aplicar(leitura: leitura(["c", "a", "b"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120)).entrega != nil)
    // Reaparecer depois de sumir não reabre na mesma geração.
    #expect(monitor.aplicar(leitura: leitura(["a"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(180)).entrega == nil)
    #expect(monitor.aplicar(leitura: leitura(["a", "b", "c"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(240)).entrega == nil)
}

@Test func fontePaginaDiferencaDeLinhasRepetidasEABAComTrechoAusente() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(
        conta: "publico", alvo: .pagina(url: "https://docs.exemplo.org", titulo: "Instalação"),
        criterio: .pagina(titulo: "Instalação")
    )
    func leitura(_ linhas: [String], completa: Bool = true) -> Acompanhamento.Leitura {
        .init(
            conta: "publico",
            facetas: [.principal: completa ? .completa : .incompleta(motivo: "trecho ausente")],
            campos: .pagina(.init(url: "https://docs.exemplo.org", titulo: "Instalação", hashesDasLinhas: linhas))
        )
    }

    // Referência A: ["a", "b", "a"]
    #expect(monitor.aplicar(leitura: leitura(["a", "b", "a"]), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // Trecho ausente -> leitura incompleta preserva referência.
    let refAntes = monitor.referencia
    let incompleta = monitor.aplicar(leitura: leitura([], completa: false), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(30))
    #expect(incompleta.entrega == nil)
    #expect(monitor.referencia == refAntes)

    // Mudança para B: ["a", "a", "b"] (1 linha entrou, 1 saiu) -> ocorrência 1.
    let rB = monitor.aplicar(leitura: leitura(["a", "a", "b"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60))
    #expect(rB.entrega != nil)
    #expect(rB.comparacao?.abriu.first?.ocorrencia == 1)
    #expect(rB.entrega?.textoEmCodigo.contains("Linhas incluídas: 1. Removidas: 1.") == true)

    // Volta para A: ["a", "b", "a"] (A -> B -> A) -> ocorrência 2!
    let rA2 = monitor.aplicar(leitura: leitura(["a", "b", "a"]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120))
    #expect(rA2.entrega != nil)
    #expect(rA2.comparacao?.abriu.first?.ocorrencia == 2)
}

@Test func fontePrecoTabelaDoGuia() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(
        conta: "publico",
        alvo: .preco(url: "https://loja.exemplo.org/mac", produto: "Mac", variante: "16GB", moeda: "BRL", limiteEmCentavos: 500_000),
        criterio: .preco(limiteEmCentavos: 500_000)
    )
    func leitura(_ centavos: Int) -> Acompanhamento.Leitura {
        .init(conta: "publico", facetas: [.principal: .completa],
              campos: .preco(.init(produto: "Mac", variante: "16GB", moeda: "BRL", centavos: centavos)))
    }
    // 5.100 -> referência
    #expect(monitor.aplicar(leitura: leitura(510_000), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // 4.990 -> 1º aviso
    #expect(monitor.aplicar(leitura: leitura(499_000), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60)).entrega != nil)
    // 4.950 -> continua abaixo, silêncio
    #expect(monitor.aplicar(leitura: leitura(495_000), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120)).entrega == nil)
    // 5.050 -> volta acima, resolve em silêncio
    #expect(monitor.aplicar(leitura: leitura(505_000), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(180)).entrega == nil)
    // 4.980 -> novo cruzamento, 2º aviso
    let r5 = monitor.aplicar(leitura: leitura(498_000), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(240))
    #expect(r5.entrega != nil)
    #expect(r5.comparacao?.abriu.first?.ocorrencia == 2)
    #expect(monitor.entregas.count == 2)
}

@Test func fonteEmailIgnoraPropriaPessoaEMensagensAnteriores() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var monitor = Acompanhamento(
        conta: "eu@exemplo.com",
        alvo: .email(conta: "eu@exemplo.com", conversa: "thread-1", participante: "ana@exemplo.com"),
        criterio: .email(participante: "ana@exemplo.com", desde: t0)
    )
    func leitura(_ msgs: [MensagemDeEmail]) -> Acompanhamento.Leitura {
        .init(conta: "eu@exemplo.com", facetas: [.principal: .completa], campos: .email(.init(conversa: "thread-1", mensagens: msgs)))
    }
    // Referência inicial com mensagem antiga da Ana.
    #expect(monitor.aplicar(leitura: leitura([.init(id: "m0", autor: "ana@exemplo.com", data: t0.addingTimeInterval(-60))]), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // Mensagem da própria pessoa depois da criação -> ignora.
    #expect(monitor.aplicar(leitura: leitura([.init(id: "m1", autor: "eu@exemplo.com", data: t0.addingTimeInterval(30))]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(40)).entrega == nil)
    // Resposta de Ana depois da criação -> encerra com entrega pessoal!
    let res = monitor.aplicar(leitura: leitura([.init(id: "m2", autor: "ana@exemplo.com", data: t0.addingTimeInterval(90))]), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(100))
    #expect(res.entrega != nil)
    #expect(res.entrega?.pessoal == true)
    #expect(monitor.estado == .concluido(.respondido))
}

@Test func fonteReuniaoHorarioCancelamentoOutraOcorrenciaEInicioPeloRelogio() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let ocorrencia = t0.addingTimeInterval(3600)
    var monitor = Acompanhamento(
        conta: "calendario",
        alvo: .reuniao(calendario: "Trabalho", evento: "ev-1", ocorrencia: ocorrencia),
        criterio: .reuniao
    )
    func leitura(ocorrencia oc: Date = ocorrencia, inicio: Date, cancelada: Bool = false) -> Acompanhamento.Leitura {
        .init(conta: "calendario", facetas: [.principal: .completa],
              campos: .reuniao(.init(calendario: "Trabalho", evento: "ev-1", ocorrencia: oc, inicio: inicio, cancelada: cancelada)))
    }
    // Referência inicial.
    #expect(monitor.aplicar(leitura: leitura(inicio: ocorrencia), geracaoAtual: monitor.geracao, agora: t0).entrega == nil)
    // Outra ocorrência da mesma série cancelada -> ignorada (incompatível com o alvo da ocorrência).
    let outra = monitor.aplicar(
        leitura: leitura(ocorrencia: ocorrencia.addingTimeInterval(7 * 86_400), inicio: ocorrencia.addingTimeInterval(7 * 86_400), cancelada: true),
        geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(60)
    )
    #expect(outra.entrega == nil)
    #expect(!monitor.estado.encerrado)

    // Mudança de horário na ocorrência acompanhada -> abre ocorrência de aviso.
    let novoInicio = ocorrencia.addingTimeInterval(1800)
    let mudou = monitor.aplicar(leitura: leitura(inicio: novoInicio), geracaoAtual: monitor.geracao, agora: t0.addingTimeInterval(120))
    #expect(mudou.entrega != nil)
    #expect(mudou.entrega?.pessoal == true)

    // Chegou o horário de início sem alteração de conteúdo -> encerra pelo relógio sem nova entrega.
    let iniciou = monitor.aplicar(leitura: leitura(inicio: novoInicio), geracaoAtual: monitor.geracao, agora: novoInicio)
    #expect(iniciou.entrega == nil)
    #expect(monitor.estado == .concluido(.iniciada))

    // Em outro monitor, cancelamento encerra com entrega.
    var monitorCancelado = Acompanhamento(
        conta: "calendario",
        alvo: .reuniao(calendario: "Trabalho", evento: "ev-2", ocorrencia: ocorrencia),
        criterio: .reuniao
    )
    let refC = Acompanhamento.Leitura(
        conta: "calendario", facetas: [.principal: .completa],
        campos: .reuniao(.init(calendario: "Trabalho", evento: "ev-2", ocorrencia: ocorrencia, inicio: ocorrencia, cancelada: false))
    )
    monitorCancelado.aplicar(leitura: refC, geracaoAtual: monitorCancelado.geracao, agora: t0)
    let cancelada = Acompanhamento.Leitura(
        conta: "calendario", facetas: [.principal: .completa],
        campos: .reuniao(.init(calendario: "Trabalho", evento: "ev-2", ocorrencia: ocorrencia, inicio: ocorrencia, cancelada: true))
    )
    let rCanc = monitorCancelado.aplicar(leitura: cancelada, geracaoAtual: monitorCancelado.geracao, agora: t0.addingTimeInterval(60))
    #expect(rCanc.entrega != nil)
    #expect(monitorCancelado.estado == .concluido(.cancelado))
}
