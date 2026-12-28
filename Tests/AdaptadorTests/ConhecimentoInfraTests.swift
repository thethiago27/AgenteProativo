#if canImport(SQLite3) && canImport(Accelerate)
import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

private func pastaNova() throws -> URL {
    let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("conhecimento-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    return pasta.resolvingSymlinksInPath()
}

private func codificado(
    _ titulo: String, _ texto: String, vetor: [Float], tipo: TipoDeTrecho = .memoria, escopo: String = "global",
    pasta: String? = nil
) -> TrechoCodificado {
    TrechoCodificado(
        trecho: Trecho(
            tipo: tipo, titulo: titulo, texto: texto, escopo: escopo, etiquetas: ["projeto"],
            data: Date(timeIntervalSince1970: 1_000), origem: titulo, pasta: pasta
        ),
        vetor: vetor
    )
}

@Suite struct IndiceSQLiteTests {
    private func indiceComDados(_ arquivo: URL) async throws -> IndiceSQLite {
        let indice = try IndiceSQLite(arquivo: arquivo)
        try await indice.substituir(Origem(id: "deploy", assinatura: "1"), fonte: "f", modelo: "m", por: [
            codificado("deploy", "Publicação na Cloudflare com wrangler", vetor: [1, 0], escopo: "dono/site"),
        ])
        try await indice.substituir(Origem(id: "teste", assinatura: "1"), fonte: "f", modelo: "m", por: [
            codificado("teste", "O teste falhou na cidade", vetor: [0, 1], tipo: .regra),
        ])
        return indice
    }

    private func titulos(_ ids: [Int64], _ indice: IndiceSQLite) async throws -> [String] {
        let trechos = try await indice.trechos(ids)
        return ids.compactMap { trechos[$0]?.titulo }
    }

    @Test func buscaPorSentidoEPorPalavraComFiltro() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try await indiceComDados(pasta.appendingPathComponent("indice.db"))

        #expect(try await titulos(await indice.porSentido([0.1, 0.9], modelo: "m", filtro: .nenhum, limite: 5), indice) == ["teste", "deploy"])
        #expect(try await titulos(await indice.porSentido([0.1, 0.9], modelo: "m", filtro: Filtro(escopos: ["dono/site"]), limite: 5), indice) == ["deploy"])
        // Sem acento acha com acento.
        #expect(try await titulos(await indice.porPalavras(["publicacao"], filtro: .nenhum, limite: 5), indice) == ["deploy"])
        #expect(try await indice.porPalavras(["publicacao"], filtro: Filtro(tipos: [.regra]), limite: 5).isEmpty)
        // Termo curto não vira prefixo: "ci" não pode achar "cidade".
        #expect(try await indice.porPalavras(["ci"], filtro: .nenhum, limite: 5).isEmpty)
    }

    /// A aba Memória mostra o que há, uma linha por arquivo, conversa ou dia, e nunca o texto.
    @Test func listaOQueHaSemOTexto() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try IndiceSQLite(arquivo: pasta.appendingPathComponent("indice.db"))
        #expect(try await indice.contagem().isEmpty)

        let hoje = Date(timeIntervalSince1970: 1_000_000)
        func guardar(_ origem: String, fonte: String, _ tipo: TipoDeTrecho, _ trechos: [(titulo: String, dias: Double)]) async throws {
            try await indice.substituir(Origem(id: origem, assinatura: "1"), fonte: fonte, modelo: "m", por: trechos.map {
                TrechoCodificado(trecho: Trecho(
                    tipo: tipo, titulo: $0.titulo, texto: "segredo do texto", escopo: "dono/site", etiquetas: [],
                    data: hoje.addingTimeInterval($0.dias * 86_400), origem: origem, pasta: nil
                ), vetor: [])
            })
        }
        try await guardar("/c/1.jsonl", fonte: "claude", .conversa, [("primeira pergunta", -5), ("última pergunta", -1), ("do meio", -3)])
        try await guardar("/c/2.jsonl", fonte: "claude", .conversa, [("outra conversa", -2)])
        // O mesmo caminho em duas fontes são duas coisas.
        try await guardar("/c/2.jsonl", fonte: "codex", .conversa, [("no codex", -9)])
        for (dia, titulo) in [(-40.0, "mês passado"), (-1, "ontem"), (0, "hoje"), (1, "amanhã"), (300, "ano que vem")] {
            try await guardar("agenda:\(titulo)", fonte: "calendario", .evento, [(titulo, dia)])
        }

        #expect(try await indice.contagem() == [.conversa: 3, .evento: 5])
        let conversas = try await indice.itens(.conversa, limite: 10, hoje: hoje)
        // O título e a data são os do trecho mais novo.
        #expect(conversas.map(\.titulo) == ["última pergunta", "outra conversa", "no codex"])
        #expect(conversas.first.map { [$0.fonte, $0.origem, $0.escopo] } == ["claude", "/c/1.jsonl", "dono/site"])
        #expect(conversas.first?.data == hoje.addingTimeInterval(-86_400))
        #expect(Set(conversas.map(\.id)).count == 3)
        #expect(try await indice.itens(.conversa, limite: 2, hoje: hoje).count == 2)
        #expect(try await indice.itens(.email, limite: 10, hoje: hoje).isEmpty)
        // A agenda começa por hoje, e não pelo ano que vem.
        #expect(try await indice.itens(.evento, limite: 10, hoje: hoje).map(\.titulo) == ["hoje", "amanhã", "ano que vem", "ontem", "mês passado"])
    }

    @Test func semModeloOVetorVazioEGravadoEABuscaEPorPalavra() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try IndiceSQLite(arquivo: pasta.appendingPathComponent("indice.db"))
        try await indice.substituir(Origem(id: "a", assinatura: "1"), fonte: "f", modelo: "sem-modelo", por: [codificado("a", "deploy", vetor: [])])

        #expect(try await indice.porPalavras(["deploy"], filtro: .nenhum, limite: 5).count == 1)
        #expect(try await indice.porSentido([], modelo: "sem-modelo", filtro: .nenhum, limite: 5).isEmpty)
    }

    @Test func caracteresEspeciaisNaoQuebramAConsulta() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try await indiceComDados(pasta.appendingPathComponent("indice.db"))

        let achados = try await indice.porPalavras(["\"teste\"", "AND", "(", "NEAR/3", "*"], filtro: .nenhum, limite: 5)
        #expect(try await titulos(achados, indice) == ["teste"])
    }

    @Test func persisteSubstituiRemoveEMantemOFTSIntegro() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("indice.db")
        _ = try await indiceComDados(arquivo)

        let reaberto = try IndiceSQLite(arquivo: arquivo)
        #expect(try await reaberto.total() == 2)
        #expect(try await reaberto.assinaturas(fonte: "f") == ["deploy": "1", "teste": "1"])
        let conhecido = codificado("teste", "O teste falhou na cidade", vetor: [0, 1], tipo: .regra).trecho.paraCodificar
        #expect(try await reaberto.vetoresConhecidos([conhecido, "nunca visto"], modelo: "m") == [conhecido: [0, 1]])
        // Vetor de outro modelo não serve nem entra na comparação.
        #expect(try await reaberto.vetoresConhecidos([conhecido], modelo: "outro").isEmpty)
        #expect(try await reaberto.porSentido([0, 1], modelo: "outro", filtro: .nenhum, limite: 5).isEmpty)
        #expect(try await reaberto.guardados(origem: "deploy", fonte: "f").map(\.titulo) == ["deploy"])

        try await reaberto.substituir(Origem(id: "teste", assinatura: "2"), fonte: "f", modelo: "m", por: [codificado("teste", "novo conteúdo", vetor: [0, 1])])
        #expect(try await reaberto.porPalavras(["cidade"], filtro: .nenhum, limite: 5).isEmpty)
        try await reaberto.remover(origem: "deploy", fonte: "f")
        #expect(try await reaberto.porPalavras(["wrangler"], filtro: .nenhum, limite: 5).isEmpty)
        #expect(try await reaberto.total() == 1)

        let banco = try BancoSQLite(caminho: arquivo.path)
        try banco.executar("INSERT INTO busca (busca, rank) VALUES ('integrity-check', 1)")

    }

    @Test func esquecePastaExcluidaSemConfundirPastasParecidas() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try IndiceSQLite(arquivo: pasta.appendingPathComponent("indice.db"))
        for (id, onde) in [("a", "/x/meu_job"), ("b", "/x/meu_job/sub"), ("c", "/x/meuXjob"), ("d", "/x/meu_job2")] {
            try await indice.substituir(
                Origem(id: id, assinatura: "1"), fonte: "f", modelo: "m", por: [codificado(id, "texto", vetor: [1], pasta: onde)]
            )
        }

        try await indice.esquecer(pastas: ["/x/meu_job"])
        #expect(try await indice.total() == 2)
        #expect(try await indice.porPalavras(["texto"], filtro: .nenhum, limite: 9).count == 2)
    }

    @Test func naoDestroiUmIndiceDeVersaoMaisNova() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("indice.db")
        _ = try await indiceComDados(arquivo)
        try BancoSQLite(caminho: arquivo.path).executar("PRAGMA user_version = 99")

        #expect(throws: IndiceSQLite.EsquemaMaisNovo.self) { try IndiceSQLite(arquivo: arquivo) }
        let linhas = try BancoSQLite(caminho: arquivo.path).consultar("SELECT count(*) FROM trechos") { $0.inteiro(0) }
        #expect(linhas == [2])
    }

    @Test func subirDoEsquema2NaoPerdeNada() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("indice.db")
        _ = try await indiceComDados(arquivo)
        try BancoSQLite(caminho: arquivo.path).executar("PRAGMA user_version = 2")

        let indice = try IndiceSQLite(arquivo: arquivo)
        #expect(try await indice.total() == 2)
        #expect(try await indice.assinaturas(fonte: "f") == ["deploy": "1", "teste": "1"])
        #expect(try await indice.porPalavras(["publicacao"], filtro: .nenhum, limite: 5).count == 1)
        #expect(try await indice.porSentido([1, 0], modelo: "m", filtro: .nenhum, limite: 5).count == 2)
        // Um programa do esquema 2 encontra um número maior que o seu e não abre.
        #expect(try BancoSQLite(caminho: arquivo.path).consultar("PRAGMA user_version") { $0.inteiro(0) } == [3])
    }

    @Test func tipoDesconhecidoNaoApareceComoDocumento() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("indice.db")
        let indice = try await indiceComDados(arquivo)
        try BancoSQLite(caminho: arquivo.path).executar("UPDATE trechos SET tipo = 'futuro' WHERE origem = 'deploy'")

        #expect(try await titulos(await indice.porSentido([1, 0], modelo: "m", filtro: .nenhum, limite: 5), indice) == ["teste"])
        #expect(try await titulos(await indice.porPalavras(["wrangler"], filtro: .nenhum, limite: 5), indice).isEmpty)
    }

    @Test func esqueceSoAFontePedidaEAchaPorPeriodo() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let indice = try await indiceComDados(pasta.appendingPathComponent("indice.db"))
        func dia(_ numero: Double) -> Date { Date(timeIntervalSince1970: numero * 86_400) }
        for numero in [3.0, 1, 2, 9] {
            var item = codificado("dia \(Int(numero))", "consulta", vetor: [1, 0], tipo: .evento, escopo: Escopo.pessoal)
            item = TrechoCodificado(trecho: { var t = item.trecho; t.data = dia(numero); return t }(), vetor: item.vetor)
            try await indice.substituir(Origem(id: "agenda:\(numero)", assinatura: "1"), fonte: "calendario", modelo: "m", por: [item])
        }

        let achados = try await indice.noPeriodo(DateInterval(start: dia(1), end: dia(3)), tipos: [.evento], limite: 9)
        #expect(achados.map(\.titulo) == ["dia 1", "dia 2"])
        #expect(try await indice.noPeriodo(DateInterval(start: dia(0), end: dia(99)), tipos: [.email], limite: 9).isEmpty)
        // `recentes` vai do mais novo para o mais antigo, e o limite corta os antigos.
        #expect(try await indice.recentes(desde: dia(2), tipos: [.evento], limite: 9).map(\.titulo) == ["dia 9", "dia 3", "dia 2"])
        #expect(try await indice.recentes(desde: dia(0), tipos: [.evento], limite: 2).map(\.titulo) == ["dia 9", "dia 3"])
        #expect(try await indice.recentes(desde: dia(0), tipos: [.email], limite: 9).isEmpty)
        #expect(try await indice.recentes(desde: dia(0), tipos: [], limite: 9).isEmpty)
        // As duas buscas respeitam o período, e o fim não entra.
        let doisDias = Filtro(tipos: [.evento], escopos: [Escopo.pessoal], periodo: DateInterval(start: dia(2), end: dia(9)))
        #expect(try await Set(titulos(await indice.porPalavras(["consulta"], filtro: doisDias, limite: 9), indice)) == ["dia 2", "dia 3"])
        #expect(try await Set(titulos(await indice.porSentido([1, 0], modelo: "m", filtro: doisDias, limite: 9), indice)) == ["dia 2", "dia 3"])

        try await indice.esquecer(fonte: "calendario")
        #expect(try await indice.total() == 2)
        #expect(try await indice.assinaturas(fonte: "calendario").isEmpty)
        #expect(try await indice.porPalavras(["consulta"], filtro: .nenhum, limite: 9).isEmpty)
        #expect(try await indice.assinaturas(fonte: "f").count == 2)
    }

    @Test func enxergaOQueOutraConexaoGravou() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("indice.db")
        let leitor = try await indiceComDados(arquivo)
        #expect(try await leitor.porSentido([1, 0], modelo: "m", filtro: .nenhum, limite: 9).count == 2)

        let escritor = try IndiceSQLite(arquivo: arquivo)
        try await escritor.substituir(Origem(id: "novo", assinatura: "1"), fonte: "f", modelo: "m", por: [codificado("novo", "x", vetor: [1, 0])])
        #expect(try await leitor.porSentido([1, 0], modelo: "m", filtro: .nenhum, limite: 9).count == 3)
    }

    @Test func soODonoLeOArquivo() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = pasta.appendingPathComponent("conhecimento/indice.db")
        _ = try await indiceComDados(arquivo)

        for (caminho, esperado) in [(arquivo.path, 0o600), (arquivo.deletingLastPathComponent().path, 0o700)] {
            let permissoes = try FileManager.default.attributesOfItem(atPath: caminho)[.posixPermissions] as? Int
            #expect(permissoes == esperado)
        }
    }
}

@Suite struct FonteDeNotasTests {
    private func escrever(_ texto: String, em arquivo: URL) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try texto.write(to: arquivo, atomically: true, encoding: .utf8)
    }

    @Test func leNotasERegrasComOEscopoCerto() async throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        // A casa de mentira fica numa pasta temporária, que normalmente é ignorada.
        let trabalho = casa.appendingPathComponent("codigo/meu-site")
        let claude = casa.appendingPathComponent(".claude/projects/" + ProjetosLocais.comoNomeDePasta(trabalho.path))
        try escrever("regras gerais", em: casa.appendingPathComponent("CLAUDE.md"))
        try escrever("regras do site", em: trabalho.appendingPathComponent("AGENTS.md"))
        try escrever("índice", em: claude.appendingPathComponent("memory/MEMORY.md"))
        try escrever(
            "---\nname: cache\ndescription: \"Como o cache funciona\"\nmetadata:\n  type: project\n---\n\nO corpo da nota.",
            em: claude.appendingPathComponent("memory/cache.md")
        )
        try escrever(#"{"type":"user","cwd":"\#(trabalho.path)"}"#, em: claude.appendingPathComponent("s.jsonl"))
        _ = try await Comando.rodar("/usr/bin/git", ["-C", trabalho.path, "init", "-q"], ambiente: ["HOME": casa.path])
        _ = try await Comando.rodar(
            "/usr/bin/git", ["-C", trabalho.path, "remote", "add", "origin", "git@github.com:Dono/Meu-Site.git"],
            ambiente: ["HOME": casa.path]
        )

        let fonte = FonteDeNotas(projetos: ProjetosLocais(casa: casa, ignorarTemporarios: false))
        var documentos: [Documento] = []
        for origem in try await fonte.origens() { documentos += try await fonte.documentos(de: origem) }

        #expect(documentos.map(\.titulo).sorted() == ["AGENTS.md (meu-site)", "CLAUDE.md (suas regras gerais)", "Como o cache funciona"])
        let nota = try #require(documentos.first { $0.tipo == .memoria })
        #expect(nota.texto == "O corpo da nota.")
        #expect(nota.escopo == "dono/meu-site")
        #expect(nota.etiquetas == ["meu-site", "project"])
        #expect(documentos.first { $0.titulo == "AGENTS.md (meu-site)" }?.escopo == "dono/meu-site")
        #expect(documentos.first { $0.titulo == "CLAUDE.md (suas regras gerais)" }?.escopo == Escopo.global)
    }

    @Test func pastaExcluidaEPastaDoAgenteFicamDeFora() throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        let projetos = casa.appendingPathComponent(".claude/projects")
        for caminho in ["/Library/Caches/AgenteProativo/tarefas/x", "/workplace/segredo", "/codigo/ok"] {
            let pasta = projetos.appendingPathComponent(ProjetosLocais.comoNomeDePasta(casa.path + caminho))
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        }

        let locais = ProjetosLocais(casa: casa, excluidas: ["~/workplace"], ignorarTemporarios: false)
        #expect(locais.doClaude.map(\.nome) == ["ok"])
    }

    @Test func sessaoApagadaAindaTemCaminhoPeloHistorico() throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        let nome = ProjetosLocais.comoNomeDePasta(casa.path + "/codigo/meu-site")
        try escrever("nota", em: casa.appendingPathComponent(".claude/projects/\(nome)/memory/a.md"))
        try escrever(#"{"display":"oi","project":"\#(casa.path)/codigo/meu-site"}"#, em: casa.appendingPathComponent(".claude/history.jsonl"))

        let locais = ProjetosLocais(casa: casa, ignorarTemporarios: false)
        #expect(locais.doClaude.map { $0.trabalho?.path } == [casa.path + "/codigo/meu-site"])
    }

    @Test(arguments: [
        "git@github.com:dono/meu-repo.git", "https://github.com/dono/meu-repo",
        "ssh://git@github.com/dono/meu-repo.git/\n",
    ])
    func reconheceORepositorioDeQualquerEndereco(_ endereco: String) {
        #expect(ProjetosLocais.repositorio(de: endereco)?.description == "dono/meu-repo")
    }
}
#endif
