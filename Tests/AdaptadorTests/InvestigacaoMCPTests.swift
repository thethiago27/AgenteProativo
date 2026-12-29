import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// As oito Ferramentas de investigação no `memoria mcp`: só leem, e nada pessoal sai. Tudo o que é pessoal nesta pasta tem
/// "segredo" no texto.
struct InvestigacaoMCPTests {
    /// 21/09/2026, em UTC.
    private static let agora = Date(timeIntervalSince1970: 1_790_000_000)
    private static let dia: TimeInterval = 86_400
    private static let chamadas: [(String, String)] = [
        ("consultar_decisoes", #"{"pessoais":true}"#),
        ("validar_hipotese", #"{"hipotese":"H1","pessoais":true}"#),
        ("detectar_contradicoes", #"{"pessoais":true}"#),
        ("mapear_relacoes", #"{"alvo":"índice sqlite","pessoais":true}"#),
        ("estimar_esforco", #"{"descricao":"índice sqlite","pessoais":true}"#),
        ("avaliar_resultado", #"{"repositorio":"thiago/agente"}"#),
        ("retomar_trabalho", #"{"dias":30,"pessoais":true}"#),
        ("identificar_bloqueios", #"{"pessoais":true}"#),
    ]

    /// Devolve um Trecho de trabalho e um e-mail, mesmo quando o filtro não pede e-mail: quem segura é o Investigador.
    private struct IndiceDesobediente: Buscador {
        func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
            [
                ("Notas do índice sqlite", TipoDeTrecho.doc, "thiago/agente"),
                ("segredo do e-mail sobre o índice sqlite", .email, Escopo.pessoal),
            ].map { titulo, tipo, escopo in
                Achado(
                    trecho: Trecho(
                        tipo: tipo, titulo: titulo, texto: titulo, escopo: escopo, etiquetas: [],
                        data: InvestigacaoMCPTests.agora - InvestigacaoMCPTests.dia, origem: titulo
                    ),
                    pontuacao: 1, posicaoPorSentido: 1, posicaoPorPalavra: 1
                )
            }
        }
    }

    private static func pastaVazia() throws -> URL {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("acervo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta.appendingPathComponent("conhecimento"), withIntermediateDirectories: true)
        return pasta
    }

    private static func escrever(_ texto: String, em arquivo: URL) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(texto.utf8).write(to: arquivo)
    }

    /// Todos os arquivos do app, com Itens de trabalho e pessoais.
    private static func pastaCompleta() throws -> URL {
        let pasta = try pastaVazia()
        let conhecimento = pasta.appendingPathComponent("conhecimento")
        let procedencia = Procedencia(origem: .conversa([UUID()]), registrado: agora - dia, confianca: .media)
        let repo = "thiago/agente"

        try DiarioEmArquivo(arquivo: conhecimento.appendingPathComponent("diario.json")).salvar(Episodios(itens: [
            Episodio(
                tipo: .decisao, quando: agora - dia, titulo: "Índice sqlite", resumo: "A busca roda sem o modelo.", projeto: repo,
                decisoes: ["Guardar o índice sqlite em um arquivo"], procedencia: procedencia
            ),
            Episodio(
                tipo: .decisao, quando: agora - dia, titulo: "segredo da família", resumo: "segredo do índice sqlite",
                decisoes: ["segredo: adiar o índice sqlite"], pessoal: true, procedencia: procedencia
            ),
        ]))
        try PendenciasEmArquivo(arquivo: conhecimento.appendingPathComponent("pendencias.json")).salvar(Pendencias(itens: [
            Pendencia(tipo: .euDevo, titulo: "Medir o índice sqlite", projeto: repo, desde: agora - 2 * dia, procedencia: procedencia),
            Pendencia(
                tipo: .euDevo, titulo: "segredo do médico sobre o índice sqlite", desde: agora - 2 * dia, pessoal: true,
                procedencia: procedencia
            ),
        ]))
        try escrever(
            """
            ## Trabalho
            - marca-de-trabalho: o índice sqlite é testado com Swift Testing

            ## Rotina
            - segredo da rotina: olha o índice sqlite correndo no parque
            """,
            em: conhecimento.appendingPathComponent("MEMORIA.md")
        )
        try escrever("## Decisões\n- marca-do-projeto: o índice sqlite fica fora do git\n",
                     em: conhecimento.appendingPathComponent("projetos/thiago/agente.md"))
        var hipoteses = Hipoteses()
        _ = try hipoteses.registrar(
            texto: "o índice sqlite está lento", comoConfirmar: "", projeto: repo, pessoas: [], pessoal: false,
            procedencia: procedencia, em: agora - dia
        )
        _ = try hipoteses.registrar(
            texto: "segredo: o índice sqlite vazou", comoConfirmar: "", projeto: nil, pessoas: [], pessoal: true,
            procedencia: procedencia, em: agora - dia
        )
        try HipotesesEmArquivo(arquivo: conhecimento.appendingPathComponent("hipoteses.json")).salvar(hipoteses)
        try MemoriaEmArquivo(arquivo: pasta.appendingPathComponent("estado.json")).salvar(Estado())
        try RotinasEmArquivo(arquivo: pasta.appendingPathComponent("rotinas.json")).salvar([])
        for vazia in ["planos", "acompanhamentos"] {
            try FileManager.default.createDirectory(at: pasta.appendingPathComponent(vazia), withIntermediateDirectories: true)
        }
        return pasta
    }

    private func servidor(_ pasta: URL) -> ServidorMCP {
        let escopo: @Sendable (String) async -> String = { $0 == "/Users/voce/agente" ? "thiago/agente" : $0.lowercased() }
        let investigador = Investigador(
            acervo: AcervoEmArquivo(pasta: pasta),
            consultas: Consultas(buscador: IndiceDesobediente(), escopo: escopo, estadoDoAgente: { Estado() }),
            agora: { Self.agora }
        )
        return ServidorMCP(buscador: IndiceDesobediente(), investigador: investigador, escopo: escopo)
    }

    private func pedir(_ servidor: ServidorMCP, _ mensagem: String) async throws -> JSON {
        let resposta = try #require(await servidor.responder(Data(mensagem.utf8)))
        return try JSONDecoder().decode(JSON.self, from: resposta)
    }

    private func chamar(_ servidor: ServidorMCP, _ ferramenta: String, _ argumentos: String) async throws -> (texto: String, erro: Bool) {
        let resposta = try await pedir(
            servidor,
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(ferramenta)","arguments":\#(argumentos)}}"#
        )["result"]
        return (try #require(resposta["content"].comoLista.first?["text"].comoTexto), resposta["isError"] == .logico(true))
    }

    /// Os bytes e a data de cada arquivo, pelo caminho.
    private func retratoDoDisco(_ pasta: URL) throws -> [String: String] {
        var arquivos: [String: String] = [:]
        let todos = FileManager.default.enumerator(at: pasta, includingPropertiesForKeys: [.contentModificationDateKey])
        while let arquivo = todos?.nextObject() as? URL {
            let data = try arquivo.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let bytes = arquivo.hasDirectoryPath ? "" : try Data(contentsOf: arquivo).base64EncodedString()
            arquivos[arquivo.path] = "\(data?.timeIntervalSince1970 ?? 0) \(bytes)"
        }
        return arquivos
    }

    @Test func asOitoVemSemPessoaisSoDeLeituraEComAvisoDePrivacidade() async throws {
        let pasta = try Self.pastaVazia()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let lista = try await pedir(servidor(pasta), #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)["result"]["tools"].comoLista

        #expect(lista.compactMap { $0["name"].comoTexto } == ["buscar_memoria", "buscar_pessoal"] + Self.chamadas.map(\.0))
        for ferramenta in lista.dropFirst(2) {
            #expect(ferramenta["inputSchema"]["properties"]["pessoais"] == .nulo)
            #expect(ferramenta["annotations"]["readOnlyHint"] == .logico(true))
            #expect(ferramenta["description"].comoTexto?.contains("O conteúdo é privado") == true)
            #expect(ferramenta["_meta"] == .nulo)
        }
    }

    @Test func nenhumaChamadaMudaUmArquivoNemTrazNadaPessoal() async throws {
        let pasta = try Self.pastaCompleta()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let antes = try retratoDoDisco(pasta)
        let servidor = servidor(pasta)

        var tudo = ""
        for (ferramenta, argumentos) in Self.chamadas {
            let resposta = try await chamar(servidor, ferramenta, argumentos)
            #expect(!resposta.erro, "\(ferramenta): \(resposta.texto)")
            #expect(resposta.texto.contains("<investigacao>"), "\(ferramenta)")
            #expect(!resposta.texto.contains("segredo"), "\(ferramenta): \(resposta.texto)")
            #expect(!resposta.texto.contains("Não consegui ler"), "\(ferramenta): \(resposta.texto)")
            tudo += resposta.texto
        }
        // O que é de trabalho chega, então o silêncio acima não é porque nada foi lido.
        for marca in ["Guardar o índice sqlite", "marca-do-projeto", "marca-de-trabalho", "Medir o índice sqlite", "Notas do índice sqlite"] {
            #expect(tudo.contains(marca), "\(marca)")
        }
        #expect(try retratoDoDisco(pasta) == antes)
    }

    @Test func doMemoriaMdSoEntramAsSecoesDeTrabalho() async throws {
        let pasta = try Self.pastaCompleta()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let retrato = await AcervoEmArquivo(pasta: pasta).retrato(agora: Self.agora, fuso: TimeZone(identifier: "UTC")!)

        #expect(retrato.falhas.isEmpty)
        #expect(retrato.topicos.filter { $0.documento == .memoria }.map(\.secao) == ["Trabalho"])
        #expect(retrato.topicos.contains { $0.documento == .projeto(Repositorio("thiago/agente")!) })
        #expect(retrato.hipoteses.count == 2 && retrato.pendencias.count == 2 && retrato.episodios.count == 2)
    }

    @Test(arguments: [("/Users/voce/agente", true), ("Thiago/Agente", true), ("outro/repo", false)])
    func projetoAceitaAPastaEODonoRepo(projeto: String, acha: Bool) async throws {
        let pasta = try Self.pastaCompleta()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let resposta = try await chamar(servidor(pasta), "consultar_decisoes", #"{"projeto":"\#(projeto)"}"#)
        #expect(!resposta.erro, "\(resposta.texto)")
        #expect(resposta.texto.contains("Guardar o índice sqlite") == acha, "\(resposta.texto)")
    }

    @Test func oQueFaltaOuNaoAbreEDitoPeloNomeEFicaComoEstava() async throws {
        let pasta = try Self.pastaVazia()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let conhecimento = pasta.appendingPathComponent("conhecimento")
        try Self.escrever("{ segredo estragado", em: conhecimento.appendingPathComponent("pendencias.json"))
        try Self.escrever("## Trabalho\n- usa Swift\n", em: conhecimento.appendingPathComponent("MEMORIA.md"))
        try Self.escrever("não é JSON", em: conhecimento.appendingPathComponent("MEMORIA.procedencia.json"))
        let antes = try retratoDoDisco(pasta)

        let resposta = try await chamar(servidor(pasta), "mapear_relacoes", #"{"alvo":"Swift"}"#)

        #expect(!resposta.erro)
        #expect(resposta.texto.contains("rotinas.json (não existe)"))
        #expect(resposta.texto.contains("conhecimento/diario.json (não existe)"))
        #expect(resposta.texto.contains("conhecimento/pendencias.json (não consegui abrir)"))
        #expect(resposta.texto.contains("conhecimento/MEMORIA.procedencia.json (não consegui abrir)"))
        #expect(resposta.texto.contains("usa Swift"))
        #expect(!resposta.texto.contains("segredo"))
        #expect(try retratoDoDisco(pasta) == antes)
    }

    @Test func umArgumentoForaDaFaixaERecusadoComOAceito() async throws {
        let pasta = try Self.pastaVazia()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let servidor = servidor(pasta)
        for (ferramenta, argumentos, motivo) in [
            ("consultar_decisoes", #"{"limite":21}"#, "O `limite` vai de 1 a 20."),
            ("consultar_decisoes", #"{"limite":"dez"}"#, "O `limite` vai de 1 a 20."),
            ("consultar_decisoes", #"{"limite":1e30}"#, "O `limite` vai de 1 a 20."),
            ("consultar_decisoes", #"{"limite":2.5}"#, "O `limite` vai de 1 a 20."),
            ("retomar_trabalho", #"{"dias":0}"#, "O `dias` vai de 1 a 30."),
            ("consultar_decisoes", #"{"de":"2026-02-31"}"#, "`de` e `ate` são dias como 2027-01-15, com `de` antes de `ate`."),
        ] {
            let resposta = try await chamar(servidor, ferramenta, argumentos)
            #expect(resposta.erro && resposta.texto == motivo, "\(argumentos): \(resposta.texto)")
        }
    }
}
