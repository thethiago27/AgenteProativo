import Foundation

/// O endereço que mostra uma conversa no app: `agenteproativo://conversa/ID`. O `empacotar.sh` o registra no macOS.
///
/// Qualquer site pode chamá-lo, por isso ele só escolhe o que aparece na tela.
public enum LinkDoApp {
    public static let esquema = "agenteproativo"
    /// O que a janela Conversar atende.
    public static let conversa = "conversa"

    public static func abrir(_ id: Chat.ID) -> URL { URL(string: "\(esquema)://\(conversa)/\(id.uuidString)")! }

    /// Nulo quando não é o endereço de uma conversa.
    public static func conversa(em url: URL) -> Chat.ID? {
        guard url.scheme?.lowercased() == esquema, url.host()?.lowercased() == conversa else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }
}
