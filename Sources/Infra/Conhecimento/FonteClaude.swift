import Aplicacao
import Foundation

/// As conversas do Claude Code: `~/.claude/projects/<pasta>/<sessão>.jsonl`.
public struct FonteClaude: FonteDeSessoes {
    public let nome = "claude"
    let ferramenta = "claude"
    let projetos: ProjetosLocais

    public init(projetos: ProjetosLocais) { self.projetos = projetos }

    func arquivos() -> [URL] {
        // Os subagentes ficam em subpastas e não entram.
        projetos.doClaude.flatMap { projeto in
            ((try? FileManager.default.contentsOfDirectory(atPath: projeto.pastaNoClaude.path)) ?? [])
                .filter { $0.hasSuffix(".jsonl") }.sorted()
                .map { projeto.pastaNoClaude.appendingPathComponent($0) }
        }
    }

    /// O Claude Code dá à pasta da sessão o nome do projeto.
    func pasta(de arquivo: URL) -> String? {
        let nome = arquivo.deletingLastPathComponent().lastPathComponent
        return projetos.doClaude.first { $0.pastaNoClaude.lastPathComponent == nome }?.trabalho?.path
    }

    /// Todos os projetos, mesmo os que já não têm sessão no disco.
    func pastasDeTrabalho() -> [String] { projetos.doClaude.compactMap { $0.trabalho?.path } }

    func ler(_ arquivo: URL) throws -> Sessao {
        var sessao = Sessao()
        var montador = Montador()
        var dePrograma = false
        try Linhas.ler(arquivo, contendo: [#""type":"user""#, #""type":"assistant""#]) { linha in
            let tipo = linha["type"] as? String
            guard tipo == "user" || tipo == "assistant", let mensagem = linha["message"] as? [String: Any] else { return }
            // Sessão aberta por um programa (inclusive este agente): não é você falando.
            if (linha["entrypoint"] as? String)?.hasPrefix("sdk") == true { dePrograma = true }
            let ignorar = ["isSidechain", "isMeta", "isCompactSummary", "isApiErrorMessage"]
            guard !ignorar.contains(where: { linha[$0] as? Bool == true }) else { return }
            sessao.pasta = sessao.pasta ?? linha["cwd"] as? String

            let blocos = mensagem["content"] as? [[String: Any]] ?? []
            if tipo == "assistant" {
                for bloco in blocos {
                    switch bloco["type"] as? String {
                    case "text": montador.respondeu(bloco["text"] as? String ?? "")
                    case "tool_use", "server_tool_use": montador.usouFerramenta()
                    default: break
                    }
                }
                return
            }
            guard linha["toolUseResult"] == nil, !blocos.contains(where: { $0["type"] as? String == "tool_result" }) else { return }
            if let origem = (linha["origin"] as? [String: Any])?["kind"] as? String, origem != "human" { return }
            if let pedido = Conversas.pedido(Linhas.texto(mensagem["content"])) {
                montador.pediu(pedido, em: Linhas.data(linha["timestamp"]))
            }
        }
        montador.fechar()
        sessao.turnos = dePrograma ? [] : montador.turnos
        return sessao
    }
}
