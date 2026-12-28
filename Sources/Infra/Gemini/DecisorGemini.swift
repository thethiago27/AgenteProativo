import Aplicacao
import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ErroGemini: Error, Hashable, CustomStringConvertible {
    public let description: String
}

/// Pergunta ao Gemini Decisions qual modelo combina com uma subtarefa. Ele só pontua opções, não gera texto.
///
/// Saem daqui o papel e o resumo da subtarefa, com segredos ocultados. As instruções completas nunca são enviadas.
public struct DecisorGemini: DecisorDeModelo {
    public static let padrao = "gemini-decision-1"
    private static let endereco = URL(string: "https://generativelanguage.googleapis.com/v1beta/decisions")!

    private let modelo: String
    private let chave: @Sendable () throws -> String
    private let enviar: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public init(
        modelo: String = padrao, chave: @escaping @Sendable () throws -> String,
        enviar: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) {
        self.modelo = modelo
        self.chave = chave
        self.enviar = enviar
    }

    public func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer {
        var pedido = URLRequest(url: Self.endereco, timeoutInterval: 10)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue(try chave(), forHTTPHeaderField: "x-goog-api-key")
        pedido.httpBody = try JSONEncoder().encode(corpo(subtarefa, candidatos))

        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await enviar(pedido)
        } catch let erro as URLError where erro.code == .cancelled {
            throw CancellationError()
        } catch let erro as URLError {
            throw ErroGemini(description: "sem conexão (\(erro.code.rawValue))")
        }
        let json = (try? JSONDecoder().decode(JSON.self, from: dados)) ?? .nulo
        let status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw ErroGemini(description: "HTTP \(status): \((json["error"]["message"].comoTexto ?? "sem detalhe").prefix(200))")
        }
        return try Self.ler(json, candidatos)
    }

    // MARK: Pedido e resposta

    /// Em inglês, menos o resumo. As opções vão por id, e a ordem delas não pesa: a API as reordena.
    func corpo(_ subtarefa: Subtarefa, _ candidatos: [ModeloDeSubagente]) -> JSON {
        let papel = switch subtarefa.papel {
        case .investigar: "investigate (read only)"
        case .editar: "edit code"
        case .revisar: "review code (read only)"
        }
        let opcoes = Dictionary(uniqueKeysWithValues: candidatos.map { ($0.id, JSON.texto($0.descricao)) })
        return [
            "model": .texto(modelo),
            "input": .texto("Role: \(papel)\nSubtask: \(Segredos.ocultar(String(subtarefa.resumo.prefix(Subtarefa.maximoDoResumo))))"),
            "questions": [
                "modelo": [
                    "type": "choice",
                    "instructions": """
                        A coding agent is delegating this subtask. Pick the lightest model that will solve it well. \
                        Use strong models only when the subtask is clearly hard.
                        """,
                    "criteria": .objeto(opcoes),
                ],
                "dificuldade": [
                    "type": "score",
                    "instructions": "How hard is this software engineering subtask?",
                    "criteria": [
                        "Trivial: locate, list, rename or change a value, with nothing to figure out.",
                        "Ordinary: a well understood change or question that needs reading some code.",
                        "Hard: unknown cause, many files, concurrency, performance or a delicate refactor.",
                        "Extreme: ambiguous or architecture-wide, where a strong engineer could fail.",
                    ],
                ],
            ],
        ]
    }

    static func ler(_ json: JSON, _ candidatos: [ModeloDeSubagente]) throws -> Parecer {
        if let motivo = json["prompt_feedback"]["block_reason"].comoTexto { throw ErroGemini(description: "bloqueado (\(motivo))") }
        let (escolha, dificuldade) = (json["answers"]["modelo"], json["answers"]["dificuldade"])
        guard let modelo = escolha["choice"].comoTexto, candidatos.contains(where: { $0.id == modelo }),
              let confianca = escolha["confidence"].comoNumero, let nota = dificuldade["score"].comoNumero
        else { throw ErroGemini(description: "resposta fora do formato") }
        // A nota é a média dos níveis, de 0 a 3, e pode cair entre dois.
        return Parecer(modelo: modelo, confianca: confianca, dificuldade: min(4, max(1, Int(nota.rounded()) + 1)))
    }
}
