import Foundation
#if canImport(Security)
import Security
#endif

public struct TokenAusente: Error, CustomStringConvertible {
    public let description = "Token do GitHub não encontrado. Rode scripts/instalar.sh."
}

public enum CofreDeToken {
    /// Lê o token gravado no Keychain por `scripts/instalar.sh`.
    @Sendable public static func github() throws -> String {
        #if canImport(Security)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "AgenteProativo", kSecAttrAccount: "github",
            kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(consulta as CFDictionary, &item) == errSecSuccess, let dados = item as? Data else { throw TokenAusente() }
        let token = String(decoding: dados, as: UTF8.self)
        #else
        let token = ProcessInfo.processInfo.environment["AGENTE_GITHUB_TOKEN"] ?? ""
        #endif
        guard !token.isEmpty else { throw TokenAusente() }
        return token
    }
}
