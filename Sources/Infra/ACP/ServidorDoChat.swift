import Aplicacao
import Dominio
import Foundation

/// As únicas ferramentas do Claude numa conversa. Aqui só se traduz: as travas estão em `Atendente`.
struct ServidorDoChat: ServidorEmbutido {
    static let nome = "chat"
    static let declaracoes = [
        visivel(ServidorMCP.descricao), visivel(ServidorMCP.descricaoPessoal), visivel(verAgente), visivel(proporTarefa),
    ]
    /// Cada capacidade ligada acrescenta as suas.
    static let porCapacidade: [CapacidadeDoChat: [JSON]] = [
        .mac: [visivel(moverParaLixeira)], .pesquisa: [visivel(pesquisar)], .paginas: [visivel(abrirPagina)],
    ]

    let ferramentas: any FerramentasDoChat
    var calendario = Calendar.current

    var oferecidas: [JSON] {
        Self.declaracoes + CapacidadeDoChat.allCases.filter(ferramentas.capacidades.contains).flatMap { Self.porCapacidade[$0] ?? [] }
    }

    func chamar(_ ferramenta: String, _ argumentos: JSON) async -> JSON {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        // O modelo pode mandar qualquer número, e converter um absurdo para inteiro encerraria o app.
        let limite = argumentos["limite"].comoNumero.map { Int(min(10, max(1, $0))) }
        guard oferecidas.contains(where: { $0["name"].comoTexto == ferramenta }) else { return Self.desconhecida(ferramenta) }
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
            case "mover_para_lixeira":
                let caminhos = argumentos["caminhos"].comoLista.compactMap(\.comoTexto)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard !caminhos.isEmpty else { return Self.texto("Faltaram os `caminhos`.", erro: true) }
                return Self.texto(try await ferramentas.moverParaLixeira(Array(caminhos.prefix(Self.maximoNaLixeira))))
            case "pesquisar":
                let consulta = campo("consulta")
                guard !consulta.isEmpty else { return Self.texto("Faltou a `consulta`.", erro: true) }
                return Self.texto(try await ferramentas.pesquisar(consulta))
            case "abrir_pagina":
                let endereco = campo("endereco")
                guard !endereco.isEmpty else { return Self.texto("Faltou o `endereco`.", erro: true) }
                return Self.texto(try await ferramentas.abrirPagina(endereco))
            default:
                return Self.desconhecida(ferramenta)
            }
        } catch {
            return Self.texto("\(error)", erro: true)
        }
    }

    // MARK: Declarações

    static let maximoNaLixeira = 50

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

    private static let moverParaLixeira: JSON = [
        "name": "mover_para_lixeira",
        "description": """
            Move arquivos ou pastas deste Mac para a Lixeira, de onde a pessoa pode recuperar. Use no lugar de `rm`. O app \
            pede a aprovação dela quando precisa, uma vez para todos os caminhos.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "caminhos": [
                    "type": "array", "items": ["type": "string"], "maxItems": .numero(Double(maximoNaLixeira)),
                    "description": "Caminhos completos ou começando com ~.",
                ],
            ],
            "required": ["caminhos"],
        ],
    ]

    private static let pesquisar: JSON = [
        "name": "pesquisar",
        "description": """
            Pesquisa na internet e traz títulos, endereços e trechos. Os trechos são curtos: abra as páginas em que a resposta se \
            apoia. Nada pessoal na consulta.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "consulta": [
                    "type": "string", "maxLength": .numero(Double(Navegador.maximoDaConsulta)),
                    "description": "Poucas palavras, como numa busca. Sem endereços.",
                ],
            ],
            "required": ["consulta"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    private static let abrirPagina: JSON = [
        "name": "abrir_pagina",
        "description": """
            Lê uma página, um PDF ou um texto da internet, sem cookies nem login. O app confere o endereço antes e pode pedir a \
            aprovação da pessoa.
            """,
        "inputSchema": [
            "type": "object",
            "properties": ["endereco": ["type": "string", "description": "O endereço completo, como veio da pessoa, da busca ou de outra página."]],
            "required": ["endereco"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]
}
