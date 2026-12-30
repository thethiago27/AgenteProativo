import Foundation

/// Ferramentas do app que só uma sessão do Claude enxerga.
///
/// Fala MCP 2026-07-28 por dentro da conexão ACP (`mcp/message`). O adaptador abre para o Claude Code um
/// endereço local, protegido por uma chave que só essa sessão recebe.
protocol ServidorEmbutido: Sendable {
    static var nome: String { get }
    /// As que toda sessão recebe.
    static var declaracoes: [JSON] { get }
    /// As desta sessão. Sem mudar, as de sempre.
    var oferecidas: [JSON] { get }
    func chamar(_ ferramenta: String, _ argumentos: JSON) async -> JSON
}

extension ServidorEmbutido {
    var oferecidas: [JSON] { Self.declaracoes }

    /// Como o Claude Code chama as ferramentas ao pedir permissão.
    static var ferramentas: Set<String> { nomes(declaracoes) }
    var nomesNaSessao: Set<String> { Self.nomes(oferecidas) }

    private static func nomes(_ declaracoes: [JSON]) -> Set<String> {
        Set(declaracoes.compactMap { $0["name"].comoTexto.map { "mcp__\(nome)__\($0)" } })
    }

    /// Sem isto, o Claude Code esconde as ferramentas atrás de uma busca.
    static var sempreVisivel: JSON { ["anthropic/alwaysLoad": true] }
    /// Se alguma desta sessão fica atrás da busca. O Claude Code só esconde quando a sessão também tem a ferramenta de busca:
    /// sem ela, mostra todas desde o começo.
    var temEscondidas: Bool { oferecidas.contains { $0["_meta"]["anthropic/alwaysLoad"].comoLogico != true } }

    /// O envelope que o ACP pede: `result` ou `error` do MCP, sempre numa resposta ACP bem-sucedida.
    func responder(_ metodo: String, _ parametros: JSON) async -> JSON {
        switch metodo {
        case "server/discover":
            ["result": [
                "resultType": "complete", "supportedVersions": ["2026-07-28"], "capabilities": ["tools": [:]],
                "ttlMs": 3_600_000, "cacheScope": "private",
                "_meta": ["io.modelcontextprotocol/serverInfo": ["name": "agente-proativo", "version": "0.1.0"]],
            ]]
        case "tools/list":
            ["result": ["resultType": "complete", "tools": .lista(oferecidas), "ttlMs": 3_600_000, "cacheScope": "private"]]
        case "tools/call":
            await chamar(parametros["name"].comoTexto ?? "", parametros["arguments"])
        default:
            ["error": ["code": -32601, "message": "Method not found"]]
        }
    }

    static func texto(_ texto: String, erro: Bool = false) -> JSON {
        ["result": ["resultType": "complete", "content": [["type": "text", "text": .texto(texto)]], "isError": .logico(erro)]]
    }

    static func desconhecida(_ ferramenta: String) -> JSON {
        ["error": ["code": -32602, "message": .texto("Unknown tool: \(ferramenta)")]]
    }
}
