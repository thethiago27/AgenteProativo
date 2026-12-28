import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct ErroGemini: Error, Hashable, CustomStringConvertible {
    public let description: String

    static func bloqueio(_ codigo: String) -> ErroGemini { ErroGemini(description: "bloqueado (\(codigo))") }
    /// O filtro de segurança não aceitou o texto enviado.
    var bloqueado: Bool { description.hasPrefix("bloqueado (") }
}

/// Um pedido à Decisions API. A chave vai no cabeçalho, nunca no endereço, que costuma parar em registros. Toda falha
/// vira um `ErroGemini` com motivo, menos o cancelamento.
struct ClienteGemini: Sendable {
    static let endereco = URL(string: "https://generativelanguage.googleapis.com/v1beta/decisions")!

    let chave: @Sendable () throws -> String
    let enviar: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    func decidir(_ corpo: JSON) async throws -> JSON {
        var pedido = URLRequest(url: Self.endereco, timeoutInterval: 10)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue(try chave(), forHTTPHeaderField: "x-goog-api-key")
        pedido.httpBody = try JSONEncoder().encode(corpo)

        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await enviar(pedido)
        } catch let erro as URLError where erro.code == .cancelled {
            throw CancellationError()
        } catch let erro as URLError {
            throw ErroGemini(description: "sem conexão (\(erro.code.rawValue))")
        }
        let json = (try? JSONDecoder().decode(JSON.self, from: dados)) ?? .nulo
        let status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // O filtro de segurança responde 400 com o código em texto, como "safety".
            if let codigo = json["error"]["code"].comoTexto { throw ErroGemini.bloqueio(codigo) }
            throw ErroGemini(description: "HTTP \(status): \((json["error"]["message"].comoTexto ?? "sem detalhe").prefix(200))")
        }
        if let motivo = json["prompt_feedback"]["block_reason"].comoTexto { throw ErroGemini.bloqueio(motivo) }
        return json
    }
}

/// A chave que se cola na aba Conexões.
public enum ChaveDoGemini {
    public static let criar = URL(string: "https://aistudio.google.com/apikey")!

    /// Pede a lista de modelos, que não custa nada. Não diz se o projeto tem cobrança ativa.
    public static func conferir(
        _ chave: String, enviar: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) async throws {
        var pedido = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1")!, timeoutInterval: 15)
        pedido.httpMethod = "GET"
        pedido.setValue(chave, forHTTPHeaderField: "x-goog-api-key")
        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await enviar(pedido)
        } catch let erro as URLError where erro.code != .cancelled {
            throw ErroGemini(description: "sem conexão com o Gemini: \(erro.localizedDescription)")
        }
        let status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard !(200..<300).contains(status) else { return }
        let motivo = (try? JSONDecoder().decode(JSON.self, from: dados))?["error"]["message"].comoTexto ?? "sem detalhe"
        let recusa = [400, 401, 403].contains(status) ? "o Gemini não aceitou esta chave" : "o Gemini respondeu \(status)"
        throw ErroGemini(description: "\(recusa): \(motivo.prefix(200))")
    }
}
