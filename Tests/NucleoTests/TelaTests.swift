import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private func janela(_ app: String = "Xcode", id: UInt32 = 1, titulo: String = "", parada: TimeInterval = 0, bloqueada: Bool = false, poucaEnergia: Bool = false) -> JanelaDaFrente {
    JanelaDaFrente(id: id, app: app, pacote: "app.\(app.lowercased())", titulo: titulo, parada: parada, bloqueada: bloqueada, poucaEnergia: poucaEnergia)
}

private func leitura(_ atividade: AtividadeNaTela = .programando, _ assunto: String = "AgenteProativo", resumo: String = "Escreve um teste.", travada: Bool = false) -> LeituraDaTela {
    LeituraDaTela(atividade: atividade, assunto: assunto, resumo: resumo, travada: travada)
}

private func hora(_ dia: Int, _ hora: Int, _ app: String = "Xcode", _ atividade: AtividadeNaTela = .programando, minutos: Double = 40) -> HoraNaTela {
    // O dia 0 é uma segunda.
    var calendario = Calendar(identifier: .gregorian)
    calendario.timeZone = saoPaulo
    let inicio = calendario.date(byAdding: .day, value: dia, to: calendario.startOfDay(for: segundaAs13))!
    return HoraNaTela(
        dia: inicio, hora: hora, diaDaSemana: calendario.component(.weekday, from: inicio) - 1, app: app, pacote: "app.\(app.lowercased())",
        atividade: atividade, minutos: minutos
    )
}

@Suite struct TelaDominioTests {
    // MARK: Discrição

    @Test func naoOlhaOQueNaoDeve() {
        func motivo(_ janela: JanelaDaFrente, _ fechados: Set<String> = []) -> DiscricaoDaTela.Motivo? { DiscricaoDaTela.motivo(para: janela, naoOlhar: fechados) }
        #expect(motivo(janela()) == nil)
        #expect(motivo(janela(bloqueada: true)) == .bloqueada)
        #expect(motivo(janela(parada: 179)) == nil && motivo(janela(parada: 180)) == .parada)
        #expect(motivo(janela(poucaEnergia: true)) == .poucaEnergia)
        #expect(motivo(janela("WhatsApp"), ["app.whatsapp"]) == .appFechado("WhatsApp"))
        for titulo in ["Banco (Anônima)", "Nova aba - Google Chrome (Incognito)", "Navegação Privada", "[InPrivate]"] {
            #expect(motivo(janela("Chrome", titulo: titulo)) == .janelaPrivada, "\(titulo)")
        }
    }

    @Test(arguments: ["com.apple.Passwords", "com.1password.1password", "com.bitwarden.desktop", "com.apple.keychainaccess", "io.github.thethiago27.agente-proativo"])
    func gerenciadorDeSenhaEOProprioAppNuncaAbrem(_ pacote: String) {
        #expect(DiscricaoDaTela.fechado(pacote, []))
    }

    // MARK: Limpeza

    @Test func aLeituraPerdeOQueNaoPodeFicar() {
        let lida = LeituraDaTela(
            atividade: .lendo, assunto: "Conta 12345-6 de ana@exemplo.com",
            resumo: "CPF 123.456.789-09,\n senha: hunter2hunter2 em https://banco.com/x?t=1 em 2027", travada: false
        )
        #expect(lida.assunto == "Conta [número] de [e-mail]")
        #expect(!lida.resumo.contains("123") && !lida.resumo.contains("hunter2") && !lida.resumo.contains("?t=") && !lida.resumo.contains("\n"))
        #expect(lida.resumo.contains("banco.com") && lida.resumo.hasSuffix("2027"))
        let longa = LeituraDaTela(atividade: .lendo, assunto: String(repeating: "a", count: 500), resumo: String(repeating: "b", count: 500), travada: false)
        #expect(longa.assunto.count == LeituraDaTela.maximoDoAssunto && longa.resumo.count == LeituraDaTela.maximoDoResumo)
    }

    // MARK: Blocos

    private func anotando(_ passos: [(minuto: Double, JanelaDaFrente, LeituraDaTela)]) -> DiarioDaTela {
        var diario = DiarioDaTela()
        for (minuto, janela, leitura) in passos { diario.anotar(leitura, em: janela, intervalo: 60, agora: segundaAs13.addingTimeInterval(minuto * 60)) }
        return diario
    }

    @Test func aMesmaCoisaEsticaOBlocoEOutraAbreUm() {
        let diario = anotando([
            (0, janela(), leitura()), (1, janela(), leitura(.programando, "Agente Proativo, AgenteProativo")), (2, janela(), leitura(.programando, "")),
            (3, janela("Mail"), leitura(.lendo, "Proposta")), (4, janela(), leitura()),
        ])
        #expect(diario.blocos.map(\.app) == ["Xcode", "Mail", "Xcode"])
        #expect(diario.blocos.map { $0.duracao / 60 } == [3, 1, 1] && diario.blocos[0].assunto == "AgenteProativo")
    }

    @Test func umaOlhadaPerdidaNaoParteOBlocoEDuasPartem() {
        #expect(anotando([(0, janela(), leitura()), (2, janela(), leitura())]).blocos.count == 1)
        #expect(anotando([(0, janela(), leitura()), (3, janela(), leitura())]).blocos.map { $0.duracao / 60 } == [1, 1])
    }

    @Test func oProblemaContaDesdeQueApareceuEZeraQuandoSai() {
        let comErro = leitura(travada: true)
        var diario = anotando([(0, janela(), leitura()), (1, janela(), comErro), (2, janela(), comErro)])
        #expect(diario.blocos.count == 1 && diario.blocos[0].travadaDesde == segundaAs13.addingTimeInterval(60))
        diario.anotar(leitura(), em: janela(), intervalo: 60, agora: segundaAs13.addingTimeInterval(180))
        #expect(diario.blocos[0].travadaDesde == nil)
    }

    /// Nenhum minuto é contado duas vezes, seja qual for a ordem do que ela fez.
    @Test func osBlocosNuncaSeSobrepoem() throws {
        try verificarPropriedade("blocos sem sobreposição") { gerador in
            var diario = DiarioDaTela()
            var agora = segundaAs13
            for _ in 0..<60 {
                let app = ["Xcode", "Mail", "Safari"].randomElement(using: &gerador.rng)!
                let atividade = AtividadeNaTela.allCases.randomElement(using: &gerador.rng)!
                diario.anotar(leitura(atividade, ["", "Um", "Dois"].randomElement(using: &gerador.rng)!), em: janela(app), intervalo: 60, agora: agora)
                agora += Double.random(in: 1...400, using: &gerador.rng)
            }
            for (um, outro) in zip(diario.blocos, diario.blocos.dropFirst()) { try #require(um.inicio <= um.fim && um.fim <= outro.inicio) }
            let porBloco = diario.blocos.map(\.duracao).reduce(0, +) / 60
            let porHora = DiarioDaTela.porHora(diario.blocos, AjustesDaIniciativa.calendario(saoPaulo)).map(\.minutos).reduce(0, +)
            try #require(abs(porBloco - porHora) < 0.001)
        }
    }

    // MARK: Poda

    @Test func osResumosSomemEmDoisDiasESobraSoAConta() {
        var diario = anotando([(0, janela(), leitura(resumo: "Segredo do projeto.")), (1, janela(), leitura())])
        diario.podar(em: segundaAs13.addingTimeInterval(86_400), fuso: saoPaulo)
        #expect(diario.blocos.count == 1 && diario.horas.isEmpty)
        diario.podar(em: segundaAs13.addingTimeInterval(2 * 86_400), fuso: saoPaulo)
        #expect(diario.blocos.isEmpty && diario.horas.map(\.minutos) == [2] && diario.horas.map(\.hora) == [13])
        // De novo, nada muda.
        let antes = diario
        diario.podar(em: segundaAs13.addingTimeInterval(2 * 86_400), fuso: saoPaulo)
        #expect(diario == antes)
        diario.podar(em: segundaAs13.addingTimeInterval(62 * 86_400), fuso: saoPaulo)
        #expect(diario.horas.isEmpty)
    }

    // MARK: Hábitos

    @Test func tresDiasNaMesmaHoraViramUmHabitoComAsHorasJuntas() throws {
        let horas = (0...2).flatMap { dia in [hora(dia, 9), hora(dia, 10), hora(dia, 14, "Mail", .lendo, minutos: 10)] }
        let habitos = DetectorDeHabitos.detectar(horas, esquecidos: [])
        let habito = try #require(habitos.first)
        #expect(habitos.count == 1 && habito.texto == "De segunda a sexta, das 9h às 11h: programando no Xcode" && habito.vezes == 3)
        #expect(DetectorDeHabitos.detectar(horas, esquecidos: [habito.id]).isEmpty)
        #expect(DetectorDeHabitos.detectar(Array(horas.prefix(6)), esquecidos: []).isEmpty)
    }

    @Test func oQueAconteceEmPoucosDiasNaoEHabito() {
        // 3 dias de Xcode às 9h em 6 dias com o Mac em uso naquela hora.
        let horas = [0, 1, 2].map { hora($0, 9) } + [3, 4, 7].map { hora($0, 9, "Safari", .navegando, minutos: 5) }
        #expect(DetectorDeHabitos.detectar(horas, esquecidos: []).isEmpty)
    }

    @Test func umDiaDaSemanaTemOHabitoDele() {
        let sextas = [4, 11, 18].map { hora($0, 16, "Numbers", .planilha) }
        let outros = (0...3).flatMap { dia in [0, 7, 14].map { hora(dia + $0, 16, "Mail", .lendo) } }
        let textos = DetectorDeHabitos.detectar(sextas + outros, esquecidos: []).map(\.texto)
        #expect(textos.contains("Toda sexta, das 16h às 17h: em uma planilha no Numbers"))
        // O de segunda a sexta não se repete dia por dia.
        #expect(textos.filter { $0.contains("Mail") } == ["De segunda a sexta, das 16h às 17h: lendo no Mail"])
    }

    /// O caso do Kiro: plano, código e leitura na mesma hora, nenhum com tempo para ser um hábito sozinho.
    @Test func umAppEmQueSeAlternaViraUmHabitoSo() throws {
        let horas = (0...2).flatMap { dia in
            [9, 10].flatMap { [hora(dia, $0, "Kiro", .escrevendo, minutos: 25), hora(dia, $0, "Kiro", .programando, minutos: 20), hora(dia, $0, "Kiro", .lendo, minutos: 5)] }
        }
        let habitos = DetectorDeHabitos.detectar(horas, esquecidos: [])
        #expect(habitos.map(\.texto) == ["De segunda a sexta, das 9h às 11h: no Kiro, entre escrever e programar"])
        #expect(habitos.first?.vezes == 3)
    }

    @Test func trocarDeAtividadeACadaDiaTambemEUmHabitoSo() {
        let horas = zip(0..., [AtividadeNaTela.escrevendo, .programando, .lendo]).map { hora($0, 9, "Kiro", $1) }
        #expect(DetectorDeHabitos.detectar(horas, esquecidos: []).map(\.texto) == ["De segunda a sexta, das 9h às 10h: no Kiro, entre escrever, ler e programar"])
    }

    @Test func umaHoraMisturadaNaoParteAManhaEQuemDominaFalaPorEla() {
        let horas = (0...2).flatMap { dia in
            [hora(dia, 9, minutos: 50), hora(dia, 10, minutos: 20), hora(dia, 10, "Xcode", .lendo, minutos: 20), hora(dia, 11, minutos: 50)]
        }
        #expect(DetectorDeHabitos.detectar(horas, esquecidos: []).map(\.texto) == ["De segunda a sexta, das 9h às 12h: programando no Xcode"])
    }

    @Test func horasComAtividadesClarasContinuamSeparadas() {
        let horas = (0...2).flatMap { dia in [hora(dia, 9, "Kiro", .programando), hora(dia, 10, "Kiro", .escrevendo)] }
        #expect(Set(DetectorDeHabitos.detectar(horas, esquecidos: []).map(\.texto)) == [
            "De segunda a sexta, das 9h às 10h: programando no Kiro", "De segunda a sexta, das 10h às 11h: escrevendo no Kiro",
        ])
    }

    /// Muito tempo num dia só não faz da atividade um hábito.
    @Test func umDiaLongoNaoFalaPelosOutros() {
        let horas = [hora(0, 9, "Kiro", .programando, minutos: 60), hora(1, 9, "Kiro", .escrevendo, minutos: 15), hora(2, 9, "Kiro", .escrevendo, minutos: 15)]
        #expect(DetectorDeHabitos.detectar(horas, esquecidos: []).map(\.texto) == ["De segunda a sexta, das 9h às 10h: no Kiro, entre programar e escrever"])
    }

    @Test func oEsquecidoNaoVoltaComOutroNome() throws {
        let misturadas = (0...2).flatMap { dia in [hora(dia, 9, "Kiro", .escrevendo, minutos: 20), hora(dia, 9, "Kiro", .programando, minutos: 20)] }
        let claras = (0...2).map { hora($0, 9, "Kiro", .programando) }
        let misturado = try #require(DetectorDeHabitos.detectar(misturadas, esquecidos: []).first)
        let claro = try #require(DetectorDeHabitos.detectar(claras, esquecidos: []).first)
        #expect(misturado.misturado && !claro.misturado && misturado.id != claro.id && misturado.noApp == claro.noApp)
        for esquecido in [misturado.id, claro.id] {
            #expect(DetectorDeHabitos.detectar(misturadas, esquecidos: [esquecido]).isEmpty)
            #expect(DetectorDeHabitos.detectar(claras, esquecidos: [esquecido]).isEmpty)
        }
    }

    /// Nos mesmos dias, um app nunca aparece duas vezes na mesma hora, e a ordem da conta não muda o resultado.
    @Test func umAppTemNoMaximoUmHabitoPorHora() throws {
        try verificarPropriedade("um hábito por app e hora") { gerador in
            let horas = (0..<Int.random(in: 0...80, using: &gerador.rng)).map { _ in
                hora(
                    Int.random(in: 0...20, using: &gerador.rng), Int.random(in: 8...12, using: &gerador.rng), ["Kiro", "Safari"].randomElement(using: &gerador.rng)!,
                    AtividadeNaTela.allCases.randomElement(using: &gerador.rng)!, minutos: Double(Int.random(in: 1...60, using: &gerador.rng))
                )
            }
            let habitos = DetectorDeHabitos.detectar(horas, esquecidos: [])
            let ocupadas = habitos.flatMap { habito in (habito.de...habito.ate).map { "\(habito.noApp) \($0)" } }
            try #require(Set(ocupadas).count == ocupadas.count)
            try #require(habitos.allSatisfy { $0.vezes >= DetectorDeHabitos.minimoDeDias && $0.atividades.count <= 3 })
            try #require(DetectorDeHabitos.detectar(horas.shuffled(using: &gerador.rng), esquecidos: []) == habitos)
        }
    }

    // MARK: Resumo

    @Test func oResumoJuntaODiaESoFalaDoProblemaQueDemora() {
        let passos: [(minuto: Double, JanelaDaFrente, LeituraDaTela)] = (0..<18).map { minuto in
            switch minuto {
            case 0..<5: (Double(minuto), janela(), leitura())
            case 5..<7: (Double(minuto), janela("Mail"), leitura(.lendo, "Proposta"))
            default: (Double(minuto), janela(), leitura(travada: true))
            }
        }
        let diario = anotando(passos)
        let agora = segundaAs13.addingTimeInterval(17 * 60)
        let resumo = ResumoDaTela.montar(diario, intervalo: 60, agora: agora, fuso: saoPaulo)
        #expect(resumo.hoje.map(\.descricao) == ["programando no Xcode (AgenteProativo)", "lendo no Mail (Proposta)"] && resumo.hoje.map(\.minutos) == [16, 2])
        #expect(resumo.travada(em: agora) == 10 && resumo.travada(em: agora.addingTimeInterval(-60)) == nil)
        #expect(ResumoDaTela.montar(diario, intervalo: 60, agora: agora.addingTimeInterval(600), fuso: saoPaulo).atual == nil)
        #expect([45, 60, 65, 130].map(ResumoDaTela.tempo) == ["45min", "1h", "1h05", "2h10"])
    }
}

// MARK: Observador

private final class OlhoFalso: OlhoDaTela {
    struct Estado {
        var naFrente: JanelaDaFrente? = janela()
        var visto: Result<VistoNaTela, FalhaDoOlho> = .success(.leitura(leitura()))
        var permissao = true
        var impedimento: String?
        var olhadas = 0
        var sempre: [Bool] = []
        var pedidos = 0
        var duranteALeitura: (@Sendable () async -> Void)?
    }
    let estado = Mutex(Estado())
    func mudar(_ mudanca: (inout sending Estado) -> Void) { estado.withLock { mudanca(&$0) } }
    var olhadas: Int { estado.withLock { $0.olhadas } }
    var impedimento: String? { estado.withLock { $0.impedimento } }
    func temPermissao() -> Bool { estado.withLock { $0.permissao } }
    func pedirPermissao() { estado.withLock { $0.pedidos += 1 } }
    func frente() async -> JanelaDaFrente? { estado.withLock { $0.naFrente } }
    func olhar(_ janela: JanelaDaFrente, sempre: Bool) async throws -> VistoNaTela {
        let (visto, durante) = estado.withLock { estado in
            estado.olhadas += 1
            estado.sempre.append(sempre)
            return (estado.visto, estado.duranteALeitura)
        }
        await durante?()
        return try visto.get()
    }
}

private struct FalhaDoOlho: Error, CustomStringConvertible { let description = "A janela fechou." }

private final class TelaFalsa: ArquivoDaTela {
    let estado = Mutex((diario: DiarioDaTela(), gravacoes: 0, estragado: false))
    var gravacoes: Int { estado.withLock { $0.gravacoes } }
    var atual: DiarioDaTela { estado.withLock { $0.diario } }
    func carregar() throws -> DiarioDaTela {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileReadCorruptFile) }
            return $0.diario
        }
    }
    func salvar(_ diario: DiarioDaTela) throws {
        try estado.withLock {
            $0.diario = try JSONDecoder().decode(DiarioDaTela.self, from: JSONEncoder().encode(diario))
            $0.gravacoes += 1
        }
    }
}

@Suite struct ObservadorTests {
    private let relogio = Relogio()
    private let olho = OlhoFalso()
    private let arquivo = TelaFalsa()
    private let observador: Observador

    init() {
        relogio.instante.withLock { $0 = segundaAs13 }
        observador = Observador(olho: olho, arquivo: arquivo, agora: { [relogio] in relogio.agora }, fuso: { saoPaulo })
    }

    private func olhar(_ vezes: Int = 1) async {
        for _ in 0..<vezes {
            await observador.passar()
            relogio.avancar(60)
        }
    }

    @Test func nasceDesligadoENaoOlhaNada() async throws {
        await olhar(3)
        #expect(olho.olhadas == 0 && arquivo.gravacoes == 0)
        #expect(try await observador.resumo() == nil)
    }

    @Test func ligadoAnotaEGravaDeCincoEmCincoMinutos() async throws {
        try await observador.ligar(true)
        await olhar(4)
        #expect(olho.olhadas == 4 && arquivo.gravacoes == 1)
        await olhar(2)
        #expect(arquivo.gravacoes == 2)
        await olhar()
        await observador.guardar()
        await observador.guardar()
        #expect(arquivo.gravacoes == 3 && arquivo.atual.blocos.map { $0.duracao / 60 } == [7])
    }

    @Test func emPausaNaoOlhaEVoltaSozinho() async throws {
        try await observador.ligar(true)
        try await observador.pausar(ate: segundaAs13.addingTimeInterval(150))
        await olhar(3)
        #expect(olho.olhadas == 0)
        #expect(try await observador.resumo() == nil)
        await olhar()
        #expect(olho.olhadas == 1)
    }

    /// Fechado, o app nem é capturado, e o que já havia dele sai.
    @Test func umAppFechadoNaoECapturadoESomeDoDiario() async throws {
        try await observador.ligar(true)
        await olhar()
        try await observador.naoOlhar("app.xcode", app: "Xcode")
        #expect(arquivo.atual.blocos.isEmpty)
        await olhar(2)
        #expect(olho.olhadas == 1)
        try await observador.voltarAOlhar("app.xcode")
        await olhar()
        #expect(olho.olhadas == 2)
    }

    @Test func oQueMudouDuranteALeituraVale() async throws {
        try await observador.ligar(true)
        olho.mudar { $0.duranteALeitura = { [observador] in try? await observador.naoOlhar("app.xcode", app: "Xcode") } }
        await olhar()
        #expect(olho.olhadas == 1)
        #expect(try await observador.ler().blocos.isEmpty)
        try await observador.voltarAOlhar("app.xcode")
        olho.mudar { $0.duranteALeitura = { [observador] in try? await observador.ligar(false) } }
        await olhar()
        let diario = try await observador.ler()
        #expect(diario.blocos.isEmpty && !diario.ligado)
    }

    @Test func semPermissaoPedeUmaVezENaoOlha() async throws {
        olho.mudar { $0.permissao = false }
        try await observador.ligar(true)
        await olhar(3)
        #expect(olho.olhadas == 0 && olho.estado.withLock { $0.pedidos } == 1)
    }

    /// Sem bloco para esticar, "igual" não diz nada: a primeira leitura e a de depois de uma pausa chamam o modelo.
    @Test func releQuandoNaoHaOQueEsticarEDeTemposEmTempos() async throws {
        try await observador.ligar(true)
        await olhar()
        olho.mudar { $0.visto = .success(.igual) }
        await olhar(2)
        #expect(olho.estado.withLock { $0.sempre } == [true, false, false])
        relogio.avancar(600)
        olho.mudar { $0.visto = .success(.leitura(leitura())) }
        await olhar()
        olho.mudar { $0.visto = .success(.igual) }
        await olhar(5)
        #expect(olho.estado.withLock { Array($0.sempre.dropFirst(3)) } == [true, false, false, false, false, true])
    }

    @Test func aRecusaGuardaSoOAppEAFalhaNaoGuardaNada() async throws {
        try await observador.ligar(true)
        olho.mudar { $0.visto = .failure(FalhaDoOlho()) }
        await olhar()
        #expect(try await observador.ler().blocos.isEmpty)
        olho.mudar { $0.visto = .success(.recusada) }
        await olhar()
        let bloco = try #require(try await observador.ler().blocos.first)
        #expect(bloco.atividade == .outra && bloco.assunto.isEmpty && bloco.resumo == "Usando Xcode.")
    }

    @Test func arquivoEstragadoNaoEOlhadoNemSobrescrito() async throws {
        arquivo.estado.withLock { $0.estragado = true }
        await #expect(throws: (any Error).self) { try await observador.ligar(true) }
        await olhar(2)
        #expect(olho.olhadas == 0 && arquivo.gravacoes == 0)
    }

    @Test func apagarTudoDeixaOsAppsFechadosEOBotao() async throws {
        try await observador.ligar(true)
        try await observador.naoOlhar("app.mail", app: "Mail")
        await olhar(2)
        try await observador.apagarTudo()
        let diario = arquivo.atual
        #expect(diario.blocos.isEmpty && diario.horas.isEmpty && diario.ligado && diario.naoOlhar == ["app.mail": "Mail"])
    }
}

// MARK: Panorama

@Suite struct TelaNoPanoramaTests {
    private func olhar(_ tela: ResumoDaTela?, conhecidas: Set<String> = [], falha: Bool = false) async -> Panorama {
        await Panorama.olhar(
            FontesDoPanorama(
                agenda: { _ in [] }, emails: { _ in [] }, estado: { Estado() }, arquivos: { _ in [] }, rotinas: { [] },
                tela: { if falha { throw FalhaDoOlho() } else { tela } }
            ),
            conhecidas: conhecidas, ultima: nil, agora: segundaAs13, fuso: saoPaulo
        )
    }

    private func resumo(travadaHa minutos: Double? = nil, habitos: [Habito] = []) -> ResumoDaTela {
        var resumo = ResumoDaTela()
        resumo.hoje = [ResumoDaTela.Uso(descricao: "programando no Xcode (AgenteProativo)", minutos: 130)]
        resumo.atual = BlocoDeTela(
            inicio: segundaAs13.addingTimeInterval(-3_600), fim: segundaAs13, app: "Xcode", pacote: "app.xcode", atividade: .programando, assunto: "AgenteProativo",
            resumo: "Tenta corrigir um erro.", travadaDesde: minutos.map { segundaAs13.addingTimeInterval(-$0 * 60) }
        )
        resumo.habitos = habitos
        return resumo
    }

    /// O uso de sempre não gasta o plano.
    @Test func oUsoComumVaiJuntoMasNaoENovidade() async {
        let panorama = await olhar(resumo(travadaHa: 9))
        #expect(!panorama.temNovidade && panorama.pessoal)
        let texto = panorama.texto(em: segundaAs13, fuso: saoPaulo)
        #expect(texto.contains("2h10 programando no Xcode (AgenteProativo)") && !texto.contains("O mesmo problema"))
    }

    @Test func umProblemaParadoEUmHabitoNovoContamUmaVezSo() async {
        let habito = Habito(dias: .uteis, de: 9, ate: 10, app: "Xcode", pacote: "app.xcode", atividades: [.programando], vezes: 4)
        let tela = resumo(travadaHa: 12, habitos: [habito])
        let primeira = await olhar(tela)
        #expect(primeira.temNovidade && primeira.marcas.count == 2)
        let texto = primeira.texto(em: segundaAs13, fuso: saoPaulo)
        #expect(texto.contains("há 12min") && texto.contains("Hábito percebido em 4 dias: De segunda a sexta, das 9h às 11h: programando no Xcode"))
        #expect(await !olhar(tela, conhecidas: primeira.marcas).temNovidade)
        // O mesmo app, agora misturado: vai junto, e não abre o Claude de novo.
        let misturado = Habito(dias: .uteis, de: 9, ate: 10, app: "Xcode", pacote: "app.xcode", atividades: [.programando, .lendo], vezes: 5)
        #expect(await !olhar(resumo(habitos: [misturado]), conhecidas: primeira.marcas).temNovidade)
        // Desligado por um tempo ou com o arquivo estragado, o hábito não vira novidade de novo.
        for semTela in [await olhar(nil, conhecidas: primeira.marcas), await olhar(nil, conhecidas: primeira.marcas, falha: true)] {
            #expect(!semTela.temNovidade && !semTela.pessoal && semTela.marcas == primeira.marcas)
            #expect(!semTela.texto(em: segundaAs13, fuso: saoPaulo).contains("Na tela"))
        }
    }

    @Test func oResumoNaoSaiNumEndereco() async throws {
        var vestigios = Vestigios()
        await olhar(resumo()).guardar(em: &vestigios)
        #expect(vestigios.aparecem(em: try EnderecoDaWeb("https://a.com/?q=tenta+corrigir+um+erro")))
    }

    @Test func asRegrasDaTelaSoVaoComATela() {
        let com = Instrucoes.daIniciativa(perfil: nil, pesquisa: nil, rotinas: false, tela: true)
        #expect(com.contains("palpites de um modelo pequeno") && com.contains("nem num endereço nada do que veio da tela") && !Instrucoes.daIniciativa(perfil: nil, pesquisa: nil, rotinas: false).contains("tela"))
    }
}
