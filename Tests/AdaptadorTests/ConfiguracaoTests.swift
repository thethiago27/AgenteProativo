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

    @Test func aListaDeModelosPodeSerTrocada() throws {
        let configuracao = try configuracao(#","subagentes":{"modelos":[{"id":"x","nome":"X","provedor":"gpt","faixa":1,"descricao":"d"}]}"#)
        #expect(configuracao.catalogo.map(\.id) == ["x"])
    }
}
