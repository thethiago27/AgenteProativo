import Foundation

/// Classifica um comando de terminal. Na dúvida, pergunta.
enum AnalisadorDeComando {
    /// Nunca, nem com aprovação: publicam, usam credenciais ou mexem no sistema.
    private static let programasProibidos: Set<String> = [
        "sudo", "su", "doas", "ssh", "scp", "sftp", "nc", "ncat", "telnet", "curl", "wget", "gh", "aws",
        "security", "osascript", "open", "launchctl", "crontab", "defaults", "dd", "diskutil", "killall", "shutdown",
    ]
    private static let subcomandosProibidos: [String: Set<String>] = [
        "git": ["push", "remote", "config", "credential", "clone", "fetch", "pull"],
        "npm": ["publish", "login", "adduser", "token", "config"],
        "pnpm": ["publish", "login", "config"],
        "yarn": ["publish", "login", "npm", "config"],
        "cargo": ["publish", "login"],
    ]
    /// Livres. `nil` aceita qualquer argumento que não aponte para fora da pasta.
    private static let livres: [String: Set<String>?] = [
        "ls": nil, "cat": nil, "head": nil, "tail": nil, "wc": nil, "grep": nil, "pwd": nil,
        "pytest": nil, "vendor/bin/phpunit": nil, "./vendor/bin/phpunit": nil,
        "git": ["status", "diff", "log", "show", "blame", "ls-files", "rev-parse"],
        "npm": ["test", "run", "ci"], "pnpm": ["test", "run"], "yarn": ["test", "run"],
        "composer": ["test", "validate"],
        "cargo": ["build", "test", "check", "clippy", "fmt"],
        "swift": ["build", "test"],
    ]
    private static let operadores = CharacterSet(charactersIn: ";|&<>(){}`$\\\n\r")

    static func avaliar(_ texto: String, pasta: URL) -> Veredito {
        if let proibido = palavraProibida(em: texto) { return .negar("\(proibido) não é permitido ao agente") }

        let etapas = texto.components(separatedBy: "&&").map { $0.trimmingCharacters(in: .whitespaces) }
        for etapa in etapas {
            guard etapa.rangeOfCharacter(from: operadores) == nil, let palavras = separar(etapa),
                  let programa = palavras.first
            else { return .perguntar("Comando composto") }
            let argumentos = Array(palavras.dropFirst())
            guard livre(programa, argumentos) else { return .perguntar("\(programa) não está na lista de comandos livres") }
            guard argumentos.allSatisfy({ dentroDaPasta($0, pasta: pasta) }) else {
                return .perguntar("Aponta para fora da pasta da tarefa")
            }
        }
        return .permitir
    }

    private static func livre(_ programa: String, _ argumentos: [String]) -> Bool {
        if programa == "python" || programa == "python3" {
            return argumentos.count >= 2 && argumentos[0] == "-m" && argumentos[1] == "pytest"
        }
        guard let regra = livres[programa] else { return false }
        guard let subcomandos = regra else { return true }
        // `git diff --output=x` grava arquivo. Opções que gravam caem na pergunta.
        if programa == "git", argumentos.contains(where: { $0.hasPrefix("--output") || $0 == "-o" }) { return false }
        return argumentos.first.map(subcomandos.contains) ?? false
    }

    /// Procura em todas as posições de comando, inclusive depois de `;`, `|` ou `$(`.
    private static func palavraProibida(em texto: String) -> String? {
        for trecho in texto.components(separatedBy: operadores) {
            let palavras = trecho.split(whereSeparator: \.isWhitespace)
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
                .drop { $0.contains("=") || ["env", "command", "exec", "nohup", "time", "xargs"].contains($0) }
            guard let primeira = palavras.first else { continue }
            let programa = (primeira as NSString).lastPathComponent
            if programasProibidos.contains(programa) { return programa }
            if let proibidos = subcomandosProibidos[programa],
               let achado = palavras.dropFirst().first(where: { proibidos.contains($0) }) {
                // `npm run config` é um script do projeto, não `npm config`.
                if palavras.dropFirst().first == "run" { continue }
                return "\(programa) \(achado)"
            }
        }
        return nil
    }

    private static func dentroDaPasta(_ argumento: String, pasta: URL) -> Bool {
        let valor = argumento.hasPrefix("-") ? argumento.split(separator: "=", maxSplits: 1).dropFirst().first.map(String.init) : argumento
        guard let valor else { return true }
        if valor.hasPrefix("~") { return false }
        guard valor.hasPrefix("/") || valor.contains("..") else { return true }
        return Caminhos.relativo(valor, a: pasta) != nil
    }

    /// Separa por espaços, respeitando aspas. Devolve nulo se as aspas não fecharem.
    private static func separar(_ texto: String) -> [String]? {
        var palavras: [String] = []
        var atual = ""
        var aspas: Character?
        var dentro = false
        for caractere in texto {
            if let abertas = aspas {
                if caractere == abertas { aspas = nil } else { atual.append(caractere) }
            } else if caractere == "'" || caractere == "\"" {
                aspas = caractere
                dentro = true
            } else if caractere.isWhitespace {
                if dentro { palavras.append(atual) }
                atual = ""
                dentro = false
            } else {
                atual.append(caractere)
                dentro = true
            }
        }
        guard aspas == nil else { return nil }
        if dentro { palavras.append(atual) }
        return palavras
    }
}
