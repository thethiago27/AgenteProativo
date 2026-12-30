#if canImport(Network) && canImport(CryptoKit)
import Aplicacao
import Dominio
import Foundation

enum ErroDoGmail: Error, CustomStringConvertible {
    /// Pedidos demais. Passa sozinho.
    case limite(String)
    case naoExiste
    case recusou(String)

    var description: String {
        switch self {
        case .limite(let motivo): "o Gmail pediu para esperar: \(motivo)"
        case .naoExiste: "a conversa não existe mais"
        case .recusou(let motivo): "o Gmail recusou: \(motivo)"
        }
    }
}

struct ConversaListada: Hashable, Sendable {
    let id: String
    /// Quantas mensagens e qual a última. Nulo quando só os identificadores foram pedidos.
    let assinatura: String?
}

struct Mensagem: Hashable, Sendable {
    var id = ""
    var assunto = ""
    var corpo = ""
    var de = ""
    var para: [String] = []
    var data = Date.distantPast
    var marcadores: Set<String> = []
}

/// O servidor MCP oficial do Gmail, só com as duas ferramentas de leitura.
///
/// O endereço `v1self` é o que não tem envio. E o token só lê, então o próprio Google recusaria o resto.
actor ClienteMCPGmail {
    static let endereco = URL(string: "https://gmailmcp.googleapis.com/mcp/v1self")!
    private static let protocolo = "2025-06-18"

    private enum Ferramenta: String { case buscar = "search_threads", abrir = "get_thread" }

    private let acesso: AcessoGoogle
    private let transporte: Transporte
    private let conta: String
    private let anotador: (any Anotador)?
    private var iniciado = false
    private var sessao: String?
    private var ultimoId = 0

    init(acesso: AcessoGoogle, transporte: @escaping Transporte = Rede.enviar, conta: String = "", anotador: (any Anotador)? = nil) {
        self.acesso = acesso
        self.transporte = transporte
        self.conta = conta
        self.anotador = anotador
    }

    /// O resumo faz o Gmail abrir cada conversa, e o limite por minuto acaba logo. Para a caixa inteira, só os identificadores.
    func buscar(_ consulta: String, pagina: String?, comResumo: Bool) async throws -> (conversas: [ConversaListada], proxima: String?) {
        var argumentos: [String: JSON] = [
            "query": .texto(consulta), "pageSize": 50, "view": comResumo ? "THREAD_VIEW_SUMMARY" : "THREAD_VIEW_IDS_ONLY",
        ]
        if let pagina { argumentos["pageToken"] = .texto(pagina) }
        let dados = try await usar(.buscar, .objeto(argumentos))
        let conversas = dados["threads"].comoLista.compactMap { conversa -> ConversaListada? in
            guard let id = conversa["id"].comoTexto else { return nil }
            let ultima = conversa["messages"].comoLista.last?["id"].comoTexto
            return ConversaListada(id: id, assinatura: ultima.map { "\(Int(conversa["messageCount"].comoNumero ?? 1))|\($0)" })
        }
        let proxima = dados["nextPageToken"].comoTexto
        return (conversas, proxima?.isEmpty == true ? nil : proxima)
    }

    func conversa(_ id: String) async throws -> [Mensagem] {
        try await usar(.abrir, ["threadId": .texto(id), "messageFormat": "PLAIN_TEXT"])["messages"].comoLista.map { mensagem in
            var nomes: [String: String] = [:]
            for par in mensagem["addressDisplayNames"].comoLista {
                if let endereco = par["emailAddress"].comoTexto, let nome = par["displayName"].comoTexto, !nome.isEmpty { nomes[endereco] = nome }
            }
            func pessoa(_ endereco: String) -> String { nomes[endereco].map { "\($0) <\(endereco)>" } ?? endereco }
            return Mensagem(
                id: mensagem["id"].comoTexto ?? "", assunto: mensagem["subject"].comoTexto ?? "",
                corpo: mensagem["plaintextBody"].comoTexto ?? mensagem["snippet"].comoTexto ?? "",
                de: pessoa(mensagem["sender"].comoTexto ?? ""),
                para: (mensagem["toRecipients"].comoLista + mensagem["ccRecipients"].comoLista).compactMap(\.comoTexto).map(pessoa),
                data: Self.data(mensagem), marcadores: Set(mensagem["labelIds"].comoLista.compactMap(\.comoTexto))
            )
        }
    }

    // MARK: Protocolo

    private func usar(_ ferramenta: Ferramenta, _ argumentos: JSON) async throws -> JSON {
        if !iniciado {
            _ = try await pedir("initialize", [
                "protocolVersion": .texto(Self.protocolo), "capabilities": [:],
                "clientInfo": ["name": "agente-proativo", "version": "0.1.0"],
            ])
            _ = try await enviar(["jsonrpc": "2.0", "method": "notifications/initialized"])
            iniciado = true
        }
        let resultado = try await pedir("tools/call", ["name": .texto(ferramenta.rawValue), "arguments": argumentos])
        let textos = resultado["content"].comoLista.compactMap { $0["text"].comoTexto }
        if resultado["isError"] == .logico(true) { throw Self.classificar(textos.joined(separator: " ")) }
        if case .objeto = resultado["structuredContent"] { return resultado["structuredContent"] }
        guard let texto = textos.first, let dados = try? JSONDecoder().decode(JSON.self, from: Data(texto.utf8)), case .objeto = dados else {
            throw ErroDoGmail.recusou("resposta em formato desconhecido")
        }
        return dados
    }

    private func pedir(_ metodo: String, _ parametros: JSON) async throws -> JSON {
        ultimoId += 1
        let id = ultimoId
        let inicio = Date()
        let operacao = metodo == "tools/call" ? (parametros["name"].comoTexto ?? metodo) : metodo
        do {
            let (resposta, status) = try await enviarComStatus(["jsonrpc": "2.0", "id": .numero(Double(id)), "method": .texto(metodo), "params": parametros], id: id)
            if case .objeto = resposta["error"] {
                let erro = Self.classificar(resposta["error"]["message"].comoTexto ?? "sem motivo")
                registrarNaTrilha(operacao: operacao, quantidade: nil, status: status, inicio: inicio, falhou: true, erro: erro)
                throw erro
            }
            guard case .objeto = resposta["result"] else {
                let erro = FonteIndisponivel("o Gmail devolveu uma resposta vazia")
                registrarNaTrilha(operacao: operacao, quantidade: nil, status: status, inicio: inicio, falhou: true, erro: erro)
                throw erro
            }
            let resultado = resposta["result"]
            let falhouTool = resultado["isError"] == .logico(true)
            let quantidade = falhouTool ? nil : Self.contarItens(em: resultado)
            registrarNaTrilha(operacao: operacao, quantidade: quantidade, status: status, inicio: inicio, falhou: falhouTool, erro: nil)
            return resultado
        } catch {
            if !(error is CancellationError) && !(error is ErroDoGmail) && !(error is FonteIndisponivel) {
                registrarNaTrilha(operacao: operacao, quantidade: nil, status: nil, inicio: inicio, falhou: true, erro: error)
            }
            throw error
        }
    }

    private func registrarNaTrilha(
        operacao: String, quantidade: Int?, status: Int?, inicio: Date, falhou: Bool, erro: (any Error)?
    ) {
        guard let anotador else { return }
        var campos: [String: String] = ["metodo": operacao]
        if !conta.isEmpty { campos["conta"] = conta }
        if let quantidade { campos["quantidade"] = "\(quantidade)" }
        if let status { campos["status"] = "\(status)" }
        if let erro { campos["erro"] = "\(erro)" }
        let resumo = if let quantidade {
            "\(quantidade) item(ns)"
        } else if let status {
            "HTTP \(status)"
        } else {
            falhou ? "falhou" : "ok"
        }
        anotador.anotar(PassoDaTrilha(
            tipo: .gmail,
            rastro: ContextoDaTrilha.atual(),
            descricao: "Gmail \(operacao): \(resumo)",
            campos: campos,
            duracao: Date().timeIntervalSince(inicio),
            falhou: falhou
        ))
    }

    private static func contarItens(em resultado: JSON) -> Int? {
        let dados: JSON? = if case .objeto = resultado["structuredContent"] {
            resultado["structuredContent"]
        } else if let texto = resultado["content"].comoLista.compactMap({ $0["text"].comoTexto }).first,
                  let decodificado = try? JSONDecoder().decode(JSON.self, from: Data(texto.utf8)),
                  case .objeto = decodificado {
            decodificado
        } else {
            nil
        }
        guard let dados else { return nil }
        if case .lista(let conversas) = dados["threads"] { return conversas.count }
        if case .lista(let mensagens) = dados["messages"] { return mensagens.count }
        return nil
    }

    private func enviar(_ corpo: JSON, id: Int? = nil, deNovo: Bool = false) async throws -> JSON {
        try await enviarComStatus(corpo, id: id, deNovo: deNovo).0
    }

    private func enviarComStatus(_ corpo: JSON, id: Int? = nil, deNovo: Bool = false) async throws -> (JSON, Int) {
        let token = try await acesso.token()
        var pedido = URLRequest(url: Self.endereco, timeoutInterval: 60)
        pedido.httpMethod = "POST"
        pedido.httpBody = try JSONEncoder().encode(corpo)
        pedido.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if iniciado { pedido.setValue(Self.protocolo, forHTTPHeaderField: "MCP-Protocol-Version") }
        if let sessao { pedido.setValue(sessao, forHTTPHeaderField: "Mcp-Session-Id") }

        let (dados, resposta) = try await transporte(pedido)
        if let nova = resposta.value(forHTTPHeaderField: "Mcp-Session-Id") { sessao = nova }
        switch resposta.statusCode {
        case 200..<300:
            return (Self.ler(dados, tipo: resposta.value(forHTTPHeaderField: "Content-Type") ?? "", id: id), resposta.statusCode)
        case 401 where !deNovo:
            await acesso.esquecer(token)
            return try await enviarComStatus(corpo, id: id, deNovo: true)
        case 401:
            let erro = FonteIndisponivel("o Google não aceitou o acesso. Conecte a conta de novo")
            registrarNaTrilha(operacao: corpo["method"].comoTexto ?? "pedido", quantidade: nil, status: 401, inicio: Date(), falhou: true, erro: erro)
            throw erro
        case 429:
            let erro = ErroDoGmail.limite("muitos pedidos")
            registrarNaTrilha(operacao: corpo["method"].comoTexto ?? "pedido", quantidade: nil, status: 429, inicio: Date(), falhou: true, erro: erro)
            throw erro
        default:
            let erroTexto = Self.ler(dados, tipo: "", id: nil)["error"]["message"].comoTexto
            let erro: any Error = if let erroTexto, case .limite = Self.classificar(erroTexto) {
                ErroDoGmail.limite(erroTexto)
            } else {
                FonteIndisponivel("o Gmail respondeu \(resposta.statusCode)\(erroTexto.map { ": \($0.prefix(200))" } ?? "")")
            }
            registrarNaTrilha(operacao: corpo["method"].comoTexto ?? "pedido", quantidade: nil, status: resposta.statusCode, inicio: Date(), falhou: true, erro: erro)
            throw erro
        }
    }

    /// A resposta vem como JSON ou como um evento SSE com o mesmo JSON dentro.
    private static func ler(_ dados: Data, tipo: String, id: Int?) -> JSON {
        guard tipo.contains("text/event-stream") else { return (try? JSONDecoder().decode(JSON.self, from: dados)) ?? .nulo }
        for evento in String(decoding: dados, as: UTF8.self).replacing("\r\n", with: "\n").components(separatedBy: "\n\n") {
            let miolo = evento.split(separator: "\n").filter { $0.hasPrefix("data:") }.map { $0.dropFirst(5) }.joined(separator: "\n")
            if let json = try? JSONDecoder().decode(JSON.self, from: Data(miolo.utf8)), json["id"].comoNumero == id.map(Double.init) { return json }
        }
        return .nulo
    }

    private static func classificar(_ motivo: String) -> ErroDoGmail {
        let minusculo = motivo.lowercased()
        if ["quota", "rate limit", "ratelimit", "resource_exhausted", "resource exhausted", "too many"].contains(where: minusculo.contains) {
            return .limite(String(motivo.prefix(200)))
        }
        if minusculo.contains("not found") || minusculo.contains("not_found") { return .naoExiste }
        return .recusou(String(motivo.prefix(200)))
    }

    private static func data(_ mensagem: JSON) -> Date {
        let milissegundos = mensagem["internalDate"].comoTexto.flatMap(Double.init) ?? mensagem["internalDate"].comoNumero
        if let milissegundos { return Date(timeIntervalSince1970: milissegundos / 1000) }
        return mensagem["date"].comoTexto.flatMap { try? Date($0, strategy: .iso8601) } ?? .distantPast
    }
}
#endif
