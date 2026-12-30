import Aplicacao
import Dominio
import Foundation

/// As ferramentas do Espaço: as declarações e a leitura do que o Claude manda. O que cabe no Mundo quem confere é o `Mundo`.
enum ArgumentosDoEspaco {
    static let nomes: Set<String> = ["ver_espaco", "criar_no_espaco", "mudar_no_espaco", "tirar_do_espaco", "mudar_ambiente", "terminar_visita"]

    struct Invalido: Error, CustomStringConvertible {
        let description: String
    }

    static func ler(_ ferramenta: String, _ argumentos: JSON) throws -> PedidoNoEspaco {
        func texto(_ nome: String) -> String? {
            let limpo = (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return limpo.isEmpty ? nil : limpo
        }
        func codigo() throws -> String {
            guard let codigo = texto("codigo") else { throw Invalido(description: "Faltou o `codigo` (C1…). Veja com `ver_espaco`.") }
            return codigo
        }
        switch ferramenta {
        case "ver_espaco": return .ver(codigo: texto("codigo"))
        case "criar_no_espaco":
            return .criar(PedidoDeCriacao(
                nome: texto("nome") ?? "", frase: texto("frase") ?? "", pecas: try pecas(argumentos["pecas"]) ?? [], lugar: try lugar(argumentos["lugar"]),
                giro: try numero(argumentos["giro"], "giro") ?? 0, movimento: try opcao(argumentos["movimento"], "movimento") ?? .parado
            ))
        case "mudar_no_espaco":
            return .mudar(codigo: try codigo(), MudancaNaCriacao(
                nome: texto("nome"), frase: texto("frase"), pecas: try pecas(argumentos["pecas"]), lugar: try lugar(argumentos["lugar"]),
                giro: try numero(argumentos["giro"], "giro"), movimento: try opcao(argumentos["movimento"], "movimento")
            ))
        case "tirar_do_espaco": return .tirar(codigo: try codigo())
        case "mudar_ambiente": return .ambiente(ceu: try opcao(argumentos["ceu"], "ceu"), chao: try opcao(argumentos["chao"], "chao"))
        default: return .terminar(relato: texto("relato") ?? "")
        }
    }

    // MARK: Campos

    private static func falta(_ valor: JSON) -> Bool { if case .nulo = valor { true } else { false } }

    private static func numero(_ valor: JSON, _ campo: String) throws -> Double? {
        if falta(valor) { return nil }
        guard let numero = valor.comoNumero else { throw Invalido(description: "O campo `\(campo)` precisa ser um número.") }
        return numero
    }

    private static func opcao<Opcao: RawRepresentable & CaseIterable>(_ valor: JSON, _ campo: String) throws -> Opcao? where Opcao.RawValue == String {
        if falta(valor) { return nil }
        guard let opcao = valor.comoTexto.flatMap({ Opcao(rawValue: $0.trimmingCharacters(in: .whitespaces).lowercased()) }) else {
            throw Invalido(description: "O campo `\(campo)` aceita: \(Opcao.allCases.map { "`\($0.rawValue)`" }.joined(separator: ", ")).")
        }
        return opcao
    }

    private static func lugar(_ valor: JSON) throws -> Lugar? {
        if falta(valor) { return nil }
        guard let x = valor["x"].comoNumero, let z = valor["z"].comoNumero else { throw Invalido(description: "O `lugar` precisa de `x` e `z`, em metros.") }
        return Lugar(x: x, z: z)
    }

    private static func vetor(_ valor: JSON, _ campo: String) throws -> Vetor {
        let numeros = valor.comoLista.compactMap(\.comoNumero)
        guard numeros.count == 3, valor.comoLista.count == 3 else { throw Invalido(description: "\(campo) precisa ser uma lista de 3 números.") }
        return Vetor(numeros[0], numeros[1], numeros[2])
    }

    private static func pecas(_ valor: JSON) throws -> [Peca]? {
        if falta(valor) { return nil }
        guard case .lista(let itens) = valor else { throw Invalido(description: "O campo `pecas` precisa ser uma lista.") }
        // O Mundo recusa o excesso, e dizer quantas são já basta: não vale ler mil.
        guard itens.count <= Mundo.maximoDePecas else { throw RecusaNoMundo.pecas(itens.count) }
        return try itens.enumerated().map { indice, item in
            let qual = "Na peça \(indice + 1), "
            guard let forma: Forma = try opcao(item["forma"], "forma da peça \(indice + 1)") else { throw Invalido(description: qual + "faltou a `forma`.") }
            guard let cor = item["cor"].comoTexto.flatMap(Cor.init) else { throw Invalido(description: qual + "a `cor` precisa ser como `#A1B2C3`.") }
            return Peca(
                forma, cor: cor, tamanho: try vetor(item["tamanho"], qual + "o `tamanho`"), posicao: try vetor(item["posicao"], qual + "a `posicao`"),
                giro: falta(item["giro"]) ? .zero : try vetor(item["giro"], qual + "o `giro`"),
                material: try opcao(item["material"], "material da peça \(indice + 1)") ?? .fosco
            )
        }
    }

    // MARK: Declarações

    private static func opcoes<Opcao: RawRepresentable & CaseIterable>(_: Opcao.Type) -> JSON where Opcao.RawValue == String {
        ["type": "string", "enum": .lista(Opcao.allCases.map { .texto($0.rawValue) })]
    }

    private static func tres(_ descricao: String) -> JSON {
        ["type": "array", "items": ["type": "number"], "minItems": 3, "maxItems": 3, "description": .texto(descricao)]
    }

    private static func campoCurto(_ maximo: Int, _ descricao: String) -> JSON {
        ["type": "string", "maxLength": .numero(Double(maximo)), "description": .texto(descricao)]
    }

    private static let campoCodigo: JSON = ["type": "string", "description": "O código da criação, como C3, que aparece em `ver_espaco`."]

    private static let camposDaCriacao: [String: JSON] = [
        "nome": campoCurto(Mundo.maximoDoNome, "Curto. Sem dados pessoais."),
        "frase": campoCurto(Mundo.maximoDaFrase, "O que é, numa frase. Sem dados pessoais."),
        "pecas": [
            "type": "array", "minItems": 1, "maxItems": .numero(Double(Mundo.maximoDePecas)),
            "items": [
                "type": "object",
                "properties": [
                    "forma": opcoes(Forma.self), "cor": ["type": "string", "description": "Como #A1B2C3."],
                    "tamanho": tres("[largura, altura, profundidade], em metros."), "posicao": tres("[x, y, z] do centro da peça."),
                    "giro": tres("Opcional. Graus em volta de [x, y, z]."), "material": opcoes(MaterialDaPeca.self),
                ],
                "required": ["forma", "cor", "tamanho", "posicao"],
            ],
        ],
        "lugar": [
            "type": "object", "properties": ["x": ["type": "number"], "z": ["type": "number"]], "required": ["x", "z"],
            "description": "Opcional. Onde no mundo, em metros a partir da praça. Ocupado, vale a vaga mais próxima.",
        ],
        "giro": ["type": "number", "description": "Opcional. Graus da criação inteira em volta do próprio eixo."],
        "movimento": opcoes(Movimento.self),
    ]

    static let doEspaco: [JSON] = [
        [
            "name": "ver_espaco",
            "description": "Mostra o Espaço, o mundo 3D do assistente: o céu, o chão e cada criação, com código, lugar e tamanho. Com um código, mostra as peças dela.",
            "inputSchema": ["type": "object", "properties": ["codigo": campoCodigo]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "criar_no_espaco",
            "description": .texto("Põe uma criação nova no Espaço, o mundo 3D do assistente.\n\(PedidoNoEspaco.comoConstruir)"),
            "inputSchema": ["type": "object", "properties": .objeto(camposDaCriacao), "required": ["nome", "frase", "pecas"]],
        ],
        [
            "name": "mudar_no_espaco",
            "description": """
                Muda uma criação do Espaço ou redesenha a casa de um projeto. Mande só o que muda. As peças vão todas de novo, porque as \
                novas substituem as antigas: veja as de agora com `ver_espaco`.
                """,
            "inputSchema": [
                "type": "object", "properties": .objeto(camposDaCriacao.merging(["codigo": campoCodigo]) { $1 }), "required": ["codigo"],
            ],
        ],
        [
            "name": "tirar_do_espaco",
            "description": "Tira uma criação do Espaço. A pessoa pode trazê-la de volta por 30 dias. As casas dos projetos não saem.",
            "inputSchema": ["type": "object", "properties": ["codigo": campoCodigo], "required": ["codigo"]],
        ],
        [
            "name": "mudar_ambiente",
            "description": "Muda o céu e o chão do Espaço. O céu `relogio` acompanha a hora do Mac.",
            "inputSchema": ["type": "object", "properties": ["ceu": opcoes(Ceu.self), "chao": opcoes(Chao.self)]],
        ],
    ]

    static let terminarVisita: JSON = [
        "name": "terminar_visita",
        "description": "Termina a visita ao Espaço contando à pessoa o que você imaginou.",
        "inputSchema": [
            "type": "object",
            "properties": ["relato": campoCurto(Mundo.maximoDoRelato, "Uma ou duas frases, no seu tom. Sem dados pessoais.")],
            "required": ["relato"],
        ],
    ]
}
