import Aplicacao
import Dominio
import Foundation

/// As únicas ferramentas do Claude numa conversa ou numa rotina. Aqui só se traduz: as travas estão em `Atendente` e em
/// `Preparo`.
struct ServidorDoChat: ServidorEmbutido {
    static let nome = "chat"
    static let declaracoes = [visivel(ServidorMCP.descricao), visivel(ServidorMCP.descricaoPessoal), visivel(verAgente)]
    /// Cada capacidade ligada acrescenta as suas.
    static let porCapacidade: [CapacidadeDoChat: [JSON]] = [
        .tarefas: [visivel(proporTarefa)], .mac: [visivel(moverParaLixeira)], .pesquisa: [visivel(pesquisar)], .paginas: [visivel(abrirPagina)],
        .rotinas: [visivel(criarRotina)], .pendencias: [visivel(verPendencias)], .mudarPendencias: [visivel(mudarPendencia)],
        .avisos: [visivel(avisar), visivel(nadaNovo)],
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
            case "criar_rotina":
                let ate = try ServidorMCP.periodo(["ate": argumentos["ate"]], calendario: calendario)?.end
                let tipo = campo("tipo")
                guard let tipo = tipo.isEmpty ? .lembrete : Rotina.Tipo(rawValue: tipo) else {
                    return Self.texto("O `tipo` é `lembrete`, `alerta` ou `pesquisa`.", erro: true)
                }
                return Self.texto(try await ferramentas.criarRotina(PedidoDeRotina(
                    tipo: tipo, titulo: campo("titulo"), objetivo: campo("texto"), cron: campo("cron"),
                    // Sem dizer, é uma vez só: repetir por engano incomoda mais.
                    umaVez: argumentos["repete"].comoLogico != true, fim: ate
                )))
            case "ver_pendencias":
                return Self.texto(try await ferramentas.verPendencias(pessoais: argumentos["pessoais"].comoLogico == true))
            case "mudar_pendencia":
                guard let acao = PedidoDePendencia.Acao(rawValue: campo("acao")) else {
                    return Self.texto("A `acao` é `abrir`, `concluir`, `adiar` ou `descartar`.", erro: true)
                }
                let tipoTexto = campo("tipo")
                let tipo: Pendencia.Tipo?
                if tipoTexto.isEmpty {
                    tipo = nil
                } else if let valido = Pendencia.Tipo(rawValue: tipoTexto) {
                    tipo = valido
                } else {
                    return Self.texto("O `tipo` é `euDevo`, `meDevem`, `prazo` ou `revisar`.", erro: true)
                }
                let prazo = try Self.dia(campo("prazo"), campo: "prazo", calendario: calendario)
                let ate = try Self.dia(campo("ate"), campo: "ate", calendario: calendario)
                let pessoas = argumentos["pessoas"].comoLista.compactMap(\.comoTexto)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let idTexto = campo("id")
                let tituloTexto = campo("titulo")
                let detalheTexto = campo("detalhe")
                let projetoTexto = campo("projeto")
                let motivoTexto = campo("motivo")
                return Self.texto(try await ferramentas.mudarPendencia(PedidoDePendencia(
                    acao: acao,
                    id: idTexto.isEmpty ? nil : idTexto,
                    tipo: tipo,
                    titulo: tituloTexto.isEmpty ? nil : tituloTexto,
                    detalhe: detalheTexto.isEmpty ? nil : detalheTexto,
                    prazo: prazo,
                    pessoas: pessoas,
                    projeto: projetoTexto.isEmpty ? nil : projetoTexto,
                    ate: ate,
                    motivo: motivoTexto.isEmpty ? nil : motivoTexto
                )))
            case "avisar":
                let assunto = campo("assunto")
                return Self.texto(try await ferramentas.avisar(campo("titulo"), campo("mensagem"), assunto: assunto.isEmpty ? nil : assunto))
            case "nada_novo":
                return Self.texto(try await ferramentas.nadaNovo(campo("motivo")))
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

    // todo: criar uma anotação para especificar ferramentas, para evitar repetição de schema e padronização

    private static let criarRotina: JSON = [
        "name": "criar_rotina",
        "description": """
            Agenda um lembrete, um alerta ou uma pesquisa, que o app roda sozinho neste Mac na hora marcada. Se a pessoa pediu nesta \
            conversa, já fica criado, e ela pode desfazer. Senão, ela recebe um cartão para confirmar. A resposta diz qual dos dois \
            aconteceu.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "tipo": [
                    "type": "string", "enum": ["lembrete", "alerta", "pesquisa"],
                    "description": """
                        `lembrete`, o padrão, só notifica. `alerta` confere se algo aconteceu e avisa quando acontecer. `pesquisa` traz o \
                        que há de novo sobre um assunto. Os dois últimos usam o Claude a cada vez.
                        """,
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Rotina.maximoDoTitulo)),
                    "description": "Do que se trata, em poucas palavras. Num lembrete, é o título da notificação.",
                ],
                "texto": [
                    "type": "string", "maxLength": .numero(Double(Rotina.maximoDoObjetivo)),
                    "description": """
                        Num lembrete, o detalhe que ajuda na hora, se houver. Num alerta ou numa pesquisa, é obrigatório: o que procurar, onde e \
                        quando avisar, para quem não viu esta conversa.
                        """,
                ],
                "cron": [
                    "type": "string",
                    "description": """
                        Quando, no fuso deste Mac, em 5 campos: minuto, hora, dia do mês, mês e dia da semana (0 é domingo). Para uma \
                        data, diga o dia e o mês: `0 9 5 3 *` é 5 de março às 9h. Não há ano: vale a próxima vez que a data chegar.
                        """,
                ],
                "repete": [
                    "type": "boolean",
                    "description": "Verdadeiro só se a pessoa quer que se repita, com no mínimo 30 minutos entre uma vez e outra. Um alerta quase sempre se repete. Sem isto, roda uma vez só.",
                ],
                "ate": [
                    "type": "string",
                    "description": "Só com `repete`: o último dia, como AAAA-MM-DD. Sem ele, expira em 30 dias, e a pessoa pode renovar.",
                ],
            ],
            "required": ["titulo", "cron"],
        ],
    ]

    private static let avisar: JSON = [
        "name": "avisar",
        "description": """
            Notifica a pessoa e põe a mensagem numa conversa, quando esta sessão terminar. Use uma vez, só para o que ela ainda não sabe.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Aviso.maximoDoTitulo)),
                    "description": "O que aconteceu, em poucas palavras. É o título da notificação.",
                ],
                "mensagem": [
                    "type": "string", "maxLength": .numero(Double(Aviso.maximoDaMensagem)),
                    "description": "O aviso completo, em Markdown, com a fonte. O começo aparece na notificação.",
                ],
                "assunto": [
                    "type": "string", "enum": .lista(Assunto.allCases.map { .texto($0.rawValue) }),
                    "description": "Tema do aviso, para respeitar o que a pessoa prefere receber.",
                ],
            ],
            "required": ["titulo", "mensagem"],
        ],
    ]

    private static let verPendencias: JSON = [
        "name": "ver_pendencias",
        "description": "Lista as pendências abertas no Livro do app. Passe `pessoais: true` só quando a pergunta precisar das pendências de e-mail ou agenda.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "pessoais": [
                    "type": "boolean",
                    "description": "Verdadeiro para incluir pendências pessoais (e-mail, agenda ou conversas pessoais). Padrão: falso.",
                ],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ]

    private static let mudarPendencia: JSON = [
        "name": "mudar_pendencia",
        "description": "Abre, conclui, adia ou descarta uma pendência no Livro do app. Use `P1`, `P2`… ou o id devolvido por `ver_pendencias`.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "acao": [
                    "type": "string", "enum": ["abrir", "concluir", "adiar", "descartar"],
                    "description": "O que fazer no Livro de pendências.",
                ],
                "id": [
                    "type": "string",
                    "description": "Código curto (`P1`…) ou id da pendência, em `concluir`, `adiar` e `descartar`.",
                ],
                "tipo": [
                    "type": "string", "enum": ["euDevo", "meDevem", "prazo", "revisar"],
                    "description": "Tipo da pendência ao `abrir`. Padrão: `euDevo`.",
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Pendencia.maximoDoTitulo)),
                    "description": "Resumo curto da pendência ao `abrir`.",
                ],
                "detalhe": [
                    "type": "string", "maxLength": .numero(Double(Pendencia.maximoDoDetalhe)),
                    "description": "Contexto extra ao `abrir`.",
                ],
                "prazo": [
                    "type": "string",
                    "description": "Data limite no formato AAAA-MM-DD.",
                ],
                "pessoas": [
                    "type": "array", "items": ["type": "string"],
                    "description": "Nomes das pessoas envolvidas.",
                ],
                "projeto": [
                    "type": "string",
                    "description": "Repositório `dono/repo`, se ligado a um projeto.",
                ],
                "ate": [
                    "type": "string",
                    "description": "Data até quando `adiar`, no formato AAAA-MM-DD.",
                ],
                "motivo": [
                    "type": "string",
                    "description": "Motivo curto em `concluir` ou `descartar`.",
                ],
            ],
            "required": ["acao"],
        ],
    ]

    private struct DataInvalida: Error, CustomStringConvertible {
        let description: String
    }

    private static func dia(_ texto: String, campo: String, calendario: Calendar) throws -> Date? {
        guard !texto.isEmpty else { return nil }
        let partes = texto.split(separator: "-")
        guard partes.count == 3, partes[0].count == 4, partes[1].count == 2, partes[2].count == 2,
              let ano = Int(partes[0]), let mes = Int(partes[1]), let dia = Int(partes[2]),
              let data = calendario.date(from: DateComponents(year: ano, month: mes, day: dia)),
              calendario.component(.year, from: data) == ano,
              calendario.component(.month, from: data) == mes,
              calendario.component(.day, from: data) == dia
        else {
            throw DataInvalida(description: "O campo `\(campo)` precisa estar no formato AAAA-MM-DD.")
        }
        return data
    }

    private static let nadaNovo: JSON = [
        "name": "nada_novo",
        "description": "Termina sem avisar a pessoa: não aconteceu o que ela espera, ou não há nada que ela já não saiba.",
        "inputSchema": [
            "type": "object",
            "properties": ["motivo": ["type": "string", "maxLength": 300, "description": "Em uma frase, o que você conferiu e o que encontrou."]],
            "required": ["motivo"],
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
