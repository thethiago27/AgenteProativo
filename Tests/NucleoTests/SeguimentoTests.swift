import Foundation
import Testing
@testable import Dominio

@Suite struct SeguimentoTests {
    private static let agora = segundaAs13

    /// Task 2.5 — Property 6: o seguimento por e-mail segue a regra (Req 2.4, 2.5, 2.15).
    @Test func oSeguimentoPorEmailSegueARegra() {
        verificarPropriedade("Property 6: seguimento por e-mail") { g in
            let trechos = g.trechosDeEmail(agora: Self.agora, conversas: 1...8)
            let dias = g.inteiro(em: 1...10)
            let conversas = ConversaDeEmail.agrupar(trechos)
            let embaralhadas = ConversaDeEmail.agrupar(trechos.shuffled(using: &g.rng))
            #expect(conversas == embaralhadas, "semente \(g.semente): ordem dos trechos alterou o agrupamento")

            var p1 = Pendencias()
            _ = p1.sincronizar(.emails(conversas, seguimentoEmDias: dias), em: Self.agora)
            var p2 = Pendencias()
            _ = p2.sincronizar(.emails(embaralhadas, seguimentoEmDias: dias), em: Self.agora)
            #expect(p1.itens.map(\.chave) == p2.itens.map(\.chave), "semente \(g.semente): ordem alterou sincronização")

            let minimo = TimeInterval(dias) * 86_400
            let maximo: TimeInterval = 30 * 86_400
            var esperadas: [String: Pendencia.Tipo] = [:]
            for conversa in conversas {
                guard let ultima = conversa.mensagens.last else { continue }
                let espera = Self.agora.timeIntervalSince(ultima.data)
                guard espera >= minimo, espera <= maximo, ultima.pedido else { continue }
                let chave = "email:\(conversa.origem)@\(Int(ultima.data.timeIntervalSince1970))"
                if ultima.daPessoa {
                    esperadas[chave] = .meDevem
                } else if conversa.mensagens.contains(where: \.daPessoa) {
                    esperadas[chave] = .euDevo
                }
            }

            let obtidas = Dictionary(uniqueKeysWithValues: p1.itens.compactMap { p in p.chave.map { ($0, p.tipo) } })
            #expect(obtidas == esperadas, "semente \(g.semente)")
            #expect(p1.itens.allSatisfy { $0.pessoal }, "semente \(g.semente): e-mail deve ser Pessoal")
        }
    }

    /// Task 2.6 — Property 7: a resposta fecha o seguimento (Req 2.6, 2.7).
    @Test func aRespostaFechaOSeguimento() {
        verificarPropriedade("Property 7: resposta fecha o seguimento") { g in
            let origem = "gmail:voce@exemplo.com/c\(g.inteiro(em: 1...9999))"
            let meDevem = g.logico()
            let tPedido = Self.agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 4...20) * 86_400))
            let tAntes = tPedido.addingTimeInterval(-3_600)

            var mensagens: [ConversaDeEmail.Mensagem] = []
            if !meDevem {
                mensagens.append(.init(data: tAntes, daPessoa: true, pedido: false, de: "Você", assunto: "Orçamento"))
            }
            mensagens.append(.init(data: tPedido, daPessoa: meDevem, pedido: true, de: meDevem ? "Você" : "Ana", assunto: "Orçamento"))

            var pendencias = Pendencias()
            let primeiro = pendencias.sincronizar(.emails([ConversaDeEmail(origem: origem, mensagens: mensagens)], seguimentoEmDias: 3), em: Self.agora)
            #expect(primeiro.abertas.count == 1, "semente \(g.semente)")

            // Mensagem mais nova do mesmo lado: não fecha, não abre outra, guarda `cobrada`.
            let tCobranca = tPedido.addingTimeInterval(86_400)
            let comCobranca = mensagens + [.init(data: tCobranca, daPessoa: meDevem, pedido: true, de: meDevem ? "Você" : "Ana", assunto: "Orçamento")]
            let segundo = pendencias.sincronizar(.emails([ConversaDeEmail(origem: origem, mensagens: comCobranca)], seguimentoEmDias: 3), em: Self.agora)
            #expect(segundo.abertas.isEmpty && segundo.fechadas.isEmpty, "semente \(g.semente)")
            #expect(pendencias.itens.count == 1 && pendencias.itens[0].situacao == .aberta && pendencias.itens[0].cobrada == tCobranca, "semente \(g.semente)")

            // Mensagem mais nova do lado que responde: fecha com o motivo certo.
            let tResposta = Self.agora.addingTimeInterval(-600)
            let comResposta = comCobranca + [.init(data: tResposta, daPessoa: !meDevem, pedido: false, de: meDevem ? "Ana" : "Você", assunto: "Orçamento")]
            let terceiro = pendencias.sincronizar(.emails([ConversaDeEmail(origem: origem, mensagens: comResposta)], seguimentoEmDias: 3), em: Self.agora)
            #expect(terceiro.fechadas.count == 1, "semente \(g.semente)")
            #expect(pendencias.itens[0].situacao == .feita, "semente \(g.semente)")
            #expect(pendencias.itens[0].motivo == (meDevem ? "chegou resposta" : "você respondeu"), "semente \(g.semente)")
        }
    }

    /// Task 2.7 — Property 8: sincronizar é idempotente e não duplica (Req 2.13, 2.14, 2.16).
    @Test func sincronizarEIdempotenteENaoDuplica() {
        verificarPropriedade("Property 8: sincronizar é idempotente e não duplica") { g in
            var pendencias = Pendencias()
            // Planta Pendências de todas as fontes (inclusive descartadas).
            for i in 0..<g.inteiro(em: 2...8) {
                let prefixo = g.escolher(["email:outro@", "agenda:2027-01-01:", "pr:https://github.com/acme/api/pull/"])
                pendencias.abrir(g.pendenciaGerada(agora: Self.agora, chave: "\(prefixo)\(i)"))
            }

            let fonte = g.inteiro(em: 0...2)
            let leitura: LeituraDoVigia
            let outrasFontesAntes: [Pendencia]
            switch fonte {
            case 0:
                leitura = .emails(ConversaDeEmail.agrupar(g.trechosDeEmail(agora: Self.agora, conversas: 1...5)), seguimentoEmDias: 3)
                outrasFontesAntes = pendencias.itens.filter { !($0.chave?.hasPrefix("email:") ?? false) }
            case 1:
                let horizonte = DateInterval(start: Self.agora, duration: 14 * 86_400)
                leitura = .agenda(g.compromissosGerados(base: Self.agora, fuso: saoPaulo, quantidade: 1...8), horizonte: horizonte)
                outrasFontesAntes = pendencias.itens.filter { !($0.chave?.hasPrefix("agenda:") ?? false) }
            default:
                let repo = Repositorio("acme/api")!
                let doAgente = (0..<g.inteiro(em: 0...4)).map { n in
                    EstadoDoPR(
                        registro: g.uuidDaSemente(), repositorio: repo, numero: n + 1, titulo: "PR \(n)",
                        url: "https://github.com/acme/api/pull/\(n + 1)", criadoEm: Self.agora.addingTimeInterval(-86_400),
                        situacao: g.escolher([.aberto, .aceito, .fechado])
                    )
                }
                let revisoes = (0..<g.inteiro(em: 0...4)).map { n in
                    PRPedido(
                        repositorio: repo, numero: n + 20, titulo: "Rev \(n)",
                        url: "https://github.com/acme/api/pull/\(n + 20)", autor: "Ana", criadoEm: Self.agora.addingTimeInterval(-86_400)
                    )
                }
                leitura = .github(doAgente: doAgente, revisoes: revisoes)
                outrasFontesAntes = pendencias.itens.filter { !($0.chave?.hasPrefix("pr:") ?? false) }
            }

            let descartadasAntes = Set(pendencias.itens.filter { $0.situacao == .descartada }.compactMap(\.chave))

            _ = pendencias.sincronizar(leitura, em: Self.agora)
            let aposPrimeira = pendencias
            _ = pendencias.sincronizar(leitura, em: Self.agora)
            #expect(pendencias == aposPrimeira, "semente \(g.semente): segunda sincronização mudou estado")

            // Máximo uma Pendência por Chave de origem.
            let chaves = pendencias.itens.compactMap(\.chave)
            #expect(Set(chaves).count == chaves.count, "semente \(g.semente): chave duplicada")

            // Nenhuma descartada voltou a ficar aberta.
            for item in pendencias.itens where item.chave.map(descartadasAntes.contains) == true {
                #expect(item.situacao != .aberta, "semente \(g.semente): reabriu descartada")
            }

            // Outras fontes intocadas.
            let outrasFontesDepois: [Pendencia] = switch fonte {
            case 0: pendencias.itens.filter { !($0.chave?.hasPrefix("email:") ?? false) }
            case 1: pendencias.itens.filter { !($0.chave?.hasPrefix("agenda:") ?? false) }
            default: pendencias.itens.filter { !($0.chave?.hasPrefix("pr:") ?? false) }
            }
            #expect(outrasFontesDepois == outrasFontesAntes, "semente \(g.semente): mexeu em outra fonte")
        }
    }

    /// Task 2.8 — Testes de exemplo do Vigia no Domínio (Req 2.8, 2.10, 2.11, 2.12, 7.1).
    @Test func exemplosDoVigiaNoDominio() {
        // Frases com e sem pedido, em português e inglês.
        #expect(PedidoNoEmail.tem("Você viu o documento?"))
        #expect(PedidoNoEmail.tem("Poderia enviar o relatório hoje"))
        #expect(PedidoNoEmail.tem("Aguardo o orçamento atualizado."))
        #expect(PedidoNoEmail.tem("Could you send me the invoice"))
        #expect(PedidoNoEmail.tem("Please let me know when ready"))
        #expect(!PedidoNoEmail.tem("Obrigado pela ajuda ontem."))
        #expect(!PedidoNoEmail.tem("Combinado, nos vemos na sexta."))
        #expect(!PedidoNoEmail.tem("Thanks for sharing the summary."))

        // Palavras de prazo com acento e maiúsculas.
        #expect(PalavrasDePrazo.tem("ENTREGA do projeto"))
        #expect(PalavrasDePrazo.tem("Apresentação para o conselho"))
        #expect(PalavrasDePrazo.tem("Submissão de artigo"))
        #expect(PalavrasDePrazo.tem("Renovação do contrato"))
        #expect(PalavrasDePrazo.tem("Q4 DEADLINE"))
        #expect(!PalavrasDePrazo.tem("Almoço com a equipe"))

        // PR aceito, fechado e sem pedido de revisão.
        let repo = Repositorio("acme/api")!
        let url1 = "https://github.com/acme/api/pull/1"
        let url2 = "https://github.com/acme/api/pull/2"
        let url3 = "https://github.com/acme/api/pull/3"
        var p = Pendencias()
        _ = p.sincronizar(.github(
            doAgente: [
                EstadoDoPR(registro: UUID(), repositorio: repo, numero: 1, titulo: "Fix 1", url: url1, criadoEm: Self.agora, situacao: .aberto),
                EstadoDoPR(registro: UUID(), repositorio: repo, numero: 2, titulo: "Fix 2", url: url2, criadoEm: Self.agora, situacao: .aberto),
            ],
            revisoes: [
                PRPedido(repositorio: repo, numero: 3, titulo: "Feat 3", url: url3, autor: "Ana", criadoEm: Self.agora),
            ]
        ), em: Self.agora)
        #expect(p.itens.count == 3 && p.itens.allSatisfy { $0.situacao == .aberta && !$0.pessoal })

        let balanco = p.sincronizar(.github(
            doAgente: [
                EstadoDoPR(registro: UUID(), repositorio: repo, numero: 1, titulo: "Fix 1", url: url1, criadoEm: Self.agora, situacao: .aceito),
                EstadoDoPR(registro: UUID(), repositorio: repo, numero: 2, titulo: "Fix 2", url: url2, criadoEm: Self.agora, situacao: .fechado),
            ],
            revisoes: []
        ), em: Self.agora.addingTimeInterval(3_600))
        #expect(balanco.fechadas.count == 3)
        #expect(p.itens.first { $0.chave == "pr:\(url1)" }?.motivo == "PR aceito")
        #expect(p.itens.first { $0.chave == "pr:\(url2)" }?.motivo == "PR fechado")
        #expect(p.itens.first { $0.chave == "pr:\(url3)" }?.motivo == "revisado ou fechado")

        // Compromisso que saiu da agenda.
        let horizonte = DateInterval(start: Self.agora, duration: 14 * 86_400)
        let entrega = Compromisso(titulo: "Entrega da proposta", inicio: Self.agora.addingTimeInterval(2 * 86_400), fim: Self.agora.addingTimeInterval(2 * 86_400 + 3_600))
        _ = p.sincronizar(.agenda([entrega], horizonte: horizonte), em: Self.agora)
        let chaveEntrega = Pendencias.chaveDaAgenda(entrega)
        #expect(p.itens.first { $0.chave == chaveEntrega }?.situacao == .aberta)
        let saiu = p.sincronizar(.agenda([], horizonte: horizonte), em: Self.agora.addingTimeInterval(1_800))
        #expect(saiu.descartadas.count == 1)
        #expect(p.itens.first { $0.chave == chaveEntrega }?.situacao == .descartada)
        #expect(p.itens.first { $0.chave == chaveEntrega }?.motivo == "saiu da agenda")

        // Dias de espera na virada do dia (23:59 -> 00:01 no fuso de São Paulo).
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = saoPaulo
        let antesDaMeiaNoite = cal.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 23, minute: 59))!
        let depoisDaMeiaNoite = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 1))!
        let pendencia = Pendencia(
            tipo: .meDevem, titulo: "Orçamento", desde: antesDaMeiaNoite,
            procedencia: Procedencia(origem: .voce, registrado: antesDaMeiaNoite)
        )
        #expect(p.diasDeEspera(pendencia, em: antesDaMeiaNoite, fuso: saoPaulo) == 0)
        #expect(p.diasDeEspera(pendencia, em: depoisDaMeiaNoite, fuso: saoPaulo) == 1)
    }
}
