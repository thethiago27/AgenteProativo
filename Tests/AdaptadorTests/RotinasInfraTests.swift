import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct RotinasInfraTests {
    @Test func guardaSoParaVoceEUmArquivoEstragadoNaoViraListaVazia() throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("rotinas-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = RotinasEmArquivo(arquivo: pasta.appendingPathComponent("rotinas.json"))
        #expect(try arquivo.carregar().isEmpty)
        let rotina = try Rotina(
            tipo: .lembrete, titulo: "Boleto", objetivo: "", cron: ExpressaoCron("0 9 * * 1"), umaVez: false, origem: .pedido,
            criada: Date(timeIntervalSince1970: 1_800_000_000)
        )
        try arquivo.salvar([rotina])
        #expect(try arquivo.carregar() == [rotina])
        #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)
        try Data("[{".utf8).write(to: arquivo.arquivo)
        #expect(throws: (any Error).self) { try arquivo.carregar() }
    }

    @Test func oAssistenteNaoAlcancaOArquivo() {
        let caminho = "~/Library/Application Support/AgenteProativo/rotinas.json"
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        for acao in [Acao.leitura(caminho: caminho), .edicao(caminho: caminho), .comando("cat '\(caminho)'"), .lixeira(caminho: caminho)] {
            guard case .negar = politica.avaliar(acao, pasta: URL(fileURLWithPath: NSHomeDirectory())) else { Issue.record("\(acao) devia ser negado"); continue }
        }
    }
}
