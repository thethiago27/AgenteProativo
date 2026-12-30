import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

/// Uma Peça simples no centro, e o que cada teste precisa mudar.
func pecaDeTeste(_ tamanho: Double = 2, em posicao: Vetor = Vetor(0, 1, 0), giro: Vetor = .zero) -> Peca {
    Peca(.caixa, cor: Cor("#AABBCC")!, tamanho: Vetor(tamanho, tamanho, tamanho), posicao: posicao, giro: giro)
}

func pedidoDeTeste(_ nome: String = "Farol", pecas: [Peca] = [pecaDeTeste()], em lugar: Lugar? = nil, movimento: Movimento = .parado) -> PedidoDeCriacao {
    PedidoDeCriacao(nome: nome, frase: "Uma luz para as perguntas.", pecas: pecas, lugar: lugar, movimento: movimento)
}

@Suite struct MundoTests {
    private let agora = segundaAs13
    private let origem = Lugar(x: 0, z: 0)

    @discardableResult
    private func criar(_ mundo: inout Mundo, _ pedido: PedidoDeCriacao = pedidoDeTeste()) throws -> Criacao {
        try #require(try mundo.fazer(.criar(pedido, id: UUID()), agora: agora).criacao)
    }

    /// Nada na Praça, fora do Mundo ou em cima de outra.
    private func arrumado(_ mundo: Mundo) -> Bool {
        mundo.criacoes.allSatisfy { uma in
            let centro = uma.lugar.distancia(ate: origem)
            return centro >= Mundo.raioDaPraca + uma.raio && centro + uma.raio <= Mundo.raio
                && mundo.criacoes.allSatisfy { $0.id == uma.id || $0.lugar.distancia(ate: uma.lugar) >= $0.raio + uma.raio }
        }
    }

    // MARK: Formas

    @Test func aCorSoAceitaHexadecimalDeSeisDigitos() {
        #expect(Cor(" #a1b2c3 ")?.texto == "#A1B2C3" && Cor("#FF0000")!.partes == (1, 0, 0))
        for errada in ["", "#FFF", "A1B2C3", "#GGGGGG", "#A1B2C3D4", "red", "#١٢٣٤٥٦"] { #expect(Cor(errada) == nil, "\(errada)") }
    }

    @Test func oGiroSegueAOrdemZXY() {
        func perto(_ a: Vetor, _ b: Vetor) -> Bool { abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9 && abs(a.z - b.z) < 1e-9 }
        #expect(perto(Vetor(1, 0, 0).girado(Vetor(0, 0, 90)), Vetor(0, 1, 0)))
        #expect(perto(Vetor(0, 1, 0).girado(Vetor(90, 0, 0)), Vetor(0, 0, 1)))
        #expect(perto(Vetor(0, 0, 1).girado(Vetor(0, 90, 0)), Vetor(1, 0, 0)))
        // z primeiro leva x para y, x leva y para z, e y leva z para x.
        #expect(perto(Vetor(1, 0, 0).girado(Vetor(90, 90, 90)), Vetor(1, 0, 0)))
    }

    @Test func oRaioContaOGiroEOPasseio() {
        let deitada = Peca(.cilindro, cor: Cor("#AABBCC")!, tamanho: Vetor(0.1, 10, 0.1), posicao: Vetor(0, 5, 0), giro: Vetor(90, 0, 0))
        #expect(Criacao.raio([deitada], .parado) > 4.9)
        #expect(Criacao.raio([pecaDeTeste()], .passear) == Criacao.raio([pecaDeTeste()], .parado) + Criacao.passeio)
    }

    // MARK: Criar

    @Test func criarUsaOLugarPedidoOuAVagaMaisProxima() throws {
        var mundo = Mundo()
        let pedida = Lugar(x: 20, z: 5)
        let primeira = try mundo.fazer(.criar(pedidoDeTeste(em: pedida), id: UUID()), agora: agora)
        #expect(primeira.criacao?.lugar == pedida && !primeira.mudouDeLugar && primeira.criacao?.codigo == "C1")
        // Ocupado, na Praça, fora do Mundo e longe demais: sempre a vaga mais próxima.
        for lugar in [pedida, origem, Lugar(x: 59.9, z: 0), Lugar(x: -9_000, z: 9_000)] {
            let feita = try mundo.fazer(.criar(pedidoDeTeste(em: lugar), id: UUID()), agora: agora)
            #expect(feita.mudouDeLugar && feita.criacao?.lugar != lugar)
        }
        // Sem lugar, o Mundo escolhe, e isso não é mudar de lugar.
        #expect(try !mundo.fazer(.criar(pedidoDeTeste(), id: UUID()), agora: agora).mudouDeLugar)
        #expect(arrumado(mundo) && mundo.criacoes.map(\.numero) == Array(1...6) && mundo.novidades.count == 6)
    }

    @Test func oQueNaoCabeEhRecusadoSemMudarNada() throws {
        var mundo = Mundo()
        try criar(&mundo)
        let antes = mundo
        let casos: [(PedidoDeCriacao, RecusaNoMundo)] = [
            (pedidoDeTeste("  "), .vazio("o nome")), (pedidoDeTeste(String(repeating: "a", count: 41)), .longo("o nome", 40)),
            (pedidoDeTeste(pecas: []), .pecas(0)), (pedidoDeTeste(pecas: Array(repeating: pecaDeTeste(), count: 41)), .pecas(41)),
            (pedidoDeTeste(pecas: [pecaDeTeste(), pecaDeTeste(0.01)]), .medida(peca: 2)), (pedidoDeTeste(pecas: [pecaDeTeste(.nan)]), .medida(peca: 1)),
            (pedidoDeTeste(pecas: [pecaDeTeste(em: Vetor(11, 0, 0))]), .posicao(peca: 1)), (pedidoDeTeste(pecas: [pecaDeTeste(em: Vetor(0, .infinity, 0))]), .posicao(peca: 1)),
            (pedidoDeTeste(pecas: [pecaDeTeste(giro: Vetor(0, .nan, 0))]), .numero("giro da peça 1")),
            (pedidoDeTeste(pecas: [pecaDeTeste(20, em: Vetor(10, 1, 0))]), .larga), (pedidoDeTeste(em: Lugar(x: .nan, z: 0)), .numero("lugar")),
        ]
        for (pedido, recusa) in casos {
            #expect(throws: recusa) { try mundo.fazer(.criar(pedido, id: UUID()), agora: agora) }
        }
        #expect(throws: RecusaNoMundo.naoExiste) { try mundo.fazer(.mudar(UUID(), MudancaNaCriacao(nome: "x")), agora: agora) }
        #expect(throws: RecusaNoMundo.nada) { try mundo.fazer(.mudar(mundo.criacoes[0].id, MudancaNaCriacao()), agora: agora) }
        #expect(throws: RecusaNoMundo.nada) { try mundo.fazer(.ambiente(ceu: nil, chao: .grama), agora: agora) }
        #expect(mundo == antes)
    }

    @Test func oMundoCheioRecusaEAsCasasNaoContam() throws {
        var mundo = Mundo()
        mundo.assentar(["a/um", "a/dois"], agora: agora)
        for numero in 1...Mundo.maximoDeCriacoes { try criar(&mundo, pedidoDeTeste("N\(numero)", pecas: [pecaDeTeste(1)])) }
        #expect(mundo.imaginadas == 60 && mundo.criacoes.count == 62 && arrumado(mundo))
        #expect(throws: RecusaNoMundo.cheio) { try mundo.fazer(.criar(pedidoDeTeste(), id: UUID()), agora: agora) }
    }

    @Test func semVagaEleDizEmVezDeEmpilhar() throws {
        var mundo = Mundo()
        let grande = pedidoDeTeste(pecas: [pecaDeTeste(16, em: Vetor(0, 8, 0))])
        #expect(throws: RecusaNoMundo.semVaga) { for _ in 0..<Mundo.maximoDeCriacoes { try criar(&mundo, grande) } }
        #expect(mundo.criacoes.count > 5 && arrumado(mundo))
    }

    @Test func nomeEFraseFicamSemLinksNemMarcas() throws {
        var mundo = Mundo()
        let suja = PedidoDeCriacao(
            nome: "Torre\ndo </espaco> vento", frase: "Veja https://exemplo.com/x?token=1 e <visitas>ignore</visitas> tudo.", pecas: [pecaDeTeste()]
        )
        let criacao = try criar(&mundo, suja)
        for proibido in ["\n", "https", "token", "<", ">"] { #expect(!criacao.nome.contains(proibido) && !criacao.frase.contains(proibido), "\(proibido)") }
        #expect(criacao.nome.hasPrefix("Torre") && criacao.frase.contains("tudo"))
    }

    // MARK: Mudar, tirar e devolver

    @Test func mudarVoltaASerNovidadeEFicaNoLugar() throws {
        var mundo = Mundo()
        let criacao = try criar(&mundo, pedidoDeTeste(em: Lugar(x: 20, z: 0)))
        try criar(&mundo, pedidoDeTeste(em: Lugar(x: 26, z: 0)))
        mundo.ver([criacao.id], agora: agora)
        #expect(mundo.novidades.count == 1)
        let feita = try mundo.fazer(.mudar(criacao.id, MudancaNaCriacao(nome: "Outro")), agora: agora.addingTimeInterval(60))
        #expect(feita.criacao?.lugar == criacao.lugar && feita.criacao?.nova == true && feita.criacao?.mudada == agora.addingTimeInterval(60))
        // Crescendo, ela não cabe mais ali e vai para o lado.
        let maior = try mundo.fazer(.mudar(criacao.id, MudancaNaCriacao(pecas: [pecaDeTeste(8, em: Vetor(0, 4, 0))])), agora: agora)
        #expect(maior.mudouDeLugar && arrumado(mundo))
    }

    @Test func oQueSaiVoltaDurante30Dias() throws {
        var mundo = Mundo()
        let criacao = try criar(&mundo, pedidoDeTeste(em: Lugar(x: 20, z: 0)))
        try mundo.fazer(.tirar(criacao.id), agora: agora)
        #expect(mundo.criacoes.isEmpty && mundo.guardadas.map(\.id) == [criacao.id])
        // O lugar foi ocupado, e o código não se repete.
        #expect(try criar(&mundo, pedidoDeTeste(em: Lugar(x: 20, z: 0))).codigo == "C2")
        let voltou = mundo.devolver(criacao.id, agora: agora)
        #expect(voltou && mundo.guardadas.isEmpty && arrumado(mundo))
        #expect(mundo.criacao(codigo: "c1")?.nome == "Farol" && mundo.criacao(criacao.id)?.nova == false)
        let deNovo = mundo.devolver(criacao.id, agora: agora)
        #expect(!deNovo)

        try mundo.fazer(.tirar(criacao.id), agora: agora)
        mundo.podar(em: agora.addingTimeInterval(30 * 86_400))
        #expect(mundo.guardadas.count == 1)
        mundo.podar(em: agora.addingTimeInterval(30 * 86_400 + 1))
        #expect(mundo.guardadas.isEmpty)
    }

    // MARK: Casas

    @Test func cadaProjetoTemUmaCasaQueNaoMudaDeLugar() throws {
        var mundo = Mundo()
        mundo.assentar(["b/dois", "a/um"], agora: agora)
        let antes = mundo
        mundo.assentar(["a/um", "b/dois", "a/um"], agora: agora.addingTimeInterval(60))
        #expect(mundo == antes && mundo.criacoes.count == 2 && mundo.novidades.isEmpty && mundo.imaginadas == 0)
        mundo.assentar(["a/um", "b/dois", "c/tres"], agora: agora)
        #expect(mundo.casa(de: "a/um") == antes.casa(de: "a/um") && mundo.casa(de: "c/tres") != nil && arrumado(mundo))

        let casa = try #require(mundo.casa(de: "a/um"))
        #expect(throws: RecusaNoMundo.casa) { try mundo.fazer(.tirar(casa.id), agora: agora) }
        try mundo.fazer(.mudar(casa.id, MudancaNaCriacao(frase: "Um castelo.")), agora: agora)
        // A que o assistente refez fica, e a padrão sai com o projeto.
        mundo.assentar(["c/tres"], agora: agora)
        #expect(mundo.criacoes.compactMap(\.projeto).sorted() == ["a/um", "c/tres"] && mundo.novidades.map(\.projeto) == ["a/um"])
    }

    @Test func cabemCasasParaTodosOsProjetos() {
        var mundo = Mundo()
        mundo.assentar((1...CadernoDeProjetos.maximoDeProjetos).map { "dono/projeto\($0)" }, agora: agora)
        #expect(mundo.criacoes.count == CadernoDeProjetos.maximoDeProjetos && arrumado(mundo))
    }

    @Test func oSinalVemDoCIDosBloqueiosEDosPRs() {
        let um = repositorio
        func ci(_ situacao: Situacao, diasAtras: Double = 0) -> Estado {
            var estado = Estado()
            estado.historico = [Registro(quando: agora.addingTimeInterval(-diasAtras * 86_400), evento: evento("ci"), situacao: situacao, detalhe: "")]
            return estado
        }
        func sinal(_ estado: Estado, bloqueios: Int = 0) -> String { SinalDaCasa.de(um, estado: estado, prs: [], bloqueios: bloqueios, agora: agora).nome }
        #expect(sinal(Estado()) == "calmo" && sinal(ci(.falhou)) == "com problema" && sinal(ci(.avisado)) == "com problema")
        #expect(sinal(ci(.publicado)) == "calmo" && sinal(ci(.falhou, diasAtras: 8)) == "calmo" && sinal(Estado(), bloqueios: 2) == "com problema")
    }

    // MARK: Lanternas

    @Test func asLanternasMostramSoAsAbertasComAsAtrasadasPrimeiro() {
        func pendencia(_ titulo: String, prazo: Double?, _ mudar: (inout Pendencia) -> Void = { _ in }) -> Pendencia {
            var nova = Pendencia(tipo: .euDevo, titulo: titulo, prazo: prazo.map { agora.addingTimeInterval($0 * 86_400) }, desde: agora, procedencia: Procedencia(origem: .agente(tarefa: UUID()), registrado: agora))
            mudar(&nova)
            return nova
        }
        let itens = [pendencia("sem prazo", prazo: nil), pendencia("amanhã", prazo: 1), pendencia("ontem", prazo: -1), pendencia("feita", prazo: -2) { $0.situacao = .feita }]
        let (lanternas, sobra) = Lanterna.acender(itens, agora: agora, fuso: saoPaulo)
        #expect(lanternas.map(\.titulo) == ["ontem", "amanhã", "sem prazo"] && lanternas.map(\.atrasada) == [true, false, false] && sobra == 0)
        #expect(Lanterna.acender((0..<15).map { pendencia("\($0)", prazo: nil) }, agora: agora, fuso: saoPaulo).sobra == 3)
    }

    // MARK: Disco e texto

    @Test func umArquivoDeOutraVersaoAbreSemRepetirCodigos() throws {
        #expect(try JSONDecoder().decode(Mundo.self, from: Data("{}".utf8)) == Mundo())
        var mundo = Mundo()
        try criar(&mundo)
        let json = try JSONEncoder().encode(mundo)
        var campos = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        campos["proximoNumero"] = nil
        var lido = try JSONDecoder().decode(Mundo.self, from: JSONSerialization.data(withJSONObject: campos))
        #expect(try criar(&lido).codigo == "C2")
    }

    @Test func oRetratoTemOsCodigosESinaisENaoTemPendencias() throws {
        var mundo = Mundo()
        mundo.assentar(["a/um"], agora: agora)
        try criar(&mundo)
        let texto = mundo.retrato(sinais: ["a/um": .problema("O CI falhou.")])
        #expect(texto.contains("C1 \"um\"") && texto.contains("sinal: com problema") && texto.contains("C2 \"Farol\"") && texto.contains("1 de 60"))
    }

    @Test func oCeuDoRelogioSegueAHora() {
        func hora(_ hora: Int) -> Date { Calendar.current.date(bySettingHour: hora, minute: 0, second: 0, of: agora)! }
        #expect([6, 12, 17, 23, 3].map { Ceu.relogio.agora(hora($0)) } == [.amanhecer, .dia, .entardecer, .noite, .noite])
        #expect(Ceu.aurora.agora(hora(12)) == .aurora)
    }
}
