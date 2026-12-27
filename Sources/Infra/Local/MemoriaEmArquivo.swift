import Aplicacao
import Dominio
import Foundation

/// Um arquivo JSON com gravação atômica. Para um usuário e uma máquina, é o bastante.
public struct MemoriaEmArquivo: Memoria {
    private let arquivo: URL

    public init(arquivo: URL) { self.arquivo = arquivo }

    public func carregar() throws -> Estado {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Estado() }
        return try JSONDecoder().decode(Estado.self, from: Data(contentsOf: arquivo))
    }

    public func salvar(_ estado: Estado) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(estado).write(to: arquivo, options: .atomic)
    }
}
