import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct AprovacoesInfraTests {
    @Test func guardaSoParaVoceEValeDepoisDeAbrirDeNovo() async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("aprovacoes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = AprovacoesEmArquivo(arquivo: pasta.appendingPathComponent("aprovacoes.json"))
        #expect(try arquivo.carregar().isEmpty)

        let politica = PoliticaDoAssistente(casa: "/Users/voce", protegidas: [])
        let chat = URL(fileURLWithPath: "/Users/voce/Library/Caches/AgenteProativo/chat")
        let contexto = Porteiro.Contexto(conversa: UUID(), leuPessoal: false)
        let porteiro = Porteiro(politica: politica, aprovador: AprovadorDeTeste(resposta: .aprovado), memoria: arquivo)
        #expect(await porteiro.autorizar(.comando("brew install jq"), pasta: chat, contexto: contexto))
        let atributos = try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)
        #expect(atributos[.posixPermissions] as? Int == 0o600)

        // Quem abre depois não pergunta: um "não" aqui faria a ação falhar.
        let depois = Porteiro(politica: politica, aprovador: AprovadorDeTeste(resposta: .recusado), memoria: arquivo)
        #expect(await depois.autorizar(.comando("brew install wget"), pasta: chat, contexto: contexto))
        #expect(try arquivo.carregar().map(\.usos) == [1])
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path) == ["aprovacoes.json"])
    }

    @Test func oAssistenteNaoAlcancaOArquivo() {
        let caminho = "~/Library/Application Support/AgenteProativo/aprovacoes.json"
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        let pasta = URL(fileURLWithPath: NSHomeDirectory())
        for acao in [Acao.leitura(caminho: caminho), .edicao(caminho: caminho), .comando("cat '\(caminho)'"), .lixeira(caminho: caminho)] {
            guard case .negar = politica.avaliar(acao, pasta: pasta) else { Issue.record("\(acao) devia ser negado"); continue }
        }
    }
}

private struct AprovadorDeTeste: Aprovador {
    let resposta: Resposta
    func pedir(_ pedido: Pedido) async -> Resposta { resposta }
}
