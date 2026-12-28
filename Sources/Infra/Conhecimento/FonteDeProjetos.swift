import Aplicacao
import Dominio
import Foundation

/// Leva as Memórias de projeto (`conhecimento/projetos/<dono>/<repo>.md`) para o índice como `.memoria`,
/// no escopo do repositório.
public struct FonteDeProjetos: FonteDeConhecimento {
    public let nome = "projetos"
    private let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public func origens() async throws -> [Origem] {
        let arquivos = FileManager.default
        guard arquivos.fileExists(atPath: pasta.path) else { return [] }
        let donos = (try? arquivos.contentsOfDirectory(at: pasta, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var lista: [Origem] = []
        for dono in donos.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard (try? dono.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let repos = (try? arquivos.contentsOfDirectory(at: dono, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])) ?? []
            for arquivo in repos.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where arquivo.pathExtension == "md" {
                guard let valores = try? arquivo.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                      valores.isRegularFile == true
                else { continue }
                let quando = valores.contentModificationDate?.timeIntervalSince1970 ?? 0
                let tamanho = valores.fileSize ?? 0
                lista.append(Origem(id: arquivo.path, assinatura: "\(quando)-\(tamanho)"))
            }
        }
        return lista
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        let arquivo = URL(fileURLWithPath: origem.id)
        let texto = try String(contentsOf: arquivo, encoding: .utf8)
        let documento = DocumentoMarkdown(texto)
        guard documento.temTopicos else { return [] }
        let limpo = documento.limpoParaPrompt()
        guard !limpo.isEmpty else { return [] }

        let dono = arquivo.deletingLastPathComponent().lastPathComponent.lowercased()
        let repo = arquivo.deletingPathExtension().lastPathComponent.lowercased()
        let escopo = "\(dono)/\(repo)"
        let data = (try? FileManager.default.attributesOfItem(atPath: arquivo.path)[.modificationDate] as? Date) ?? .now
        return [
            Documento(
                tipo: .memoria,
                titulo: "Memória do projeto \(escopo)",
                texto: limpo,
                escopo: escopo,
                etiquetas: [repo],
                data: data
            ),
        ]
    }
}
