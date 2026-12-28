import Dominio
import Foundation

/// As pastas em que você trabalha e a que repositório cada uma pertence.
public struct ProjetosLocais: Sendable {
    public struct Projeto: Sendable {
        /// Pasta do projeto em `~/.claude/projects`.
        public let pastaNoClaude: URL
        /// Onde o código está. Nulo se nenhuma sessão informou.
        public let trabalho: URL?

        public var nome: String {
            trabalho?.lastPathComponent ?? pastaNoClaude.lastPathComponent.split(separator: "-").last.map(String.init) ?? "?"
        }
    }

    let casa: URL
    /// Lidos uma vez, na criação: é o retrato de uma indexação.
    public private(set) var doClaude: [Projeto] = []
    private let excluidas: [String]
    /// Só as que você pediu, já com o `~` expandido: o que veio delas é apagado do índice.
    let excluidasPeloUsuario: [String]

    /// `excluidas` aceita `~`. As pastas temporárias e as tarefas do próprio agente ficam sempre de fora,
    /// senão ele aprenderia com o que ele mesmo escreveu.
    /// `ignorarTemporarios` só é desligado nos testes, que montam a pasta pessoal numa temporária.
    public init(casa: URL = URL(fileURLWithPath: NSHomeDirectory()), excluidas: [String] = [], ignorarTemporarios: Bool = true) {
        self.casa = casa
        let temporarios = ignorarTemporarios ? ["/private/tmp", "/private/var/folders", "/tmp", "/var/folders"] : []
        let fixas = [casa.path + "/Library/Caches/AgenteProativo"] + temporarios
        excluidasPeloUsuario = excluidas.map { caminho in
            let expandido = caminho.hasPrefix("~") ? casa.path + caminho.dropFirst() : caminho
            return expandido.count > 1 && expandido.hasSuffix("/") ? String(expandido.dropLast()) : expandido
        }
        self.excluidas = fixas + excluidasPeloUsuario
        doClaude = lerDoClaude()
    }

    private func lerDoClaude() -> [Projeto] {
        let raiz = casa.appendingPathComponent(".claude/projects")
        let doHistorico = lerDoHistorico()
        // O Claude Code apaga sessões antigas, mas as notas e o histórico de pedidos ficam.
        let pastas = (try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? []
        return Set(pastas).union(doHistorico.keys).sorted().compactMap { nome in
            // O nome da pasta é o caminho com tudo que não é letra ou número trocado por "-".
            guard !excluidas.contains(where: { Self.comoNomeDePasta($0) == nome || nome.hasPrefix(Self.comoNomeDePasta($0) + "-") })
            else { return nil }
            let pasta = raiz.appendingPathComponent(nome)
            return Projeto(pastaNoClaude: pasta, trabalho: Self.pastaDeTrabalho(pasta) ?? doHistorico[nome].map { URL(fileURLWithPath: $0) })
        }
    }

    /// Nome de pasta para caminho, pelos pedidos registrados em `~/.claude/history.jsonl`.
    private func lerDoHistorico() -> [String: String] {
        struct Linha: Decodable { let project: String? }
        let dados = (try? Data(contentsOf: casa.appendingPathComponent(".claude/history.jsonl"))) ?? Data()
        var caminhos: [String: String] = [:]
        for linha in dados.split(separator: UInt8(ascii: "\n")) {
            if let caminho = (try? JSONDecoder().decode(Linha.self, from: linha))?.project {
                caminhos[Self.comoNomeDePasta(caminho)] = caminho
            }
        }
        return caminhos
    }

    public func ignorada(_ caminho: String) -> Bool {
        excluidas.contains { caminho == $0 || caminho.hasPrefix($0 + "/") }
    }

    /// `dono/repo` quando há `origin`, `global` na pasta pessoal, senão o próprio caminho.
    public func escopo(de pasta: URL) async -> String {
        if pasta.standardizedFileURL.path == casa.standardizedFileURL.path { return Escopo.global }
        let endereco = try? await Comando.rodar(
            "/usr/bin/git", ["-C", pasta.path, "config", "--get", "remote.origin.url"], ambiente: ["HOME": casa.path]
        )
        return endereco.flatMap(Self.repositorio)?.description.lowercased() ?? pasta.path
    }

    /// O que um assistente informou como projeto: um caminho vira o repositório dele, e `dono/repo` já é o escopo.
    public func escopo(citado projeto: String) async -> String {
        projeto.hasPrefix("/") ? await escopo(de: URL(fileURLWithPath: projeto)) : projeto.lowercased()
    }

    /// Repositórios `dono/repo` achados nas pastas de trabalho conhecidas no Mac.
    public func repositorios() async -> [Repositorio] {
        var vistos: Set<String> = []
        var lista: [Repositorio] = []
        for projeto in doClaude {
            guard let trabalho = projeto.trabalho, !ignorada(trabalho.path) else { continue }
            let nome = await escopo(de: trabalho)
            if let repo = Repositorio(nome), vistos.insert(repo.description.lowercased()).inserted {
                lista.append(repo)
            }
        }
        return lista
    }

    static func repositorio(de endereco: String) -> Repositorio? {
        var texto = endereco.trimmingCharacters(in: .whitespacesAndNewlines)
        if texto.hasSuffix("/") { texto.removeLast() }
        if texto.hasSuffix(".git") { texto.removeLast(4) }
        let partes = texto.split { $0 == "/" || $0 == ":" }
        guard partes.count >= 3 else { return nil }
        return Repositorio(partes.suffix(2).joined(separator: "/"))
    }

    static func comoNomeDePasta(_ caminho: String) -> String {
        String(caminho.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }

    private static func pastaDeTrabalho(_ pasta: URL) -> URL? {
        struct Linha: Decodable { let cwd: String? }
        let sessoes = ((try? FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" }
        for sessao in sessoes.prefix(5) {
            guard let arquivo = try? FileHandle(forReadingFrom: sessao) else { continue }
            defer { try? arquivo.close() }
            let comeco = (try? arquivo.read(upToCount: 1 << 20)) ?? Data()
            for linha in comeco.split(separator: UInt8(ascii: "\n")) {
                // Uma sessão pode mudar de pasta no meio. Vale a que deu nome ao projeto.
                if let cwd = (try? JSONDecoder().decode(Linha.self, from: linha))?.cwd,
                   comoNomeDePasta(cwd) == pasta.lastPathComponent {
                    return URL(fileURLWithPath: cwd)
                }
            }
        }
        return nil
    }
}
