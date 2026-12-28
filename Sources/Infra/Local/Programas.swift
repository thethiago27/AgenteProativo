import Foundation

/// O adaptador do Claude é um programa em Node.
struct SemNode: Error, Hashable, CustomStringConvertible {
    /// O mais novo que havia, quando nenhum serve.
    let encontrado: String?

    var description: String {
        let motivo = encontrado.map { "o Node deste Mac é o \($0)" } ?? "não achei o Node neste Mac"
        return "O app precisa do Node \(Programas.nodeMinimo) ou mais novo, e \(motivo). Instale pelo site nodejs.org e reabra o app."
    }
}

struct FalhaAoInstalar: Error, CustomStringConvertible {
    let nome: String
    let motivo: String
    var description: String { "Não consegui instalar \(nome). Confira a internet e reabra o app. \(motivo)" }
}

/// Acha os programas de que o app depende. Um app aberto pelo Finder não herda o PATH do Terminal, então a procura é nos
/// lugares em que cada instalador os põe.
enum Programas {
    static let nodeMinimo = 22

    static func node(entre candidatos: [URL] = candidatosDoNode()) throws -> URL {
        var encontrado: String?
        for candidato in candidatos where FileManager.default.isExecutableFile(atPath: candidato.path) {
            guard let versao = versao(de: candidato) else { continue }
            if (numeros(versao).first ?? 0) >= nodeMinimo { return candidato }
            if encontrado.map({ numeros($0).lexicographicallyPrecedes(numeros(versao)) }) ?? true { encontrado = versao }
        }
        throw SemNode(encontrado: encontrado)
    }

    static func codex() -> URL? {
        let casa = URL(fileURLWithPath: NSHomeDirectory())
        let candidatos = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", casa.path + "/.local/bin/codex"].map { URL(fileURLWithPath: $0) }
            + candidatosDoNode(casa: casa).map { $0.deletingLastPathComponent().appendingPathComponent("codex") }
            + [PacoteNpm.codex.comando("codex")]
        return candidatos.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    public static func chrome(casa: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL? {
        let candidatos = [
            URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
            casa.appendingPathComponent("Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
        ]
        return candidatos.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static func candidatosDoNode(casa: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [URL] {
        /// Uma pasta por versão. A mais nova na frente.
        func versoes(_ pasta: String, _ dentro: String) -> [URL] {
            let raiz = casa.appendingPathComponent(pasta)
            return ((try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? [])
                .sorted { numeros($1).lexicographicallyPrecedes(numeros($0)) }
                .map { raiz.appendingPathComponent("\($0)/\(dentro)") }
        }
        return [URL(fileURLWithPath: "/opt/homebrew/bin/node"), URL(fileURLWithPath: "/usr/local/bin/node")]
            + versoes(".nvm/versions/node", "bin/node") + [casa.appendingPathComponent(".volta/bin/node")]
            + versoes(".local/share/fnm/node-versions", "installation/bin/node") + versoes(".local/share/mise/installs/node", "bin/node")
    }

    private static func numeros(_ versao: String) -> [Int] {
        versao.drop { !$0.isNumber }.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    private static func versao(de node: URL) -> String? {
        let processo = Process()
        let saida = Pipe()
        processo.executableURL = node
        processo.arguments = ["--version"]
        processo.standardInput = FileHandle.nullDevice
        processo.standardOutput = saida
        processo.standardError = FileHandle.nullDevice
        guard (try? processo.run()) != nil else { return nil }
        let dados = saida.fileHandleForReading.readDataToEndOfFile()
        processo.waitUntilExit()
        let texto = String(decoding: dados, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard processo.terminationStatus == 0, texto.hasPrefix("v") else { return nil }
        return String(texto.dropFirst())
    }
}

/// Um programa que o app instala na pasta dele, sempre na versão com que foi testado.
struct PacoteNpm: Sendable {
    let nome: String
    let versao: String
    let pasta: URL

    /// Antes de trocar uma destas versões, rode `scripts/testar-adaptador.sh` com ela.
    static var adaptador: PacoteNpm {
        PacoteNpm(nome: "@agentclientprotocol/claude-agent-acp", versao: "0.120.1", pasta: Configuracao.pasta.appendingPathComponent("adaptador"))
    }

    /// Só para quem não tem o Codex no Mac.
    static var codex: PacoteNpm {
        PacoteNpm(nome: "@openai/codex", versao: "0.180.0", pasta: Configuracao.pasta.appendingPathComponent("codex-cli"))
    }

    private var raiz: URL { pasta.appendingPathComponent("node_modules/\(nome)") }

    func arquivo(_ caminho: String) -> URL { raiz.appendingPathComponent(caminho) }
    func comando(_ nome: String) -> URL { pasta.appendingPathComponent("node_modules/.bin/\(nome)") }

    var instalada: String? {
        struct Manifesto: Decodable { let version: String }
        return (try? Data(contentsOf: arquivo("package.json"))).flatMap { try? JSONDecoder().decode(Manifesto.self, from: $0) }?.version
    }

    /// Verdadeiro se precisou instalar. Sem internet, segue com a versão que já estiver lá: a próxima abertura tenta de novo.
    @discardableResult func garantir(node: URL, aoInstalar: @Sendable () -> Void) async throws -> Bool {
        guard instalada != versao else { return false }
        aoInstalar()
        let bin = node.deletingLastPathComponent()
        var ambiente = Ambiente.semCredenciais(ProcessInfo.processInfo.environment)
        ambiente["PATH"] = "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin"
        do {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            _ = try await Comando.rodar(
                bin.appendingPathComponent("npm").path,
                ["install", "--silent", "--no-fund", "--no-audit", "--save-exact", "--prefix", pasta.path, "\(nome)@\(versao)"], ambiente: ambiente
            )
        } catch {
            if instalada != nil { return false }
            throw FalhaAoInstalar(nome: nome, motivo: "\(error)")
        }
        return true
    }
}
