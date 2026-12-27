import Aplicacao
import Dominio
import Foundation

/// O README, a pasta `docs/` e as suas mensagens de commit dos repositórios em que você trabalha.
public struct FonteDeRepositorio: FonteDeConhecimento {
    public let nome = "repositorios"
    private let projetos: ProjetosLocais
    private let pastas: @Sendable () -> [String]

    private static let marcaDeCommits = "#commits"
    private static let maximoDeDocumentos = 40
    private static let maiorDocumento = 100_000
    /// Commit sem corpo quase nunca explica nada.
    private static let menorCorpo = 80

    /// `pastas` é onde houve sessões de trabalho. Só entram as que são a raiz de um repositório.
    public init(projetos: ProjetosLocais, pastas: @escaping @Sendable () -> [String]) {
        self.projetos = projetos
        self.pastas = pastas
    }

    public func origens() async throws -> [Origem] {
        var origens: [Origem] = []
        for pasta in Set(pastas()).sorted() where ehRepositorio(pasta) {
            for arquivo in Self.documentos(de: URL(fileURLWithPath: pasta)) {
                guard let atributos = try? FileManager.default.attributesOfItem(atPath: arquivo.path),
                      let tamanho = atributos[.size] as? Int, tamanho <= Self.maiorDocumento
                else { continue }
                let quando = (atributos[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                origens.append(Origem(id: arquivo.path, assinatura: "\(quando)-\(tamanho)"))
            }
            // Repositório sem commit nenhum não tem `HEAD`.
            if let topo = try? await git(pasta, "rev-parse", "HEAD") {
                origens.append(Origem(id: pasta + Self.marcaDeCommits, assinatura: topo.trimmingCharacters(in: .newlines)))
            }
        }
        return origens
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        if origem.id.hasSuffix(Self.marcaDeCommits) {
            return try await commits(String(origem.id.dropLast(Self.marcaDeCommits.count)))
        }
        let arquivo = URL(fileURLWithPath: origem.id)
        var raiz = arquivo.deletingLastPathComponent()
        while raiz.path != "/" && !ehRepositorio(raiz.path) { raiz = raiz.deletingLastPathComponent() }
        let data = try FileManager.default.attributesOfItem(atPath: arquivo.path)[.modificationDate] as? Date
        return [Documento(
            tipo: .doc, titulo: "\(arquivo.lastPathComponent) (\(raiz.lastPathComponent))",
            texto: try String(contentsOf: arquivo, encoding: .utf8), escopo: await projetos.escopo(de: raiz),
            etiquetas: [raiz.lastPathComponent], data: data ?? .now, pasta: raiz.path
        )]
    }

    private func ehRepositorio(_ pasta: String) -> Bool {
        pasta != projetos.casa.path && !projetos.ignorada(pasta) && FileManager.default.fileExists(atPath: pasta + "/.git")
    }

    private static func documentos(de raiz: URL) -> [URL] {
        let naRaiz = ((try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? [])
            .filter { $0.lowercased().hasPrefix("readme") && $0.lowercased().hasSuffix(".md") }
            .map { raiz.appendingPathComponent($0) }
        let emDocs = (FileManager.default.enumerator(
            at: raiz.appendingPathComponent("docs"), includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension.lowercased() == "md" && !$0.pathComponents.contains("node_modules") }
        return Array((naRaiz + emDocs.sorted { $0.path < $1.path }).prefix(maximoDeDocumentos))
    }

    private func commits(_ pasta: String) async throws -> [Documento] {
        let email = try await git(pasta, "config", "user.email").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { return [] }
        // `showSignature` desligado: ligado na configuração do repositório, ele chamaria um programa externo.
        let saida = try await git(
            pasta, "-c", "log.showSignature=false", "log", "--no-merges", "--fixed-strings", "--author=\(email)",
            "-n", "300", "--format=%x1e%aI%x1f%s%x1f%b"
        )
        let escopo = await projetos.escopo(de: URL(fileURLWithPath: pasta))
        let repositorio = (pasta as NSString).lastPathComponent
        return saida.split(separator: "\u{1e}").compactMap { registro in
            let campos = registro.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            guard campos.count == 3 else { return nil }
            let corpo = campos[2].trimmingCharacters(in: .whitespacesAndNewlines)
            guard corpo.count >= Self.menorCorpo else { return nil }
            return Documento(
                tipo: .solucao, titulo: campos[1], texto: Conversas.cortar(corpo, 2_000), escopo: escopo,
                etiquetas: [repositorio, "commit"], data: Linhas.data(campos[0]), pasta: pasta
            )
        }
    }

    private func git(_ pasta: String, _ argumentos: String...) async throws -> String {
        try await Comando.rodar("/usr/bin/git", ["-C", pasta] + argumentos, ambiente: ["HOME": projetos.casa.path])
    }
}
