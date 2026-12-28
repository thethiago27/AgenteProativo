import Foundation

/// O jeito de uma mudança, sem os detalhes. Aprovar `brew install jq` uma vez libera `brew install wget`, e mover de
/// `~/Downloads` para `~/Documents` libera mover outros arquivos entre as mesmas pastas.
///
/// Só uma mudança comum tem molde, e só quando o que ela faz está nos argumentos: mexer em arquivos e instalar pacotes.
/// O que pergunta sempre (apagar de vez, enviar, sair do sandbox), os comandos compostos e os que rodam um código
/// escrito na hora (`python3 -c`, `sh`, `make`) valem só para a vez em que você aprovou.
public struct Molde: Codable, Hashable, Sendable {
    /// O programa, a operação e as opções, como "brew install --cask". Ou "editar" e "lixeira".
    public let operacao: String
    /// As pastas que ela toca, como `~/Downloads`, na ordem do comando. Vazio quando não toca nenhuma.
    public let pastas: [String]

    public init(operacao: String, pastas: [String]) {
        self.operacao = operacao
        self.pastas = pastas
    }

    public var texto: String { pastas.isEmpty ? operacao : "\(operacao) \(pastas.joined(separator: " → "))" }

    /// O que pode virar molde. `nil` não tem subcomando; um conjunto diz quais subcomandos valem.
    /// Fora daqui, cada vez é avaliada de novo: um interpretador roda o que vier escrito, e `defaults write` muda o Mac
    /// de mil jeitos, inclusive o que roda ao ligar.
    private static let comMolde: [String: Set<String>?] = [
        "mv": nil, "cp": nil, "mkdir": nil, "touch": nil, "ln": nil, "ditto": nil, "rsync": nil,
        "zip": nil, "unzip": nil, "tar": nil, "gzip": nil, "gunzip": nil,
        "brew": ["install", "uninstall", "reinstall", "upgrade", "update", "tap", "untap", "cleanup"],
        "npm": ["install", "i", "uninstall", "update", "ci"], "pnpm": ["add", "install", "remove", "update"],
        "yarn": ["add", "install", "remove"], "pip": ["install", "uninstall"], "pip3": ["install", "uninstall"],
        "pipx": ["install", "uninstall", "upgrade"], "gem": ["install", "uninstall"], "cargo": ["install", "uninstall"],
        "mas": ["install"], "git": ["add", "commit", "init", "switch", "clone", "fetch", "pull", "merge"],
    ]

    /// Nulo quando a ação não pode virar molde.
    public static func de(_ acao: Acao, politica: PoliticaDoAssistente, pasta: URL) -> Molde? {
        switch politica.avaliar(acao, pasta: pasta) {
        case .revisar:
            switch acao {
            case .edicao(let caminho): return Molde(operacao: "editar", pastas: [politica.pastaDoMolde(caminho, pasta: pasta)])
            case .lixeira(let caminho): return Molde(operacao: "lixeira", pastas: [politica.pastaDoMolde(caminho, pasta: pasta)])
            case .comando(let texto): return comando(texto, politica: politica, pasta: pasta)
            // Cada mudança na agenda é conferida de novo: aprovar um evento não libera os outros.
            case .comandoForaDoSandbox, .rede, .leitura, .pagina, .navegar, .clicar, .preencher, .usarLogin, .agenda, .outra: return nil
            }
        case .perguntarUmaVez:
            guard case .usarLogin(_, let site, let email) = acao else { return nil }
            return Molde(operacao: "entrar em \(Site.normalizado(site)) como \(email)", pastas: [])
        case .livre, .livreSemDesconfianca, .perguntar, .negar:
            return nil
        }
    }

    private static func comando(_ texto: String, politica: PoliticaDoAssistente, pasta: URL) -> Molde? {
        guard let etapas = politica.etapas(texto), etapas.count == 1 else { return nil }
        // `HOMEBREW_NO_AUTO_UPDATE=1` entra no molde: com outra variável, como `PATH`, rodaria outro programa.
        let ambiente = Array(etapas[0].prefix { $0.contains("=") })
        let palavras = etapas[0].dropFirst(ambiente.count)
        // Com caminho, `./brew` seria outro programa com o mesmo nome. `env`, `xargs` e afins também ficam de fora.
        guard let programa = palavras.first, !programa.contains("/"), let regra = comMolde[programa] else { return nil }
        let argumentos = Array(palavras.dropFirst())
        var operacao = ambiente + [programa]
        if let subcomandos = regra {
            guard let subcomando = argumentos.first(where: { !$0.hasPrefix("-") }), subcomandos.contains(subcomando) else { return nil }
            operacao.append(subcomando)
        }
        // As opções mudam o que ele faz: `rsync --delete` apaga, `tar -x` não é `tar -c`.
        operacao += Set(argumentos.filter { $0.hasPrefix("-") }.map { String($0.prefix { $0 != "=" }) }).sorted()
        var pastas: [String] = []
        for caminho in argumentos.compactMap(PoliticaDoAssistente.caminho) {
            let nivel = politica.pastaDoMolde(caminho, pasta: pasta)
            if !pastas.contains(nivel) { pastas.append(nivel) }
        }
        return Molde(operacao: operacao.joined(separator: " "), pastas: pastas)
    }
}

/// Um molde que você aprovou, para a aba Permissões.
public struct Aprovacao: Codable, Hashable, Identifiable, Sendable {
    public let molde: Molde
    public let desde: Date
    /// Quantas vezes passou sem perguntar.
    public var usos: Int
    public var ultimoUso: Date?

    public init(molde: Molde, desde: Date, usos: Int = 0, ultimoUso: Date? = nil) {
        self.molde = molde
        self.desde = desde
        self.usos = usos
        self.ultimoUso = ultimoUso
    }

    public var id: Molde { molde }
}

extension PoliticaDoAssistente {
    /// A pasta que o molde guarda: `~/Downloads/a/b.pdf` vira `~/Downloads`, e `/tmp/x`, `/tmp`. Em `~/Library` e
    /// `~/.config`, onde ficam os dados de todos os apps, desce um nível: `~/Library/Preferences`.
    func pastaDoMolde(_ caminho: String, pasta: URL) -> String {
        let alvo = (absoluto(caminho, pasta: pasta) as NSString).standardizingPath
        guard alvo == casa || alvo.hasPrefix(casa + "/") else { return "/" + (alvo.split(separator: "/").first.map(String.init) ?? "") }
        let partes = alvo.dropFirst(casa.count).split(separator: "/").map(String.init)
        guard let primeira = partes.first else { return "~" }
        return "~/" + partes.prefix(["Library", ".config"].contains(primeira) ? 2 : 1).joined(separator: "/")
    }

    /// As etapas como a política as lê.
    func etapas(_ texto: String) -> [[String]]? { AnalisadorDeComando.etapas(de: preparado(texto)) }
}
