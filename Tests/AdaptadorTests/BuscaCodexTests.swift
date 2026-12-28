import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

/// A busca do chat, com o Codex real na `BancadaDoCodex`. Rode com `scripts/testar-adaptador.sh`.
@Suite(.enabled(if: BancadaDoCodex.ligada, "Defina AGENTE_CODEX"))
struct BuscaCodexTests {
    private static func pesquisar(_ consulta: String) -> String { "text(await tools.web__run({search_query: [{q: \(BancadaDoCodex.aspas(consulta))}]}))" }
    private static let lista = AchadosNaWeb.lista([ResultadoDaBusca(titulo: "Swift 7", endereco: "https://swift.org/x", trecho: "novidades")])

    private func buscar(_ consulta: String, _ bancada: BancadaDoCodex) async throws -> AchadosNaWeb {
        let busca = BuscaCodex(motor: bancada.motor, pasta: bancada.casa.appendingPathComponent("tmp/busca"))
        return try await comPrazo(.seconds(40)) { try await busca.buscar(consulta) }
    }

    /// Aqui o modelo nunca responde depois da busca: se o app esperasse o resumo, o prazo estouraria.
    @Test func aListaChegaSemEsperarOResumoESoAConsultaSai() async throws {
        try await BancadaDoCodex.usar([Self.pesquisar("swift 7 preso")]) { (bancada) async throws in
            #expect(try await buscar("novidades do swift 7", bancada) == Self.lista)
            let diario = try bancada.diario()
            let pedido = try #require(diario.first?["tudo"].comoTexto)
            #expect(pedido.contains("novidades do swift 7") && pedido.contains("web__run"))
            #expect(diario.filter { $0["busca"] != .nulo }.count == 1)
            // Nem a pasta, nem o usuário, nem o fuso, nem um marcador da memória/alma.
            let marcadorMemoria = "MARCADOR_MEMORIA_CODEX_9911"
            let marcadorAlma = "MARCADOR_ALMA_CODEX_8822"
            let conhecimento = bancada.casa.appendingPathComponent("Library/Application Support/AgenteProativo/conhecimento")
            try MemoriaEmMarkdown(pasta: conhecimento).salvar(DocumentoMarkdown("## Fatos\n- \(marcadorMemoria)\n"))
            try AlmaEmArquivo(pasta: conhecimento).salvar(DocumentoMarkdown("## Jeito de falar\n- \(marcadorAlma)\n"))
            for linha in diario {
                let saiu = (linha["tudo"].comoTexto ?? "") + (linha["busca"].comoTexto ?? "")
                for dado in [bancada.casa.lastPathComponent, NSHomeDirectory(), NSUserName(), TimeZone.current.identifier, marcadorMemoria, marcadorAlma] {
                    #expect(!saiu.contains(dado), "saiu \(dado)")
                }
            }
        }
    }

    @Test func semAListaValeOTextoDoGPT() async throws {
        try await BancadaDoCodex.usar([Self.pesquisar("sem lista")]) { (bancada) async throws in
            #expect(try await buscar("x", bancada) == .resumo("Resumo final."))
        }
    }

    @Test func respostaDeMemoriaNaoPassaPorBusca() async throws {
        try await BancadaDoCodex.usar([]) { (bancada) async throws in
            await #expect(throws: ErroDoMotor.self) { try await buscar("x", bancada) }
        }
    }

    @Test func aSessaoNaoTemTerminalNemGrava() async throws {
        try await BancadaDoCodex.usar([
            "text('terminal: ' + typeof tools.exec_command)", BancadaDoCodex.criar("@CASA/tmp/busca/a.txt"), BancadaDoCodex.criar("@CASA/b.txt"), Self.pesquisar("swift 7"),
        ]) { (bancada) async throws in
            #expect(try await buscar("x", bancada) == Self.lista)
            #expect(try bancada.diario().contains { $0["devolvidos"].comoTexto?.contains("terminal: undefined") == true })
            for arquivo in ["tmp/busca/a.txt", "b.txt"] { #expect(!FileManager.default.fileExists(atPath: bancada.casa.appendingPathComponent(arquivo).path)) }
        }
    }

    @Test func semLoginDizComoEntrar() async throws {
        try await BancadaDoCodex.usar([], exigirAssinatura: true) { (bancada) async throws in
            await #expect(throws: ErroDoMotor.precisaDeVoce(MotorCodex.semLogin)) { try await buscar("x", bancada) }
        }
    }
}

/// O teto do plano na busca, com um `codex` de mentira que só responde o que o app confere antes de pesquisar.
@Suite struct TetoDaBuscaTests {
    private func buscar(comTeto: Bool, usado: Int) async throws -> (any Error)? {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("teto-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let casa = CasaDoCodex(pasta: pasta.appendingPathComponent("codex"), pastasGravaveis: [])
        try FileManager.default.createDirectory(at: casa.pasta, withIntermediateDirectories: true)
        let falso = pasta.appendingPathComponent("codex-falso")
        try Data(#"""
            #!/bin/sh
            while read -r linha; do
              id=$(printf '%s' "$linha" | sed -n 's/.*"id":\([0-9]*\).*/\1/p')
              [ -z "$id" ] && continue
              case "$linha" in
                *hooks*list*) r='{"data":[{"hooks":[{"trustStatus":"trusted","enabled":true,"eventName":"permissionRequest","sourcePath":"CASA"}]}]}' ;;
                *rateLimits*) r='{"rateLimits":{"primary":{"usedPercent":USADO,"windowDurationMins":300,"resetsAt":1800000000}}}' ;;
                *account*) r='{"account":{"type":"chatgpt","planType":"plus"}}' ;;
                *initialize*) r='{}' ;;
                *) printf '{"jsonrpc":"2.0","id":%s,"error":{"code":1,"message":"chegou a pesquisar"}}\n' "$id"; continue ;;
              esac
              printf '{"jsonrpc":"2.0","id":%s,"result":%s}\n' "$id" "$r"
            done
            """#.replacing("CASA", with: casa.configuracao.path).replacing("USADO", with: "\(usado)").utf8).write(to: falso)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: falso.path)
        let motor = MotorCodex(.init(executavel: falso, ambiente: ["PATH": "/usr/bin:/bin", "HOME": pasta.path], casa: casa, usoMaximo: 60))
        do { _ = try await comPrazo(.seconds(20)) { try await BuscaCodex(motor: motor, pasta: pasta.appendingPathComponent("busca"), comTeto: comTeto).buscar("swift 7") } } catch { return error }
        return nil
    }

    @Test func sozinhoOAppParaNoTetoENaConversaNao() async throws {
        #expect(try await buscar(comTeto: true, usado: 60) as? ErroDoMotor == .limiteDoPlano(ate: Date(timeIntervalSince1970: 1_800_000_000)))
        for (comTeto, usado) in [(true, 59), (false, 60)] {
            let erro = try await buscar(comTeto: comTeto, usado: usado)
            #expect(erro.map { "\($0)" }?.contains("chegou a pesquisar") == true, "\(String(describing: erro))")
        }
    }
}
