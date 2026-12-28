import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

@Suite struct ConfiguracaoTests {
    /// Como `scripts/instalar.sh` grava.
    private func configuracao(_ extra: String = "") throws -> Configuracao {
        try JSONDecoder().decode(Configuracao.self, from: Data("""
            {"repositorios":["dono/repo"],"modelo":"sonnet","intervaloEmMinutos":10,"usoMaximoDoPlano":60,
            "limites":{"tarefasPorDia":6,"minutosPorTarefa":20,"tentativasPorAssunto":2},"sandbox":true,"dominiosLiberados":[],
            "adaptador":{"executavel":"/usr/bin/true","argumentos":[],"path":"/usr/bin"}\(extra)}
            """.utf8))
    }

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
        #expect(try configuracao().navegador(codex: nil) == nil)
        let ligado = try configuracao(#","assistente":{},"subagentes":{"codex":"/usr/bin/true"}"#)
        #expect(ligado.navegador(codex: nil)?.pesquisa == false)
        #expect(ligado.navegador(codex: ligado.codex)?.pesquisa == true)
    }

    @Test func asRotinasPrecisamDoAssistenteESeguemOsAjustes() throws {
        #expect(try configuracao().agendador { _, _ in true } == nil)
        let ligado = try configuracao(#","assistente":{"rotinas":{"intervaloMinimoEmMinutos":60,"execucoesPorDia":6}}"#)
        #expect(ligado.agendador { _, _ in true } != nil)
        #expect(ligado.limitesDasRotinas == LimitesDasRotinas(intervaloMinimo: 60, expiraEmDias: 30, execucoesPorDia: 6))
        #expect(try configuracao(#","assistente":{}"#).limitesDasRotinas == LimitesDasRotinas(execucoesPorDia: 24))
    }

    @Test func aIniciativaPrecisaDoAssistenteESegueOsAjustes() throws {
        #expect(try configuracao().ajustesDaIniciativa() == nil)
        #expect(try configuracao(#","assistente":{}"#).ajustesDaIniciativa() == AjustesDaIniciativa(intervaloEmMinutos: 30, de: "08:00", ate: "20:00", chamadasPorDia: 3))
        let ligado = try configuracao(#","assistente":{"iniciativa":{"intervaloEmMinutos":60,"de":"09:30","chamadasPorDia":1}}"#)
        #expect(try ligado.ajustesDaIniciativa() == AjustesDaIniciativa(intervaloEmMinutos: 60, de: "09:30", ate: "20:00", chamadasPorDia: 1))
        let errado = try configuracao(#","assistente":{"iniciativa":{"ate":"8 da noite"}}"#)
        #expect(throws: AjustesDaIniciativa.Invalido.self) { try errado.ajustesDaIniciativa() }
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
}
