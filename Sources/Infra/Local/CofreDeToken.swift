import Foundation
#if canImport(Security)
import Security
#endif

public struct TokenAusente: Error, CustomStringConvertible {
    public let description: String
}

public enum CofreDeToken {
    /// O que se cola na aba Conexões.
    public enum Chave: String, Sendable { case github, gemini }

    @Sendable public static func github() throws -> String {
        try ler("github", variavel: "AGENTE_GITHUB_TOKEN", falta: "Falta o token do GitHub. Cole em Ajustes › Conexões.")
    }

    @Sendable public static func gemini() throws -> String {
        try ler("gemini", variavel: "AGENTE_GEMINI_CHAVE", falta: "chave do Gemini não encontrada")
    }

    /// Quem copia de uma página ou de um arquivo leva junto espaços, quebras de linha e aspas. Nenhuma chave tem isso.
    public static func limpar(_ colado: String) -> String { colado.filter { !$0.isWhitespace && !"\"'".contains($0) } }

    /// Quem usa outra pasta de dados está testando e não pode mexer nas chaves nem nas contas de verdade.
    private static let servico = ProcessInfo.processInfo.environment["AGENTE_PASTA"] == nil ? "AgenteProativo" : "AgenteProativo.teste"

    private static func ler(_ conta: String, variavel: String, falta: String) throws -> String {
        #if canImport(Security)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: conta,
            kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(consulta as CFDictionary, &item) == errSecSuccess, let dados = item as? Data else {
            throw TokenAusente(description: falta)
        }
        let token = String(decoding: dados, as: UTF8.self)
        #else
        let token = ProcessInfo.processInfo.environment[variavel] ?? ""
        #endif
        guard !token.isEmpty else { throw TokenAusente(description: falta) }
        return token
    }
}

#if canImport(Security)
struct ErroDoCofre: Error, CustomStringConvertible {
    let codigo: OSStatus
    var description: String { "Keychain: \(SecCopyErrorMessageString(codigo, nil) as String? ?? "erro \(codigo)")" }
}

extension CofreDeToken {
    private static func item(_ chave: Chave) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: chave.rawValue]
    }

    /// Não lê o segredo, então o macOS não pergunta nada.
    public static func tem(_ chave: Chave) -> Bool { SecItemCopyMatching(item(chave) as CFDictionary, nil) == errSecSuccess }

    /// Apaga a entrada antiga em vez de mudá-la: a que os scripts criavam é do Terminal, e o macOS perguntaria a cada leitura.
    public static func guardar(_ segredo: String, como chave: Chave) async throws {
        try await apagar(chave)
        let nome = chave == .github ? "Agente Proativo: GitHub" : "Agente Proativo: Gemini"
        let nova: [CFString: Any] = [kSecValueData: Data(segredo.utf8), kSecAttrLabel: nome]
        let codigo = SecItemAdd(item(chave).merging(nova) { $1 } as CFDictionary, nil)
        guard codigo == errSecSuccess else { throw ErroDoCofre(codigo: codigo) }
    }

    public static func apagar(_ chave: Chave) async throws { try await apagar(conta: chave.rawValue) }

    private static func apagar(conta: String) async throws {
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: conta]
        let codigo = SecItemDelete(item as CFDictionary)
        // O macOS só deixa o app apagar o que esta mesma compilação criou. O que veio dos scripts antigos ou, sem certificado,
        // de uma versão anterior do app, só o `security` apaga.
        if codigo == errSecInvalidOwnerEdit {
            _ = try await Comando.rodar("/usr/bin/security", ["delete-generic-password", "-s", servico, "-a", conta], ambiente: [:])
            return
        }
        guard codigo == errSecSuccess || codigo == errSecItemNotFound else { throw ErroDoCofre(codigo: codigo) }
    }
}
#endif

#if canImport(Network) && canImport(CryptoKit) && canImport(Security)
/// Uma entrada por conta do Google, com o cliente e o token de renovação.
extension CofreDeToken {
    private static let prefixo = "gmail:"

    private static func item(_ conta: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecAttrAccount: prefixo + conta]
    }

    static func contasGoogle() -> [String] {
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: servico, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll,
        ]
        var itens: CFTypeRef?
        guard SecItemCopyMatching(consulta as CFDictionary, &itens) == errSecSuccess else { return [] }
        return (itens as? [[CFString: Any]] ?? []).compactMap { $0[kSecAttrAccount] as? String }
            .filter { $0.hasPrefix(prefixo) }.map { String($0.dropFirst(prefixo.count)) }.sorted()
    }

    static func google(_ conta: String) throws -> CredencialGoogle {
        var dados: CFTypeRef?
        let codigo = SecItemCopyMatching(item(conta).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &dados)
        guard codigo == errSecSuccess, let dados = dados as? Data else { throw ErroDoCofre(codigo: codigo) }
        return try JSONDecoder().decode(CredencialGoogle.self, from: dados)
    }

    static func guardar(_ credencial: CredencialGoogle) throws {
        let novos: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(credencial), kSecAttrLabel: "Agente Proativo: Gmail"]
        var codigo = SecItemUpdate(item(credencial.conta) as CFDictionary, novos as CFDictionary)
        if codigo == errSecItemNotFound { codigo = SecItemAdd(item(credencial.conta).merging(novos) { $1 } as CFDictionary, nil) }
        guard codigo == errSecSuccess else { throw ErroDoCofre(codigo: codigo) }
    }

    static func apagarGoogle(_ conta: String) async throws { try await apagar(conta: prefixo + conta) }
}
#endif
