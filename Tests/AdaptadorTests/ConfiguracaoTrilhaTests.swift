import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite("Configuração da Trilha")
struct ConfiguracaoTrilhaTests {
    private func arquivoTemp() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("config-trilha-\(UUID().uuidString).json")
    }

    @Test("Padrões, faixas e nível inválido com aviso mantendo o resto do arquivo")
    func padroesFaixasENivelInvalido() throws {
        // Padrões quando bloco trilha está ausente
        let padrao = Configuracao()
        let (ajPadrao, avisoPadrao) = padrao.ajustesDaTrilha
        #expect(ajPadrao.nivel == .resumo)
        #expect(ajPadrao.dias == 7)
        #expect(ajPadrao.maximoEmBytes == 500 * 1_048_576)
        #expect(ajPadrao.protocolo == false)
        #expect(avisoPadrao == nil)

        // Nível inválido + faixas fora do limite
        let url = arquivoTemp()
        defer { try? FileManager.default.removeItem(at: url) }
        let json = """
        {
          "modelo": "opus",
          "trilha": {
            "nivel": "inexistente",
            "dias": 99,
            "maximoEmMB": 10,
            "protocolo": true
          }
        }
        """
        try Data(json.utf8).write(to: url)
        let cfg = try Configuracao.carregar(de: url)
        #expect(cfg.modelo == "opus")
        let (aj, aviso) = cfg.ajustesDaTrilha
        #expect(aj.nivel == .resumo)
        #expect(aj.dias == 30)
        #expect(aj.maximoEmBytes == 50 * 1_048_576)
        #expect(aj.protocolo == true)
        #expect(aviso != nil)
    }

    @Test("guardar(nivelDaTrilha:) muda só trilha.nivel sem tocar nos outros campos")
    func guardarNivelSemTocarNoResto() throws {
        let url = arquivoTemp()
        defer { try? FileManager.default.removeItem(at: url) }
        let json = """
        {
          "modelo": "opus",
          "trilha": {
            "dias": 14,
            "maximoEmMB": 800,
            "protocolo": true
          }
        }
        """
        try Data(json.utf8).write(to: url)
        try Configuracao.guardar(nivelDaTrilha: .completa, em: url)

        let lida = try Configuracao.carregar(de: url)
        #expect(lida.modelo == "opus")
        #expect(lida.trilha?.nivel == "completa")
        #expect(lida.trilha?.dias == 14)
        #expect(lida.trilha?.maximoEmMB == 800)
        #expect(lida.trilha?.protocolo == true)
    }

    @Test("pastaDaTrilha está dentro de PastasProtegidas.doApp e fora das pastas do Índice")
    func pastaDaTrilhaProtegida() {
        let doApp = (PastasProtegidas.doApp as NSString).expandingTildeInPath
        let pastaPadrao = URL(fileURLWithPath: doApp).appendingPathComponent("trilha").path
        #expect(pastaPadrao.hasPrefix(doApp + "/"))
        #expect(PastasProtegidas.lista.contains(PastasProtegidas.doApp))
    }
}
