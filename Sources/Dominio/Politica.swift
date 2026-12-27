import Foundation

/// O que o Claude pediu para fazer.
public enum Acao: Hashable, Sendable {
    case comando(String)
    case leitura(caminho: String)
    case edicao(caminho: String)
    case outra(ferramenta: String)

    /// Texto exato usado para lembrar aprovações. Comandos parecidos contam separado.
    public var assinatura: String {
        switch self {
        case .comando(let texto): "comando:\(texto)"
        case .leitura(let caminho): "leitura:\(caminho)"
        case .edicao(let caminho): "edicao:\(caminho)"
        case .outra(let ferramenta): "ferramenta:\(ferramenta)"
        }
    }

    public var descricao: String {
        switch self {
        case .comando(let texto): texto
        case .leitura(let caminho): "Ler \(caminho)"
        case .edicao(let caminho): "Editar \(caminho)"
        case .outra(let ferramenta): "Usar \(ferramenta)"
        }
    }
}

public enum Veredito: Hashable, Sendable {
    case permitir
    case perguntar(String)
    case negar(String)
}

/// Decide em código, fora do prompt, o que o agente faz sozinho.
///
/// Isto reduz perguntas e erros, mas não é a barreira de segurança: `npm test` executa código
/// que o próprio agente pode ter editado. A barreira é o sandbox, somado ao fato de que só o
/// app tem o token do GitHub e só ele faz push.
public struct PoliticaDeAutonomia: Sendable {
    public var aprovacoesParaConfiar: Int
    public var maximoDeArquivos: Int

    public init(aprovacoesParaConfiar: Int = 10, maximoDeArquivos: Int = 30) {
        self.aprovacoesParaConfiar = aprovacoesParaConfiar
        self.maximoDeArquivos = maximoDeArquivos
    }

    public func avaliar(_ acao: Acao, pasta: URL, aprovacoes: Int) -> Veredito {
        let veredito = switch acao {
        case .comando(let texto): AnalisadorDeComando.avaliar(texto, pasta: pasta)
        case .leitura(let caminho): avaliarLeitura(caminho, pasta: pasta)
        case .edicao(let caminho): avaliarEdicao(caminho, pasta: pasta)
        case .outra(let ferramenta): Veredito.negar("\(ferramenta) não faz parte das ferramentas do agente")
        }
        // Só o que é "perguntar" pode virar automático. "Negar" nunca muda.
        if case .perguntar = veredito, aprovacoes >= aprovacoesParaConfiar { return .permitir }
        return veredito
    }

    /// Última conferência antes do push, sobre os arquivos que de fato mudaram.
    public func avaliarPublicacao(_ arquivos: [String]) -> Veredito {
        if arquivos.count > maximoDeArquivos {
            return .negar("\(arquivos.count) arquivos alterados, o máximo é \(maximoDeArquivos)")
        }
        if let segredo = arquivos.first(where: Self.pareceSegredo) {
            return .negar("\(segredo) pode conter segredo")
        }
        let fluxos = arquivos.filter { $0.hasPrefix(".github/") }
        if !fluxos.isEmpty {
            return .perguntar("Altera a automação do GitHub: \(fluxos.joined(separator: ", "))")
        }
        return .permitir
    }

    private func avaliarLeitura(_ caminho: String, pasta: URL) -> Veredito {
        Caminhos.relativo(caminho, a: pasta) == nil ? .negar("Fora da pasta da tarefa") : .permitir
    }

    private func avaliarEdicao(_ caminho: String, pasta: URL) -> Veredito {
        guard let relativo = Caminhos.relativo(caminho, a: pasta) else { return .negar("Fora da pasta da tarefa") }
        if relativo == ".git" || relativo.hasPrefix(".git/") { return .negar("Controle interno do git") }
        if Self.pareceSegredo(relativo) { return .negar("Pode conter segredo") }
        return .permitir
    }

    private static func pareceSegredo(_ caminho: String) -> Bool {
        let nome = (caminho as NSString).lastPathComponent.lowercased()
        if [".env.example", ".env.sample", ".env.template"].contains(nome) { return false }
        return nome == ".env" || nome.hasPrefix(".env.") || nome.hasSuffix(".pem") || nome.hasSuffix(".p12")
            || nome.hasPrefix("id_rsa") || nome.hasPrefix("id_ed25519")
    }
}
