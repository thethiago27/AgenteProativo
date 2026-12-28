import Foundation
#if canImport(Security)
import Security
#endif

public struct TokenAusente: Error, CustomStringConvertible {
    public let description: String
}

public enum CofreDeToken {
    /// Gravado no Keychain por `scripts/instalar.sh`.
    @Sendable public static func github() throws -> String {
        try ler("github", variavel: "AGENTE_GITHUB_TOKEN", falta: "Token do GitHub não encontrado. Rode scripts/instalar.sh.")
    }

    /// Gravada no Keychain por `scripts/instalar-subagentes.sh` ou `scripts/instalar-assistente.sh`.
    @Sendable public static func gemini() throws -> String {
        try ler("gemini", variavel: "AGENTE_GEMINI_CHAVE", falta: "chave do Gemini não encontrada")
    }

    private static func ler(_ conta: String, variavel: String, falta: String) throws -> String {
        #if canImport(Security)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "AgenteProativo", kSecAttrAccount: conta,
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

#if canImport(Network) && canImport(CryptoKit) && canImport(Security)
struct ErroDoCofre: Error, CustomStringConvertible {
    let codigo: OSStatus
    var description: String { "Keychain: \(SecCopyErrorMessageString(codigo, nil) as String? ?? "erro \(codigo)")" }
}

/// Uma entrada por conta do Google, com o cliente e o token de renovação.
extension CofreDeToken {
    /// Quem usa outra pasta de dados está testando e não pode mexer nas contas de verdade.
    private static let servico = ProcessInfo.processInfo.environment["AGENTE_PASTA"] == nil ? "AgenteProativo" : "AgenteProativo.teste"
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

    static func apagarGoogle(_ conta: String) throws {
        let codigo = SecItemDelete(item(conta) as CFDictionary)
        guard codigo == errSecSuccess || codigo == errSecItemNotFound else { throw ErroDoCofre(codigo: codigo) }
    }
}
#endif
