import Aplicacao
import Foundation

/// As conversas do Codex: `~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl`.
public struct FonteCodex: FonteDeSessoes {
    public let nome = "codex"
    let ferramenta = "codex"
    let projetos: ProjetosLocais

    public init(projetos: ProjetosLocais) { self.projetos = projetos }

    func arquivos() -> [URL] {
        let raiz = projetos.casa.appendingPathComponent(".codex/sessions")
        let todos = FileManager.default.enumerator(at: raiz, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return todos
            .filter { $0.lastPathComponent.hasPrefix("rollout-") && $0.pathExtension == "jsonl" }
            .filter { arquivo in pasta(de: arquivo).map { !projetos.ignorada($0) } ?? true }
            .sorted { $0.path < $1.path }
    }

    /// Está na primeira linha, o `session_meta`.
    func pasta(de arquivo: URL) -> String? {
        guard let leitor = try? FileHandle(forReadingFrom: arquivo) else { return nil }
        defer { try? leitor.close() }
        let comeco = (try? leitor.read(upToCount: 1 << 18)) ?? Data()
        guard let linha = comeco.split(separator: UInt8(ascii: "\n")).first,
              let objeto = try? JSONSerialization.jsonObject(with: linha) as? [String: Any]
        else { return nil }
        return (objeto["payload"] as? [String: Any])?["cwd"] as? String
    }

    func ler(_ arquivo: URL) throws -> Sessao {
        var sessao = Sessao()
        var montador = Montador()
        var dePrograma = false
        // Sessões antigas não registram `UserMessage`, e o pedido vem misturado com o contexto injetado.
        let limpo = try Data(contentsOf: arquivo, options: .mappedIfSafe).range(of: Data(#""UserMessage""#.utf8)) != nil
        // As aspas fechando deixam de fora `function_call_output`, que é enorme.
        let marcas = ["session_meta", "turn_context", "UserMessage", "task_complete", #""type":"message""#, #""function_call""#, #""custom_tool_call""#]

        try Linhas.ler(arquivo, contendo: marcas) { linha in
            guard let corpo = linha["payload"] as? [String: Any] else { return }
            let tipo = corpo["type"] as? String
            let data = Linhas.data(linha["timestamp"])
            switch linha["type"] as? String {
            case "session_meta":
                let origem = corpo["originator"] as? String ?? ""
                let subagente = (corpo["source"] as? [String: Any])?["subagent"] != nil || corpo["thread_source"] as? String == "subagent"
                dePrograma = dePrograma || subagente || origem.contains("sdk") || origem.contains("exec")
                sessao.pasta = sessao.pasta ?? corpo["cwd"] as? String
            case "turn_context":
                sessao.pasta = sessao.pasta ?? corpo["cwd"] as? String
            case "event_msg" where tipo == "task_complete":
                montador.terminou(com: corpo["last_agent_message"] as? String ?? "")
            case "event_msg" where tipo == "item_completed":
                guard let item = corpo["item"] as? [String: Any], item["type"] as? String == "UserMessage",
                      let pedido = Conversas.pedido(Linhas.texto(item["content"]))
                else { return }
                montador.pediu(pedido, em: data)
            case "response_item" where tipo == "message":
                switch corpo["role"] as? String {
                case "assistant": montador.respondeu(Linhas.texto(corpo["content"]))
                case "user" where !limpo:
                    if let pedido = Conversas.pedido(Linhas.texto(corpo["content"])) { montador.pediu(pedido, em: data) }
                default: break
                }
            case "response_item" where tipo == "function_call" || tipo == "custom_tool_call":
                montador.usouFerramenta()
            default:
                break
            }
        }
        montador.fechar()
        sessao.turnos = dePrograma ? [] : montador.turnos
        return sessao
    }
}
