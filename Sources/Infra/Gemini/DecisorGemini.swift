import Aplicacao
import Dominio
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Pergunta ao Gemini Decisions qual modelo combina com uma subtarefa. Ele só pontua opções, não gera texto.
///
/// Saem daqui o papel e o resumo da subtarefa, com segredos ocultados. As instruções completas nunca são enviadas.
public struct DecisorGemini: DecisorDeModelo {
    public static let padrao = "gemini-decision-1"

    private let modelo: String
    private let cliente: ClienteGemini

    public init(
        modelo: String = padrao, chave: @escaping @Sendable () throws -> String,
        enviar: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) },
        anotador: (any Anotador)? = nil
    ) {
        self.modelo = modelo
        cliente = ClienteGemini(chave: chave, enviar: enviar, anotador: anotador)
    }

    public func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer {
        try Self.ler(try await cliente.decidir(corpo(subtarefa, candidatos), uso: "decisor"), candidatos)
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
        let (escolha, dificuldade) = (json["answers"]["modelo"], json["answers"]["dificuldade"])
        guard let modelo = escolha["choice"].comoTexto, candidatos.contains(where: { $0.id == modelo }),
              let confianca = escolha["confidence"].comoNumero, let nota = dificuldade["score"].comoNumero
        else { throw ErroGemini(description: "resposta fora do formato") }
        // A nota é a média dos níveis, de 0 a 3, e pode cair entre dois.
        return Parecer(modelo: modelo, confianca: confianca, dificuldade: min(4, max(1, Int(nota.rounded()) + 1)))
    }
}
