import Foundation

/// O nome (host) de um site, em minúsculas, sem ponto final e com `www.` opcional.
///
/// É a única definição de Site usada pelo Piloto, pelo Porteiro e pelos Logins.
public enum Site {
    public static func normalizado(_ host: String) -> String {
        var nome = host.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        while nome.hasSuffix(".") { nome.removeLast() }
        if nome.hasPrefix("www.") { nome = String(nome.dropFirst(4)) }
        return nome
    }

    public static func mesmo(_ a: String, _ b: String) -> Bool {
        let na = normalizado(a)
        let nb = normalizado(b)
        return !na.isEmpty && na == nb
    }
}
