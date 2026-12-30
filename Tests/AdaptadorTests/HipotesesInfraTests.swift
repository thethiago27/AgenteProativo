import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

/// O que a camada das Hipóteses e as Ferramentas de raciocínio deixam no disco e mostram ao Claude.
@Suite struct HipotesesInfraTests {
    private struct Ferramentas: FerramentasDoChat {
        var capacidades: Set<CapacidadeDoChat> = []
        var delegado: @Sendable (PedidoDeDelegacao) -> Void = { _ in }
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "nada" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "nada" }
        func verAgente() async throws -> String { "livre" }
        func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String { "não" }
        func delegar(_ pedido: PedidoDeDelegacao) async throws -> String {
            delegado(pedido)
            return "mostrei o cartão"
        }
    }

    private func comPasta(_ corpo: (URL) throws -> Void) throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("hipoteses-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try corpo(pasta)
    }

    private func nomes(_ declaracoes: [JSON]) -> Set<String> { Set(declaracoes.compactMap { $0["name"].comoTexto }) }

    /// Req 6.1, 6.2 e 6.6.
    @Test func oArquivoDasHipotesesEhSoSeuEAbreVazioQuandoNaoExiste() throws {
        try comPasta { pasta in
            let conhecimento = pasta.appendingPathComponent("conhecimento")
            let arquivo = HipotesesEmArquivo(arquivo: conhecimento.appendingPathComponent("hipoteses.json"))
            #expect(try arquivo.carregar() == Hipoteses())
            #expect(!FileManager.default.fileExists(atPath: arquivo.arquivo.path), "ler não cria o arquivo")

            var hipoteses = Hipoteses()
            for texto in ["o deploy falha sem o wrangler", "o índice está lento"] {
                _ = try hipoteses.registrar(
                    texto: texto, comoConfirmar: "medir", projeto: "dono/site", pessoas: ["Ana"], pessoal: false,
                    procedencia: Procedencia(origem: .voce, registrado: Date(timeIntervalSince1970: 1_800_000_000), confianca: .media),
                    em: Date(timeIntervalSince1970: 1_800_000_000)
                )
                try arquivo.salvar(hipoteses)
                #expect(try arquivo.carregar() == hipoteses)
            }
            #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)
            // Gravado de uma vez: nenhum pedaço sobra ao lado.
            #expect(try FileManager.default.contentsOfDirectory(atPath: conhecimento.path) == ["hipoteses.json"])
        }
    }

    /// Req 6.5: o motivo aparece, e o arquivo fica como estava.
    @Test func umArquivoEstragadoLancaEFicaComoEsta() throws {
        try comPasta { pasta in
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            let destino = pasta.appendingPathComponent("hipoteses.json")
            try Data("{ estragado".utf8).write(to: destino)
            #expect(throws: (any Error).self) { try HipotesesEmArquivo(arquivo: destino).carregar() }
            #expect(try String(contentsOf: destino, encoding: .utf8) == "{ estragado")
        }
    }

    @Test func oArquivoDasHipotesesEstaNasDuasListasProtegidas() {
        let caminho = PastasProtegidas.doApp + "/conhecimento/hipoteses.json"
        #expect(PastasProtegidas.lista.contains(caminho) && PastasProtegidas.semEscrita.contains(caminho))
    }

    /// Req 1.1 e 19.7: cada capacidade traz só as suas, sem a marca que as deixaria sempre à vista.
    @Test func cadaCapacidadeTrazSoAsSuasESemMarca() throws {
        let deInvestigar = Set([
            "consultar_decisoes", "validar_hipotese", "detectar_contradicoes", "mapear_relacoes", "estimar_esforco", "avaliar_resultado",
            "retomar_trabalho", "identificar_bloqueios",
        ])
        let sem = ServidorDoChat(ferramentas: Ferramentas())
        let casos: [(CapacidadeDoChat, Set<String>)] = [
            (.investigar, deInvestigar), (.hipoteses, ["registrar_hipotese"]), (.simular, ["simular_acao"]),
        ]
        for (capacidade, esperadas) in casos {
            let com = ServidorDoChat(ferramentas: Ferramentas(capacidades: [capacidade]))
            #expect(nomes(com.oferecidas).subtracting(nomes(sem.oferecidas)) == esperadas)
            for declaracao in com.oferecidas where esperadas.contains(declaracao["name"].comoTexto ?? "") {
                #expect(declaracao["_meta"] == .nulo, "\(declaracao["name"])")
                // Só anotar uma hipótese grava alguma coisa.
                #expect((declaracao["annotations"]["readOnlyHint"] == .logico(true)) == (capacidade != .hipoteses), "\(declaracao["name"])")
            }
        }
    }

    /// Sem a busca, o Claude Code mostra as escondidas desde o começo: só a sessão que tem alguma escondida a recebe.
    @Test func soASessaoComFerramentaEscondidaPedeABusca() {
        #expect(!ServidorDoChat(ferramentas: Ferramentas()).temEscondidas)
        let visiveis = Set(CapacidadeDoChat.allCases).subtracting([.investigar, .hipoteses, .simular, .espaco])
        #expect(!ServidorDoChat(ferramentas: Ferramentas(capacidades: visiveis)).temEscondidas)
        for capacidade in [CapacidadeDoChat.investigar, .hipoteses, .simular, .espaco] {
            #expect(ServidorDoChat(ferramentas: Ferramentas(capacidades: [capacidade])).temEscondidas, "\(capacidade)")
        }
    }

    /// Req 20.5.
    @Test func delegarAceitaInvestigar() async {
        await confirmation { chegou in
            let servidor = ServidorDoChat(ferramentas: Ferramentas(capacidades: [.delegar]) { pedido in
                #expect(pedido.ferramentas == [.memoria, .investigar])
                chegou()
            })
            let resposta = await servidor.chamar("delegar", [
                "especialista": "Segurança", "pergunta": "o que já decidimos?", "ferramentas": ["memoria", "investigar"],
            ])
            #expect(resposta["result"]["isError"] == .logico(false), "\(resposta)")
            let declarada = servidor.oferecidas.first { $0["name"].comoTexto == "delegar" }
            let opcoes = declarada?["inputSchema"]["properties"]["ferramentas"]["items"]["enum"].comoLista.compactMap(\.comoTexto) ?? []
            #expect(Set(opcoes) == Set(FerramentaDeLeitura.allCases.map(\.rawValue)))
        }
    }

    /// Req 20.3: um perfil gravado antes de `investigar` existir abre igual, sem ganhar a ferramenta.
    @Test func umPerfilAntigoAbreIgual() throws {
        try comPasta { pasta in
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            let arquivo = pasta.appendingPathComponent("especialistas.json")
            // Como o app gravava antes desta spec.
            try Data("""
                [{"nome":"Segurança","objetivo":"Revisar auth","ferramentas":["pesquisa","paginas","memoria","pessoal","pendencias","agente"],
                "projetos":["dono/site"],"orcamento":{"pesquisas":2,"paginas":3,"minutos":5}}]
                """.utf8).write(to: arquivo)
            let loja = EspecialistasEmArquivo(arquivo: arquivo)
            let perfil = PerfilDeEspecialista(
                nome: "Segurança", objetivo: "Revisar auth", ferramentas: [.pesquisa, .paginas, .memoria, .pessoal, .pendencias, .agente],
                projetos: [Repositorio("dono/site")!], orcamento: OrcamentoDeEspecialista(pesquisas: 2, paginas: 3, minutos: 5)
            )
            #expect(try loja.carregar() == [perfil])
        }
    }
}
