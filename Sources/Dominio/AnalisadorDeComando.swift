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
        "ls": nil, "cat": nil, "head": nil, "tail": nil, "wc": nil, "grep": nil, "pwd": nil, "nl": nil,
        "pytest": nil, "vendor/bin/phpunit": nil, "./vendor/bin/phpunit": nil,
        "git": ["status", "diff", "log", "show", "blame", "ls-files", "rev-parse"],
        "npm": ["test", "run", "ci"], "pnpm": ["test", "run"], "yarn": ["test", "run"],
        "composer": ["test", "validate"],
        "cargo": ["build", "test", "check", "clippy", "fmt"],
        "swift": ["build", "test"],
    ]
    static let operadores = CharacterSet(charactersIn: ";|&<>(){}`$\\\n\r")

    static func avaliar(_ texto: String, pasta: URL) -> Veredito {
        guard let etapas = etapas(de: texto) else {
            // Com `;`, `$(...)` e afins não dá para saber tudo o que roda. Procura o proibido em qualquer posição.
            for trecho in texto.components(separatedBy: operadores) {
                let palavras = trecho.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
                if let proibido = proibido(em: palavras) { return .negar("\(proibido) não é permitido ao agente") }
            }
            return .perguntar("Comando composto")
        }
        for palavras in etapas {
            if let proibido = proibido(em: palavras) { return .negar("\(proibido) não é permitido ao agente") }
        }
        for palavras in etapas {
            let (programa, argumentos) = (palavras[0], Array(palavras.dropFirst()))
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
        if programa == "rg" { return buscaSimples(argumentos) }
        if programa == "sed" { return soMostraLinhas(argumentos) }
        guard let regra = livres[programa] else { return false }
        guard let subcomandos = regra else { return true }
        // `git diff --output=x` grava arquivo. Opções que gravam caem na pergunta.
        if programa == "git", argumentos.contains(where: { $0.hasPrefix("--output") || $0 == "-o" }) { return false }
        return argumentos.first.map(subcomandos.contains) ?? false
    }

    /// `--pre` e `--hostname-bin` executam um programa, e `-z` chama descompactadores.
    static func buscaSimples(_ argumentos: [String]) -> Bool {
        !argumentos.contains { argumento in
            if argumento.hasPrefix("--") { return ["--pre", "--hostname-bin", "--search-zip"].contains { argumento.hasPrefix($0) } }
            return argumento.hasPrefix("-") && argumento.contains("z")
        }
    }

    /// Só `sed -n '1,20p' arquivo`. Um roteiro de sed também grava (`w`) e executa (`e`).
    private static func soMostraLinhas(_ argumentos: [String]) -> Bool {
        guard argumentos.count >= 2, argumentos[0] == "-n", argumentos.dropFirst(2).allSatisfy({ !$0.hasPrefix("-") }) else { return false }
        return argumentos[1].wholeMatch(of: /[0-9]+(,([0-9]+|\$))?p(;[0-9]+(,([0-9]+|\$))?p)*/) != nil
    }

    /// O programa ou subcomando proibido que estas palavras chamam, se houver.
    private static func proibido(em palavras: [String]) -> String? {
        let palavras = palavras.drop { $0.contains("=") || ["env", "command", "exec", "nohup", "time", "xargs"].contains($0) }
        guard let primeira = palavras.first else { return nil }
        let programa = (primeira as NSString).lastPathComponent
        if programasProibidos.contains(programa) { return programa }
        guard let proibidos = subcomandosProibidos[programa],
              let achado = palavras.dropFirst().first(where: { proibidos.contains($0) }),
              // `npm run config` é um script do projeto, não `npm config`.
              palavras.dropFirst().first != "run"
        else { return nil }
        return "\(programa) \(achado)"
    }

    private static func dentroDaPasta(_ argumento: String, pasta: URL) -> Bool {
        let valor = argumento.hasPrefix("-") ? argumento.split(separator: "=", maxSplits: 1).dropFirst().first.map(String.init) : argumento
        guard let valor else { return true }
        if valor.hasPrefix("~") { return false }
        guard valor.hasPrefix("/") || valor.contains("..") else { return true }
        return Caminhos.relativo(valor, a: pasta) != nil
    }

    /// Sem o comentário: do `#` que começa uma palavra, fora de aspas, até o fim. Vale para uma linha só.
    static func semComentario(_ texto: String) -> String {
        var aspas: Character?
        var escapado = false
        var comecoDePalavra = true
        for posicao in texto.indices {
            let caractere = texto[posicao]
            // `\ ` e `\#` são texto: nem separam palavras nem começam comentário.
            let literal = escapado
            escapado = false
            if !literal {
                if caractere == "\\", aspas != "'" {
                    escapado = true
                } else if let abertas = aspas {
                    if caractere == abertas { aspas = nil }
                } else if caractere == "'" || caractere == "\"" {
                    aspas = caractere
                } else if caractere == "#", comecoDePalavra {
                    return texto[..<posicao].trimmingCharacters(in: .whitespaces)
                }
            }
            comecoDePalavra = !literal && !escapado && aspas == nil && (caractere.isWhitespace || caractere == "|" || caractere == "&")
        }
        return texto
    }

    /// Divide em comandos ligados por `&&` ou `|`, cada um em palavras. Nulo quando há qualquer outra coisa que
    /// o shell interpretaria: nesse caso, o que está escrito não é o que vai rodar.
    static func etapas(de texto: String) -> [[String]]? {
        var etapas: [[String]] = []
        var palavras: [String] = []
        var atual = ""
        var aspas: Character?
        var dentro = false

        func fecharPalavra() {
            if dentro { palavras.append(atual) }
            (atual, dentro) = ("", false)
        }
        var resto = Substring(texto)
        while let caractere = resto.popFirst() {
            if let abertas = aspas {
                if caractere == abertas {
                    aspas = nil
                } else if abertas == "\"", "$`\\".contains(caractere) {
                    return nil
                } else {
                    atual.append(caractere)
                }
            } else if caractere == "'" || caractere == "\"" {
                (aspas, dentro) = (caractere, true)
            } else if caractere == "|" || caractere == "&" {
                // `&&` e `|` ligam comandos. `&`, `||` e `|&` ficam para a pergunta.
                if caractere == "&", resto.popFirst() != "&" { return nil }
                if let proximo = resto.first, "|&".contains(proximo) { return nil }
                fecharPalavra()
                guard !palavras.isEmpty else { return nil }
                etapas.append(palavras)
                palavras = []
            } else if caractere.unicodeScalars.contains(where: operadores.contains) {
                return nil
            } else if caractere.isWhitespace {
                fecharPalavra()
            } else {
                atual.append(caractere)
                dentro = true
            }
        }
        fecharPalavra()
        guard aspas == nil, !palavras.isEmpty else { return nil }
        return etapas + [palavras]
    }
}
