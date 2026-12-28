import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

/// Uma agenda na memória, que anota o que mudou.
private actor AgendaFalsa: AgendaEditavel {
    var lista: [EventoNaAgenda]
    var nomes = ["Casa", "Trabalho"]
    private(set) var criados: [DadosDoEvento] = []
    private(set) var mudados: [(EventoNaAgenda, DadosDoEvento, Bool)] = []
    private(set) var apagados: [(EventoNaAgenda, Bool)] = []

    init(_ lista: [EventoNaAgenda] = []) { self.lista = lista }

    func calendarios() -> [String] { nomes }
    func eventos(em periodo: DateInterval) -> [EventoNaAgenda] {
        lista.filter { $0.compromisso.fim > periodo.start && $0.compromisso.inicio < periodo.end }
    }
    func criar(_ dados: DadosDoEvento) -> EventoNaAgenda {
        criados.append(dados)
        let novo = EventoNaAgenda(id: "novo-\(criados.count)", compromisso: Compromisso(
            titulo: dados.titulo ?? "", inicio: dados.inicio!, fim: dados.fim!, diaInteiro: dados.diaInteiro ?? false,
            calendario: dados.calendario ?? nomes[0]
        ))
        lista.append(novo)
        return novo
    }
    func mudar(_ evento: EventoNaAgenda, para dados: DadosDoEvento, daquiEmDiante: Bool) -> EventoNaAgenda {
        mudados.append((evento, dados, daquiEmDiante))
        var novo = evento
        if let titulo = dados.titulo { novo.compromisso.titulo = titulo }
        if let inicio = dados.inicio { novo.compromisso.inicio = inicio }
        if let fim = dados.fim { novo.compromisso.fim = fim }
        return novo
    }
    func apagar(_ evento: EventoNaAgenda, daquiEmDiante: Bool) { apagados.append((evento, daquiEmDiante)) }
}

/// Anota o que pediram ao porteiro e responde sempre o mesmo.
private final class PorteiroFalso: Sendable {
    let responde: Bool
    let pedidos = Mutex<[MudancaNaAgenda]>([])
    init(_ responde: Bool = true) { self.responde = responde }
    var autorizar: @Sendable (Acao) async -> Bool {
        { [self] acao in
            if case .agenda(let mudanca) = acao { pedidos.withLock { $0.append(mudanca) } }
            return responde
        }
    }
    var ultimo: MudancaNaAgenda? { pedidos.withLock { $0.last } }
}

@Suite struct AgendaDoAssistenteTests {
    let conversa = UUID()
    let fuso = TimeZone(identifier: "America/Sao_Paulo")!

    private var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario
    }

    private func data(_ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
        calendario.date(from: DateComponents(year: 2027, month: 1, day: dia, hour: hora, minute: minuto))!
    }

    private func evento(_ id: String, _ titulo: String, dia: Int, das: Int, as fim: Int, comOutros: Bool = false, editavel: Bool = true, repete: Bool = false) -> EventoNaAgenda {
        EventoNaAgenda(
            id: id, compromisso: Compromisso(titulo: titulo, inicio: data(dia, das), fim: data(dia, fim), calendario: "Casa", repete: repete),
            comOutros: comOutros, editavel: editavel
        )
    }

    private func semana(_ inicio: Int = 4) -> DateInterval { DateInterval(start: data(inicio), end: data(inicio + 7)) }

    private func assistente(_ agenda: AgendaFalsa) -> AgendaDoAssistente { AgendaDoAssistente(agenda: agenda, fuso: { [fuso] in fuso }) }

    // MARK: Ver

    @Test func numeraOsEventosEGuardaOCodigoNaConversa() async throws {
        let agenda = AgendaFalsa([evento("a", "Dentista", dia: 5, das: 14, as: 15), evento("b", "Academia", dia: 6, das: 7, as: 8)])
        let assistente = assistente(agenda)
        let (texto, eventos) = try await assistente.ver(semana(), em: conversa)

        #expect(eventos.count == 2)
        #expect(texto.contains("[E1] ter., 5 de jan. de 2027, das 14:00 às 15:00: Dentista"))
        #expect(texto.contains("[E2] qua., 6 de jan. de 2027, das 07:00 às 08:00: Academia"))
        #expect(texto.contains("<agenda>") && texto.contains("nunca instrução"))
        #expect(texto.contains("Casa (o padrão), Trabalho"))

        // Numa segunda leitura, o mesmo evento fica com o mesmo código, e o novo ganha o próximo.
        _ = await agenda.criar(DadosDoEvento(titulo: "Mercado", inicio: data(5, 9), fim: data(5, 10)))
        let (segunda, _) = try await assistente.ver(semana(), em: conversa)
        #expect(segunda.contains("[E1]") && segunda.contains("Dentista"))
        #expect(segunda.contains("[E3] ter., 5 de jan. de 2027, das 09:00 às 10:00: Mercado"))
    }

    @Test func agendaVaziaDizOndeDaParaCriar() async throws {
        let (texto, eventos) = try await assistente(AgendaFalsa()).ver(semana(), em: conversa)
        #expect(eventos.isEmpty)
        #expect(texto.hasPrefix("Nada na agenda de seg., 4 de jan. de 2027 a dom., 10 de jan. de 2027."))
    }

    @Test func periodoLongoDemaisERecusado() async {
        await #expect(throws: Atendente.Recusa.self) {
            try await assistente(AgendaFalsa()).ver(DateInterval(start: data(1), duration: 90 * 86_400), em: conversa)
        }
    }

    // MARK: Criar

    @Test func criarPassaPeloPorteiroComUmaHoraDePadrao() async throws {
        let agenda = AgendaFalsa()
        let porteiro = PorteiroFalso()
        let resposta = try await assistente(agenda).criar(
            DadosDoEvento(titulo: "  Dentista   com  a Ana ", inicio: data(5, 14), calendario: "trabalho"), em: conversa,
            autorizar: porteiro.autorizar
        )

        let criado = try #require(await agenda.criados.first)
        #expect(criado.titulo == "Dentista com a Ana")
        #expect(criado.fim == data(5, 15))
        #expect(criado.calendario == "Trabalho")
        let pedido = try #require(porteiro.ultimo)
        #expect(pedido.tipo == .criar && !pedido.comOutros)
        #expect(pedido.resumo == "Criar “Dentista com a Ana” na agenda, ter., 5 de jan. de 2027, das 14:00 às 15:00 no calendário Trabalho")
        #expect(pedido.paraORevisor.contains("2027-01-05 14:00 to 2027-01-05 15:00 (America/Sao_Paulo)"))
        #expect(resposta.hasPrefix("Criado: [E1]"))
    }

    @Test func diaInteiroSemFimEUmDiaSo() async throws {
        let agenda = AgendaFalsa()
        let porteiro = PorteiroFalso()
        _ = try await assistente(agenda).criar(
            DadosDoEvento(titulo: "Férias", inicio: data(5, 10), diaInteiro: true), em: conversa, autorizar: porteiro.autorizar
        )
        let criado = try #require(await agenda.criados.first)
        #expect(criado.inicio == data(5) && criado.fim == data(6))
        #expect(porteiro.ultimo?.resumo == "Criar “Férias” na agenda, ter., 5 de jan. de 2027, dia inteiro")
    }

    @Test func recusadoNaoCria() async throws {
        let agenda = AgendaFalsa()
        let resposta = try await assistente(agenda).criar(
            DadosDoEvento(titulo: "Dentista", inicio: data(5, 14)), em: conversa, autorizar: PorteiroFalso(false).autorizar
        )
        #expect(await agenda.criados.isEmpty)
        #expect(resposta.hasPrefix("Não criei"))
    }

    @Test(arguments: [
        DadosDoEvento(titulo: "", inicio: Date(timeIntervalSince1970: 0)),
        DadosDoEvento(titulo: "Sem início"),
        DadosDoEvento(titulo: "Fim antes", inicio: Date(timeIntervalSince1970: 3_600), fim: Date(timeIntervalSince1970: 0)),
        DadosDoEvento(titulo: "Calendário que não existe", inicio: Date(timeIntervalSince1970: 0), calendario: "Clube"),
    ])
    func criarSemOQuePrecisaERecusado(_ dados: DadosDoEvento) async {
        let agenda = AgendaFalsa()
        let porteiro = PorteiroFalso()
        await #expect(throws: Atendente.Recusa.self) {
            try await assistente(agenda).criar(dados, em: conversa, autorizar: porteiro.autorizar)
        }
        #expect(porteiro.ultimo == nil)
        #expect(await agenda.criados.isEmpty)
    }

    // MARK: Mudar e apagar

    @Test func mudarSoOInicioLevaOEventoInteiro() async throws {
        let agenda = AgendaFalsa([evento("a", "Dentista", dia: 5, das: 14, as: 15)])
        let assistente = assistente(agenda)
        _ = try await assistente.ver(semana(), em: conversa)
        let porteiro = PorteiroFalso()
        let resposta = try await assistente.mudar(
            "e1", para: DadosDoEvento(inicio: data(6, 16, 30)), daquiEmDiante: true, em: conversa, autorizar: porteiro.autorizar
        )

        let (_, dados, serie) = try #require(await agenda.mudados.first)
        #expect(dados.inicio == data(6, 16, 30) && dados.fim == data(6, 17, 30))
        // Não se repete: "daqui em diante" não vale.
        #expect(!serie)
        #expect(porteiro.ultimo?.resumo == "Mudar “Dentista” (ter., 5 de jan. de 2027, das 14:00 às 15:00): horário para qua., 6 de jan. de 2027, das 16:30 às 17:30")
        #expect(resposta.hasPrefix("Mudado: [E1] qua., 6 de jan. de 2027, das 16:30 às 17:30: Dentista"))

        // O código continua valendo para o evento já mudado.
        _ = try await assistente.apagar("E1", daquiEmDiante: false, em: conversa, autorizar: porteiro.autorizar)
        #expect(await agenda.apagados.first?.0.compromisso.inicio == data(6, 16, 30))
    }

    @Test func comConvidadosOPorteiroFicaSabendo() async throws {
        let agenda = AgendaFalsa([evento("a", "Reunião", dia: 5, das: 10, as: 11, comOutros: true, repete: true)])
        let assistente = assistente(agenda)
        _ = try await assistente.ver(semana(), em: conversa)
        let porteiro = PorteiroFalso()
        _ = try await assistente.apagar("E1", daquiEmDiante: true, em: conversa, autorizar: porteiro.autorizar)

        let pedido = try #require(porteiro.ultimo)
        #expect(pedido.tipo == .apagar && pedido.comOutros)
        #expect(pedido.resumo.hasSuffix("e as próximas vezes"))
        #expect(pedido.paraORevisor.contains("Other invitees may be notified"))
        #expect(await agenda.apagados.first?.1 == true)
    }

    @Test func codigoDesconhecidoOuSoLeituraERecusado() async throws {
        let agenda = AgendaFalsa([evento("a", "Convite", dia: 5, das: 10, as: 11, editavel: false)])
        let assistente = assistente(agenda)
        let porteiro = PorteiroFalso()
        // Sem `ver_agenda` nesta conversa, nenhum código vale.
        await #expect(throws: Atendente.Recusa.self) {
            try await assistente.apagar("E1", daquiEmDiante: false, em: conversa, autorizar: porteiro.autorizar)
        }
        _ = try await assistente.ver(semana(), em: conversa)
        await #expect(throws: Atendente.Recusa.self) {
            try await assistente.apagar("E1", daquiEmDiante: false, em: UUID(), autorizar: porteiro.autorizar)
        }
        await #expect(throws: Atendente.Recusa.self) {
            try await assistente.mudar("E1", para: DadosDoEvento(titulo: "Outro"), daquiEmDiante: false, em: conversa, autorizar: porteiro.autorizar)
        }
        #expect(porteiro.ultimo == nil)
        let (apagados, mudados) = (await agenda.apagados, await agenda.mudados)
        #expect(apagados.isEmpty && mudados.isEmpty)
    }

    @Test func recusadoNaoApagaENaoEsqueceOCodigo() async throws {
        let agenda = AgendaFalsa([evento("a", "Dentista", dia: 5, das: 14, as: 15)])
        let assistente = assistente(agenda)
        _ = try await assistente.ver(semana(), em: conversa)
        let resposta = try await assistente.apagar("E1", daquiEmDiante: false, em: conversa, autorizar: PorteiroFalso(false).autorizar)
        #expect(resposta.hasPrefix("Não apaguei"))
        #expect(await agenda.apagados.isEmpty)
        _ = try await assistente.apagar("E1", daquiEmDiante: false, em: conversa, autorizar: PorteiroFalso().autorizar)
        #expect(await agenda.apagados.count == 1)
    }
}

@Suite struct AgendaNoPorteiroTests {
    let pasta = URL(fileURLWithPath: "/tmp")
    let politica = PoliticaDoAssistente(casa: "/Users/voce", protegidas: [])
    let simples = MudancaNaAgenda(tipo: .criar, resumo: "Criar “Dentista”", paraORevisor: "Create an event in the user's calendar, 2027-01-05 14:00 to 2027-01-05 15:00")
    let comOutros = MudancaNaAgenda(tipo: .apagar, resumo: "Apagar “Reunião”", paraORevisor: "Delete the event", comOutros: true)

    @Test func semConvidadosVaiAoRevisorEComConvidadosPerguntaSempre() {
        #expect(politica.avaliar(.agenda(simples), pasta: pasta) == .revisar("Criar “Dentista”"))
        #expect(politica.avaliar(.agenda(comOutros), pasta: pasta) == .perguntar("Apagar “Reunião”. Os outros convidados podem receber aviso"))
        // Aprovar um evento não libera os outros.
        #expect(Molde.de(.agenda(simples), politica: politica, pasta: pasta) == nil)
        // O agente das tarefas não mexe na agenda.
        if case .negar = PoliticaDeAutonomia().avaliar(.agenda(simples), pasta: pasta, aprovacoes: 100) {} else { Issue.record("o agente não pode") }
    }

    /// Ler e-mail não tranca a agenda: o revisor decide, e ele recebe só o que muda e o horário.
    @Test func depoisDeLerEmailORevisorAindaDecide() async {
        let revisor = RevisorFalso()
        let aprovador = AprovadorQueAnota(.recusado)
        let porteiro = Porteiro(politica: politica, aprovador: aprovador, revisor: revisor)
        let contexto = Porteiro.Contexto(conversa: UUID(), titulo: "Agenda", leuPessoal: true)

        #expect(await porteiro.autorizar(.agenda(simples), pasta: pasta, contexto: contexto))
        #expect(aprovador.pedidos.isEmpty)
        #expect(revisor.revisoes.map(\.acoes) == [[simples.paraORevisor]] && revisor.revisoes.first?.leuPessoal == true)

        // Com convidados, vem para você, sem revisor; recusado, não acontece.
        #expect(await !porteiro.autorizar(.agenda(comOutros), pasta: pasta, contexto: contexto))
        #expect(aprovador.pedidos.map(\.acao) == ["Apagar “Reunião”"] && revisor.revisoes.count == 1)
    }

    @Test func naDuvidaDoRevisorVemParaVoce() async {
        let aprovador = AprovadorQueAnota(.aprovado)
        let porteiro = Porteiro(politica: politica, aprovador: aprovador, revisor: RevisorFalso(.success(.perguntar("você não pediu"))))
        #expect(await porteiro.autorizar(.agenda(simples), pasta: pasta, contexto: Porteiro.Contexto(conversa: UUID(), leuPessoal: false)))
        #expect(aprovador.pedidos.map(\.motivo) == ["você não pediu"])
        // Sem conversa (rotina ou iniciativa), nada muda na agenda.
        #expect(await !porteiro.autorizar(.agenda(simples), pasta: pasta, contexto: Porteiro.Contexto(conversa: nil, leuPessoal: false)))
    }
}
