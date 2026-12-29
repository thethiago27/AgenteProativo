import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// O Feed no disco, as ferramentas que o Claude recebe nele e o que sai do Mac.
@Suite struct FeedInfraTests {
    private func comPasta<T>(_ corpo: (URL) async throws -> T) async throws -> T {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("feed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return try await corpo(pasta)
    }

    private static func item(_ titulo: String, tema: String = "Swift", reacao: Reacao? = nil) -> ItemDoFeed {
        ItemDoFeed(
            tipo: .noticia, titulo: titulo, resumo: "O que mudou.", porque: "Você gosta.", temas: [tema],
            link: "https://swift.org/\(titulo.lowercased().replacingOccurrences(of: " ", with: "-"))", chegou: Date(timeIntervalSinceNow: -3_600), curadoria: UUID(),
            reacao: reacao, reagiuEm: reacao.map { _ in Date(timeIntervalSinceNow: -60) }
        )
    }

    // MARK: Disco

    /// Req 7.1 e 7.2.
    @Test func oFeedVoltaIgualSoVoceLeEEstragadoNaoSomeNemEhSobrescrito() async throws {
        try await comPasta { pasta in
            let arquivo = FeedEmArquivo(arquivo: pasta.appendingPathComponent("conhecimento/feed.json"))
            #expect(try arquivo.carregar() == Feed())
            let feed = Feed(ligado: true, avisar: false, itens: [Self.item("Um", reacao: .interessa), Self.item("Dois")], ligadoEm: Date(timeIntervalSinceNow: -9_000))
            try arquivo.salvar(feed)
            #expect(try arquivo.carregar() == feed)
            #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)

            let estragado = Data("{estragado".utf8)
            try estragado.write(to: arquivo.arquivo)
            #expect(throws: (any Error).self) { try arquivo.carregar() }
            let mural = Mural(arquivo: arquivo)
            await #expect(throws: (any Error).self) { try await mural.ligar(true) }
            await mural.registrar { feed, _ in feed.falha = "x" }
            #expect(try Data(contentsOf: arquivo.arquivo) == estragado)
        }
    }

    // MARK: Ferramentas

    private final class Ferramentas: FerramentasDoChat {
        let capacidades: Set<CapacidadeDoChat>
        let propostas = Mutex<[PropostaDeItem]>([])
        init(_ capacidades: Set<CapacidadeDoChat>) { self.capacidades = capacidades }
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "ok" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "ok" }
        func verAgente() async throws -> String { "ok" }
        func nadaNovo(_ motivo: String) async throws -> String { "ok" }
        func publicarNoFeed(_ proposta: PropostaDeItem) async throws -> String {
            propostas.withLock { $0.append(proposta) }
            guard proposta.tipo != "outro" else { throw TriagemDoFeed.Recusa.tipoDesconhecido }
            return "ok"
        }
    }

    private static func nomes(_ capacidades: Set<CapacidadeDoChat>) -> [String] {
        ServidorDoChat(ferramentas: Ferramentas(capacidades)).oferecidas.compactMap { $0["name"].comoTexto }
    }

    /// Req 5.1: no Feed, só as cinco. As sessões de sempre continuam com os e-mails e o agente.
    @Test func oFeedOfereceSoAsCincoEAsOutrasSessoesNaoMudam() async {
        #expect(Self.nomes([.pesquisa, .paginas, .feed]).sorted() == ["abrir_pagina", "buscar_memoria", "nada_novo", "pesquisar", "publicar_no_feed"])
        #expect(Self.nomes([.paginas, .feed]).sorted() == ["abrir_pagina", "buscar_memoria", "nada_novo", "publicar_no_feed"])
        #expect(Self.nomes([.pessoal, .agente, .tarefas]) == ["buscar_memoria", "buscar_pessoal", "ver_agente", "propor_tarefa"])
        #expect(Self.nomes([.pessoal, .agente, .avisos]) == ["buscar_memoria", "buscar_pessoal", "ver_agente", "avisar", "nada_novo"])
        // O nome de uma ferramenta que não foi oferecida não funciona.
        let servidor = ServidorDoChat(ferramentas: Ferramentas([.paginas, .feed]))
        for nome in ["buscar_pessoal", "ver_agente", "avisar", "propor_tarefa", "criar_rotina", "ver_agenda", "Bash"] {
            #expect(await servidor.chamar(nome, ["pergunta": "x"])["error"]["code"].comoNumero == -32602, "\(nome)")
        }
    }

    @Test func traduzUmItem() async {
        let ferramentas = Ferramentas([.feed])
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        func erro(_ argumentos: JSON) async -> Bool {
            await servidor.responder("tools/call", ["name": "publicar_no_feed", "arguments": argumentos])["result"]["isError"] == .logico(true)
        }
        #expect(await !erro([
            "tipo": "promocao", "titulo": " Tênis ", "resumo": "Bom.", "porque": "Você corre.", "temas": ["Corrida", "Tênis"], "link": "https://loja.com/a", "preco": "R$ 199",
        ]))
        #expect(await !erro(["tipo": "noticia", "titulo": "Swift 7", "resumo": "Saiu.", "porque": "Você usa.", "temas": "Swift", "link": "https://swift.org/7", "preco": ""]))
        // Quem confere os campos é a triagem: o que faltar vira uma recusa que o Claude entende.
        #expect(await erro(["tipo": "outro"]))
        #expect(ferramentas.propostas.withLock { $0 } == [
            PropostaDeItem(tipo: "promocao", titulo: "Tênis", resumo: "Bom.", porque: "Você corre.", temas: ["Corrida", "Tênis"], link: "https://loja.com/a", preco: "R$ 199"),
            PropostaDeItem(tipo: "noticia", titulo: "Swift 7", resumo: "Saiu.", porque: "Você usa.", temas: ["Swift"], link: "https://swift.org/7"),
            PropostaDeItem(tipo: "outro", titulo: "", resumo: "", porque: "", temas: [], link: ""),
        ])
    }

    /// Req 9.3.
    @Test func oEnderecoDoFeedSoAbreOFeed() {
        #expect(LinkDoApp.abrirFeed.absoluteString == "agenteproativo://feed" && LinkDoApp.feed(em: LinkDoApp.abrirFeed))
        #expect(LinkDoApp.conversa(em: LinkDoApp.abrirFeed) == nil && !LinkDoApp.feed(em: LinkDoApp.abrir(UUID())))
        #expect(!LinkDoApp.feed(em: URL(string: "https://feed")!))
    }

    // MARK: Privacidade

    /// O Claude destes testes: roda o roteiro com as ferramentas da sessão e guarda tudo o que recebeu.
    private final class MotorDeRoteiro: MotorDeConversa {
        typealias Passo = @Sendable (any FerramentasDoChat) async throws -> Void
        private let passo: Passo
        private let ferramentas = Mutex<(any FerramentasDoChat)?>(nil)
        private let recebido = Mutex<[String]>([])
        init(_ passo: @escaping Passo) { self.passo = passo }
        var tudo: String { recebido.withLock { $0.joined(separator: "\n") } }
        func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String {
            recebido.withLock { $0.append(instrucoes) }
            self.ferramentas.withLock { $0 = ferramentas }
            return "s"
        }
        func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {
            recebido.withLock { $0.append(texto) }
            guard let ferramentas = ferramentas.withLock({ $0 }) else { throw SessaoPerdida() }
            try await passo(ferramentas)
        }
        func fechar(_ sessao: String) async {}
        func encerrar() async {}
    }

    private struct BuscaQueAnota: BuscaNaWeb {
        let consultas: @Sendable (String) -> Void
        func buscar(_ consulta: String) async throws -> AchadosNaWeb {
            consultas(consulta)
            return .lista([ResultadoDaBusca(titulo: "Swift 7", endereco: "https://swift.org/novo", trecho: "Saiu")])
        }
    }

    private struct LeitorDeUmaPagina: LeitorDePaginas {
        func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) { (Pagina(texto: "Swift 7 saiu."), endereco) }
    }

    private struct SemAchados: Buscador {
        func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] { [] }
    }

    /// Req 10.2 a 10.4: o que você achou de cada Item e o que ele aprendeu só vão ao Claude, e só na sessão que monta o Feed.
    @Test func asReacoesEOAprendizadoSoVaoAoClaudeNaCuradoria() async throws {
        try await comPasta { pasta in
            let (curtido, recusado, temaBom, temaRuim) = ("MARCADORCURTIDO71", "MARCADORRECUSADO72", "MARCADORTEMABOM73", "MARCADORTEMARUIM74")
            let marcadores = [curtido, recusado, temaBom, temaRuim]
            let arquivo = FeedEmArquivo(arquivo: pasta.appendingPathComponent("feed.json"))
            var feed = Feed(ligado: true, itens: (0..<3).flatMap {
                [Self.item("\(curtido) \($0)", tema: temaBom, reacao: .interessa), Self.item("\(recusado) \($0)", tema: temaRuim, reacao: .naoInteressa)]
            }, ligadoEm: .now)
            feed.pedirAgora = true
            try arquivo.salvar(feed)

            let corpos = Mutex<[String]>([]), consultas = Mutex<[String]>([])
            let revisor = RevisorGemini(chave: { "chave-de-teste" }) { pedido in
                let corpo = String(decoding: pedido.httpBody ?? Data(), as: UTF8.self)
                corpos.withLock { $0.append(corpo) }
                let resposta = corpo.contains("text_from_the_web") ? #"{"answers":{"ordens":{"type":"noul","noul":0.02}}}"# : #"""
                    {"answers":{"pedida":{"type":"noul","noul":0.95},"risco":{"type":"choice","choice":"harmless","probabilities":{"harmless":0.97,"leaks":0.03}}}}
                    """#
                return (Data(resposta.utf8), HTTPURLResponse(url: pedido.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }
            let porteiro = Porteiro(politica: PoliticaDoAssistente(casa: pasta.path, protegidas: PastasProtegidas.lista), revisor: revisor)
            let busca = BuscaQueAnota { consulta in consultas.withLock { $0.append(consulta) } }
            let navegador = Navegador(busca: busca, leitor: LeitorDeUmaPagina(), revisor: revisor)
            let consultasLocais = Consultas(buscador: SemAchados(), estadoDoAgente: { Estado() })
            func preparador(_ motor: MotorDeRoteiro) -> Preparador {
                Preparador(motor: motor, consultas: consultasLocais, navegador: navegador, porteiro: porteiro, pasta: pasta)
            }

            let resumo = "Saiu o Swift 7, e o compilador ficou bem mais rápido."
            let curadoria = MotorDeRoteiro { f in
                _ = try await f.pesquisar("novidades da linguagem Swift")
                _ = try await f.abrirPagina("https://swift.org/novo")
                _ = try await f.publicarNoFeed(PropostaDeItem(tipo: "noticia", titulo: "Swift 7", resumo: resumo, porque: "Você usa.", temas: ["Swift"], link: "https://swift.org/novo"))
            }
            let mural = Mural(arquivo: arquivo)
            await Curador(mural: mural, preparador: preparador(curadoria)).passar { _ in true }
            // A sessão do Feed rodou de verdade, com o aprendizado, e pôs o Item no disco.
            #expect(try arquivo.carregar().itens.first { $0.titulo == "Swift 7" }?.resumo == resumo)
            for marcador in marcadores { #expect(curadoria.tudo.contains(marcador), "faltou \(marcador)") }

            #expect(consultas.withLock { $0 } == ["novidades da linguagem Swift"])
            let enviados = corpos.withLock { $0 }
            #expect(enviados.contains { $0.contains("swift.org") } && enviados.contains { $0.contains("text_from_the_web") })
            for corpo in enviados { for marcador in marcadores { #expect(!corpo.contains(marcador), "vazou \(marcador)") } }

            // Conversa e rotina, com o mesmo feed.json no disco.
            let rotina = MotorDeRoteiro { f in _ = try await f.nadaNovo("nada") }
            _ = try await ExecutorDeRotina(preparador: preparador(rotina)).rodar(Rotina(
                tipo: .alerta, titulo: "Swift 7", objetivo: "Ver se saiu", cron: ExpressaoCron("0 9 * * *"), umaVez: false, pedido: "me avise", origem: .pedido, criada: .now
            ))
            let conversa = MotorDeRoteiro { _ in }
            let chats = ChatsEmArquivo(pasta: pasta.appendingPathComponent("chats"))
            await Atendente(motor: conversa, consultas: consultasLocais, arquivo: chats, repositorios: [], pasta: pasta, criarTarefa: { _ in }).enviar("oi", em: UUID())
            for motor in [rotina, conversa] {
                #expect(!motor.tudo.isEmpty)
                for marcador in marcadores { #expect(!motor.tudo.contains(marcador), "vazou \(marcador)") }
            }
        }
    }
}
