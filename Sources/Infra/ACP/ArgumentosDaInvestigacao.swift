import Aplicacao
import Dominio
import Foundation

/// Os argumentos e as declarações das oito Ferramentas de investigação, iguais no servidor do chat e no do `memoria`.
enum ArgumentosDaInvestigacao {
    struct Invalido: Error, CustomStringConvertible { let description: String }

    static let nomes: Set<String> = [
        "consultar_decisoes", "validar_hipotese", "detectar_contradicoes", "mapear_relacoes", "estimar_esforco",
        "avaliar_resultado", "retomar_trabalho", "identificar_bloqueios",
    ]

    /// Confere o formato e a faixa de cada argumento. Sem `comPessoais`, o pedido de dados pessoais é ignorado.
    static func ler(_ ferramenta: String, _ argumentos: JSON, calendario: Calendar, comPessoais: Bool) throws -> PedidoDeInvestigacao {
        func texto(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func opcional(_ nome: String) -> String? { texto(nome).isEmpty ? nil : texto(nome) }
        func inteiro(_ nome: String, _ faixa: ClosedRange<Int>, padrao: Int) throws -> Int {
            let valor = argumentos[nome]
            if valor == .nulo { return padrao }
            guard let numero = valor.comoNumero, numero == numero.rounded(),
                  numero >= Double(faixa.lowerBound), numero <= Double(faixa.upperBound)
            else { throw Invalido(description: "O `\(nome)` vai de \(faixa.lowerBound) a \(faixa.upperBound).") }
            return Int(numero)
        }
        let pessoais = comPessoais && argumentos["pessoais"].comoLogico == true

        switch ferramenta {
        case "consultar_decisoes":
            return .decisoes(
                pergunta: opcional("pergunta"), projeto: opcional("projeto"),
                periodo: try ServidorMCP.periodo(argumentos, calendario: calendario), pessoais: pessoais,
                limite: try inteiro("limite", 1...20, padrao: 10)
            )
        case "validar_hipotese":
            return .validar(hipotese: texto("hipotese"), pessoais: pessoais, limite: try inteiro("limite", 1...15, padrao: 10))
        case "detectar_contradicoes":
            return .contradicoes(
                projeto: opcional("projeto"), tema: opcional("tema"), pessoais: pessoais,
                limite: try inteiro("limite", 1...15, padrao: 8)
            )
        case "mapear_relacoes":
            return .relacoes(alvo: texto("alvo"), pessoais: pessoais, limite: try inteiro("limite", 1...40, padrao: 25))
        case "estimar_esforco":
            return .esforco(
                descricao: texto("descricao"), projeto: opcional("projeto"), pessoais: pessoais,
                limite: try inteiro("limite", 1...20, padrao: 10)
            )
        case "avaliar_resultado":
            return .resultado(pr: opcional("pr"), repositorio: opcional("repositorio"), pergunta: opcional("pergunta"))
        case "retomar_trabalho":
            return .retomada(
                descricao: opcional("descricao"), projeto: opcional("projeto"), dias: try inteiro("dias", 1...30, padrao: 14),
                pessoais: pessoais
            )
        case "identificar_bloqueios":
            return .bloqueios(objetivo: opcional("objetivo"), projeto: opcional("projeto"), pessoais: pessoais)
        default:
            throw Invalido(description: "Ferramenta de investigação desconhecida: `\(ferramenta)`.")
        }
    }

    // MARK: Declarações

    /// `comPessoais` acrescenta o parâmetro `pessoais`. `privado` diz, em cada descrição, que o conteúdo não sai daqui.
    static func declaracoes(comPessoais: Bool, privado: Bool) -> [JSON] {
        let projeto = propriedade("string", "Opcional. `dono/repo`, para olhar só esse projeto.")
        func limite(_ ate: Int, _ padrao: Int) -> JSON {
            propriedade("integer", "Quantos itens, de 1 a \(ate). O padrão é \(padrao).")
        }

        func declarar(
            _ nome: String, _ descricao: String, _ propriedades: [String: JSON], obrigatorios: [String] = [], temPessoais: Bool = true
        ) -> JSON {
            var propriedades = propriedades
            if comPessoais, temPessoais {
                propriedades["pessoais"] = propriedade(
                    "boolean",
                    "Verdadeiro inclui o que é pessoal. Use só quando a pessoa pedir algo que dependa de e-mails, agenda ou pendências pessoais."
                )
            }
            var esquema: [String: JSON] = ["type": "object", "properties": .objeto(propriedades)]
            if !obrigatorios.isEmpty { esquema["required"] = .lista(obrigatorios.map { .texto($0) }) }
            let aviso = privado ? " O conteúdo é privado: não o copie para arquivos, commits ou textos públicos sem que peçam." : ""
            return [
                "name": .texto(nome), "description": .texto(descricao + aviso), "inputSchema": .objeto(esquema),
                "annotations": ["readOnlyHint": true],
            ]
        }

        return [
            declarar(
                "consultar_decisoes",
                "O que foi decidido e por quê, segundo o Diário e a Memória dos projetos deste app. Traz registros, não conclusões.",
                [
                    "pergunta": propriedade("string", "Opcional. O assunto da decisão, em poucas palavras."),
                    "projeto": projeto,
                    "de": propriedade("string", "Opcional. Primeiro dia, como AAAA-MM-DD."),
                    "ate": propriedade("string", "Opcional. Último dia, incluído, como AAAA-MM-DD."),
                    "limite": limite(20, 10),
                ]
            ),
            declarar(
                "validar_hipotese",
                "O que no app apoia ou contradiz uma suspeita. Você classifica as Evidências; quem confirma ou refuta é a pessoa.",
                [
                    "hipotese": propriedade("string", "O código de uma hipótese anotada, como `H3`, ou a suspeita em uma frase."),
                    "limite": limite(15, 10),
                ],
                obrigatorios: ["hipotese"]
            ),
            declarar(
                "detectar_contradicoes",
                "Pares de registros que não combinam, para você conferir. São candidatos, não contradições confirmadas.",
                [
                    "projeto": projeto, "tema": propriedade("string", "Opcional. Só os pares sobre este tema."), "limite": limite(15, 8),
                ]
            ),
            declarar(
                "mapear_relacoes",
                "O que liga uma pessoa, um projeto, uma hipótese ou um tema aos outros registros do app.",
                [
                    "alvo": propriedade("string", "Uma pessoa, um `dono/repo`, um código `H…` ou um tema."),
                    "limite": limite(40, 25),
                ],
                obrigatorios: ["alvo"]
            ),
            declarar(
                "estimar_esforco",
                "Quanto levaram trabalhos parecidos que já terminaram. É histórico, não previsão.",
                [
                    "descricao": propriedade("string", "O trabalho a estimar, em uma ou duas frases."),
                    "projeto": projeto, "limite": limite(20, 10),
                ],
                obrigatorios: ["descricao"]
            ),
            declarar(
                "avaliar_resultado",
                "Se o que o agente fez resolveu, pelo registro, pelo PR e pela etapa. Diga o `pr` ou o `repositorio`.",
                [
                    "pr": propriedade("string", "`dono/repo#número` ou o endereço do PR."),
                    "repositorio": propriedade("string", "`dono/repo`, para avaliar as últimas ações dele."),
                    "pergunta": propriedade("string", "Opcional. O que as ações deveriam ter resolvido."),
                ],
                temPessoais: false
            ),
            declarar(
                "retomar_trabalho",
                "Onde a pessoa parou: o que aconteceu, o que está em aberto e o próximo passo registrado.",
                [
                    "descricao": propriedade("string", "Opcional. O trabalho a retomar, em poucas palavras."),
                    "projeto": projeto,
                    "dias": propriedade("integer", "Quantos dias olhar, de 1 a 30. O padrão é 14."),
                ]
            ),
            declarar(
                "identificar_bloqueios",
                "Por que um objetivo parou, com o que os registros dizem estar travando.",
                [
                    "objetivo": propriedade("string", "Opcional. O objetivo, em poucas palavras."),
                    "projeto": projeto,
                ]
            ),
        ]
    }

    private static func propriedade(_ tipo: String, _ descricao: String) -> JSON {
        ["type": .texto(tipo), "description": .texto(descricao)]
    }
}
