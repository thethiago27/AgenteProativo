import Aplicacao
import Foundation

/// O que chegou em Downloads e na Mesa. Só lista os nomes: nenhum arquivo é aberto.
///
/// O macOS pergunta a você na primeira vez que o app olha cada pasta.
public struct ArquivosNovos: Sendable {
    private let pastas: [(nome: String, url: URL)]
    /// Downloads que ainda não terminaram.
    private static let pelaMetade: Set<String> = ["crdownload", "download", "part", "partial", "tmp"]

    public init(casa: URL = URL(fileURLWithPath: NSHomeDirectory())) {
        pastas = [("Downloads", casa.appendingPathComponent("Downloads")), ("Mesa", casa.appendingPathComponent("Desktop"))]
    }

    /// Do mais novo para o mais antigo. Uma pasta que não dá para ler fica de fora, e só falha se nenhuma der.
    public func desde(_ data: Date) throws -> [ArquivoNovo] {
        // A data de criação de um arquivo baixado pode ser a de quando ele foi feito. Nem todo disco guarda a de chegada.
        let campos: Set<URLResourceKey> = [.addedToDirectoryDateKey, .creationDateKey]
        var achados: [(quando: Date, arquivo: ArquivoNovo)] = []
        var falha: (any Error)?
        var lidas = 0
        for pasta in pastas {
            do {
                for url in try FileManager.default.contentsOfDirectory(at: pasta.url, includingPropertiesForKeys: Array(campos), options: .skipsHiddenFiles) {
                    guard !Self.pelaMetade.contains(url.pathExtension.lowercased()), let valores = try? url.resourceValues(forKeys: campos),
                          let quando = valores.addedToDirectoryDate ?? valores.creationDate, quando >= data
                    else { continue }
                    achados.append((quando, ArquivoNovo(nome: url.lastPathComponent, pasta: pasta.nome)))
                }
                lidas += 1
            } catch { falha = error }
        }
        if lidas == 0, let falha { throw falha }
        return achados.sorted { $0.quando > $1.quando }.map(\.arquivo)
    }
}
