#if canImport(Network) && canImport(CryptoKit)
import Aplicacao
import CryptoKit
import Foundation

typealias Transporte = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

enum Rede {
    /// Sem cache nem cookies em disco: o que passa aqui são os seus e-mails.
    private static let sessao = URLSession(configuration: .ephemeral)

    @Sendable static func enviar(_ pedido: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (dados, resposta) = try await sessao.data(for: pedido)
            guard let http = resposta as? HTTPURLResponse else { throw FonteIndisponivel("resposta que não é HTTP") }
            return (dados, http)
        } catch let erro as URLError {
            if erro.code == .cancelled { throw CancellationError() }
            throw FonteIndisponivel("sem conexão com o Google: \(erro.localizedDescription)")
        }
    }
}

struct ErroDeLogin: Error, CustomStringConvertible {
    let description: String
    init(_ motivo: String) { description = motivo }
}

/// O JSON que se baixa do Google Cloud ao criar um cliente do tipo App para computador.
struct ClienteOAuth: Codable, Hashable, Sendable {
    let id: String
    let chave: String

    init(id: String, chave: String) {
        self.id = id
        self.chave = chave
    }

    init(json: Data) throws {
        guard let lido = try? JSONDecoder().decode(JSON.self, from: json) else { throw ErroDeLogin("Este arquivo não é o JSON do Google Cloud.") }
        guard lido["web"] == .nulo else {
            throw ErroDeLogin("Este cliente é do tipo Web. Crie um do tipo App para computador e baixe o JSON dele.")
        }
        // Só o id e a chave. Os endereços que vêm no arquivo são ignorados: quem define para onde vai a chave é o app.
        guard let id = lido["installed"]["client_id"].comoTexto, let chave = lido["installed"]["client_secret"].comoTexto, !chave.isEmpty else {
            throw ErroDeLogin("Faltam o ID ou a chave secreta neste arquivo. Crie outra chave no Google Cloud e baixe o JSON na hora.")
        }
        self.init(id: id, chave: chave)
    }
}

/// O que fica no Keychain de cada conta. O token só lê e-mail.
struct CredencialGoogle: Codable, Hashable, Sendable {
    let conta: String
    let cliente: ClienteOAuth
    let renovacao: String
}

/// Login pelo navegador, com a volta em `127.0.0.1` e PKCE.
struct LoginGoogle: Sendable {
    static let leituraDoGmail = "https://www.googleapis.com/auth/gmail.readonly"
    static let token = URL(string: "https://oauth2.googleapis.com/token")!
    static let revogacao = URL(string: "https://oauth2.googleapis.com/revoke")!
    private static let autorizacao = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!

    var transporte: Transporte = Rede.enviar
    let abrir: @Sendable (URL) async -> Void

    func entrar(_ cliente: ClienteOAuth) async throws -> CredencialGoogle {
        let estado = Self.sorteio()
        let verificador = Self.sorteio()
        let escuta = try await EscutaLocal(estado: estado)
        defer { escuta.fechar() }
        let volta = "http://127.0.0.1:\(escuta.porta)"

        await abrir(Self.autorizacao.appending(queryItems: [
            "client_id": cliente.id, "redirect_uri": volta, "response_type": "code",
            "scope": "openid email \(Self.leituraDoGmail)", "state": estado,
            "code_challenge": Self.base64URL(Data(SHA256.hash(data: Data(verificador.utf8)))), "code_challenge_method": "S256",
            "access_type": "offline", "prompt": "select_account consent",
        ].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }))

        let resposta = try await escuta.resposta()
        guard let codigo = resposta["code"] else {
            throw ErroDeLogin(resposta["error"] == "access_denied" ? "Você não deu a permissão." : "O Google recusou: \(resposta["error"] ?? "sem motivo")")
        }
        let (status, dados) = try await Self.formulario(Self.token, [
            "client_id": cliente.id, "client_secret": cliente.chave, "code": codigo, "code_verifier": verificador,
            "grant_type": "authorization_code", "redirect_uri": volta,
        ], transporte)
        guard status == 200, let renovacao = dados["refresh_token"].comoTexto else {
            throw ErroDeLogin("O Google não concluiu o login: \(Self.motivo(dados, status))")
        }
        // A pessoa pode desmarcar a leitura na tela de permissão e continuar.
        guard (dados["scope"].comoTexto ?? "").split(separator: " ").contains(Substring(Self.leituraDoGmail)) else {
            _ = try? await Self.formulario(Self.revogacao, ["token": renovacao], transporte)
            throw ErroDeLogin("Faltou permitir a leitura dos e-mails na tela do Google. Tente de novo e marque essa opção.")
        }
        guard let conta = Self.conta(dados["id_token"].comoTexto) else { throw ErroDeLogin("O Google não informou de quem é a conta.") }
        return CredencialGoogle(conta: conta, cliente: cliente, renovacao: renovacao)
    }

    /// Falso quando o Google não confirmou. Um token que ele não conhece mais já está revogado.
    static func revogar(_ credencial: CredencialGoogle, _ transporte: Transporte = Rede.enviar) async -> Bool {
        guard let (status, dados) = try? await formulario(revogacao, ["token": credencial.renovacao], transporte) else { return false }
        return status == 200 || dados["error"].comoTexto == "invalid_token"
    }

    static func formulario(_ url: URL, _ campos: [String: String], _ transporte: Transporte) async throws -> (Int, JSON) {
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.httpMethod = "POST"
        pedido.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // `URLComponents` deixa o "+" passar, e num formulário ele quer dizer espaço.
        let permitidos = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        pedido.httpBody = Data(campos.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: permitidos) ?? "")" }.joined(separator: "&").utf8)
        let (dados, resposta) = try await transporte(pedido)
        return (resposta.statusCode, (try? JSONDecoder().decode(JSON.self, from: dados)) ?? .nulo)
    }

    static func motivo(_ dados: JSON, _ status: Int) -> String {
        dados["error_description"].comoTexto ?? dados["error"].comoTexto ?? "código \(status)"
    }

    /// O e-mail de dentro do `id_token`. Ele chegou direto do Google por TLS, então a assinatura não precisa ser conferida.
    private static func conta(_ token: String?) -> String? {
        let partes = (token ?? "").split(separator: ".")
        guard partes.count == 3 else { return nil }
        var miolo = partes[1].replacing("-", with: "+").replacing("_", with: "/")
        miolo += String(repeating: "=", count: (4 - miolo.count % 4) % 4)
        guard let dados = Data(base64Encoded: String(miolo)), let campos = try? JSONDecoder().decode(JSON.self, from: dados) else { return nil }
        return campos["email"].comoTexto?.lowercased()
    }

    private static func sorteio() -> String { base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) }

    private static func base64URL(_ dados: Data) -> String {
        dados.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}

/// Troca o token de renovação por um de acesso, que vale uma hora e só existe na memória.
actor AcessoGoogle {
    private let credencial: CredencialGoogle
    private let transporte: Transporte
    private let agora: @Sendable () -> Date
    private var atual: (token: String, ate: Date)?

    init(_ credencial: CredencialGoogle, transporte: @escaping Transporte = Rede.enviar, agora: @escaping @Sendable () -> Date = { .now }) {
        self.credencial = credencial
        self.transporte = transporte
        self.agora = agora
    }

    func token() async throws -> String {
        if let atual, atual.ate > agora() { return atual.token }
        let (status, dados) = try await LoginGoogle.formulario(LoginGoogle.token, [
            "client_id": credencial.cliente.id, "client_secret": credencial.cliente.chave,
            "refresh_token": credencial.renovacao, "grant_type": "refresh_token",
        ], transporte)
        guard status == 200, let token = dados["access_token"].comoTexto else {
            let motivo = dados["error"].comoTexto
            // Acesso retirado na conta do Google, ou chave apagada no Google Cloud.
            if motivo == "invalid_grant" || motivo == "invalid_client" { throw FonteIndisponivel("o Google encerrou o acesso. Conecte a conta de novo") }
            throw FonteIndisponivel("o Google não renovou o acesso: \(LoginGoogle.motivo(dados, status))")
        }
        atual = (token, agora().addingTimeInterval((dados["expires_in"].comoNumero ?? 3600) - 60))
        return token
    }

    /// O servidor recusou este token antes da hora.
    func esquecer(_ token: String) { if atual?.token == token { atual = nil } }
}
#endif
