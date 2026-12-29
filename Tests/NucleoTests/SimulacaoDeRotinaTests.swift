import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

private let fusoFixo = TimeZone(identifier: "America/Sao_Paulo")!

/// Um campo de cron, só nas formas que o gerador usa: `*`, `*/n`, um número ou uma lista.
private func aceita(_ campo: Substring, _ valor: Int) -> Bool {
    if campo == "*" { return true }
    if campo.hasPrefix("*/") { return valor % Int(campo.dropFirst(2))! == 0 }
    return campo.split(separator: ",").contains { Int($0) == valor }
}

/// Modelo de referência do cron, minuto a minuto, sem usar `ExpressaoCron`. O gerador nunca restringe o dia do mês e o
/// da semana juntos.
private func roda(_ cron: String, em data: Date) -> Bool {
    var calendario = Calendar(identifier: .gregorian)
    calendario.timeZone = fusoFixo
    let agora = calendario.dateComponents([.minute, .hour, .day, .month, .weekday], from: data)
    let campos = cron.split(separator: " ")
    return aceita(campos[0], agora.minute!) && aceita(campos[1], agora.hour!) && aceita(campos[2], agora.day!)
        && aceita(campos[3], agora.month!) && aceita(campos[4], agora.weekday! - 1)
}

extension Gerador {
    /// Os três tipos, crons válidos e inválidos, com e sem repetição, com e sem data de fim.
    mutating func pedidoDeRotina(agora: Date) -> PedidoDeRotina {
        let minuto = escolher(["0", "15", "30", "7", "0", "30", "0,30", "*/15", "*/30", "*/45", "*"])
        let hora = escolher(["9", "14", "23", "0", "8,18", "9", "14", "*", "*/2"])
        let dia = escolher(["*", "*", "*", "*", "*", "*", "1", "15", "31"])
        let mes = escolher(["*", "*", "*", "*", "*", "*", "2", "10"])
        let semana = dia == "*" ? escolher(["*", "1", "5", "0,6"]) : "*"
        var cron = "\(minuto) \(hora) \(dia) \(mes) \(semana)"
        if logico(chance: 0.12) { cron = escolher(["", "todo dia", "61 9 * * *", "0 9 * *", "0 9 30 2 *"]) }
        return PedidoDeRotina(
            tipo: escolher([Rotina.Tipo.lembrete, .alerta, .pesquisa]),
            titulo: logico(chance: 0.04) ? "" : "rotina \(termosDoAcervo(1...2))",
            objetivo: logico(chance: 0.04) ? "" : "procurar novidades", cron: cron, umaVez: logico(chance: 0.25),
            fim: logico(chance: 0.3) ? agora.addingTimeInterval(TimeInterval(inteiro(em: -2...90)) * 86_400) : nil
        )
    }
}

struct SimulacaoDeRotinaTests {
    /// Property 18: a Simulação de uma Rotina é a do Agendador.
    @Test func propriedade18ASimulacaoDeUmaRotinaEhADoAgendador() async throws {
        var recusadas = 0
        var aceitas = 0
        try await verificarPropriedadeAsync("Property 18: a Simulação de uma Rotina é a do Agendador", iteracoes: 300) { g in
            let agora = Gerador.instanteDoAcervo
            let limites = LimitesDasRotinas(
                intervaloMinimo: g.escolher([1, 1, 30, 60]), expiraEmDias: g.escolher([7, 30, 30]), ativas: 3, execucoesPorDia: 24
            )
            let existentes = try (0..<g.inteiro(em: 0...3)).map { _ in
                try Rotina(
                    tipo: .lembrete, titulo: "já existe", objetivo: "", cron: ExpressaoCron("0 9 * * *"), umaVez: false,
                    origem: .pedido, criada: agora
                )
            }
            let arquivo = RotinasFalsas(existentes)
            let agendador = Agendador(
                arquivo: arquivo, limites: limites, notificar: { _, _ in true }, agora: { agora }, fuso: { fusoFixo }
            )
            let pedido = g.pedidoDeRotina(agora: agora)
            let contexto = ContextoDaSimulacao(
                conversa: UUID(), porteiro: Porteiro.Contexto(conversa: UUID(), leuPessoal: false),
                pasta: URL(fileURLWithPath: "/Users/voce/projeto"), capacidades: [.rotinas]
            )

            let texto = try await simuladorDeTeste(agendador: agendador, agora: agora).simular(.rotina(pedido), em: contexto)

            let semente: Comment = "semente \(g.semente), \(pedido)"
            var montada: Rotina?
            var motivo: String?
            do { montada = try await agendador.montar(pedido, suas: "", origem: .pedido) } catch { motivo = "\(error)" }
            #expect(arquivo.rotinas == existentes, semente)
            #expect(texto.hasPrefix(Simulador.comeco) && texto.hasSuffix(Simulador.fim), semente)
            guard let montada else {
                recusadas += 1
                #expect(texto.contains("Encaminhamento: seria recusada"), semente)
                #expect(texto.contains(motivo ?? "sem motivo"), semente)
                #expect(!texto.contains("Próximas vezes"), semente)
                return
            }
            aceitas += 1
            #expect(!texto.contains("seria recusada"), semente)
            #expect(texto.contains("fica criada na hora, com Desfazer"), semente)
            #expect(texto.contains("aparece um cartão"), semente)

            let cron = try ExpressaoCron(pedido.cron)
            let expira = montada.expira(limites)
            var proximas: [String] = []
            var desde = agora
            while proximas.count < 3, let proxima = cron.proxima(depoisDe: desde, fuso: fusoFixo),
                  expira.map({ proxima <= $0 }) ?? true {
                proximas.append("\(Instrucoes.dia(proxima, fuso: fusoFixo)), \(Instrucoes.hora(proxima, fuso: fusoFixo))")
                desde = proxima
                if pedido.umaVez { break }
            }
            #expect(texto.contains("Próximas vezes: \(proximas.joined(separator: "; "))."), semente)

            var minuto = Date(timeIntervalSince1970: (agora.timeIntervalSince1970 / 60).rounded(.down) * 60 + 60)
            var vezes = 0
            while minuto <= agora.addingTimeInterval(86_400) {
                if roda(pedido.cron, em: minuto), expira.map({ minuto <= $0 }) ?? true {
                    vezes += 1
                    if pedido.umaVez { break }
                }
                minuto += 60
            }
            let esperado = vezes == 1 ? "1 vez" : "\(vezes) vezes"
            #expect(texto.contains("roda sozinha neste Mac, \(esperado) nas próximas 24 horas."), semente)
            #expect(texto.contains("Pode custar: usa o plano do Claude a cada vez.") == pedido.tipo.usaOClaude, semente)
            #expect(texto.contains("Pode custar: não usa o plano do Claude.") == !pedido.tipo.usaOClaude, semente)
        }
        #expect(recusadas > 30)
        #expect(aceitas > 100)
    }
}
