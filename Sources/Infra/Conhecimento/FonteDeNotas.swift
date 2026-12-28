import Aplicacao
import Dominio
import Foundation

/// O que você já escreveu de propósito: as notas de memória do Claude Code e os arquivos de regras.
public struct FonteDeNotas: FonteDeConhecimento {
    public let nome = "notas"
    private let projetos: ProjetosLocais
    /// Só a parte de trabalho entra: assim nenhuma busca devolve pessoas, rotina ou gostos.
    private let memoria: MemoriaEmMarkdown?

    private static let regrasGlobais = ["CLAUDE.md", ".claude/CLAUDE.md", ".codex/AGENTS.md"]
    private static let regrasDeProjeto = ["CLAUDE.md", "AGENTS.md", ".claude/CLAUDE.md"]

    public init(projetos: ProjetosLocais, memoria: MemoriaEmMarkdown? = nil) {
        self.projetos = projetos
        self.memoria = memoria
    }

    public func origens() async throws -> [Origem] {
        var arquivos: [URL] = []
        /// Pasta das notas para a pasta do código: se esta mudar, o escopo da nota muda junto.
        var trabalhoDasNotas: [String: String] = [:]
        let casa = projetos.casa
        arquivos += Self.regrasGlobais.map { casa.appendingPathComponent($0) }
        arquivos += Self.markdowns(em: casa.appendingPathComponent(".kiro/steering"))
        if let memoria {
            // Traz o `perfil.json`/`perfil.md` antigo, se ainda não foi trazido.
            _ = try? memoria.carregar()
            arquivos.append(memoria.arquivo)
        }

        for projeto in projetos.doClaude {
            // `MEMORY.md` é só o índice das outras notas.
            let memoria = projeto.pastaNoClaude.appendingPathComponent("memory")
            arquivos += Self.markdowns(em: memoria).filter { $0.lastPathComponent != "MEMORY.md" }
            trabalhoDasNotas[memoria.path] = projeto.trabalho?.path
            guard let trabalho = projeto.trabalho, !projetos.ignorada(trabalho.path) else { continue }
            arquivos += Self.regrasDeProjeto.map { trabalho.appendingPathComponent($0) }
            arquivos += Self.markdowns(em: trabalho.appendingPathComponent(".kiro/steering"))
        }

        // O mesmo arquivo pode chegar por dois caminhos (CLAUDE.md apontando para AGENTS.md).
        var vistos: Set<String> = []
        return arquivos.compactMap { arquivo in
            let real = arquivo.resolvingSymlinksInPath()
            guard let atributos = try? FileManager.default.attributesOfItem(atPath: real.path),
                  atributos[.type] as? FileAttributeType == .typeRegular, vistos.insert(real.path).inserted
            else { return nil }
            let quando = (atributos[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            // O teto faz parte: quando ele muda, a parte de trabalho é indexada de novo, mesmo com o arquivo igual.
            let trabalho = arquivo.standardizedFileURL.path == memoria?.arquivo.standardizedFileURL.path
                ? "\(DocumentoMarkdown.maximoParaTarefa)" : trabalhoDasNotas[arquivo.deletingLastPathComponent().path] ?? ""
            return Origem(id: arquivo.path, assinatura: "\(quando)-\(atributos[.size] ?? 0)-\(trabalho)")
        }
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        let arquivo = URL(fileURLWithPath: origem.id)
        let data = try FileManager.default.attributesOfItem(atPath: arquivo.resolvingSymlinksInPath().path)[.modificationDate] as? Date
        if let memoria, arquivo.standardizedFileURL.path == memoria.arquivo.standardizedFileURL.path {
            let texto = try memoria.carregar().texto(para: .tarefa)
            return texto.isEmpty ? [] : [Documento(tipo: .estilo, titulo: "Perfil de trabalho", texto: texto, data: data ?? .now)]
        }
        let texto = try String(contentsOf: arquivo.resolvingSymlinksInPath(), encoding: .utf8)
        if arquivo.deletingLastPathComponent().lastPathComponent == "memory" {
            return [await nota(arquivo, texto: texto, data: data ?? .now)]
        }
        return [await regra(arquivo, texto: texto, data: data ?? .now)]
    }

    private func nota(_ arquivo: URL, texto: String, data: Date) async -> Documento {
        let pastaNoClaude = arquivo.deletingLastPathComponent().deletingLastPathComponent()
        let projeto = projetos.doClaude.first { $0.pastaNoClaude.lastPathComponent == pastaNoClaude.lastPathComponent }
        let escopo = if let trabalho = projeto?.trabalho { await projetos.escopo(de: trabalho) } else { pastaNoClaude.lastPathComponent }
        let pasta = projeto?.trabalho?.path
        let (campos, corpo) = Self.cabecalho(texto)
        return Documento(
            tipo: .memoria,
            titulo: campos["description"] ?? campos["name"] ?? arquivo.deletingPathExtension().lastPathComponent,
            texto: corpo, escopo: escopo,
            etiquetas: [projeto?.nome, campos["type"]].compactMap { $0 }, data: data, pasta: pasta
        )
    }

    private func regra(_ arquivo: URL, texto: String, data: Date) async -> Documento {
        let relativo = arquivo.path.hasPrefix(projetos.casa.path + "/") ? String(arquivo.path.dropFirst(projetos.casa.path.count + 1)) : ""
        var pasta = arquivo.deletingLastPathComponent()
        if pasta.lastPathComponent == "steering" { pasta = pasta.deletingLastPathComponent() }
        if [".claude", ".kiro"].contains(pasta.lastPathComponent) { pasta = pasta.deletingLastPathComponent() }

        let global = Self.regrasGlobais.contains(relativo) || relativo.hasPrefix(".kiro/steering/")
        let escopo = global ? Escopo.global : await projetos.escopo(de: pasta)
        let onde = global ? "suas regras gerais" : pasta.lastPathComponent
        return Documento(
            tipo: .regra, titulo: "\(arquivo.lastPathComponent) (\(onde))", texto: texto, escopo: escopo,
            etiquetas: global ? [] : [pasta.lastPathComponent], data: data, pasta: global ? nil : pasta.path
        )
    }

    private static func markdowns(em pasta: URL) -> [URL] {
        let nomes = (try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []
        return nomes.filter { $0.hasSuffix(".md") }.sorted().map { pasta.appendingPathComponent($0) }
    }

    /// Lê os campos `chave: valor` do cabeçalho entre `---`, inclusive os recuados.
    static func cabecalho(_ texto: String) -> (campos: [String: String], corpo: String) {
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false)
        guard linhas.first == "---", let fim = linhas.dropFirst().firstIndex(of: "---") else { return ([:], texto) }
        var campos: [String: String] = [:]
        for linha in linhas[1..<fim] {
            let partes = linha.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if partes.count == 2, !partes[1].isEmpty {
                campos[partes[0]] = partes[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            }
        }
        return (campos, linhas[(fim + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
