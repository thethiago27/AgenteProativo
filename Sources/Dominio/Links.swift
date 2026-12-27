import Foundation

/// Links de convites e e-mails levam senha de reunião, redefinição de senha e rastreio no endereço.
public enum Links {
    private static let expressao = try! NSRegularExpression(
        pattern: #"\b(?:https?://|www\.)(?:[^\s/@<>"'()\[\]]+@)?([^\s/:?#<>"'()\[\],;]+)[^\s<>"'\]]*"#, options: .caseInsensitive
    )

    /// Fica só o endereço do site: `https://zoom.us/j/1?pwd=abc` vira `zoom.us`.
    public static func soSite(_ texto: String) -> String {
        expressao.stringByReplacingMatches(in: texto, range: NSRange(texto.startIndex..., in: texto), withTemplate: "$1")
    }
}
