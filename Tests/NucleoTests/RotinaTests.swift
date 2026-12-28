import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

/// Segunda-feira, 28 de dezembro de 2026, 13h em São Paulo.
let segundaAs13 = Date(timeIntervalSince1970: 1_798_473_600)
let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!

func rotina(_ cron: String = "0 9 * * *", umaVez: Bool = false, titulo: String = "Pagar o boleto", fim: Date? = nil, criada: Date = segundaAs13) throws -> Rotina {
    try Rotina(tipo: .lembrete, titulo: titulo, objetivo: "O da luz", cron: ExpressaoCron(cron), umaVez: umaVez, pedido: "me lembre", origem: .pedido, fim: fim, criada: criada)
}

@Suite struct RotinaTests {
    private let limites = LimitesDasRotinas()
    private func dias(_ quantos: Double) -> Date { segundaAs13.addingTimeInterval(quantos * 86_400) }

    private func motivo(_ rotina: Rotina, em agora: Date = segundaAs13) -> String? {
        do { try rotina.conferir(limites, em: agora, fuso: saoPaulo) } catch { return error.description }
        return nil
    }

    @Test func oIntervaloMinimoValeSoParaOQueSeRepete() throws {
        #expect(try motivo(rotina("*/30 * * * *")) == nil)
        #expect(try motivo(rotina("*/29 * * * *")) == "Ela rodaria a cada 2 minutos, e o mínimo é 30.")
        #expect(try motivo(rotina("* * * * *", umaVez: true)) == nil)
    }

    @Test func recusaOQueNuncaRodaria() throws {
        #expect(try motivo(rotina("0 9 30 2 *")) == "Esse dia não existe: ela nunca rodaria.")
        #expect(try motivo(rotina("0 9 5 3 *"))?.contains("Diga até quando ela vale") == true)
        #expect(try motivo(rotina("0 9 5 3 *", fim: dias(90))) == nil)
        #expect(try motivo(rotina("0 9 5 3 *", umaVez: true)) == nil)
        #expect(try motivo(rotina("0 9 * * *", fim: dias(0.5))) == "Ela acabaria antes de rodar a primeira vez.")
        // Um cartão confirmado tarde demais não vira um lembrete para o ano que vem.
        #expect(try motivo(rotina("0 14 28 12 *", umaVez: true)) == nil)
        #expect(try motivo(rotina("0 14 28 12 *", umaVez: true), em: dias(0.1)) == "Esse horário já passou.")
    }

    @Test func oTituloEObrigatorioEOTamanhoTemTeto() throws {
        #expect(try rotina(titulo: "  Pagar\n o  boleto ").titulo == "Pagar o boleto")
        #expect(throws: Rotina.Invalida.self) { try rotina(titulo: " \n") }
        #expect(throws: Rotina.Invalida.self) { try rotina(titulo: String(repeating: "a", count: 121)) }
        var outra = try rotina()
        #expect(throws: Rotina.Invalida.self) { try outra.editar(titulo: "a", objetivo: String(repeating: "a", count: 1_001), cron: outra.cron, fim: nil, em: segundaAs13) }
    }

    @Test func expiraEm30DiasSemDataDeFimEOLembreteDeUmaVezNao() throws {
        #expect(try rotina().expira(limites) == dias(30))
        #expect(try rotina(fim: dias(3)).expira(limites) == dias(3))
        #expect(try rotina("0 9 5 3 *", umaVez: true, fim: dias(3)).expira(limites) == nil)
        var outra = try rotina()
        outra.renovar(em: dias(10))
        #expect(outra.expira(limites) == dias(40))
        // Passada a data de fim, não há próxima.
        #expect(try rotina(fim: dias(0.1)).proxima(limites, fuso: saoPaulo) == nil)
    }

    @Test func aPausaPulaOQueSeRepeteEGuardaOQueRodaUmaVezSo() throws {
        var diaria = try rotina()
        var unica = try rotina("0 9 29 12 *", umaVez: true)
        for pausada in [diaria, unica] { #expect(pausada.proxima(limites, fuso: saoPaulo) == segundaAs13.addingTimeInterval(20 * 3_600)) }
        diaria.pausar()
        unica.pausar()
        #expect(!diaria.ativa)
        diaria.retomar(em: dias(3))
        unica.retomar(em: dias(3))
        #expect(diaria.proxima(limites, fuso: saoPaulo) == segundaAs13.addingTimeInterval((3 * 24 + 20) * 3_600))
        #expect(unica.proxima(limites, fuso: saoPaulo) == segundaAs13.addingTimeInterval(20 * 3_600))
    }

    @Test func dizQuandoEmPortugues() throws {
        func quando(_ horas: Double) -> String { Rotina.quando(segundaAs13.addingTimeInterval(horas * 3_600), agora: segundaAs13, fuso: saoPaulo) }
        #expect(quando(5.5) == "hoje às 18h30")
        #expect(quando(12) == "amanhã à 1h")
        #expect(quando(20) == "amanhã às 9h")
        #expect(quando(-24) == "ontem às 13h")
        #expect(quando(48) == "quarta-feira, 30 de dezembro às 13h")
        #expect(quando(8 * 24) == "terça-feira, 5 de janeiro de 2027 às 13h")
        #expect(try rotina("0 9 29 12 *", umaVez: true).horario(agora: segundaAs13, fuso: saoPaulo) == "amanhã às 9h")
        #expect(try rotina("0 9 * * 1").horario(agora: segundaAs13, fuso: saoPaulo) == "toda segunda às 9h")
    }

    /// Com as duas datas, o revisor sabe se o horário é o "amanhã" que você escreveu.
    @Test func oRevisorRecebeODiaDeHojeEODoLembrete() throws {
        let uma = Revisao(try rotina("0 9 29 12 *", umaVez: true), intencao: ["me lembre amanhã às 9h"], fuso: saoPaulo)
        #expect(uma.acoes == ["Schedule a reminder that only shows a notification on this Mac, once, first on Tuesday 2026-12-29 09:00. It is now Monday 2026-12-28 13:00. Title: Pagar o boleto. Text: O da luz"])
        #expect(uma.intencao == ["me lembre amanhã às 9h"] && !uma.leuPessoal)
        #expect(Revisao(try rotina("0 9 * * 1"), intencao: [], fuso: saoPaulo).acoes[0].contains("repeatedly, at cron 0 9 * * 1, first on Monday 2027-01-04 09:00."))
    }

    /// Como a primeira versão grava, com os campos opcionais ausentes.
    @Test func abreOFormatoGravado() throws {
        let gravada = #"""
            {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","tipo":"lembrete","titulo":"Boleto","objetivo":"","cron":"0 9 29 12 *","umaVez":true,
             "pedido":"me lembre","origem":"pedido","pausada":false,"encerrada":false,"desde":0,"renovada":0}
            """#
        let rotina = try JSONDecoder().decode(Rotina.self, from: Data(gravada.utf8))
        #expect(rotina.titulo == "Boleto" && rotina.fim == nil && rotina.falha == nil && rotina.ativa)
        #expect(rotina.ultimoMotivo == nil && rotina.execucoes == nil && rotina.leuPessoal == nil)
        #expect(try JSONDecoder().decode(Rotina.self, from: JSONEncoder().encode(rotina)) == rotina)
    }

    @Test func oQueUsaOClaudePrecisaDizerOQueProcurar() throws {
        #expect(throws: Rotina.Invalida.self) {
            try Rotina(tipo: .alerta, titulo: "Swift 7", objetivo: " \n", cron: ExpressaoCron("0 9 * * *"), umaVez: false, pedido: "p", origem: .pedido, criada: segundaAs13)
        }
        var outra = try alerta()
        #expect(throws: Rotina.Invalida.self) { try outra.editar(titulo: "a", objetivo: "", cron: outra.cron, fim: nil, em: segundaAs13) }
        #expect(outra.titulo == "Swift 7")
    }

    @Test func cadaTipoTemOSeuNome() {
        #expect(Rotina.Tipo.lembrete.criado == "Lembrete criado" && Rotina.Tipo.alerta.criado == "Alerta criado" && Rotina.Tipo.pesquisa.criado == "Pesquisa criada")
        #expect(Rotina.Tipo.alerta.comArtigo == "o alerta" && Rotina.Tipo.pesquisa.comArtigo == "a pesquisa")
    }

    @Test func soGuardaAsExecucoesDas24Horas() throws {
        var rotina = try alerta()
        for dia in [0.1, 0.5, 1.2] { rotina.comecar(em: dias(dia)) }
        #expect(rotina.execucoes == [dias(0.5), dias(1.2)])
        // Um lembrete não usa o Claude.
        var lembrete = try Self.umaRotina()
        lembrete.comecar(em: dias(1))
        #expect(lembrete.execucoes == nil && lembrete.falha == nil)
    }
    private static func umaRotina() throws -> Rotina { try rotina() }

    @Test func oRevisorSabeQueUmAlertaLeAInternetEOsEmails() throws {
        let acao = Revisao(try alerta(), intencao: ["me avise quando sair o Swift 7"], fuso: saoPaulo).acoes[0]
        #expect(acao.hasPrefix("Schedule a check in which an AI assistant reads the web and the user's own notes, e-mail and calendar"))
        #expect(acao.contains("What to check: Conferir em swift.org se saiu") && !acao.contains("reminder"))
    }
}
