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
        // Dali em diante a conversa pode citar e-mails, e uma conversa indexada chega ao agente e a um PR.
        let noSubagente = usoPessoalNosSubagentes(de: arquivo)
        var viuPessoal = false
        try Linhas.ler(arquivo, contendo: [#""type":"user""#, #""type":"assistant""#]) { linha in
            let tipo = linha["type"] as? String
            guard tipo == "user" || tipo == "assistant", let mensagem = linha["message"] as? [String: Any] else { return }
            // Sessão aberta por um programa (inclusive este agente): não é você falando.
            if (linha["entrypoint"] as? String)?.hasPrefix("sdk") == true { dePrograma = true }
            if !viuPessoal, Self.usaPessoal(linha) || noSubagente.map({ Linhas.data(linha["timestamp"]) >= $0 }) == true {
                viuPessoal = true
                montador.descartar()
            }
            guard !viuPessoal else { return }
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

    /// A ferramenta do servidor MCP ou o mesmo pedido pelo Terminal.
    private static func usaPessoal(_ linha: [String: Any]) -> Bool {
        ((linha["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []).contains { bloco in
            guard bloco["type"] as? String == "tool_use" else { return false }
            if (bloco["name"] as? String)?.hasSuffix(ServidorMCP.ferramentaPessoal) == true { return true }
            let comando = (bloco["input"] as? [String: Any])?["command"] as? String ?? ""
            return comando.contains("memoria") && comando.contains("--pessoal")
        }
    }

    /// O subagente grava à parte, em `<sessão>/subagents`, e só o resumo dele volta para a conversa.
    private func usoPessoalNosSubagentes(de arquivo: URL) -> Date? {
        let pasta = arquivo.deletingPathExtension()
        let outros = (FileManager.default.enumerator(at: pasta, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "jsonl" }
        var primeiro: Date?
        for outro in outros {
            try? Linhas.ler(outro, contendo: [ServidorMCP.ferramentaPessoal, "--pessoal"]) { linha in
                guard Self.usaPessoal(linha) else { return }
                primeiro = min(primeiro ?? .distantFuture, Linhas.data(linha["timestamp"]))
            }
        }
        return primeiro
    }
}
