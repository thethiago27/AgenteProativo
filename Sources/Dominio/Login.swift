import Foundation

/// Um cadastro de login salvo pela pessoa em Ajustes › Logins. A senha nunca fica aqui.
public struct Login: Codable, Hashable, Identifiable, Sendable {
    public struct Recusa: Error, Hashable, CustomStringConvertible {
        public let description: String
        public init(_ motivo: String) { description = motivo }
    }

    public static let maximoDoNome = 60
    public static let maximoDoEmail = 200

    public let id: UUID
    /// Até 60 caracteres, único.
    public var nome: String
    /// Só o nome (host), em minúsculas, sem esquema, porta ou caminho (com ou sem `www.`).
    public var site: String
    /// E-mail ou usuário, até 200 caracteres.
    public var email: String

    public init(id: UUID = UUID(), nome: String, site: String, email: String) {
        self.id = id
        self.nome = nome
        self.site = site
        self.email = email
    }

    /// Aceita `exemplo.com`, `https://exemplo.com/entrar` e afins. Recusa http, IP, porta, usuário no endereço e Endereço local.
    public static func site(de texto: String) throws(Recusa) -> String {
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { throw Recusa("Falta o site.") }
        guard limpo.count <= EnderecoDaWeb.maximo else { throw Recusa("O site é comprido demais.") }

        let comEsquema: String
        if let faixa = limpo.range(of: "://") {
            let esquema = limpo[..<faixa.lowerBound].lowercased()
            if esquema == "http" { throw Recusa("Não aceito site em http. Use https.") }
            guard esquema == "https" else { throw Recusa("Só aceito sites em https.") }
            comEsquema = limpo
        } else {
            // Rejeita outros esquemas sem `://` como `javascript:…`, `mailto:…` ou `host:8080`.
            if limpo.contains(":") {
                // Pode ser porta (`exemplo.com:443`), IPv6 (`[::1]`), ou outro esquema.
                if limpo.hasPrefix("[") || limpo.filter({ $0 == ":" }).count > 1 {
                    throw Recusa("Não aceito endereço IP como site.")
                }
                let antes = String(limpo.prefix { $0 != ":" })
                let depois = String(limpo.dropFirst(antes.count + 1))
                if let primeira = depois.prefix(while: { $0 != "/" && $0 != "?" && $0 != "#" }) as Substring?,
                   !primeira.isEmpty, primeira.allSatisfy(\.isNumber) {
                    throw Recusa("Não aceito site com porta.")
                }
                throw Recusa("Só aceito sites em https.")
            }
            comEsquema = "https://" + limpo
        }

        // Confere explicitamente se há porta escrita na autoridade (inclusive `:443`).
        let depoisDoEsquema = String(comEsquema.dropFirst("https://".count))
        let autoridade = String(depoisDoEsquema.prefix { $0 != "/" && $0 != "?" && $0 != "#" })
        guard !autoridade.isEmpty else { throw Recusa("Não entendi o site.") }
        if autoridade.contains("@") { throw Recusa("O site não pode levar usuário ou senha.") }
        if autoridade.hasPrefix("[") || autoridade.contains("]") {
            throw Recusa("Não aceito endereço IP como site.")
        }
        if autoridade.contains(":") {
            throw Recusa("Não aceito site com porta.")
        }

        guard let partes = URLComponents(string: comEsquema), let hostBruto = partes.encodedHost, !hostBruto.isEmpty else {
            throw Recusa("Não entendi o site.")
        }
        guard partes.user == nil, partes.password == nil else { throw Recusa("O site não pode levar usuário ou senha.") }
        guard partes.port == nil else { throw Recusa("Não aceito site com porta.") }

        var nome = hostBruto.lowercased()
        while nome.hasSuffix(".") { nome.removeLast() }
        guard !nome.isEmpty, !nome.contains("%"), !nome.contains(".."), !nome.hasPrefix(".") else {
            throw Recusa("Não entendi o site.")
        }
        // Recusa qualquer IP (público ou privado), inclusive `127.1`, `0x7f000001` e `2130706433`.
        var enderecoV4 = in_addr()
        if inet_aton(nome, &enderecoV4) != 0 {
            throw Recusa("Não aceito endereço IP como site.")
        }
        var bytesV6 = [UInt8](repeating: 0, count: 16)
        if inet_pton(AF_INET6, nome, &bytesV6) == 1 {
            throw Recusa("Não aceito endereço IP como site.")
        }
        // Também recusa nomes só com dígitos no último rótulo (como IPs parciais) e nomes locais.
        do {
            _ = try EnderecoDaWeb("https://\(nome)")
        } catch {
            throw Recusa(error.description)
        }
        // Garante que sem `www.` ainda sobra um site válido (recusa `www.com`).
        let semWww = Site.normalizado(nome)
        guard semWww.contains(".") else { throw Recusa("Não entendi o site.") }
        return nome
    }

    /// Valida todos os campos antes de salvar. `senha` deve ser `true` quando há senha informada (ou mantida numa edição).
    public static func validar(
        id: UUID = UUID(), nome: String, site: String, email: String, senha: Bool, outros: [Login]
    ) throws(Recusa) -> Login {
        let nomeLimpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nomeLimpo.isEmpty else { throw Recusa("Falta o nome do login.") }
        guard nomeLimpo.count <= maximoDoNome else { throw Recusa("O nome do login pode ter no máximo \(maximoDoNome) caracteres.") }

        let siteLimpo = try Self.site(de: site)

        let emailLimpo = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !emailLimpo.isEmpty else { throw Recusa("Falta o e-mail ou usuário.") }
        guard emailLimpo.count <= maximoDoEmail else { throw Recusa("O e-mail ou usuário pode ter no máximo \(maximoDoEmail) caracteres.") }

        guard senha else { throw Recusa("Falta a senha.") }

        if outros.contains(where: { $0.id != id && $0.nome.caseInsensitiveCompare(nomeLimpo) == .orderedSame }) {
            throw Recusa("Já existe outro login com o nome “\(nomeLimpo)”.")
        }

        return Login(id: id, nome: nomeLimpo, site: siteLimpo, email: emailLimpo)
    }

    public func atende(_ host: String) -> Bool { Site.mesmo(site, host) }
}

/// Os metadados do `Login` guardados em `kSecAttrGeneric` no Keychain, sem a senha.
public struct MetadadosDoLogin: Codable, Hashable, Sendable {
    public static let versaoAtual = 1

    public let v: Int
    public let nome: String
    public let site: String
    public let email: String

    public init(v: Int = versaoAtual, nome: String, site: String, email: String) {
        self.v = v
        self.nome = nome
        self.site = site
        self.email = email
    }

    public static func codificar(_ login: Login) throws -> Data {
        let dados = MetadadosDoLogin(v: versaoAtual, nome: login.nome, site: login.site, email: login.email)
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.sortedKeys]
        return try codificador.encode(dados)
    }

    public static func decodificar(_ dados: Data, id: UUID) throws -> Login {
        let meta = try JSONDecoder().decode(MetadadosDoLogin.self, from: dados)
        return Login(id: id, nome: meta.nome, site: meta.site, email: meta.email)
    }
}
