import Foundation
import Testing
@testable import Dominio

@Suite struct PeriodoTests {
    private let calendario: Calendar = {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "America/Cuiaba")!
        return calendario
    }()

    /// Terça-feira, 29 de dezembro de 2026, 15h30.
    private var agora: Date { calendario.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 15, minute: 30))! }

    private func dias(_ pergunta: String) -> String? {
        guard let periodo = Periodo.de(pergunta, agora: agora, calendario: calendario) else { return nil }
        func texto(_ data: Date) -> String {
            let partes = calendario.dateComponents([.year, .month, .day, .hour], from: data)
            return "\(partes.year!)-\(partes.month!)-\(partes.day!)" + (partes.hour == 0 ? "" : "T\(partes.hour!)")
        }
        return "\(texto(periodo.start)) \(texto(periodo.end))"
    }

    @Test(arguments: [
        ("o que tenho hoje?", "2026-12-29 2026-12-30"),
        ("O que tenho AMANHÃ?", "2026-12-30 2026-12-31"),
        ("e depois de amanhã", "2026-12-31 2027-1-1"),
        ("quem me escreveu ontem?", "2026-12-28 2026-12-29"),
        ("anteontem teve reunião?", "2026-12-27 2026-12-28"),
        ("como está esta semana", "2026-12-28 2027-1-4"),
        ("compromissos da semana que vem", "2027-1-4 2027-1-11"),
        ("próxima semana", "2027-1-4 2027-1-11"),
        ("o que fiz semana passada", "2026-12-21 2026-12-28"),
        ("tenho algo na sexta?", "2027-1-1 2027-1-2"),
        ("terça-feira estou livre?", "2026-12-29 2026-12-30"),
        ("reunião de segunda-feira", "2027-1-4 2027-1-5"),
        ("com quem falei segunda passada", "2026-12-28 2026-12-29"),
        ("e na última terça", "2026-12-22 2026-12-23"),
        ("festa de sábado", "2027-1-2 2027-1-3"),
        ("dia 15/01 tenho o quê", "2027-1-15 2027-1-16"),
        ("20/12 onde eu estava", "2026-12-20 2026-12-21"),
        ("3/2/27", "2027-2-3 2027-2-4"),
        ("consulta em 15 de janeiro", "2027-1-15 2027-1-16"),
        ("foi em 1º de março de 2026?", "2026-3-1 2026-3-2"),
    ])
    func reconheceODiaDaPergunta(_ pergunta: String, _ esperado: String) {
        #expect(dias(pergunta) == esperado)
    }

    @Test(arguments: [
        "segunda via do boleto", "na segunda via da fatura", "quinta parcela do carro", "quando vence o seguro?",
        "versão 1/2/3 do contrato", "31/02 existe?", "acesso 24/7", "",
    ])
    func naoInventaData(_ pergunta: String) {
        #expect(dias(pergunta) == nil)
    }

    @Test(arguments: [
        ("entre em https://zoom.us/j/123?pwd=SEGREDO agora", "entre em zoom.us agora"),
        ("Redefina (https://conta.exemplo.com/reset/abc123).", "Redefina (conta.exemplo.com"),
        ("veja www.exemplo.com.br/a?utm=1 e http://u:senha@interno:8080/x", "veja exemplo.com.br e interno"),
        ("sem link nenhum", "sem link nenhum"),
    ])
    func doLinkFicaSoOSite(_ texto: String, _ esperado: String) {
        #expect(Links.soSite(texto).hasPrefix(esperado))
        for segredo in ["SEGREDO", "abc123", "senha", "utm"] { #expect(!Links.soSite(texto).contains(segredo)) }
    }
}
