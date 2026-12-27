import Aplicacao
import Dominio
import Foundation

/// Um pedido seu e a resposta com que ele terminou. Raciocínio e saída de ferramenta ficam de fora.
struct Turno: Equatable {
    var pedido: String
    var resposta: String
    var data: Date
}

/// Monta os turnos de uma sessão a partir dos eventos, na ordem em que aconteceram.
struct Montador {
    private(set) var turnos: [Turno] = []
    private var pedido: String?
    private var data = Date.distantPast
    private var resposta: [String] = []
    /// A última coisa dita antes de uma ferramenta, para o turno que não teve fecho.
    private var narracao = ""

    mutating func pediu(_ texto: String, em quando: Date) {
        // Dois pedidos seguidos, sem resposta no meio, são um só.
        if let atual = pedido, resposta.isEmpty, narracao.isEmpty {
            pedido = atual + "\n" + texto
            return
        }
        fechar()
        pedido = texto
        data = quando
    }

    mutating func respondeu(_ texto: String) {
        if pedido != nil, !texto.isEmpty { resposta.append(texto) }
    }

    /// O que foi dito antes de usar uma ferramenta é o caminho, não a resposta.
    mutating func usouFerramenta() {
        guard !resposta.isEmpty else { return }
        narracao = resposta.joined(separator: "\n\n")
        resposta = []
    }

    /// O turno em andamento não entra.
    mutating func descartar() { (pedido, resposta, narracao) = (nil, [], "") }

    /// Quando o programa informa qual foi a resposta final.
    mutating func terminou(com final: String) {
        if pedido != nil, !final.isEmpty { resposta = [final] }
    }

    mutating func fechar() {
        defer { descartar() }
        guard let pedido else { return }
        let final = resposta.isEmpty ? narracao : resposta.joined(separator: "\n\n")
        if !final.isEmpty { turnos.append(Turno(pedido: pedido, resposta: final, data: data)) }
    }
}

struct Sessao {
    var pasta: String?
    var turnos: [Turno] = []
}

/// Uma fonte com um arquivo por conversa. Cada uma só precisa saber listar e ler o seu formato.
protocol FonteDeSessoes: FonteDeConhecimento {
    /// Aparece como etiqueta: `claude`, `codex`, `kiro`.
    var ferramenta: String { get }
    var projetos: ProjetosLocais { get }
    /// Já sem as pastas excluídas.
    func arquivos() -> [URL]
    func ler(_ arquivo: URL) throws -> Sessao
    /// A pasta em que a conversa aconteceu, sem ler a conversa toda.
    func pasta(de arquivo: URL) -> String?
    /// As pastas em que houve trabalho.
    func pastasDeTrabalho() -> [String]
}

/// Aumente quando um leitor mudar, para as sessões que ainda existem serem relidas.
private let versaoDosLeitores = 2

extension FonteDeSessoes {
    public func origens() async throws -> [Origem] {
        arquivos().compactMap { arquivo in
            guard let atributos = try? FileManager.default.attributesOfItem(atPath: arquivo.path) else { return nil }
            let quando = (atributos[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return Origem(id: arquivo.path, assinatura: "\(versaoDosLeitores)-\(quando)-\(atributos[.size] ?? 0)")
        }
    }

    func pastasDeTrabalho() -> [String] { arquivos().compactMap(pasta(de:)) }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        let sessao = try ler(URL(fileURLWithPath: origem.id))
        guard !sessao.turnos.isEmpty else { return [] }
        let pasta = sessao.pasta
        if let pasta, projetos.ignorada(pasta) { return [] }
        var escopo = Escopo.global
        if let pasta { escopo = await projetos.escopo(de: URL(fileURLWithPath: pasta)) }
        let projeto = pasta.map { ($0 as NSString).lastPathComponent }
        return Conversas.documentos(sessao.turnos, escopo: escopo, pasta: pasta, etiquetas: [projeto, ferramenta].compactMap { $0 })
    }

    /// Só o que perdeu o arquivo é guardado. Se o arquivo está lá e saiu da lista, foi excluído.
    public func guarda(_ origemSumida: String) -> Bool { !FileManager.default.fileExists(atPath: origemSumida) }
}

enum Conversas {
    private static let maximoDoPedido = 1_500
    private static let maximoDaResposta = 2_500
    /// Abaixo disto é "feito", "ok", "vou olhar": não ensina nada.
    private static let minimoDaResposta = 200
    /// Um "sim, pode" não serve de título. Vale o último pedido que dizia alguma coisa.
    private static let minimoDoAssunto = 25

    static func documentos(_ turnos: [Turno], escopo: String, pasta: String?, etiquetas: [String]) -> [Documento] {
        var assunto = ""
        return turnos.compactMap { turno in
            let linha = String(turno.pedido.split(whereSeparator: \.isNewline).first?.prefix(90) ?? "")
            if turno.pedido.count >= minimoDoAssunto { assunto = linha }
            guard turno.resposta.count >= minimoDaResposta else { return nil }
            // Sem nenhum pedido que diga o assunto, o começo da resposta diz mais que um "ok".
            let primeiraDaResposta = String(turno.resposta.split(whereSeparator: \.isNewline).first?.prefix(90) ?? "")
            return Documento(
                tipo: .conversa, titulo: assunto.isEmpty ? primeiraDaResposta : assunto,
                texto: "Pedido: \(cortar(turno.pedido, maximoDoPedido))\n\nResposta: \(cortar(turno.resposta, maximoDaResposta))",
                escopo: escopo, etiquetas: etiquetas, data: turno.data, pasta: pasta
            )
        }
    }

    /// Fica com o começo e o fim: a conclusão costuma estar num dos dois.
    static func cortar(_ texto: String, _ maximo: Int) -> String {
        guard texto.count > maximo else { return texto }
        return "\(texto.prefix(maximo * 7 / 10)) […] \(texto.suffix(maximo * 3 / 10))"
    }

    /// Marcas do que o programa escreveu no seu lugar.
    private static let marcasDeMaquina = [
        "<local-command", "<bash-", "<task-notification", "<user_shell_command", "<environment_context", "<turn_aborted",
        "<skill>", "<send_user_message_question_reply", "<recommended_plugins", "<subagent_notification",
        "<system_instruction", "<goal_context", "<codex_internal_context", "<agent-message", "<Error>",
        "[Request interrupted", "This session is being continued", "Another Claude session", "Base directory for this skill",
        "Caveat:", "# AGENTS.md", "[AGENT SYSTEM PROMPT]", "[RUNTIME]", "[SESSION CONTEXT", "[SESSION RESUMED",
    ]

    /// O que você escreveu de fato, ou nulo se a mensagem é do programa.
    static func pedido(_ texto: String) -> String? {
        var limpo = texto
            .replacingOccurrences(of: "(?s)<system-reminder.*?</system-reminder[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "</?pasted_content[^>]*>", with: "", options: .regularExpression)
            // O Codex escreve uma skill como link: `[$nome](/caminho/SKILL.md)`.
            .replacingOccurrences(of: #"\[\$([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // De um comando `/algo` só interessa o que você escreveu depois dele.
        if limpo.hasPrefix("<command-") {
            guard let inicio = limpo.range(of: "<command-args>"), let fim = limpo.range(of: "</command-args>"),
                  inicio.upperBound <= fim.lowerBound
            else { return nil }
            limpo = String(limpo[inicio.upperBound..<fim.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !limpo.isEmpty, !marcasDeMaquina.contains(where: limpo.hasPrefix) else { return nil }
        return limpo
    }
}

/// Leitura de JSONL sem esquema: os formatos mudam a cada versão dos programas.
enum Linhas {
    /// Só decodifica as linhas que contêm uma das marcas: saídas de ferramenta são enormes e não interessam.
    static func ler(_ arquivo: URL, contendo marcas: [String], _ corpo: ([String: Any]) -> Void) throws {
        let dados = try Data(contentsOf: arquivo, options: .mappedIfSafe)
        let procuradas = marcas.map { Data($0.utf8) }
        for linha in dados.split(separator: UInt8(ascii: "\n")) {
            guard procuradas.isEmpty || procuradas.contains(where: { linha.range(of: $0) != nil }),
                  let objeto = try? JSONSerialization.jsonObject(with: linha) as? [String: Any]
            else { continue }
            corpo(objeto)
        }
    }

    /// O texto dos blocos `[{type, text}]`, ou o próprio texto.
    static func texto(_ conteudo: Any?, tipos: Set<String> = ["text", "input_text", "output_text"]) -> String {
        if let texto = conteudo as? String { return texto }
        return (conteudo as? [[String: Any]] ?? [])
            .filter { tipos.contains($0["type"] as? String ?? "") }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n")
    }

    static func data(_ valor: Any?) -> Date {
        if let milissegundos = valor as? Double { return Date(timeIntervalSince1970: milissegundos / 1000) }
        guard let texto = valor as? String else { return .distantPast }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(texto))
            ?? (try? Date.ISO8601FormatStyle().parse(texto)) ?? .distantPast
    }
}
