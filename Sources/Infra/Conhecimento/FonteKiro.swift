import Aplicacao
import Foundation

/// As conversas do Kiro: `~/.kiro/sessions/<área>/sess_*/messages.jsonl`, com a pasta em `session.json`.
public struct FonteKiro: FonteDeSessoes {
    public let nome = "kiro"
    let ferramenta = "kiro"
    let projetos: ProjetosLocais

    public init(projetos: ProjetosLocais) { self.projetos = projetos }

    func arquivos() -> [URL] {
        let raiz = projetos.casa.appendingPathComponent(".kiro/sessions")
        func subpastas(_ pasta: URL) -> [URL] {
            ((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).sorted()
                .map { pasta.appendingPathComponent($0) }
        }
        return subpastas(raiz).flatMap(subpastas)
            .filter { $0.lastPathComponent.hasPrefix("sess_") }
            .map { $0.appendingPathComponent("messages.jsonl") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .filter { arquivo in pasta(de: arquivo).map { !projetos.ignorada($0) } ?? true }
    }

    func pasta(de arquivo: URL) -> String? {
        (Self.dados(de: arquivo.deletingLastPathComponent())?["workspacePaths"] as? [String])?.first
    }

    private static func dados(de sessao: URL) -> [String: Any]? {
        let dados = (try? Data(contentsOf: sessao.appendingPathComponent("session.json"))) ?? Data()
        return try? JSONSerialization.jsonObject(with: dados) as? [String: Any]
    }

    private static func campo(_ nome: String, de sessao: URL) -> String? { dados(de: sessao)?[nome] as? String }

    func ler(_ arquivo: URL) throws -> Sessao {
        var montador = Montador()
        var subagentes = 0
        // Nas sessões do KiroCrew quem escreve o "pedido" muitas vezes é o orquestrador.
        let orquestrada = Self.campo("agentMode", de: arquivo.deletingLastPathComponent())?.hasPrefix("kirocrew") == true
        try Linhas.ler(arquivo, contendo: [#""user""#, #""assistant""#, "tool_call", "sub_agent"]) { linha in
            guard let corpo = linha["payload"] as? [String: Any] else { return }
            switch corpo["type"] as? String {
            case "sub_agent_start": subagentes += 1
            case "sub_agent_complete": subagentes = max(0, subagentes - 1)
            case "tool_call" where subagentes == 0: montador.usouFerramenta()
            case "user" where subagentes == 0:
                let pedido = Conversas.pedido(Linhas.texto(corpo["content"]))
                if let pedido, !(orquestrada && pedido.hasPrefix("You are ")) {
                    montador.pediu(pedido, em: Linhas.data(linha["timestamp"]))
                } else {
                    // O que vier depois responde à máquina, não ao seu pedido anterior.
                    montador.fechar()
                }
            // `Reasoning` e `Summary` não são o que foi dito a você.
            case "assistant" where subagentes == 0 && corpo["operationType"] as? String == "Say":
                montador.respondeu(Linhas.texto(corpo["content"]))
            default: break
            }
        }
        montador.fechar()
        return Sessao(pasta: pasta(de: arquivo), turnos: montador.turnos)
    }
}
