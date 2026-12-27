#if canImport(Network)
import Foundation
import Network

/// Recebe, só nesta máquina, a volta do navegador depois do login.
final class EscutaLocal: Sendable {
    let porta: UInt16
    private let escuta: NWListener
    private let respostas: AsyncStream<[String: String]>

    /// `estado` é o valor sorteado para este login. Pedido sem ele não é a volta do Google e é ignorado.
    init(estado: String) async throws {
        let parametros = NWParameters.tcp
        parametros.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let escuta = try NWListener(using: parametros)
        let (respostas, entrada) = AsyncStream.makeStream(of: [String: String].self)
        let fila = DispatchQueue(label: "agente-proativo.login")

        escuta.newConnectionHandler = { conexao in
            conexao.start(queue: fila)
            Self.ler(conexao, Data()) { campos in
                guard campos["state"] == estado, campos["code"] != nil || campos["error"] != nil else { return false }
                entrada.yield(campos)
                return true
            }
        }
        let (prontidao, sinal) = AsyncThrowingStream.makeStream(of: UInt16.self)
        escuta.stateUpdateHandler = { situacao in
            switch situacao {
            case .ready:
                sinal.yield(escuta.port?.rawValue ?? 0)
                sinal.finish()
            case .failed(let erro):
                sinal.finish(throwing: erro)
                entrada.finish()
            case .cancelled:
                sinal.finish(throwing: CancellationError())
                entrada.finish()
            default: break
            }
        }
        escuta.start(queue: fila)
        var porta: UInt16 = 0
        for try await pronta in prontidao { porta = pronta }
        guard porta != 0 else {
            escuta.cancel()
            throw CancellationError()
        }
        self.porta = porta
        self.escuta = escuta
        self.respostas = respostas
    }

    /// Espera a volta do navegador. Cancelar a tarefa encerra a espera.
    func resposta() async throws -> [String: String] {
        for await campos in respostas { return campos }
        throw CancellationError()
    }

    func fechar() { escuta.cancel() }

    private static func ler(_ conexao: NWConnection, _ lido: Data, aceitar: @escaping @Sendable ([String: String]) -> Bool) {
        conexao.receive(minimumIncompleteLength: 1, maximumLength: 8192) { dados, _, fim, erro in
            let tudo = lido + (dados ?? Data())
            guard let linha = tudo.range(of: Data("\r\n".utf8)) else {
                guard !fim, erro == nil, tudo.count < 16384 else { return conexao.cancel() }
                return ler(conexao, tudo, aceitar: aceitar)
            }
            let partes = String(decoding: tudo[..<linha.lowerBound], as: UTF8.self).split(separator: " ")
            let itens = partes.count > 1 && partes[0] == "GET" ? URLComponents(string: "http://127.0.0.1\(partes[1])")?.queryItems ?? [] : []
            let aceito = aceitar(Dictionary(itens.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { primeiro, _ in primeiro }))
            let pagina = aceito
                ? "<!doctype html><meta charset=utf-8><title>Agente Proativo</title><p style='font:16px system-ui;margin:3em'>Pronto. Pode fechar esta aba e voltar ao app."
                : ""
            let cabecalho = """
                HTTP/1.1 \(aceito ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\n\
                Content-Length: \(pagina.utf8.count)\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n
                """
            conexao.send(content: Data((cabecalho + pagina).utf8), completion: .contentProcessed { _ in conexao.cancel() })
        }
    }
}
#endif
