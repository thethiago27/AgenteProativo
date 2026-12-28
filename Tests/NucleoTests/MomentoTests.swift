import Foundation
import Testing
@testable import Dominio

/// Segunda-feira, 28/12/2026, na hora `hora` de São Paulo. `segundaAs13` e `saoPaulo` vêm do `RotinaTests`.
private func segunda(_ hora: Double) -> Date { segundaAs13.addingTimeInterval((hora - 13) * 3_600) }

@Suite struct MomentoTests {
    @Test func osHorariosEAsTolerancias() {
        let ajustes = AjustesDosMomentos()
        #expect(ajustes.manha.texto == "30 8 * * 1-5" && ajustes.fimDoDia.texto == "0 18 * * 1-5" && ajustes.semana.texto == "0 17 * * 5")
        #expect(ajustes.antecedencia == 3_600 && ajustes.preparacoesPorDia == 4)
        // Na ordem de `Momento.allCases`: livre, manhã, reunião, fim do dia e semana.
        let esperadas: [TimeInterval] = [0, 3 * 3_600, 0, 3 * 3_600, 24 * 3_600]
        #expect(Momento.allCases.map(ajustes.tolerancia) == esperadas)
    }

    // MARK: Horários

    private func devida(
        _ agora: Date, desde: Date = segunda(0), _ cron: ExpressaoCron = AjustesDosMomentos.manhaPadrao, tolerancia: Double = 3 * 3_600
    ) -> AgendaDosMomentos.Ocorrencia? {
        AgendaDosMomentos.devida(cron, desde: desde, agora: agora, tolerancia: tolerancia, fuso: saoPaulo)
    }

    @Test func dentroDaToleranciaRodaEDepoisEPerdido() {
        let horario = segunda(8.5)
        #expect(devida(segunda(8.49)) == nil)
        #expect(devida(horario) == .rodar(horario))
        #expect(devida(segunda(11.5)) == .rodar(horario))
        #expect(devida(segunda(11.5) + 1) == .perdida(horario))
        // Depois que ela teve a sua vez, só o horário seguinte conta.
        #expect(devida(segunda(10), desde: horario) == nil)
        #expect(devida(segunda(10) + 86_400, desde: horario) == .rodar(horario + 86_400))
    }

    @Test func comOAppFechadoSoValeAUltimaOcorrencia() {
        // Na quarta às 9h, as das 8h30 de segunda e de terça nunca rodam.
        let quarta = segunda(8.5) + 2 * 86_400
        #expect(devida(quarta + 1_800) == .rodar(quarta))
        #expect(devida(quarta + 6 * 3_600) == .perdida(quarta))
        // No sábado, a última foi a de sexta.
        let sexta = segunda(8.5) + 4 * 86_400
        #expect(devida(segunda(10) + 5 * 86_400) == .perdida(sexta))
        // Um ano depois do último horário, a conta não passa por todos os que vieram.
        #expect(devida(sexta + 365 * 86_400, desde: .distantPast) != nil)
    }

    @Test func aSemanaTemUmDiaDeTolerancia() throws {
        let sexta = segunda(17) + 4 * 86_400
        let semana = AjustesDosMomentos.semanaPadrao
        #expect(devida(sexta + 86_400, semana, tolerancia: 86_400) == .rodar(sexta))
        #expect(devida(sexta + 86_401, semana, tolerancia: 86_400) == .perdida(sexta))
        // Um dia que não existe nunca roda.
        #expect(try devida(sexta + 86_400, ExpressaoCron("0 9 30 2 *")) == nil)
    }

    // MARK: Preparação

    private func reuniao(
        _ titulo: String = "Reunião com a Acme", comeca hora: Double = 14, participantes: [String] = ["Ana"], diaInteiro: Bool = false
    ) -> Compromisso {
        Compromisso(titulo: titulo, inicio: segunda(hora), fim: segunda(hora + 1), diaInteiro: diaInteiro, participantes: participantes)
    }

    private func proxima(
        _ compromissos: [Compromisso], _ agora: Double, preparadas: [String: Date] = [:], silenciadas: [String: Date] = [:],
        ajustes: AjustesDosMomentos = AjustesDosMomentos()
    ) throws -> Compromisso? {
        Preparacoes.proxima(
            compromissos, agora: segunda(agora), janela: try AjustesDaIniciativa(), ajustes: ajustes, preparadas: preparadas,
            silenciadas: silenciadas, fuso: saoPaulo
        )
    }

    @Test func aPreparacaoComecaUmaAntecedenciaAntesEAcabaNoInicio() throws {
        let compromisso = reuniao()
        #expect(try proxima([compromisso], 12.99) == nil)
        #expect(try proxima([compromisso], 13) == compromisso)
        #expect(try proxima([compromisso], 13.99) == compromisso)
        #expect(try proxima([compromisso], 14) == nil)
        #expect(try proxima([compromisso], 12, ajustes: AjustesDosMomentos(antecedenciaEmMinutos: 120)) == compromisso)
    }

    @Test func soPreparaQuemTemParticipanteHoraDeRelogioEJanela() throws {
        #expect(try proxima([reuniao(participantes: [])], 13.5) == nil)
        #expect(try proxima([reuniao(diaInteiro: true)], 13.5) == nil)
        // A das 7h e a das 20h começam fora do horário das 8h às 20h, mesmo com a preparação dentro dele.
        #expect(try proxima([reuniao(comeca: 7)], 6.5) == nil)
        #expect(try proxima([reuniao(comeca: 20)], 19.5) == nil)
        #expect(try proxima([reuniao(comeca: 8)], 7.5) != nil)
    }

    @Test func umaVezSoSilencioELimiteDoDia() throws {
        let compromisso = reuniao("Daily")
        let preparada = [Preparacoes.marca(compromisso): segunda(13)]
        #expect(try proxima([compromisso], 13.5, preparadas: preparada) == nil)
        // Outra ocorrência da mesma série tem outra marca.
        #expect(try proxima([reuniao("Daily", comeca: 14.5)], 13.9, preparadas: preparada) != nil)

        let ate = segunda(13.5)
        #expect(try proxima([compromisso], 13.4, silenciadas: ["daily": ate]) == nil)
        #expect(try proxima([compromisso], 13.5, silenciadas: ["daily": ate]) == compromisso)

        let hoje = Dictionary(uniqueKeysWithValues: (1...4).map { ("hoje \($0)", segunda(Double($0) + 8)) })
        #expect(try proxima([compromisso], 13.5, preparadas: hoje) == nil)
        #expect(try proxima([compromisso], 13.5, preparadas: hoje, ajustes: AjustesDosMomentos(preparacoesPorDia: 5)) == compromisso)
        // As de ontem não contam.
        #expect(try proxima([compromisso], 13.5, preparadas: hoje.mapValues { $0 - 86_400 }) == compromisso)
    }

    @Test func aPrimeiraEAMaisCedoEAOrdemDaEntradaNaoImporta() throws {
        let cedo = reuniao("Cedo", comeca: 14), tarde = reuniao("Tarde", comeca: 14.2)
        #expect(try proxima([tarde, cedo], 13.4) == cedo && proxima([cedo, tarde], 13.4) == cedo)
        // A que já foi preparada dá a vez à seguinte.
        #expect(try proxima([cedo, tarde], 13.4, preparadas: [Preparacoes.marca(cedo): segunda(13.3)]) == tarde)
    }

    @Test func aMarcaEASerie() {
        #expect(Preparacoes.marca(reuniao()) == "1798477200 Reunião com a Acme")
        #expect(Preparacoes.serie("  Daily ") == "daily" && Preparacoes.serie("DAILY") == "daily")
        #expect(Preparacoes.serie("Reunião  com\ta ACME") == "reuniao com a acme")
        #expect(Preparacoes.serie("Daily") != Preparacoes.serie("Daily de produto"))
    }

    /// Task 4.5 — Property 10: cada horário de Momento roda uma vez, na hora (Req 4.2, 4.3).
    @Test func cadaHorarioDeMomentoRodaUmaVezNaHora() throws {
        let crons = [
            try ExpressaoCron("30 8 * * 1-5"),
            try ExpressaoCron("0 18 * * 1-5"),
            try ExpressaoCron("0 17 * * 5"),
            try ExpressaoCron("15 10 * * *"),
        ]
        verificarPropriedade("Property 10: cada horário de Momento roda uma vez") { g in
            let cron = g.escolher(crons)
            let tolerancia = TimeInterval(g.escolher([1_800, 3 * 3_600, 24 * 3_600]))
            let inicio = segunda(0)
            let fim = inicio.addingTimeInterval(10 * 86_400)

            // Gera sequência estritamente crescente de passadas.
            var passadas: [Date] = []
            var cursor = inicio
            while cursor < fim {
                cursor = cursor.addingTimeInterval(TimeInterval(g.inteiro(em: 900...18_000)))
                passadas.append(cursor)
            }

            var desde = inicio
            var rodadas: [Date] = []
            var vistas: Set<Date> = []
            for agora in passadas {
                guard let ocorrencia = AgendaDosMomentos.devida(cron, desde: desde, agora: agora, tolerancia: tolerancia, fuso: saoPaulo) else {
                    continue
                }
                switch ocorrencia {
                case .rodar(let horario):
                    #expect(agora >= horario && agora.timeIntervalSince(horario) <= tolerancia, "semente \(g.semente): fora da janela")
                    #expect(vistas.insert(horario).inserted, "semente \(g.semente): rodou duas vezes \(horario)")
                    rodadas.append(horario)
                    desde = horario
                case .perdida(let horario):
                    #expect(agora.timeIntervalSince(horario) > tolerancia, "semente \(g.semente): perdida dentro da tolerância")
                    desde = horario
                }
            }

            // Toda ocorrência que teve alguma passada em [horario, horario + tolerancia] rodou exatamente uma vez
            // (a menos que uma ocorrência posterior já estivesse na vez nessa passada).
            var esperada = cron.proxima(depoisDe: inicio, fuso: saoPaulo)
            while let horario = esperada, horario <= fim {
                let proxima = cron.proxima(depoisDe: horario, fuso: saoPaulo)
                let caiuNaJanela = passadas.contains { p in
                    p >= horario && p <= horario.addingTimeInterval(tolerancia) && (proxima.map { p < $0 } ?? true)
                }
                if caiuNaJanela {
                    #expect(rodadas.contains(horario), "semente \(g.semente): não rodou \(horario)")
                }
                esperada = proxima
            }
        }
    }

    /// Task 4.6 — Property 11: preparação só para quem merece, uma vez (Req 6.1, 6.2, 6.5).
    @Test func preparacaoSoParaQuemMereceUmaVez() throws {
        let janela = try AjustesDaIniciativa()
        verificarPropriedade("Property 11: preparação só para quem merece, uma vez") { g in
            let compromissos = g.compromissosGerados(base: segunda(0), fuso: saoPaulo, quantidade: 2...14)
            let ajustes = AjustesDosMomentos(antecedenciaEmMinutos: g.escolher([30, 60, 90]), preparacoesPorDia: g.inteiro(em: 1...5))

            // Passadas a cada 15 minutos por 4 dias.
            var preparadas: [String: Date] = [:]
            var vezesPorMarca: [String: Int] = [:]
            var porDia: [Date: Int] = [:]
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = saoPaulo

            let inicio = segunda(0)
            for passo in 0..<(4 * 24 * 4) {
                let agora = inicio.addingTimeInterval(TimeInterval(passo * 900))
                while let proxima = Preparacoes.proxima(
                    compromissos, agora: agora, janela: janela, ajustes: ajustes,
                    preparadas: preparadas, silenciadas: [:], fuso: saoPaulo
                ) {
                    let marca = Preparacoes.marca(proxima)
                    #expect(!proxima.diaInteiro && !proxima.participantes.isEmpty, "semente \(g.semente): inelegível")
                    #expect(janela.dentro(proxima.inicio, fuso: saoPaulo), "semente \(g.semente): fora da janela")
                    #expect(agora >= proxima.inicio.addingTimeInterval(-ajustes.antecedencia) && agora < proxima.inicio, "semente \(g.semente): fora da antecedência")
                    vezesPorMarca[marca, default: 0] += 1
                    #expect(vezesPorMarca[marca] == 1, "semente \(g.semente): preparada mais de uma vez")
                    preparadas[marca] = agora
                    let dia = cal.startOfDay(for: agora)
                    porDia[dia, default: 0] += 1
                    #expect(porDia[dia]! <= ajustes.preparacoesPorDia, "semente \(g.semente): passou do limite diário")
                }
            }
        }
    }
}

@Suite struct MemoriaDaIniciativaTests {
    @Test func guardaAsChamadasDeDoisMesesEEncurtaOResumoDasAntigas() {
        var memoria = MemoriaDaIniciativa()
        let comprido = String(repeating: "x", count: 1_000)
        for numero in 0..<(MemoriaDaIniciativa.maximoDeChamadas + 10) {
            memoria.chamou(Chamada(conversa: UUID(), titulo: "c\(numero)", resumo: comprido, quando: segundaAs13))
        }
        #expect(MemoriaDaIniciativa.maximoDeChamadas == 200 && memoria.chamadas.count == 200)
        #expect(memoria.chamadas.first?.titulo == "c10" && memoria.chamadas.last?.titulo == "c209")
        // As 50 mais novas guardam o resumo inteiro. As outras 150, só o começo.
        #expect(memoria.chamadas.suffix(50).allSatisfy { $0.resumo == comprido })
        #expect(memoria.chamadas.dropLast(50).allSatisfy { $0.resumo == String(comprido.prefix(400)) })
    }

    @Test func soAsChamadasLivresContamNoDia() {
        var memoria = MemoriaDaIniciativa()
        let momentos: [Momento?] = [nil, .livre, .manha, .reuniao, .fimDoDia, .semana]
        for momento in momentos {
            memoria.chamou(Chamada(conversa: UUID(), titulo: "c", resumo: "r", quando: segundaAs13, momento: momento))
        }
        memoria.chamou(Chamada(conversa: UUID(), titulo: "outro dia", resumo: "r", quando: segundaAs13 + 86_400))
        #expect(memoria.chamadas.map(\.livre) == [true, true, false, false, false, false, true])
        #expect(memoria.chamadas(noDiaDe: segundaAs13, fuso: saoPaulo) == 2)
        #expect(memoria.chamadas(noDiaDe: segundaAs13 + 86_400, fuso: saoPaulo) == 1)
    }

    @Test func oArquivoDeUmaVersaoAnteriorAbreComOsCamposNovosVazios() throws {
        let conversa = UUID()
        let antigo = """
        {"ligada": true, "ultima": 800000000, "conhecidas": ["agenda:1"], "motivo": "Nada mudou.",
         "chamadas": [{"conversa": "\(conversa.uuidString)", "titulo": "Preparei", "resumo": "r", "quando": 800000100, "dispensada": true}]}
        """
        let memoria = try JSONDecoder().decode(MemoriaDaIniciativa.self, from: Data(antigo.utf8))
        #expect(memoria.ligada && memoria.conhecidas == ["agenda:1"] && memoria.motivo == "Nada mudou." && memoria.falha == nil)
        let chamada = try #require(memoria.chamadas.first)
        #expect(chamada.conversa == conversa && chamada.dispensada && chamada.momento == nil && chamada.livre)
        #expect(memoria.momentos.isEmpty && memoria.preparadas.isEmpty && memoria.seriesSilenciadas.isEmpty)
        #expect(memoria.padroesSugeridos.isEmpty && memoria.aprendizadoDesde == nil)
    }

    @Test func osCamposNovosVoltamDoArquivoComoForam() throws {
        var memoria = MemoriaDaIniciativa()
        memoria.ligada = true
        memoria.momentos = [
            .manha: EstadoDoMomento(ligado: true, ligadoEm: segundaAs13, ultimaOcorrencia: segundaAs13, tentativas: 1, motivo: "Sem nada.", falha: "caiu"),
            .semana: EstadoDoMomento(),
        ]
        memoria.preparadas = ["1798477200 Reunião com a Acme": segundaAs13]
        memoria.seriesSilenciadas = ["daily": segundaAs13 + 30 * 86_400]
        memoria.padroesSugeridos = ["resuma emails"]
        memoria.aprendizadoDesde = segundaAs13
        memoria.chamou(Chamada(conversa: UUID(), titulo: "Fechamento", resumo: "r", quando: segundaAs13, momento: .fimDoDia))
        let dados = try JSONEncoder().encode(memoria)
        #expect(try JSONDecoder().decode(MemoriaDaIniciativa.self, from: dados) == memoria)
        // No arquivo, os Momentos são um objeto pelo nome, e não uma lista de pares.
        let arquivo = try #require(JSONSerialization.jsonObject(with: dados) as? [String: Any])
        #expect((arquivo["momentos"] as? [String: Any])?.keys.sorted() == ["manha", "semana"])
    }
}
