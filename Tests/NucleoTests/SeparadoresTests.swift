import Foundation
import Testing
@testable import Dominio

@Suite struct SeparadoresTests {
    /// Property 2: Cabeçalhos e dias aparecem só onde devem (Req 1.4, 1.6).
    @Test func cabecalhosEDiasAparecemSoOndeDevem() {
        verificarPropriedade("Property 2: cabeçalhos e dias", iteracoes: 120) { g in
            let chats = g.assuntos(quantidade: 0...12, mensagensPorAssunto: 0...25)
            let fuso = g.fusoVariado()
            let total = chats.reduce(0) { $0 + $1.mensagens.count }
            let mostrar = g.inteiro(em: 0...(total + 20))
            let linha = LinhaDoTempo.montar(chats, mostrar: mostrar, fuso: fuso)

            // Mapa de hora efetiva por mensagem.
            var horaEfetiva: [Mensagem.ID: Date] = [:]
            for chat in chats {
                var maior: Date?
                for msg in chat.mensagens {
                    let h = maior.map { max($0, msg.quando) } ?? msg.quando
                    maior = h
                    horaEfetiva[msg.id] = h
                }
            }

            var calendario = Calendar(identifier: .gregorian)
            calendario.timeZone = fuso

            // Percorre os itens verificando exatamente o que precede cada mensagem.
            var indice = 0
            if case .anteriores = linha.itens.first { indice = 1 }

            var diaAnterior: Date?
            var chatAnterior: Chat.ID?
            var mensagensVistas = 0

            while indice < linha.itens.count {
                // Coleta os separadores antes da próxima mensagem.
                var diaAntes: Date?
                var cabecalhoAntes: Chat.ID?

                if case .dia(let d) = linha.itens[indice] {
                    diaAntes = d
                    indice += 1
                }
                if indice < linha.itens.count, case .cabecalho(let c) = linha.itens[indice] {
                    cabecalhoAntes = c
                    indice += 1
                }

                // Depois de `.dia` e/ou `.cabecalho` (ou direto), tem que vir uma `.mensagem`.
                #expect(indice < linha.itens.count, "semente \(g.semente): separador solto no fim")
                guard indice < linha.itens.count, case .mensagem(let chatID, let msgID) = linha.itens[indice] else {
                    Issue.record("semente \(g.semente): esperado .mensagem em \(indice), veio \(String(describing: linha.itens[safe: indice]))")
                    return
                }
                indice += 1
                mensagensVistas += 1

                let diaEsperado = calendario.startOfDay(for: horaEfetiva[msgID]!)
                let precisaDia = diaAnterior == nil || diaAnterior != diaEsperado
                let precisaCabecalho = chatAnterior == nil || chatAnterior != chatID

                if precisaDia {
                    #expect(diaAntes == diaEsperado, "semente \(g.semente): esperado .dia(\(diaEsperado)), veio \(String(describing: diaAntes))")
                } else {
                    #expect(diaAntes == nil, "semente \(g.semente): .dia inesperado")
                }

                if precisaCabecalho {
                    #expect(cabecalhoAntes == chatID, "semente \(g.semente): esperado .cabecalho(\(chatID)), veio \(String(describing: cabecalhoAntes))")
                } else {
                    #expect(cabecalhoAntes == nil, "semente \(g.semente): .cabecalho inesperado")
                }

                diaAnterior = diaEsperado
                chatAnterior = chatID
            }

            // Sem mensagens mostradas, nenhum separador de dia nem cabeçalho.
            if mensagensVistas == 0 {
                #expect(!linha.itens.contains {
                    switch $0 {
                    case .dia, .cabecalho: true
                    case .anteriores, .mensagem: false
                    }
                }, "semente \(g.semente)")
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
