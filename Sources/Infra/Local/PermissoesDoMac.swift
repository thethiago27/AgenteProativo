import Foundation

/// As pastas que o macOS só abre com a sua permissão.
public enum PermissoesDoMac {
    public enum Situacao: Hashable, Sendable {
        case liberada, negada, ausente
    }

    /// O macOS não diz antes se uma pasta está liberada. Só dá para saber olhando, e na primeira vez ele pergunta a você.
    public static func pastas(casa: URL = URL(fileURLWithPath: NSHomeDirectory())) -> [(nome: String, situacao: Situacao)] {
        [("Downloads", "Downloads"), ("Mesa", "Desktop"), ("Documentos", "Documents")].map { nome, pasta in
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: casa.appendingPathComponent(pasta).path)
                return (nome, .liberada)
            } catch CocoaError.fileReadNoSuchFile {
                return (nome, .ausente)
            } catch {
                return (nome, .negada)
            }
        }
    }
}
