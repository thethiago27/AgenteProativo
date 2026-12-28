import Aplicacao
import Dominio
import Foundation

/// As ferramentas da agenda. Aqui só se traduz: as regras estão em `AgendaDoAssistente`, e quem decide é o `Porteiro`.
extension ServidorDoChat {
    static let nomesDaAgenda: Set<String> = ["ver_agenda", "criar_evento", "mudar_evento", "apagar_evento"]

    static var ferramentasDaAgenda: [JSON] { [verAgenda, criarEvento, mudarEvento, apagarEvento] }

    func chamarAgenda(_ ferramenta: String, _ argumentos: JSON) async throws -> JSON {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        /// Nulo quando não veio: não muda. Vazio apaga.
        func opcional(_ nome: String) -> String? { argumentos[nome].comoTexto.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        let daquiEmDiante = argumentos["daqui_em_diante"].comoLogico == true
        switch ferramenta {
        case "ver_agenda":
            let hoje = calendario.startOfDay(for: .now)
            let de = try Self.quando(campo("de"), campo: "de", calendario: calendario)?.data ?? hoje
            let ate = try Self.quando(campo("ate"), campo: "ate", calendario: calendario)?.data
                ?? calendario.date(byAdding: .day, value: 6, to: de) ?? de
            let inicio = calendario.startOfDay(for: de)
            guard let fim = calendario.date(byAdding: .day, value: 1, to: calendario.startOfDay(for: ate)), fim > inicio else {
                return Self.texto("O `ate` vem antes do `de`.", erro: true)
            }
            return Self.texto(try await ferramentas.usarAgenda(.ver(DateInterval(start: inicio, end: fim))))
        case "criar_evento":
            var dados = try dadosDoEvento(argumentos, opcional: opcional)
            if dados.diaInteiro == nil, let inicio = try Self.quando(campo("inicio"), campo: "inicio", calendario: calendario), inicio.soODia {
                dados.diaInteiro = true
            }
            return Self.texto(try await ferramentas.usarAgenda(.criar(dados)))
        case "mudar_evento":
            let codigo = campo("codigo")
            guard !codigo.isEmpty else { return Self.texto("Faltou o `codigo` (E1…) que `ver_agenda` mostrou.", erro: true) }
            var dados = try dadosDoEvento(argumentos, opcional: opcional)
            if dados.diaInteiro == nil, let inicio = try Self.quando(campo("inicio"), campo: "inicio", calendario: calendario), inicio.soODia {
                dados.diaInteiro = true
            }
            return Self.texto(try await ferramentas.usarAgenda(.mudar(codigo: codigo, dados, daquiEmDiante: daquiEmDiante)))
        case "apagar_evento":
            let codigo = campo("codigo")
            guard !codigo.isEmpty else { return Self.texto("Faltou o `codigo` (E1…) que `ver_agenda` mostrou.", erro: true) }
            return Self.texto(try await ferramentas.usarAgenda(.apagar(codigo: codigo, daquiEmDiante: daquiEmDiante)))
        default:
            return Self.desconhecida(ferramenta)
        }
    }

    private func dadosDoEvento(_ argumentos: JSON, opcional: (String) -> String?) throws -> DadosDoEvento {
        let inicio = try Self.quando(opcional("inicio") ?? "", campo: "inicio", calendario: calendario)
        let fim = try Self.quando(opcional("fim") ?? "", campo: "fim", calendario: calendario)
        // Só o dia, no fim, quer dizer até o fim daquele dia.
        let fimDeVerdade = fim.map { fim in fim.soODia ? calendario.date(byAdding: .day, value: 1, to: fim.data) ?? fim.data : fim.data }
        let calendarioPedido = opcional("calendario")
        return DadosDoEvento(
            titulo: opcional("titulo"), inicio: inicio?.data, fim: fimDeVerdade, diaInteiro: argumentos["dia_inteiro"].comoLogico,
            local: opcional("local"), notas: opcional("notas"), calendario: calendarioPedido?.isEmpty == true ? nil : calendarioPedido
        )
    }

    private struct HorarioInvalido: Error, CustomStringConvertible {
        let description: String
    }

    /// `AAAA-MM-DD`, ou com a hora: `AAAA-MM-DDTHH:MM`, no fuso deste Mac.
    static func quando(_ texto: String, campo: String, calendario: Calendar) throws -> (data: Date, soODia: Bool)? {
        guard !texto.isEmpty else { return nil }
        let erro = HorarioInvalido(description: "O campo `\(campo)` vai como AAAA-MM-DD, ou AAAA-MM-DDTHH:MM com a hora, no fuso deste Mac.")
        let partes = texto.split(whereSeparator: { $0 == "T" || $0 == " " }).map(String.init)
        guard (1...2).contains(partes.count) else { throw erro }
        let dia = partes[0].split(separator: "-")
        guard dia.count == 3, dia[0].count == 4, let ano = Int(dia[0]), let mes = Int(dia[1]), let diaDoMes = Int(dia[2]) else { throw erro }
        var componentes = DateComponents(year: ano, month: mes, day: diaDoMes)
        if partes.count == 2 {
            // Sem fuso nem segundos: o modelo às vezes manda `14:00:00` ou `14:00-03:00`.
            let hora = partes[1].prefix { $0.isNumber || $0 == ":" }.split(separator: ":")
            guard (2...3).contains(hora.count), let horas = Int(hora[0]), let minutos = Int(hora[1]), (0..<24).contains(horas), (0..<60).contains(minutos)
            else { throw erro }
            componentes.hour = horas
            componentes.minute = minutos
        }
        // O calendário aceitaria 31 de fevereiro e devolveria março.
        guard let data = calendario.date(from: componentes),
              calendario.dateComponents([.year, .month, .day], from: data) == DateComponents(year: ano, month: mes, day: diaDoMes)
        else { throw erro }
        return (data, partes.count == 1)
    }

    // MARK: Declarações

    private static let verAgenda: JSON = [
        "name": "ver_agenda",
        "description": """
            Lê a agenda do Calendário deste Mac, agora, num período, e numera cada evento (E1, E2…) para `mudar_evento` e \
            `apagar_evento`. Use antes de mudar ou apagar, e para conferir conflitos antes de criar.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "de": ["type": "string", "description": "O primeiro dia, como AAAA-MM-DD. Padrão: hoje."],
                "ate": [
                    "type": "string",
                    "description": .texto("O último dia, como AAAA-MM-DD, até \(AgendaDoAssistente.maximoDeDias) dias depois do `de`. Padrão: uma semana."),
                ],
            ],
        ],
        "annotations": ["readOnlyHint": true],
        "_meta": sempreVisivel,
    ]

    private static let campoInicio: JSON = [
        "type": "string",
        "description": "AAAA-MM-DDTHH:MM, no fuso deste Mac. Só o dia (AAAA-MM-DD) faz um evento de dia inteiro.",
    ]
    private static let campoFim: JSON = [
        "type": "string",
        "description": "Como o `inicio`. Sem ele, o evento dura 1 hora, ou um dia, se for de dia inteiro. No dia inteiro, é o último dia.",
    ]

    private static let criarEvento: JSON = [
        "name": "criar_evento",
        "description": """
            Cria um evento no Calendário deste Mac, sem convidados. Use quando a pessoa pedir. O app pode pedir a aprovação dela \
            antes, e a resposta diz o que aconteceu.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "titulo": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDoTitulo)), "description": "O nome do evento."],
                "inicio": campoInicio,
                "fim": campoFim,
                "dia_inteiro": ["type": "boolean", "description": "Verdadeiro para um evento de dia inteiro."],
                "local": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDoLocal))],
                "notas": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDasNotas))],
                "calendario": ["type": "string", "description": "O nome de um calendário que `ver_agenda` mostrou. Sem ele, o padrão do Mac."],
            ],
            "required": ["titulo", "inicio"],
        ],
        "_meta": sempreVisivel,
    ]

    private static let mudarEvento: JSON = [
        "name": "mudar_evento",
        "description": """
            Muda um evento que `ver_agenda` mostrou nesta conversa. Só os campos enviados mudam; texto vazio tira o local ou as \
            notas. Mudar só o `inicio` leva o evento inteiro, com a mesma duração. O app pode pedir a aprovação da pessoa antes, \
            e sempre pede quando há convidados, que podem receber aviso.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "codigo": ["type": "string", "description": "O código (E1…) que `ver_agenda` mostrou."],
                "titulo": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDoTitulo))],
                "inicio": campoInicio,
                "fim": campoFim,
                "dia_inteiro": ["type": "boolean"],
                "local": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDoLocal))],
                "notas": ["type": "string", "maxLength": .numero(Double(DadosDoEvento.maximoDasNotas))],
                "calendario": ["type": "string", "description": "Para mover o evento para outro calendário."],
                "daqui_em_diante": [
                    "type": "boolean",
                    "description": "Num evento que se repete, verdadeiro muda também as próximas vezes. Padrão: só esta.",
                ],
            ],
            "required": ["codigo"],
        ],
        "_meta": sempreVisivel,
    ]

    private static let apagarEvento: JSON = [
        "name": "apagar_evento",
        "description": """
            Apaga um evento que `ver_agenda` mostrou nesta conversa. Não tem volta pelo app. Use só quando a pessoa pedir. O app \
            pode pedir a aprovação dela antes, e sempre pede quando há convidados, que podem receber aviso.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "codigo": ["type": "string", "description": "O código (E1…) que `ver_agenda` mostrou."],
                "daqui_em_diante": [
                    "type": "boolean",
                    "description": "Num evento que se repete, verdadeiro apaga também as próximas vezes. Padrão: só esta.",
                ],
            ],
            "required": ["codigo"],
        ],
        "_meta": sempreVisivel,
    ]
}
