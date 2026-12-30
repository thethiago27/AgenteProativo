import Aplicacao
import Dominio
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
    let anotador: (any Anotador)?

    init(
        chave: @escaping @Sendable () throws -> String,
        enviar: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse),
        anotador: (any Anotador)? = nil
    ) {
        self.chave = chave
        self.enviar = enviar
        self.anotador = anotador
    }

    func decidir(_ corpo: JSON, uso: String = "gemini") async throws -> JSON {
        let inicio = Date()
        let modelo = corpo["model"].comoTexto ?? ""
        let corpoDados = try JSONEncoder().encode(corpo)
        let corpoTexto: String? = (anotador?.querConteudo == true) ? String(decoding: corpoDados, as: UTF8.self) : nil

        var pedido = URLRequest(url: Self.endereco, timeoutInterval: 10)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.setValue(try chave(), forHTTPHeaderField: "x-goog-api-key")
        pedido.httpBody = corpoDados

        func registrar(status: Int?, motivo: String?, resposta: String?, falhou: Bool) {
            guard let anotador else { return }
            var campos: [String: String] = ["uso": uso, "modelo": modelo]
            if let status, status > 0 { campos["status"] = "\(status)" }
            if let motivo { campos["motivo"] = motivo }
            var conteudo: [String: String] = [:]
            if anotador.querConteudo {
                if let corpoTexto { conteudo["pedido"] = corpoTexto }
                if let resposta { conteudo["resposta"] = resposta }
            }
            let desc = if let motivo {
                "Gemini (\(uso)): \(motivo)"
            } else if let status {
                "Gemini (\(uso)): HTTP \(status)"
            } else {
                "Gemini (\(uso))"
            }
            var rastro = ContextoDaTrilha.atual()
            rastro.motor = "gemini"
            anotador.anotar(PassoDaTrilha(
                tipo: .chamada,
                rastro: rastro,
                descricao: desc,
                campos: campos,
                duracao: Date().timeIntervalSince(inicio),
                falhou: falhou,
                conteudo: conteudo
            ))
        }

        let (dados, resposta): (Data, URLResponse)
        do {
            (dados, resposta) = try await enviar(pedido)
        } catch let erro as URLError where erro.code == .cancelled {
            throw CancellationError()
        } catch let erro as URLError {
            let falha = ErroGemini(description: "sem conexão (\(erro.code.rawValue))")
            registrar(status: nil, motivo: falha.description, resposta: nil, falhou: true)
            throw falha
        }
        let json = (try? JSONDecoder().decode(JSON.self, from: dados)) ?? .nulo
        let status = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // O filtro de segurança responde 400 com o código em texto, como "safety".
            let falha: ErroGemini = if let codigo = json["error"]["code"].comoTexto {
                .bloqueio(codigo)
            } else {
                ErroGemini(description: "HTTP \(status): \((json["error"]["message"].comoTexto ?? "sem detalhe").prefix(200))")
            }
            registrar(status: status, motivo: falha.description, resposta: nil, falhou: true)
            throw falha
        }
        if let motivo = json["prompt_feedback"]["block_reason"].comoTexto {
            let falha = ErroGemini.bloqueio(motivo)
            registrar(status: status, motivo: falha.description, resposta: nil, falhou: true)
            throw falha
        }
        let respostaTexto: String? = (anotador?.querConteudo == true) ? String(decoding: dados, as: UTF8.self) : nil
        registrar(status: status, motivo: nil, resposta: respostaTexto, falhou: false)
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
