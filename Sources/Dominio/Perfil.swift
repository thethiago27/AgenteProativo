import Foundation

public enum Perfil {
    /// A lista de fontes é para você conferir, não para o agente: ela tem caminhos do seu computador.
    public static func paraOAgente(_ perfil: String) -> String {
        let semFontes = perfil.components(separatedBy: "\n## Fontes").first ?? perfil
        return semFontes.replacingOccurrences(of: #"( ?\[\d+\])+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
