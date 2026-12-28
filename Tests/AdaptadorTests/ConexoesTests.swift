import Foundation
import Synchronization
import Testing
@testable import Dominio
@testable import Infra

/// O que a aba Conexões confere antes de guardar.
@Suite struct ConexoesTests {
    private func resposta(_ pedido: URLRequest, _ corpo: String, _ status: Int = 200) -> (Data, URLResponse) {
        (Data(corpo.utf8), HTTPURLResponse(url: pedido.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    // MARK: Gemini

    @Test func aChaveDoGeminiVaiSoNoCabecalho() async throws {
        let pedido = Mutex<URLRequest?>(nil)
        try await ChaveDoGemini.conferir("abc") { recebido in
            pedido.withLock { $0 = recebido }
            return resposta(recebido, #"{"models":[]}"#)
        }
        let enviado = try #require(pedido.withLock { $0 })
        #expect(enviado.httpMethod == "GET" && enviado.value(forHTTPHeaderField: "x-goog-api-key") == "abc")
        #expect(enviado.url?.absoluteString.contains("abc") == false)
    }

    @Test(arguments: [400, 401, 403]) func umaChaveRecusadaDizOPorque(_ status: Int) async throws {
        await #expect(throws: ErroGemini(description: "o Gemini não aceitou esta chave: API key not valid.")) {
            try await ChaveDoGemini.conferir("abc") { resposta($0, #"{"error":{"code":400,"message":"API key not valid."}}"#, status) }
        }
    }

    // MARK: GitHub

    private func repositorio(_ nome: String, grava: Bool = true, arquivado: Bool = false) -> String {
        #"{"full_name":"\#(nome)","private":true,"archived":\#(arquivado),"permissions":{"push":\#(grava)}}"#
    }

    @Test func aListaJuntaAsPaginasESoTemOndeVoceGrava() async throws {
        let paginas = Mutex<[String]>([])
        let github = ClienteGitHub(token: { "t" }) { pedido in
            let itens = URLComponents(url: pedido.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let pagina = itens.first { $0.name == "page" }?.value ?? ""
            paginas.withLock { $0.append(pagina) }
            let cheia = (0..<100).map { self.repositorio("dono/r\($0)") }
            let ultima = [self.repositorio("dono/fim"), self.repositorio("outro/leitura", grava: false), self.repositorio("dono/velho", arquivado: true)]
            return self.resposta(pedido, "[" + (pagina == "1" ? cheia : ultima).joined(separator: ",") + "]")
        }
        let lista = try await github.repositorios()
        #expect(paginas.withLock { $0 } == ["1", "2"])
        #expect(lista.count == 101 && lista.last?.id.description == "dono/fim" && lista.last?.privado == true)
    }

    @Test func umTokenErradoNaoTemUsuario() async throws {
        let github = ClienteGitHub(token: { "t" }) { resposta($0, #"{"message":"Bad credentials"}"#, 401) }
        await #expect(throws: ErroGitHub.self) { try await github.usuario() }
        let bom = ClienteGitHub(token: { "t" }) { resposta($0, #"{"login":"dono"}"#) }
        #expect(try await bom.usuario() == "dono")
    }

    // MARK: Chaves coladas

    @Test(arguments: [("  abc\n", "abc"), ("\"abc\"", "abc"), ("'a b'", "ab"), ("ab\nc", "abc"), ("  ", "")])
    func oQueSeColaVemComSobras(_ colado: String, _ chave: String) {
        #expect(CofreDeToken.limpar(colado) == chave)
    }
}

#if canImport(Security)
/// Com o Keychain de verdade, no serviço de teste. Rode com `AGENTE_PASTA` apontando para uma pasta temporária.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["AGENTE_PASTA"] != nil))
struct CofreDeTokenTests {
    @Test(arguments: [CofreDeToken.Chave.gemini, .github]) func guardaTrocaEApaga(_ chave: CofreDeToken.Chave) async throws {
        func ler() throws -> String { try chave == .gemini ? CofreDeToken.gemini() : CofreDeToken.github() }
        try await CofreDeToken.apagar(chave)
        #expect(!CofreDeToken.tem(chave))
        #expect(throws: TokenAusente.self) { try ler() }

        // Como os scripts antigos criavam: a entrada é do Terminal, e não do app.
        _ = try await Comando.rodar(
            "/usr/bin/security", ["add-generic-password", "-U", "-s", "AgenteProativo.teste", "-a", chave.rawValue, "-w", "velha"], ambiente: [:]
        )
        #expect(CofreDeToken.tem(chave))
        try await CofreDeToken.guardar("nova", como: chave)
        #expect(try ler() == "nova")
        try await CofreDeToken.guardar("outra", como: chave)
        #expect(try ler() == "outra")

        try await CofreDeToken.apagar(chave)
        #expect(!CofreDeToken.tem(chave))
        try await CofreDeToken.apagar(chave)
    }

    @Test func desconectarOGmailApagaMesmoOQueOutraVersaoCriou() async throws {
        func contas() -> [String] { CofreDeToken.contasGoogle() }
        _ = try await Comando.rodar(
            "/usr/bin/security", ["add-generic-password", "-U", "-s", "AgenteProativo.teste", "-a", "gmail:a@exemplo.com", "-w", "{}"], ambiente: [:]
        )
        #expect(contas() == ["a@exemplo.com"])
        try await CofreDeToken.apagarGoogle("a@exemplo.com")
        #expect(contas().isEmpty)
    }
}
#endif
