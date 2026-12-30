import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

@Suite struct ConfiguracaoTests {
    /// Como a versão com scripts de instalação gravava.
    private func configuracao(_ extra: String = "") throws -> Configuracao {
        try JSONDecoder().decode(Configuracao.self, from: Data("""
            {"repositorios":["dono/repo"],"modelo":"sonnet","intervaloEmMinutos":10,"usoMaximoDoPlano":60,
            "limites":{"tarefasPorDia":6,"minutosPorTarefa":20,"tentativasPorAssunto":2},"sandbox":true,"dominiosLiberados":[],
            "adaptador":{"executavel":"/usr/bin/true","argumentos":[],"path":"/usr/bin"}\(extra)}
            """.utf8))
    }

    private static let semAssistente = #","assistente":{"ligado":false}"#

    // MARK: De fábrica

    @Test func semArquivoValemOsAjustesDeFabrica() throws {
        try naPasta { arquivo in
            let configuracao = try Configuracao.carregar(de: arquivo)
            #expect(configuracao.repositorios.isEmpty && configuracao.modelo == "sonnet" && configuracao.sandbox)
            #expect(configuracao.usoMaximoDoPlano == 60 && configuracao.limites == Limites())
            #expect(configuracao.assistente != nil && configuracao.subagentes == nil)
            #expect(configuracao.navegador(codex: nil) != nil)
        }
    }

    @Test func umArquivoAntigoLigaOAssistenteEMantemOResto() throws {
        let configuracao = try configuracao()
        #expect(configuracao.assistente != nil)
        #expect(configuracao.repositorios.map(\.description) == ["dono/repo"])
        #expect(configuracao.adaptador?.executavel == "/usr/bin/true")
    }

    @Test func oAssistenteEOsSubagentesTemUmBotaoCada() throws {
        #expect(try configuracao(Self.semAssistente).assistente == nil)
        // Desligar os subagentes não tira o Codex da pesquisa.
        let desligados = try configuracao(#","subagentes":{"ligado":false,"codex":"/usr/bin/true"}"#)
        #expect(desligados.subagentes == nil && desligados.codex != nil)
        #expect(try configuracao(#","subagentes":{}"#).subagentes != nil)
    }

    // MARK: Guardar

    @Test func guardarMantemOQueOAppNaoConhece() throws {
        try naPasta { arquivo in
            try Data(#"{"modelo":"opus","meu":{"campo":[1,2.5]},"assistente":{"dominiosDoTerminal":["a.com"]}}"#.utf8).write(to: arquivo)
            try Configuracao.guardar(repositorios: [Repositorio("dono/um")!, Repositorio("dono/dois")!], em: arquivo)
            try Configuracao.guardar(assistente: false, em: arquivo)
            try Configuracao.guardar(subagentes: true, em: arquivo)

            let lido = try JSONDecoder().decode(JSON.self, from: Data(contentsOf: arquivo))
            #expect(lido["meu"]["campo"] == [1, .numero(2.5)] && lido["modelo"] == "opus")
            #expect(lido["assistente"] == ["ligado": false, "dominiosDoTerminal": ["a.com"]])
            var configuracao = try Configuracao.carregar(de: arquivo)
            #expect(configuracao.repositorios.map(\.description) == ["dono/um", "dono/dois"])
            #expect(configuracao.assistente == nil && configuracao.subagentes != nil)

            try Configuracao.guardar(assistente: true, em: arquivo)
            configuracao = try Configuracao.carregar(de: arquivo)
            #expect(configuracao.assistente?.dominiosDoTerminal == ["a.com"])
            #expect(try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test(arguments: ["{ isto não é json", "[]", #"{"repositorios":"dono/repo"}"#])
    func umArquivoComErroFicaComoEsta(_ texto: String) throws {
        try naPasta { arquivo in
            try Data(texto.utf8).write(to: arquivo)
            #expect(throws: (any Error).self) { try Configuracao.carregar(de: arquivo) }
            #expect(throws: (any Error).self) { try Configuracao.guardar(assistente: false, em: arquivo) }
            #expect(try String(contentsOf: arquivo, encoding: .utf8) == texto)
        }
    }

    private func naPasta(_ corpo: (_ arquivo: URL) throws -> Void) throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try corpo(pasta.appendingPathComponent("config.json"))
    }

    // MARK: Subagentes

    @Test func semOBlocoNaoHaEquipe() throws {
        let configuracao = try configuracao()
        #expect(configuracao.codex == nil)
        #expect(configuracao.equipe(claude: configuracao.motor, codex: nil) == nil)
    }

    @Test func semCodexConcorremSoOsDoClaude() async throws {
        let configuracao = try configuracao(#","subagentes":{"aoMesmoTempo":0}"#)
        #expect(configuracao.codex == nil)
        let equipe = try #require(configuracao.equipe(claude: configuracao.motor, codex: configuracao.codex))
        // Zero deixaria a fila parada para sempre.
        #expect(equipe.limites == LimitesDaEquipe(aoMesmoTempo: 1, porTarefa: 6))
        #expect(equipe.roteador.motor(de: ModeloDeSubagente.catalogo.first { $0.provedor == .gpt }!) == nil)
    }

    @Test func aInternetPrecisaDoAssistenteEABuscaDoCodex() throws {
        #expect(try configuracao(Self.semAssistente).navegador(codex: nil) == nil)
        let ligado = try configuracao(#","assistente":{},"subagentes":{"codex":"/usr/bin/true"}"#)
        #expect(ligado.navegador(codex: nil)?.pesquisa == false)
        #expect(ligado.navegador(codex: ligado.codex)?.pesquisa == true)
    }

    @Test func asRotinasPrecisamDoAssistenteESeguemOsAjustes() throws {
        #expect(try configuracao(Self.semAssistente).agendador { _, _ in true } == nil)
        let ligado = try configuracao(#","assistente":{"rotinas":{"intervaloMinimoEmMinutos":60,"execucoesPorDia":6}}"#)
        #expect(ligado.agendador { _, _ in true } != nil)
        #expect(ligado.limitesDasRotinas == LimitesDasRotinas(intervaloMinimo: 60, expiraEmDias: 30, execucoesPorDia: 6))
        #expect(try configuracao(#","assistente":{}"#).limitesDasRotinas == LimitesDasRotinas(execucoesPorDia: 24))
    }

    @Test func aIniciativaPrecisaDoAssistenteESegueOsAjustes() throws {
        #expect(try configuracao(Self.semAssistente).ajustesDaIniciativa() == nil)
        #expect(try configuracao(#","assistente":{}"#).ajustesDaIniciativa() == AjustesDaIniciativa(intervaloEmMinutos: 30, de: "08:00", ate: "20:00", chamadasPorDia: 3))
        let ligado = try configuracao(#","assistente":{"iniciativa":{"intervaloEmMinutos":60,"de":"09:30","chamadasPorDia":1}}"#)
        #expect(try ligado.ajustesDaIniciativa() == AjustesDaIniciativa(intervaloEmMinutos: 60, de: "09:30", ate: "20:00", chamadasPorDia: 1))
        let errado = try configuracao(#","assistente":{"iniciativa":{"ate":"8 da noite"}}"#)
        #expect(throws: AjustesDaIniciativa.Invalido.self) { try errado.ajustesDaIniciativa() }
    }

    @Test(arguments: [("{ \"repositorios\": [], ", "JSON válido"), (#"{"repositorios":"x"}"#, "repositorios")])
    func umArquivoComErroDizOQueHouve(_ texto: String, _ trecho: String) throws {
        let arquivo = FileManager.default.temporaryDirectory.appendingPathComponent("config-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: arquivo) }
        try Data(texto.utf8).write(to: arquivo)
        let erro = #expect(throws: ConfiguracaoInvalida.self) { try Configuracao.carregar(de: arquivo) }
        #expect(erro?.motivo.contains(trecho) == true)
    }

    /// O código vai para a OpenAI: ter o Codex e o login da pesquisa não pode bastar.
    @Test func oGPTSoEntraNaEquipeQuandoVocePede() async throws {
        let gpt = try #require(ModeloDeSubagente.catalogo.first { $0.provedor == .gpt })
        func entra(_ bloco: String) throws -> Bool {
            var configuracao = try configuracao(#","subagentes":\#(bloco)"#)
            configuracao.executavelDoCodex = "/usr/bin/true"
            return try #require(configuracao.equipe(claude: configuracao.motor, codex: configuracao.codex)).roteador.motor(de: gpt) != nil
        }
        #expect(try !entra("{}") && !entra(#"{"aoMesmoTempo":3,"porTarefa":6}"#))
        #expect(try entra(#"{"gpt":true}"#) && entra(#"{"codex":"/usr/bin/true"}"#))
        #expect(try !entra(#"{"codex":"/usr/bin/true","gpt":false}"#))
    }

    @Test func aListaDeModelosPodeSerTrocada() throws {
        let configuracao = try configuracao(#","subagentes":{"modelos":[{"id":"x","nome":"X","provedor":"gpt","faixa":1,"descricao":"d"}]}"#)
        #expect(configuracao.catalogo.map(\.id) == ["x"])
    }

    /// Req 7.22, 8.2, 8.13: bloco `personalidade` opcional com padrões ligados/24h e controles individuais.
    @Test func personalidadeTemPadroesEControlesNoConfig() throws {
        let padrao = try configuracao()
        #expect(padrao.atualizarMemoria && padrao.mudarAlma && padrao.intervaloDaAlmaEmHoras == 24)

        let ajustada = try configuracao(#","personalidade":{"atualizarMemoria":false,"mudarAlma":false,"intervaloDaAlmaEmHoras":48}"#)
        #expect(!ajustada.atualizarMemoria && !ajustada.mudarAlma && ajustada.intervaloDaAlmaEmHoras == 48)

        let minimo = try configuracao(#","personalidade":{"intervaloDaAlmaEmHoras":0}"#)
        #expect(minimo.intervaloDaAlmaEmHoras == 1)
    }

    /// Um clique em Ajustes › Conexões não pode religar a atualização da memória que você desligou.
    @Test func osBotoesDasConexoesNaoMexemNaPersonalidade() throws {
        try naPasta { arquivo in
            try Data(#"{"personalidade":{"atualizarMemoria":false,"intervaloDaAlmaEmHoras":48}}"#.utf8).write(to: arquivo)
            try Configuracao.guardar(assistente: false, em: arquivo)
            try Configuracao.guardar(subagentes: true, em: arquivo)
            let configuracao = try Configuracao.carregar(de: arquivo)
            #expect(!configuracao.atualizarMemoria && configuracao.mudarAlma && configuracao.intervaloDaAlmaEmHoras == 48)
        }
    }

    /// Task 13.4/13.5: novos campos de Momentos e `pendencias.seguimentoEmDias` no `config.json`.
    @Test func momentosEPendenciasSeguemOsAjustesECronErradoLanca() throws {
        #expect(try configuracao(Self.semAssistente).ajustesDosMomentos() == nil)
        let padrao = try configuracao()
        #expect(padrao.seguimentoEmDias == 3)
        let momentosPadrao = try #require(try padrao.ajustesDosMomentos())
        #expect(momentosPadrao == AjustesDosMomentos())

        let custom = try configuracao(#","assistente":{"iniciativa":{"manha":"0 9 * * 1-5","fimDoDia":"30 17 * * 1-5","semana":"0 16 * * 5","antecedenciaEmMinutos":45,"preparacoesPorDia":2}},"pendencias":{"seguimentoEmDias":5}"#)
        #expect(custom.seguimentoEmDias == 5)
        let momentos = try #require(try custom.ajustesDosMomentos())
        #expect(momentos.manha == (try ExpressaoCron("0 9 * * 1-5")))
        #expect(momentos.fimDoDia == (try ExpressaoCron("30 17 * * 1-5")))
        #expect(momentos.semana == (try ExpressaoCron("0 16 * * 5")))
        #expect(momentos.antecedencia == 45 * 60 && momentos.preparacoesPorDia == 2)

        let minimo = try configuracao(#","pendencias":{"seguimentoEmDias":0}"#)
        #expect(minimo.seguimentoEmDias == 1)

        let cronErrado = try configuracao(#","assistente":{"iniciativa":{"manha":"toda manha"}}"#)
        #expect(throws: ConfiguracaoInvalida.self) { try cronErrado.ajustesDosMomentos() }
    }

    /// Feed, Req 8.10–8.13: `assistente.feed` no `config.json`.
    @Test func oFeedSegueOsAjustesECronErradoLanca() throws {
        #expect(try configuracao(Self.semAssistente).ajustesDoFeed() == nil)
        let padrao = try #require(try configuracao().ajustesDoFeed())
        #expect(padrao == AjustesDoFeed(horario: try ExpressaoCron("0 9 * * *"), itensPorVez: 5))

        let custom = try configuracao(#","assistente":{"feed":{"horario":"30 7 * * 1-5","itensPorVez":3}}"#).ajustesDoFeed()
        #expect(custom == AjustesDoFeed(horario: try ExpressaoCron("30 7 * * 1-5"), itensPorVez: 3))
        for (escrito, vale) in [(0, 1), (-4, 1), (10, 10), (500, 10)] {
            #expect(try configuracao(#","assistente":{"feed":{"itensPorVez":\#(escrito)}}"#).ajustesDoFeed()?.itensPorVez == vale)
        }

        let errado = try configuracao(#","assistente":{"feed":{"horario":"todo dia"}}"#)
        let erro = #expect(throws: ConfiguracaoInvalida.self) { try errado.ajustesDoFeed() }
        #expect(erro?.motivo.hasPrefix("assistente.feed.horario: ") == true)
        // Um erro no Feed não para o resto do assistente.
        #expect(try errado.ajustesDosMomentos() == AjustesDosMomentos())
    }

    /// Espaço: `assistente.espaco.horario` no `config.json`.
    @Test func oEspacoSegueOHorarioECronErradoLanca() throws {
        #expect(try configuracao(Self.semAssistente).ajustesDoEspaco() == nil)
        #expect(try configuracao().ajustesDoEspaco() == AjustesDoEspaco(horario: try ExpressaoCron("0 18 * * *")))
        let custom = try configuracao(#","assistente":{"espaco":{"horario":"30 7 * * 1-5"}}"#).ajustesDoEspaco()
        #expect(custom?.horario == (try ExpressaoCron("30 7 * * 1-5")))
        let errado = try configuracao(#","assistente":{"espaco":{"horario":"todo dia"}}"#)
        let erro = #expect(throws: ConfiguracaoInvalida.self) { try errado.ajustesDoEspaco() }
        #expect(erro?.motivo.hasPrefix("assistente.espaco.horario: ") == true)
        // Um erro no Espaço não para o Feed.
        #expect(try errado.ajustesDoFeed() == AjustesDoFeed())
    }

    /// Req 11.1–11.3: bloco `conversa` opcional no `config.json`, com limites aplicados e erro para tipo inválido.
    @Test func conversaLeELimitaOsAjustesERecusaTipoErrado() throws {
        #expect(try configuracao().ajustesDaConversa == .padrao)

        let custom = try configuracao(#","conversa":{"novoAssuntoEmMinutos":90,"caracteresAoRetomar":8000,"tokensPorSessao":45000}"#)
        #expect(custom.ajustesDaConversa == AjustesDaConversa(novoAssuntoEmMinutos: 90, caracteresAoRetomar: 8_000, tokensPorSessao: 45_000))

        let abaixo = try configuracao(#","conversa":{"novoAssuntoEmMinutos":1,"caracteresAoRetomar":100,"tokensPorSessao":1000}"#)
        #expect(abaixo.ajustesDaConversa.tempoParaNovoAssunto == 10 * 60)
        #expect(abaixo.ajustesDaConversa.limiteDaRetomada == 2_000)
        #expect(abaixo.ajustesDaConversa.tetoDaSessao == 20_000)

        let acima = try configuracao(#","conversa":{"novoAssuntoEmMinutos":9999,"caracteresAoRetomar":99999,"tokensPorSessao":999999}"#)
        #expect(acima.ajustesDaConversa.tempoParaNovoAssunto == 1_440 * 60)
        #expect(acima.ajustesDaConversa.limiteDaRetomada == 24_000)
        #expect(acima.ajustesDaConversa.tetoDaSessao == 150_000)

        try naPasta { arquivo in
            try Data(#"{"conversa":{"tokensPorSessao":"muitos"}}"#.utf8).write(to: arquivo)
            let erro = #expect(throws: ConfiguracaoInvalida.self) { try Configuracao.carregar(de: arquivo) }
            #expect(erro?.motivo.contains("conversa") == true)
        }
    }
}
