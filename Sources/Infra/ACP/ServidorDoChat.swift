import Aplicacao
import Dominio
import Foundation

/// As únicas ferramentas do Claude numa conversa. Aqui só se traduz: as travas estão em `Atendente`.
struct ServidorDoChat: ServidorEmbutido {
    static let nome = "chat"
    static let declaracoes = [
        visivel(ServidorMCP.descricao), visivel(ServidorMCP.descricaoPessoal), visivel(verAgente), visivel(proporTarefa),
    ]

    let ferramentas: any FerramentasDoChat
    var calendario = Calendar.current

    func chamar(_ ferramenta: String, _ argumentos: JSON) async -> JSON {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        // O modelo pode mandar qualquer número, e converter um absurdo para inteiro encerraria o app.
        let limite = argumentos["limite"].comoNumero.map { Int(min(10, max(1, $0))) }
        do {
            switch ferramenta {
            case ServidorMCP.ferramenta, ServidorMCP.ferramentaPessoal:
                let pergunta = campo("pergunta")
                guard !pergunta.isEmpty else { return Self.texto("Faltou a `pergunta`.", erro: true) }
                if ferramenta == ServidorMCP.ferramenta {
                    let projeto = campo("projeto")
                    return Self.texto(try await ferramentas.buscarMemoria(pergunta, projeto: projeto.isEmpty ? nil : projeto, limite: limite))
                }
                let periodo = try ServidorMCP.periodo(argumentos, calendario: calendario)
                return Self.texto(try await ferramentas.buscarPessoal(pergunta, periodo: periodo, limite: limite))
            case "ver_agente":
                return Self.texto(try await ferramentas.verAgente())
            case "propor_tarefa":
                return Self.texto(try await ferramentas.proporTarefa(
                    repositorio: campo("repositorio"), titulo: campo("titulo"), instrucoes: campo("instrucoes")
                ))
            default:
                return Self.desconhecida(ferramenta)
            }
        } catch {
            return Self.texto("\(error)", erro: true)
        }
    }

    // MARK: Declarações

    private static func visivel(_ declaracao: JSON) -> JSON {
        guard case .objeto(var campos) = declaracao else { return declaracao }
        campos["_meta"] = sempreVisivel
        return .objeto(campos)
    }

    private static let verAgente: JSON = [
        "name": "ver_agente",
        "description": "Mostra o que o agente está fazendo agora, a fila e as últimas tarefas, com o resultado e o PR de cada uma.",
        "inputSchema": ["type": "object", "properties": [:]],
        "annotations": ["readOnlyHint": true],
    ]

    private static let proporTarefa: JSON = [
        "name": "propor_tarefa",
        "description": """
            Mostra à pessoa um cartão com uma tarefa para o agente fazer num repositório. Não cria nada: só ela confirma, e \
            pode mudar o texto antes. Use só quando ela pedir que algo seja feito.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "repositorio": ["type": "string", "description": "`dono/repo`, um dos que o agente cuida."],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Proposta.maximoDoTitulo)),
                    "description": "Uma linha, no imperativo. Vira o título do pull request, que pode ser público.",
                ],
                "instrucoes": [
                    "type": "string", "maxLength": .numero(Double(Proposta.maximoDasInstrucoes)),
                    "description": """
                        O pedido completo, para quem não viu esta conversa: objetivo, o que já se sabe, restrições e como \
                        confirmar. Sem nada privado nem de outro projeto.
                        """,
                ],
            ],
            "required": ["repositorio", "titulo", "instrucoes"],
        ],
    ]
}
