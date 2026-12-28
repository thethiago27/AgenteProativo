import Foundation
import Testing
@testable import Dominio

@Suite struct PreferenciasTests {
    private static let agora = segundaAs13

    /// Task 4.7 — Property 27: o interesse acompanha as reações (Req 16.4, 16.5, 16.6, 16.13).
    @Test func oInteresseAcompanhaAsReacoes() {
        verificarPropriedade("Property 27: o interesse acompanha as reações") { g in
            let historico = g.chamadasComReacoes(agora: Self.agora, quantidade: 0...25)
            let base = Preferencias.calcular(historico, desde: nil, agora: Self.agora, fuso: saoPaulo)

            let assuntoAlvo = g.escolher(Assunto.allCases)
            let outroAssunto = g.escolher(Assunto.allCases.filter { $0 != assuntoAlvo })
            let momentoAlvo = g.escolher(Momento.allCases)
            let horaAlvo = g.escolher([9, 15, 21]) // manhã, tarde, noite
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = saoPaulo
            let diaAlvo = cal.date(byAdding: .day, value: -g.inteiro(em: 2...25), to: cal.startOfDay(for: Self.agora))!
            let quandoAlvo = cal.date(bySettingHour: horaAlvo, minute: 0, second: 0, of: diaAlvo)!
            let faixaAlvo = FaixaDoDia.de(quandoAlvo, fuso: saoPaulo)

            // 1. Reação positiva nunca baixa o interesse (assunto, faixa e momento).
            let positiva = Chamada(
                conversa: g.uuidDaSemente(), titulo: "Pos", resumo: "r", quando: quandoAlvo,
                momento: momentoAlvo, assunto: assuntoAlvo, aberta: quandoAlvo.addingTimeInterval(60),
                respondida: g.logico() ? quandoAlvo.addingTimeInterval(120) : nil,
                avaliacao: g.logico() ? true : nil
            )
            let comPositiva = Preferencias.calcular(historico + [positiva], desde: nil, agora: Self.agora, fuso: saoPaulo)
            #expect(comPositiva.interesse(assuntoAlvo) >= base.interesse(assuntoAlvo), "semente \(g.semente): positiva baixou assunto")
            #expect(comPositiva.interesse(faixaAlvo) >= base.interesse(faixaAlvo), "semente \(g.semente): positiva baixou faixa")
            #expect(comPositiva.interesse(momentoAlvo) >= base.interesse(momentoAlvo), "semente \(g.semente): positiva baixou momento")

            // 2. Reação negativa nunca sobe o interesse.
            let negativa = Chamada(
                conversa: g.uuidDaSemente(), titulo: "Neg", resumo: "r", quando: quandoAlvo,
                dispensada: true, momento: momentoAlvo, assunto: assuntoAlvo,
                avaliacao: g.logico() ? false : nil
            )
            let comNegativa = Preferencias.calcular(historico + [negativa], desde: nil, agora: Self.agora, fuso: saoPaulo)
            #expect(comNegativa.interesse(assuntoAlvo) <= base.interesse(assuntoAlvo), "semente \(g.semente): negativa subiu assunto")
            #expect(comNegativa.interesse(faixaAlvo) <= base.interesse(faixaAlvo), "semente \(g.semente): negativa subiu faixa")
            #expect(comNegativa.interesse(momentoAlvo) <= base.interesse(momentoAlvo), "semente \(g.semente): negativa subiu momento")

            // 3. Chamadas de outro Assunto não mudam o interesse de assuntoAlvo.
            let deOutro = Chamada(
                conversa: g.uuidDaSemente(), titulo: "Outro", resumo: "r", quando: quandoAlvo,
                momento: momentoAlvo, assunto: outroAssunto, avaliacao: g.logico()
            )
            let comOutro = Preferencias.calcular(historico + [deOutro], desde: nil, agora: Self.agora, fuso: saoPaulo)
            #expect(comOutro.interesse(assuntoAlvo) == base.interesse(assuntoAlvo), "semente \(g.semente): outro assunto mudou o alvo")

            // 4. Reação mais antiga pesa no máximo o mesmo que a igual mais nova.
            let maisNova = Chamada(
                conversa: g.uuidDaSemente(), titulo: "Nova", resumo: "r",
                quando: Self.agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 2...15) * 86_400)),
                momento: momentoAlvo, assunto: assuntoAlvo, avaliacao: true
            )
            let maisAntiga = Chamada(
                conversa: g.uuidDaSemente(), titulo: "Antiga", resumo: "r",
                quando: Self.agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 20...55) * 86_400)),
                momento: momentoAlvo, assunto: assuntoAlvo, avaliacao: true
            )
            let pNova = Preferencias.calcular([maisNova], desde: nil, agora: Self.agora, fuso: saoPaulo)
            let pAntiga = Preferencias.calcular([maisAntiga], desde: nil, agora: Self.agora, fuso: saoPaulo)
            #expect(pAntiga.interesse(assuntoAlvo) <= pNova.interesse(assuntoAlvo), "semente \(g.semente): antiga pesou mais que nova")
            #expect(pAntiga.interesse(momentoAlvo) <= pNova.interesse(momentoAlvo), "semente \(g.semente)")

            // 5. Esquecer o que aprendeu no instante t == calcular só com Chamadas depois de t.
            let corte = Self.agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 1...40) * 86_400))
            let comCorte = Preferencias.calcular(historico, desde: corte, agora: Self.agora, fuso: saoPaulo)
            let soDepois = Preferencias.calcular(historico.filter { $0.quando > corte }, desde: nil, agora: Self.agora, fuso: saoPaulo)
            #expect(comCorte == soDepois, "semente \(g.semente): aprendizadoDesde divergiu")
        }
    }

    /// Task 4.8 — Property 28: silêncio e limite seguem a regra (Req 16.7, 16.9).
    @Test func silencioELimiteSeguemARegra() {
        verificarPropriedade("Property 28: silêncio e limite seguem a regra") { g in
            let historico = g.chamadasComReacoes(agora: Self.agora, quantidade: 0...35)
            let prefs = Preferencias.calcular(historico, desde: nil, agora: Self.agora, fuso: saoPaulo)

            let limite30 = Self.agora.addingTimeInterval(-30 * 86_400)
            for assunto in Assunto.allCases {
                let em30 = historico.filter { $0.assunto == assunto && $0.quando <= Self.agora && $0.quando >= limite30 }
                let recusas = em30.filter { Preferencias.sinal(de: $0, em: Self.agora)?.ehRecusa == true }
                let temPositiva = em30.contains { Preferencias.sinal(de: $0, em: Self.agora)?.ehPositiva == true }
                let esperadoAte = recusas.count >= 3 && !temPositiva
                    ? recusas.map(\.quando).max().map { $0.addingTimeInterval(30 * 86_400) }.flatMap { Self.agora < $0 ? $0 : nil }
                    : nil
                #expect(prefs.silenciado(assunto) == esperadoAte, "semente \(g.semente): silêncio de \(assunto)")
            }

            let limite14 = Self.agora.addingTimeInterval(-14 * 86_400)
            let livres14 = historico.filter { $0.livre && $0.quando <= Self.agora && $0.quando >= limite14 }
            let pos14 = livres14.count { Preferencias.sinal(de: $0, em: Self.agora)?.ehPositiva == true }
            let deveReduzir = livres14.count >= 5 && pos14 * 5 < livres14.count

            for base in [1, 2, 3, 4, 5, 10] {
                let obtido = prefs.limiteDoDia(base: base)
                #expect(obtido >= 1 && obtido <= base, "semente \(g.semente)")
                if base >= 2 {
                    #expect((obtido < base) == deveReduzir, "semente \(g.semente): base=\(base)")
                }
            }
        }
    }

    /// Task 4.12 — Testes de exemplo dos Momentos e das Preferências (Req 4.13, 6.6, 9.3, 16.8, 16.14).
    @Test func exemplosDePreferenciasECompatibilidade() throws {
        // Chamada de versão anterior decodifica sem campos novos.
        let jsonAntigo = """
        {"conversa": "\(UUID().uuidString)", "titulo": "Aviso", "resumo": "Texto", "quando": 800000000, "dispensada": false}
        """
        let antiga = try JSONDecoder().decode(Chamada.self, from: Data(jsonAntigo.utf8))
        #expect(antiga.momento == nil && antiga.livre && antiga.assunto == nil && antiga.aberta == nil && antiga.respondida == nil && antiga.avaliacao == nil)

        // Assunto desconhecido ou ausente vira `.outro`.
        #expect(Assunto.de(nil) == .outro)
        #expect(Assunto.de("inventado") == .outro)
        #expect(Assunto.de("reunião") == .reuniao)
        #expect(Assunto.de("pendência") == .pendencia)
        #expect(Assunto.de("e-mail") == .email)

        // Faixa evitada: 4 recusas e interesse < 0,3 à noite.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = saoPaulo
        let noite = cal.date(bySettingHour: 21, minute: 0, second: 0, of: Self.agora)!
        let recusasNoite = (1...4).map { dia in
            Chamada(
                conversa: UUID(), titulo: "Noite \(dia)", resumo: "r",
                quando: noite.addingTimeInterval(-TimeInterval(dia * 86_400)),
                dispensada: true, momento: .livre, assunto: .pesquisa
            )
        }
        let pNoite = Preferencias.calcular(recusasNoite, desde: nil, agora: Self.agora, fuso: saoPaulo)
        #expect(pNoite.evita(.noite) && !pNoite.evita(.manha) && !pNoite.evita(.tarde))
        #expect(pNoite.interesse(.noite) < 0.3)
        #expect(pNoite.silenciado(.pesquisa) != nil)

        // 5 recusas seguidas de um Momento.
        let recusasManha = (1...5).map { dia in
            Chamada(
                conversa: UUID(), titulo: "Manhã \(dia)", resumo: "r",
                quando: Self.agora.addingTimeInterval(-TimeInterval(dia * 86_400)),
                momento: .manha, assunto: .agenda, aberta: Self.agora, avaliacao: false
            )
        }
        let pManha = Preferencias.calcular(recusasManha, desde: nil, agora: Self.agora, fuso: saoPaulo)
        #expect(pManha.recusasSeguidas(.manha) == 5)
        // Uma reação positiva mais nova zera as recusas seguidas.
        let comUtil = recusasManha + [Chamada(conversa: UUID(), titulo: "Hoje", resumo: "r", quando: Self.agora, momento: .manha, avaliacao: true)]
        #expect(Preferencias.calcular(comUtil, desde: nil, agora: Self.agora, fuso: saoPaulo).recusasSeguidas(.manha) == 0)
    }

    /// Task 4.13 — Property 1: ida e volta em JSON (Req 1.1, 11.1, 14.1, 16.1).
    @Test func idaEVoltaEmJSON() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        try verificarPropriedade("Property 1: ida e volta em JSON") { g in
            let pendencia = g.pendenciaGerada(agora: Self.agora)
            let pVolta = try decoder.decode(Pendencia.self, from: encoder.encode(pendencia))
            #expect(pVolta == pendencia, "semente \(g.semente): Pendencia")

            let episodio = g.episodioGerado(agora: Self.agora)
            let eVolta = try decoder.decode(Episodio.self, from: encoder.encode(episodio))
            #expect(eVolta == episodio, "semente \(g.semente): Episodio")

            let doc = g.documentoMarkdown(maxTopicosPorSecao: 4)
            let fichario = g.fichario(coerenteCom: doc, agora: Self.agora)
            let fVolta = try decoder.decode(Fichario.self, from: encoder.encode(fichario))
            #expect(fVolta == fichario, "semente \(g.semente): Fichario")

            let chamadas = g.chamadasComReacoes(agora: Self.agora, quantidade: 1...5)
            let cVolta = try decoder.decode([Chamada].self, from: encoder.encode(chamadas))
            #expect(cVolta == chamadas, "semente \(g.semente): Chamada")
        }
    }
}
