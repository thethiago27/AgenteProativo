import Foundation

/// Os endereços que mostram algo no app: `agenteproativo://conversa/ID`, `agenteproativo://feed` e `agenteproativo://espaco`. O
/// `empacotar.sh` os registra no macOS.
///
/// Qualquer site pode chamá-los, por isso eles só escolhem o que aparece na tela.
public enum LinkDoApp {
    public static let esquema = "agenteproativo"
    /// O que a janela Conversar atende.
    public static let conversa = "conversa"
    /// O Feed, na mesma janela.
    public static let feed = "feed"
    public static let abrirFeed = URL(string: "\(esquema)://\(feed)")!
    /// O Espaço, também nela.
    public static let espaco = "espaco"
    public static let abrirEspaco = URL(string: "\(esquema)://\(espaco)")!

    public static func abrir(_ id: Chat.ID) -> URL { URL(string: "\(esquema)://\(conversa)/\(id.uuidString)")! }

    /// Nulo quando não é o endereço de uma conversa.
    public static func conversa(em url: URL) -> Chat.ID? {
        guard url.scheme?.lowercased() == esquema, url.host()?.lowercased() == conversa else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    public static func feed(em url: URL) -> Bool { url.scheme?.lowercased() == esquema && url.host()?.lowercased() == feed }

    public static func espaco(em url: URL) -> Bool { url.scheme?.lowercased() == esquema && url.host()?.lowercased() == espaco }
}
