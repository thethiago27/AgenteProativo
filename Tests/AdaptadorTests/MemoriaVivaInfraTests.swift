#if canImport(SQLite3) && canImport(Accelerate)
import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct MemoriaVivaInfraTests {
    private func comPasta(_ corpo: (URL) async throws -> Void) async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("mv-infra-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try await corpo(pasta)
    }

    private func permissoes(_ url: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    }

    // MARK: 13.1 Arquivos das camadas novas

    @Test func pendenciasDiarioFichasEProjetosGravamCom0600ETratamCorrupcao() async throws {
        try await comPasta { pasta in
            let agora = Date(timeIntervalSince1970: 1_798_365_600)

            // PendenciasEmArquivo
            let arqPendencias = PendenciasEmArquivo(arquivo: pasta.appendingPathComponent("pendencias.json"))
            #expect(try arqPendencias.carregar().itens.isEmpty)
            var pendencias = Pendencias()
            pendencias.abrir(Pendencia(
                tipo: .meDevem, titulo: "Orçamento", desde: agora, pessoal: true,
                procedencia: Procedencia(origem: .voce, registrado: agora, confianca: .alta)
            ))
            try arqPendencias.salvar(pendencias)
            #expect(try permissoes(arqPendencias.arquivo) == 0o600)
            #expect(try arqPendencias.carregar() == pendencias)
            try Data("{estragado".utf8).write(to: arqPendencias.arquivo)
            #expect(throws: (any Error).self) { _ = try arqPendencias.carregar() }

            // DiarioEmArquivo
            let arqDiario = DiarioEmArquivo(arquivo: pasta.appendingPathComponent("diario.json"))
            #expect(try arqDiario.carregar().itens.isEmpty)
            var diario = Episodios()
            diario.registrar([Episodio(
                tipo: .decisao, quando: agora, titulo: "Migração", resumo: "Vamos usar SQLite.",
                pessoal: false, procedencia: Procedencia(origem: .voce, registrado: agora, confianca: .alta)
            )])
            try arqDiario.salvar(diario)
            #expect(try permissoes(arqDiario.arquivo) == 0o600)
            #expect(try arqDiario.carregar() == diario)
            try Data("{estragado".utf8).write(to: arqDiario.arquivo)
            #expect(throws: (any Error).self) { _ = try arqDiario.carregar() }

            // FichasEmArquivo: arquivo estragado vira .estragado e devolve nil para remigrar.
            let memArquivo = MemoriaEmMarkdown(pasta: pasta)
            try memArquivo.salvar(DocumentoMarkdown("## Trabalho\n- Usa Swift 6\n"))
            let arqFichas = FichasEmArquivo.aoLado(de: memArquivo.arquivo)
            #expect(arqFichas.arquivo.lastPathComponent == "MEMORIA.procedencia.json")
            #expect(try arqFichas.carregar() == nil)
            let fichario = Fichario.migrar(DocumentoMarkdown("## Trabalho\n- Usa Swift 6\n"), agora: agora, fuso: .gmt)
            try arqFichas.salvar(fichario)
            #expect(try permissoes(arqFichas.arquivo) == 0o600)
            #expect(try arqFichas.carregar() == fichario)
            try Data("{corrompido".utf8).write(to: arqFichas.arquivo)
            #expect(try arqFichas.carregar() == nil)
            #expect(FileManager.default.fileExists(atPath: arqFichas.estragado.path))
            #expect(!FileManager.default.fileExists(atPath: arqFichas.arquivo.path))

            // Caderno remigra sem travar depois do .estragado.
            let caderno = Caderno(
                arquivo: memArquivo,
                historico: HistoricoEmArquivo(pasta: pasta.appendingPathComponent("historico")),
                fichas: arqFichas,
                agora: { agora }
            )
            let doc = try await caderno.ler()
            #expect(doc.temTopicos)
            #expect(try arqFichas.carregar()?.fichas.count == 1)

            // ProjetosEmMarkdown
            let repo = try #require(Repositorio("Acme/API"))
            let projetos = ProjetosEmMarkdown(
                pasta: pasta.appendingPathComponent("projetos"),
                historico: pasta.appendingPathComponent("historico")
            )
            let docProjeto = projetos.documento(repo)
            #expect(docProjeto.caminho?.path.hasSuffix("/projetos/acme/api.md") == true)
            // Ler antes de existir devolve o modelo sem criar arquivo vazio no disco.
            let inicial = try docProjeto.carregar()
            #expect(!inicial.temTopicos && !FileManager.default.fileExists(atPath: projetos.arquivo(de: repo).path))
            try docProjeto.salvar(DocumentoMarkdown("## Decisões\n- REST com JSON\n"))
            #expect(try permissoes(projetos.arquivo(de: repo)) == 0o600)
            #expect(throws: ConflitoDeArquivo.self) {
                try docProjeto.salvar(DocumentoMarkdown("## Decisões\n- Outro\n"), seAindaFor: "velho")
            }
            let cadernoProjetos = CadernoDeProjetos(arquivos: projetos, conhecidos: { [repo] }, agora: { agora })
            _ = try await cadernoProjetos.aplicar(
                [MudancaComProcedencia(mudanca: .acrescentar(secao: "Funcionou", texto: "Rodar swift test antes"), procedencia: Procedencia(origem: .agente(tarefa: UUID()), registrado: agora))],
                em: repo, de: .operacional
            )
            #expect(try permissoes(projetos.arquivo(de: repo).deletingPathExtension().appendingPathExtension("procedencia.json")) == 0o600)
            #expect(await cadernoProjetos.registrosRecentes(de: repo).count == 1)
        }
    }

    // MARK: 13.2 Fontes do índice (FonteDoDiario e FonteDeProjetos)

    @Test func fonteDoDiarioEFonteDeProjetosPassamPeloIndexadorERemovemApagados() async throws {
        try await comPasta { pasta in
            let agora = Date(timeIntervalSince1970: 1_798_365_600)
            let arqDiario = DiarioEmArquivo(arquivo: pasta.appendingPathComponent("diario.json"))
            let pastaProjetos = pasta.appendingPathComponent("projetos")
            let projetos = ProjetosEmMarkdown(pasta: pastaProjetos, historico: pasta.appendingPathComponent("historico"))

            let epTrabalho = Episodio(
                tipo: .decisao, quando: agora, titulo: "Escolhemos PostgreSQL", resumo: "Melhor para relatórios do faturamento.",
                projeto: "acme/api", pessoal: false,
                procedencia: Procedencia(origem: .voce, registrado: agora, confianca: .alta)
            )
            let epPessoal = Episodio(
                tipo: .combinado, quando: agora, titulo: "Consulta da Marina", resumo: "Levar exames na terça.",
                pessoal: true, procedencia: Procedencia(origem: .conversa([UUID()]), registrado: agora, confianca: .media)
            )
            var diario = Episodios()
            diario.registrar([epTrabalho, epPessoal])
            try arqDiario.salvar(diario)

            let repo = try #require(Repositorio("Acme/API"))
            try projetos.documento(repo).salvar(DocumentoMarkdown("## Arquitetura\n- Fila de pagamentos usa worker dedicado\n"))

            let indice = try IndiceSQLite(arquivo: pasta.appendingPathComponent("indice.db"))
            let indexador = Indexador(
                fontes: [FonteDoDiario(arquivo: arqDiario), FonteDeProjetos(pasta: pastaProjetos)],
                indice: indice,
                codificador: SemModelo()
            )
            let balanco1 = try await indexador.indexar()
            #expect(balanco1.atualizadas == 3 && balanco1.falhas.isEmpty)

            // Busca de trabalho encontra o episódio de trabalho e a memória do projeto, mas NUNCA o episódio pessoal.
            let recuperador = Recuperador(indice: indice, codificador: SemModelo(), padrao: .palavras)
            let achadosTrabalho = try await recuperador.buscar("PostgreSQL", filtro: Filtro(tipos: Set(TipoDeTrecho.allCases).subtracting(TipoDeTrecho.pessoais)), limite: 5)
            #expect(achadosTrabalho.count == 1 && achadosTrabalho[0].trecho.tipo == .episodio && achadosTrabalho[0].trecho.escopo == "acme/api")

            let achadosProjeto = try await recuperador.buscar("worker dedicado", filtro: Filtro(escopos: ["acme/api"]), limite: 5)
            #expect(achadosProjeto.count == 1 && achadosProjeto[0].trecho.tipo == .memoria)

            let vazouPessoal = try await recuperador.buscar("Marina", filtro: Filtro(tipos: Set(TipoDeTrecho.allCases).subtracting(TipoDeTrecho.pessoais)), limite: 5)
            #expect(vazouPessoal.isEmpty)

            let achadoPessoal = try await recuperador.buscar("Marina", filtro: Filtro(tipos: TipoDeTrecho.pessoais), limite: 5)
            #expect(achadoPessoal.count == 1 && achadoPessoal[0].trecho.tipo == .episodioPessoal && achadoPessoal[0].trecho.escopo == Escopo.pessoal)

            // Apagar um episódio do diário o remove do índice na passada seguinte.
            diario.esquecer(epTrabalho.id)
            try arqDiario.salvar(diario)
            let balanco2 = try await indexador.indexar()
            #expect(balanco2.removidas == 1)
            let depoisDeApagar = try await recuperador.buscar("PostgreSQL", filtro: .nenhum, limite: 5)
            #expect(depoisDeApagar.isEmpty)
        }
    }

    // MARK: 13.3 PRsNoGitHub com JSON gravado

    @Test func prsNoGitHubInterpretaEstadosRevisoesEIgnoraReposSemAcesso() async throws {
        let repo1 = try #require(Repositorio("dono/api"))
        let repo2 = try #require(Repositorio("dono/fechado"))
        let agora = Date(timeIntervalSince1970: 1_798_365_600)

        let prAceito = PullRequestDoAgente(registro: UUID(), repositorio: repo1, numero: 10, titulo: "Corrige bug", url: "https://github.com/dono/api/pull/10", criadoEm: agora)
        let prFechado = PullRequestDoAgente(registro: UUID(), repositorio: repo1, numero: 11, titulo: "Descartado", url: "https://github.com/dono/api/pull/11", criadoEm: agora)
        let prAberto = PullRequestDoAgente(registro: UUID(), repositorio: repo1, numero: 12, titulo: "Em aberto", url: "https://github.com/dono/api/pull/12", criadoEm: agora)
        let prSumiu = PullRequestDoAgente(registro: UUID(), repositorio: repo2, numero: 99, titulo: "Sem acesso", url: "https://github.com/dono/fechado/pull/99", criadoEm: agora)

        // Funções estáticas sobre JSON gravado
        let est1 = try PRsNoGitHub.estado(de: Data(#"{"state":"closed","merged_at":"2026-12-27T12:00:00Z","html_url":"https://github.com/dono/api/pull/10"}"#.utf8), para: prAceito)
        let est2 = try PRsNoGitHub.estado(de: Data(#"{"state":"closed","merged_at":null,"html_url":"https://github.com/dono/api/pull/11"}"#.utf8), para: prFechado)
        let est3 = try PRsNoGitHub.estado(de: Data(#"{"state":"open","merged_at":null,"html_url":"https://github.com/dono/api/pull/12"}"#.utf8), para: prAberto)
        #expect(est1.situacao == .aceito && est2.situacao == .fechado && est3.situacao == .aberto)

        let listaPulls = Data("""
            [
              {"number":42,"title":"Refatora auth","html_url":"https://github.com/dono/api/pull/42","created_at":"2026-12-27T10:00:00Z","user":{"login":"ana"},"requested_reviewers":[{"login":"Thiago"}]},
              {"number":43,"title":"Outro PR","html_url":"https://github.com/dono/api/pull/43","created_at":"2026-12-27T11:00:00Z","user":{"login":"bia"},"requested_reviewers":[{"login":"joao"}]}
            ]
            """.utf8)
        let revs = try PRsNoGitHub.revisoes(de: listaPulls, em: repo1, para: "thiago")
        #expect(revs.count == 1 && revs[0].numero == 42 && revs[0].autor == "ana")

        // Chamada via ClienteGitHub com transporte falso: /user só uma vez e 403/404 vira vazio.
        let caminhos = Mutex<[String]>([])
        let github = ClienteGitHub(token: { "tok" }) { pedido in
            let caminho = pedido.url?.path ?? ""
            caminhos.withLock { $0.append(caminho) }
            let (status, corpo): (Int, String) = switch caminho {
            case "/user": (200, #"{"login":"thiago"}"#)
            case "/repos/dono/api/pulls/10": (200, #"{"state":"closed","merged_at":"2026-12-27T12:00:00Z"}"#)
            case "/repos/dono/api/pulls/11": (200, #"{"state":"closed","merged_at":null}"#)
            case "/repos/dono/api/pulls/12": (200, #"{"state":"open","merged_at":null}"#)
            case "/repos/dono/fechado/pulls/99": (404, #"{"message":"Not Found"}"#)
            case "/repos/dono/api/pulls": (200, String(decoding: listaPulls, as: UTF8.self))
            case "/repos/dono/fechado/pulls": (403, #"{"message":"Forbidden"}"#)
            default: (404, #"{"message":"Not Found"}"#)
            }
            return (Data(corpo.utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        let cliente = PRsNoGitHub(github: github)
        let estados = try await cliente.estados([prAceito, prFechado, prAberto, prSumiu])
        #expect(estados.map(\.situacao) == [.aceito, .fechado, .aberto])

        let pedidas = try await cliente.revisoesPedidas(em: [repo1, repo2])
        #expect(pedidas.map(\.numero) == [42])
        #expect(caminhos.withLock { $0.filter { $0 == "/user" }.count } == 1)
    }
}
#endif
