import Foundation

enum Caminhos {
    /// Caminho relativo à pasta, ou nulo se ele sair dela, inclusive por link simbólico.
    static func relativo(_ caminho: String, a pasta: URL) -> String? {
        let base = real(pasta.path)
        let alvo = real(caminho.hasPrefix("/") ? caminho : pasta.path + "/" + caminho)
        if alvo == base { return "" }
        guard alvo.hasPrefix(base + "/") else { return nil }
        return String(alvo.dropFirst(base.count + 1))
    }

    /// Resolve links do trecho que já existe e mantém o restante, que pode ser um arquivo novo.
    private static func real(_ caminho: String) -> String {
        var existente = (caminho as NSString).standardizingPath
        var restante: [String] = []
        while existente != "/", !existente.isEmpty {
            if let resolvido = realpath(existente, nil) {
                defer { free(resolvido) }
                return ([String(cString: resolvido)] + restante.reversed()).joined(separator: "/")
            }
            // Link quebrado: gravar nele criaria o arquivo no destino, talvez fora da pasta.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: existente)) != nil { return "" }
            restante.append((existente as NSString).lastPathComponent)
            existente = (existente as NSString).deletingLastPathComponent
        }
        return "/" + restante.reversed().joined(separator: "/")
    }
}
