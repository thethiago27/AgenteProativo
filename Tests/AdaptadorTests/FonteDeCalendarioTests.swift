import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct FonteDeCalendarioTests {
    private let calendario: Calendar = {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "America/Cuiaba")!
        return calendario
    }()

    private func em(_ mes: Int, _ dia: Int, _ hora: Int = 0, _ minuto: Int = 0, ano: Int = 2026) -> Date {
        calendario.date(from: DateComponents(year: ano, month: mes, day: dia, hour: hora, minute: minuto))!
    }

    /// Lê como o EventKit: devolve o que encosta no intervalo.
    private func fonte(_ compromissos: [Compromisso], acesso: AcessoAoCalendario = .liberado) -> FonteDeCalendario {
        let agora = em(12, 29, 15)
        return FonteDeCalendario(
            acesso: { acesso },
            ler: { periodo in compromissos.filter { $0.inicio < periodo.end && $0.fim >= periodo.start } },
            calendario: calendario, agora: { agora }
        )
    }

    private func ler(_ fonte: FonteDeCalendario) async throws -> [String: Documento] {
        var documentos: [String: Documento] = [:]
        for origem in try await fonte.origens() { documentos[origem.id] = try await fonte.documentos(de: origem).first }
        return documentos
    }

    @Test func umDocumentoPorDiaEmOrdemComOQueInteressa() async throws {
        let documentos = try await ler(fonte([
            Compromisso(titulo: "Dentista", inicio: em(12, 30, 14), fim: em(12, 30, 15), local: "Rua das Flores, 10"),
            Compromisso(
                titulo: "Reunião", inicio: em(12, 30, 9, 30), fim: em(12, 30, 10),
                notas: "Entrar em https://zoom.us/j/1?pwd=SEGREDO\n\nLevar o contrato", participantes: ["Ana", "Rui"], calendario: "Trabalho"
            ),
            Compromisso(titulo: "Feriado local", inicio: em(12, 30), fim: em(12, 30, 23, 59), diaInteiro: true),
        ]))

        #expect(documentos.keys.sorted() == ["agenda:2026-12-30"])
        let dia = try #require(documentos["agenda:2026-12-30"])
        #expect(dia.titulo == "Agenda de quarta-feira, 30 de dezembro de 2026")
        #expect(dia.texto == """
            Dia inteiro: Feriado local

            09:30 às 10:00: Reunião. Com: Ana, Rui. Calendário: Trabalho. Notas: Entrar em zoom.us Levar o contrato

            14:00 às 15:00: Dentista. Local: Rua das Flores, 10
            """)
        #expect(dia.tipo == .evento && dia.escopo == Escopo.pessoal && dia.data == em(12, 30))
    }

    @Test func eventoRepetidoEDeVariosDiasApareceEmCadaDia() async throws {
        let documentos = try await ler(fonte([
            Compromisso(titulo: "Academia", inicio: em(12, 28, 7), fim: em(12, 28, 8)),
            Compromisso(titulo: "Academia", inicio: em(1, 4, 7, ano: 2027), fim: em(1, 4, 8, ano: 2027)),
            Compromisso(titulo: "Viagem", inicio: em(12, 30), fim: em(1, 1, ano: 2027), diaInteiro: true),
            // Termina à meia-noite: não pertence ao dia 28.
            Compromisso(titulo: "Festa", inicio: em(12, 26, 20), fim: em(12, 27)),
            Compromisso(titulo: "Plantão", inicio: em(12, 27, 22), fim: em(12, 28, 6)),
            Compromisso(titulo: "Lembrete", inicio: em(12, 29, 9), fim: em(12, 29, 9)),
        ]))

        #expect(documentos.mapValues(\.texto) == [
            "agenda:2026-12-26": "De 26/12 20:00 a 27/12 00:00: Festa",
            "agenda:2026-12-27": "De 27/12 22:00 a 28/12 06:00: Plantão",
            "agenda:2026-12-28": "De 27/12 22:00 a 28/12 06:00: Plantão\n\n07:00 às 08:00: Academia",
            "agenda:2026-12-29": "09:00: Lembrete",
            "agenda:2026-12-30": "De 30/12 a 31/12, dia inteiro: Viagem",
            "agenda:2026-12-31": "De 30/12 a 31/12, dia inteiro: Viagem",
            "agenda:2027-01-04": "07:00 às 08:00: Academia",
        ])
    }

    /// O Calendário do Mac para de responder a quem o consulta muitas vezes seguidas.
    @Test func leOCalendarioUmaVezPorPassada() async throws {
        let agora = em(12, 29, 15)
        let muitos = (0..<40).map { Compromisso(titulo: "Dia \($0)", inicio: agora + Double($0) * 86400, fim: agora + Double($0) * 86400 + 60) }
        let leituras = Mutex(0)
        let fonte = FonteDeCalendario(
            acesso: { .liberado },
            ler: { _ in leituras.withLock { $0 += 1; return $0 == 1 ? muitos : [] } },
            calendario: calendario, agora: { agora }
        )
        #expect(try await ler(fonte).count == 40)
        #expect(leituras.withLock { $0 } == 1)
        // Um dia que não foi lido não pode virar um dia vazio.
        await #expect(throws: FonteIndisponivel.self) { try await fonte.documentos(de: Origem(id: "agenda:2020-01-01", assinatura: "")) }
    }

    @Test func soMudaAAssinaturaDoDiaQueMudou() async throws {
        let fixo = Compromisso(titulo: "Fixo", inicio: em(12, 30, 9), fim: em(12, 30, 10))
        var movel = Compromisso(titulo: "Móvel", inicio: em(12, 31, 9), fim: em(12, 31, 10))
        let antes = try await fonte([fixo, movel]).origens()
        movel.fim = em(12, 31, 11)
        let depois = try await fonte([fixo, movel]).origens()

        #expect(antes[0] == depois[0])
        #expect(antes[1].id == depois[1].id && antes[1].assinatura != depois[1].assinatura)
    }

    @Test func foraDaJanelaDeUmAnoNaoEntra() async throws {
        let origens = try await fonte([
            Compromisso(titulo: "Antigo", inicio: em(12, 1, 9, ano: 2025), fim: em(12, 1, 10, ano: 2025)),
            // Começou antes da janela e continua dentro dela.
            Compromisso(titulo: "Longo", inicio: em(12, 1, ano: 2025), fim: em(12, 30, ano: 2025), diaInteiro: true),
        ]).origens()
        #expect(origens.map(\.id) == ["agenda:2025-12-29"])
    }

    @Test func semPermissaoNaoApagaENegadaEsquece() async throws {
        let compromisso = [Compromisso(titulo: "x", inicio: em(12, 30, 9), fim: em(12, 30, 10))]
        #expect(try await fonte(compromisso, acesso: .negado).origens().isEmpty)
        await #expect(throws: FonteIndisponivel.self) { try await fonte(compromisso, acesso: .naoPerguntado).origens() }
    }
}
