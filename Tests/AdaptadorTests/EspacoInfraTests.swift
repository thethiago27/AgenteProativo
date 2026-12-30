import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// O Mundo no disco, as ferramentas que o Claude recebe para ele e o que ele manda nelas.
@Suite struct EspacoInfraTests {
    private final class Ferramentas: FerramentasDoChat {
        let capacidades: Set<CapacidadeDoChat>
        let pedidos = Mutex<[PedidoNoEspaco]>([])
        init(_ capacidades: Set<CapacidadeDoChat>) { self.capacidades = capacidades }
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "ok" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "ok" }
        func verAgente() async throws -> String { "ok" }
        func usarEspaco(_ pedido: PedidoNoEspaco) async throws -> String {
            pedidos.withLock { $0.append(pedido) }
            return "ok"
        }
    }

    private static let doEspaco = ["ver_espaco", "criar_no_espaco", "mudar_no_espaco", "tirar_do_espaco", "mudar_ambiente"]

    @Test func oMundoVoltaIgualSoVoceLeEEstragadoNaoEhSobrescrito() async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("espaco-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = MundoEmArquivo(arquivo: pasta.appendingPathComponent("conhecimento/mundo.json"))
        #expect(try arquivo.carregar() == Mundo())
        var mundo = Mundo()
        let agora = Date(timeIntervalSince1970: 1_800_000_000)
        mundo.assentar(["a/um", "b/dois"], agora: agora)
        let peca = Peca(.anel, cor: Cor("#A1B2C3")!, tamanho: Vetor(3, 0.3, 3), posicao: Vetor(0, 2, 0), giro: Vetor(90, 0, 0), material: .vidro)
        try mundo.fazer(.criar(PedidoDeCriacao(nome: "Portal", frase: "Dá para longe.", pecas: [peca], movimento: .girar), id: UUID()), agora: agora)
        mundo.ligar(true, agora: agora)
        try arquivo.salvar(mundo)
        #expect(try arquivo.carregar() == mundo)
        #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)

        let estragado = Data("{estragado".utf8)
        try estragado.write(to: arquivo.arquivo)
        await #expect(throws: (any Error).self) { try await Zelador(arquivo: arquivo).ligar(false) }
        #expect(try Data(contentsOf: arquivo.arquivo) == estragado)
    }

    /// Numa conversa, elas esperam pela busca de ferramentas. Numa Visita, estão à vista, e só há elas e a memória.
    @Test func aVisitaMostraOEspacoEAConversaOEsconde() async {
        let conversa = ServidorDoChat(ferramentas: Ferramentas([.pessoal, .agente, .espaco]))
        let visita = ServidorDoChat(ferramentas: Ferramentas([.espaco, .visita]))
        func nomes(_ servidor: ServidorDoChat) -> [String] { servidor.oferecidas.compactMap { $0["name"].comoTexto } }
        #expect(nomes(conversa) == ["buscar_memoria", "buscar_pessoal", "ver_agente"] + Self.doEspaco && conversa.temEscondidas)
        #expect(nomes(visita) == ["buscar_memoria"] + Self.doEspaco + ["terminar_visita"] && !visita.temEscondidas)
        #expect(ArgumentosDoEspaco.nomes == Set(Self.doEspaco + ["terminar_visita"]))
        #expect(await conversa.chamar("terminar_visita", ["relato": "x"])["error"]["code"].comoNumero == -32602)
        #expect(await ServidorDoChat(ferramentas: Ferramentas([])).chamar("ver_espaco", [:])["error"]["code"].comoNumero == -32602)
    }

    @Test func oQueOClaudeMandaViraPedido() async throws {
        let ferramentas = Ferramentas([.espaco, .visita])
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        let peca: JSON = ["forma": "Esfera", "cor": "#ffcc00", "tamanho": [2, 2, 2], "posicao": [0, 1, 0], "material": "luz"]
        let chamadas: [(String, JSON)] = [
            ("ver_espaco", [:]), ("ver_espaco", ["codigo": "C2"]),
            ("criar_no_espaco", ["nome": "Sol", "frase": "Um sol pequeno.", "pecas": [peca], "lugar": ["x": 12, "z": -4], "movimento": "flutuar"]),
            ("mudar_no_espaco", ["codigo": "C1", "giro": 45]), ("tirar_do_espaco", ["codigo": "C1"]), ("mudar_ambiente", ["ceu": "aurora"]),
            ("terminar_visita", ["relato": "Fiz um sol."]),
        ]
        for (nome, argumentos) in chamadas { #expect(await servidor.chamar(nome, argumentos)["result"]["isError"] == .logico(false), "\(nome)") }
        let sol = Peca(.esfera, cor: Cor("#FFCC00")!, tamanho: Vetor(2, 2, 2), posicao: Vetor(0, 1, 0), material: .luz)
        #expect(ferramentas.pedidos.withLock { $0 } == [
            .ver(codigo: nil), .ver(codigo: "C2"),
            .criar(PedidoDeCriacao(nome: "Sol", frase: "Um sol pequeno.", pecas: [sol], lugar: Lugar(x: 12, z: -4), movimento: .flutuar)),
            .mudar(codigo: "C1", MudancaNaCriacao(giro: 45)), .tirar(codigo: "C1"), .ambiente(ceu: .aurora, chao: nil), .terminar(relato: "Fiz um sol."),
        ])
    }

    /// O texto do erro volta ao Claude: precisa dizer qual peça e qual campo.
    @Test func oQueEleMandaErradoDizOndeEstaOErro() async {
        let ferramentas = Ferramentas([.espaco])
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        func criar(_ peca: JSON) -> JSON { ["nome": "x", "frase": "y", "pecas": [["forma": "caixa", "cor": "#000000", "tamanho": [1, 1, 1], "posicao": [0, 0, 0]], peca]] }
        let casos: [(String, JSON, String)] = [
            ("criar_no_espaco", criar(["forma": "cubo", "cor": "#000000", "tamanho": [1, 1, 1], "posicao": [0, 0, 0]]), "forma da peça 2"),
            ("criar_no_espaco", criar(["forma": "caixa", "cor": "azul", "tamanho": [1, 1, 1], "posicao": [0, 0, 0]]), "Na peça 2, a `cor`"),
            ("criar_no_espaco", criar(["forma": "caixa", "cor": "#000000", "tamanho": [1, 1], "posicao": [0, 0, 0]]), "Na peça 2, o `tamanho`"),
            ("criar_no_espaco", ["nome": "x", "frase": "y", "pecas": "muitas"], "precisa ser uma lista"),
            ("criar_no_espaco", ["nome": "x", "frase": "y", "pecas": .lista(Array(repeating: [:], count: 2_000))], "esta tem 2000"),
            ("mudar_no_espaco", ["nome": "x"], "Faltou o `codigo`"), ("mudar_ambiente", ["ceu": "roxo"], "`aurora`"),
        ]
        for (nome, argumentos, trecho) in casos {
            let resposta = await servidor.chamar(nome, argumentos)
            #expect(resposta["result"]["isError"] == .logico(true) && resposta["result"]["content"].comoLista[0]["text"].comoTexto?.contains(trecho) == true, "\(resposta)")
        }
        #expect(ferramentas.pedidos.withLock { $0 }.isEmpty)
    }

    @Test func oMundoEstaNasDuasListasProtegidas() {
        let caminho = PastasProtegidas.doApp + "/conhecimento/mundo.json"
        #expect(PastasProtegidas.lista.contains(caminho) && PastasProtegidas.semEscrita.contains(caminho))
        #expect(ConhecimentoLocal.mundo.arquivo.path.hasSuffix("/conhecimento/mundo.json"))
    }

    @Test func oEnderecoDoEspacoSoAbreOEspaco() {
        #expect(LinkDoApp.abrirEspaco.absoluteString == "agenteproativo://espaco" && LinkDoApp.espaco(em: LinkDoApp.abrirEspaco))
        #expect(!LinkDoApp.feed(em: LinkDoApp.abrirEspaco) && !LinkDoApp.espaco(em: LinkDoApp.abrirFeed) && !LinkDoApp.espaco(em: URL(string: "https://espaco")!))
    }
}
