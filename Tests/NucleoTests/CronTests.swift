import Foundation
import Testing
@testable import Dominio

@Suite struct CronTests {
    static let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!
    /// Tem horário de verão: em 2027, pula 14/3 das 2h às 3h e repete 7/11 da 1h às 2h.
    static let novaYork = TimeZone(identifier: "America/New_York")!

    private func data(_ texto: String, _ fuso: TimeZone = saoPaulo) throws -> Date {
        try Date(texto, strategy: Date.ISO8601FormatStyle(timeZone: fuso).year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false))
    }

    private func seguidas(_ cron: String, de: String, _ quantas: Int, _ fuso: TimeZone = saoPaulo) throws -> [String] {
        let cron = try ExpressaoCron(cron)
        var (atual, lista) = (try data(de, fuso), [String]())
        for _ in 0..<quantas {
            guard let proxima = cron.proxima(depoisDe: atual, fuso: fuso) else { break }
            #expect(proxima > atual)
            atual = proxima
            lista.append(proxima.formatted(Date.ISO8601FormatStyle(timeZone: fuso).year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false)))
        }
        return lista
    }

    // 28/12/2026 é uma segunda-feira.
    @Test(arguments: [
        ("0 9 * * *", "2026-12-28 08:59:59", "2026-12-28 09:00:00"),
        // No próprio horário, é a seguinte.
        ("0 9 * * *", "2026-12-28 09:00:00", "2026-12-29 09:00:00"),
        ("*/30 * * * *", "2026-12-28 09:10:05", "2026-12-28 09:30:00"),
        ("0,45 8-10/2 * * *", "2026-12-28 08:45:00", "2026-12-28 10:00:00"),
        ("0 9 * * 1-5", "2027-01-01 10:00:00", "2027-01-04 09:00:00"),
        ("0 9 * * 0", "2026-12-28 09:00:00", "2027-01-03 09:00:00"),
        ("0 9 * * 7", "2026-12-28 09:00:00", "2027-01-03 09:00:00"),
        ("0 9 * * 5-7", "2027-01-02 09:00:00", "2027-01-03 09:00:00"),
        ("30 23 31 * *", "2027-01-31 23:30:00", "2027-03-31 23:30:00"),
        ("0 9 28 12 *", "2026-12-28 13:00:00", "2027-12-28 09:00:00"),
        ("  0  9 * *   1 ", "2026-12-28 10:00:00", "2027-01-04 09:00:00"),
        // 2100 não é bissexto.
        ("0 0 29 2 *", "2026-12-28 00:00:00", "2028-02-29 00:00:00"),
        ("0 0 29 2 *", "2096-02-29 00:00:00", "2104-02-29 00:00:00"),
    ])
    func achaAProxima(_ cron: String, _ de: String, _ esperada: String) throws {
        #expect(try seguidas(cron, de: de, 1) == [esperada])
    }

    @Test func diaDoMesEDaSemanaCombinamComOu() throws {
        #expect(try seguidas("0 9 1 * 1", de: "2026-12-28 10:00:00", 3) == ["2027-01-01 09:00:00", "2027-01-04 09:00:00", "2027-01-11 09:00:00"])
    }

    @Test func aHoraPuladaRodaLogoDepoisEUmaVezSo() throws {
        #expect(try seguidas("30 2 * * *", de: "2027-03-13 03:00:00", 2, Self.novaYork) == ["2027-03-14 03:30:00", "2027-03-15 02:30:00"])
        #expect(try seguidas("*/30 * * * *", de: "2027-03-14 01:00:00", 4, Self.novaYork)
            == ["2027-03-14 01:30:00", "2027-03-14 03:00:00", "2027-03-14 03:30:00", "2027-03-14 04:00:00"])
    }

    @Test func aHoraRepetidaRodaNaPrimeiraVez() throws {
        let cron = try ExpressaoCron("30 1 * * *")
        let primeira = try #require(cron.proxima(depoisDe: try data("2027-11-06 12:00:00", Self.novaYork), fuso: Self.novaYork))
        // 1h30 ainda no horário de verão, quatro horas atrás de UTC.
        #expect(primeira == Date(timeIntervalSince1970: try data("2027-11-07 05:30:00", .gmt).timeIntervalSince1970))
        #expect(cron.proxima(depoisDe: primeira, fuso: Self.novaYork) == (try data("2027-11-08 01:30:00", Self.novaYork)))
    }

    @Test(arguments: ["0 9 30 2 *", "0 9 31 4,6,9,11 *"])
    func umDiaQueNaoExisteNuncaRoda(_ cron: String) throws { #expect(try seguidas(cron, de: "2026-12-28 00:00:00", 1) == []) }

    @Test(arguments: [
        "", "0 9 * *", "0 9 * * * *", "60 * * * *", "* 24 * * *", "0 9 0 * *", "0 9 32 * *", "0 9 * 13 *", "0 9 * * 8", "0 9 * * SEG",
        "5/15 * * * *", "*/0 * * * *", "10-5 * * * *", "1,,2 * * * *", "-1 * * * *", "1- * * * *", "0 9 L * *", "0 ٩ * * *", "@daily",
    ])
    func recusaOQueNaoEntende(_ cron: String) { #expect(throws: ExpressaoCron.Invalida.self) { try ExpressaoCron(cron) } }

    @Test(arguments: [
        ("0 9 * * *", 1440), ("*/30 * * * *", 30), ("0,20 * * * *", 20), ("0 */2 * * *", 120), ("* * * * *", 1), ("0 9,18 * * 1", 540),
        // A virada do dia também conta.
        ("0,45 0,23 * * *", 15), ("*/7 * * * *", 4),
    ])
    func menorIntervalo(_ cron: String, _ minutos: Int) throws { #expect(try ExpressaoCron(cron).menorIntervalo == minutos) }

    @Test(arguments: [
        ("0 9 * * *", "todo dia às 9h"), ("30 18 * * 1-5", "de segunda a sexta às 18h30"), ("0 1 * * 2", "toda terça à 1h"),
        ("5 9,12 * * 0,6", "todo sábado e domingo às 9h05 e 12h05"), ("0 9 * * 0", "todo domingo às 9h"),
        ("0 9 * * 0,1,3", "toda segunda, quarta e domingo às 9h"), ("0 9 1 * *", "dia 1 de cada mês às 9h"),
        ("0 9 5,20 1 *", "dias 5 e 20 de janeiro às 9h"), ("0 9 1 * 1", "dia 1 de cada mês e toda segunda às 9h"),
        ("0 9 */2 * *", "16 dias por mês às 9h"), ("0 9 * 1,2 1", "toda segunda em janeiro e fevereiro às 9h"),
        ("*/30 * * * *", "a cada 30 minutos"), ("0 * * * *", "de hora em hora"), ("0 */2 * * *", "a cada 2 horas"),
        ("*/30 9-17 * * 1-5", "de segunda a sexta, a cada 30 minutos, das 9h às 17h30"), ("15 * * * *", "de hora em hora, das 0h15 às 23h15"),
        ("0 8,9,12,18,20 * * *", "todo dia, 5 vezes por dia, das 8h às 20h"),
    ])
    func descreveEmPortugues(_ cron: String, _ esperado: String) throws { #expect(try ExpressaoCron(cron).descricao == esperado) }

    @Test func umaDataViraOCronDaqueleMinuto() throws {
        let quando = try data("2027-03-05 18:30:00")
        let cron = ExpressaoCron(em: quando, fuso: Self.saoPaulo)
        #expect(cron.texto == "30 18 5 3 *")
        #expect(try cron == ExpressaoCron(cron.texto))
        #expect(cron.proxima(depoisDe: quando.addingTimeInterval(-60), fuso: Self.saoPaulo) == quando)
    }

    @Test func noArquivoEUmTexto() throws {
        let cron = try ExpressaoCron("0 9 * * 1")
        let dados = try JSONEncoder().encode([cron])
        #expect(String(decoding: dados, as: UTF8.self) == #"["0 9 * * 1"]"#)
        #expect(try JSONDecoder().decode([ExpressaoCron].self, from: dados) == [cron])
        #expect(throws: (any Error).self) { try JSONDecoder().decode([ExpressaoCron].self, from: Data(#"["9h"]"#.utf8)) }
    }
}
