#if canImport(Network) && canImport(CryptoKit) && canImport(Security)
import Aplicacao
import Dominio
import Foundation

/// As contas do Gmail ligadas neste Mac. Quais são e como entrar nelas fica no Keychain.
public enum ContasGmail {
    /// Onde se cria o acesso, já com as APIs do Gmail escolhidas.
    public static let criarCliente = URL(string: "https://console.cloud.google.com/auth/overview/personal?apis=ws,wsmcp")!

    /// Não lê segredo nenhum, então o macOS não pergunta nada.
    public static func ligadas() -> [String] { CofreDeToken.contasGoogle() }

    /// Abre o navegador e espera a permissão. Devolve de quem é a conta.
    public static func conectar(json: Data, abrir: @escaping @Sendable (URL) async -> Void) async throws -> String {
        let credencial = try await LoginGoogle(abrir: abrir).entrar(ClienteOAuth(json: json))
        try CofreDeToken.guardar(credencial)
        return credencial.conta
    }

    /// Com o mesmo cliente de antes, sem pedir o JSON outra vez.
    public static func reconectar(_ conta: String, abrir: @escaping @Sendable (URL) async -> Void) async throws {
        let nova = try await LoginGoogle(abrir: abrir).entrar(CofreDeToken.google(conta).cliente)
        guard nova.conta == conta else {
            _ = await LoginGoogle.revogar(nova)
            throw ErroDeLogin("Você entrou com outra conta. Escolha \(conta).")
        }
        try CofreDeToken.guardar(nova)
    }

    /// Apaga tudo desta conta no Mac e devolve o acesso ao Google. Falso se o Google não confirmou.
    public static func desconectar(_ conta: String, indice: any Indice) async throws -> Bool {
        try await indice.esquecer(fonte: FonteGmail.nome(conta))
        let lista = FonteGmail.arquivo(conta, em: pasta)
        if FileManager.default.fileExists(atPath: lista.path) { try FileManager.default.removeItem(at: lista) }
        // O Keychain por último: se algo falhar antes, a conta continua na tela e dá para tentar de novo.
        let revogado = if let credencial = try? CofreDeToken.google(conta) { await LoginGoogle.revogar(credencial) } else { false }
        try await CofreDeToken.apagarGoogle(conta)
        return revogado
    }

    public static func fontes(anotador: (any Anotador)? = nil) -> [any FonteDeConhecimento] {
        ligadas().map { conta in
            guard let credencial = try? CofreDeToken.google(conta) else { return SemAcesso(nome: FonteGmail.nome(conta)) }
            return FonteGmail(
                conta: conta,
                cliente: ClienteMCPGmail(acesso: AcessoGoogle(credencial), conta: conta, anotador: anotador),
                arquivo: FonteGmail.arquivo(conta, em: pasta)
            )
        }
    }

    /// Quantas conversas a conta tem para indexar. Nulo antes da primeira lista.
    public static func conversas(_ conta: String) -> Int? { ListaDoGmail.ler(FonteGmail.arquivo(conta, em: pasta))?.conversas.count }

    public static func nomeDaFonte(_ conta: String) -> String { FonteGmail.nome(conta) }

    private static var pasta: URL { Configuracao.pasta.appendingPathComponent("conhecimento") }

    /// O Keychain negou a leitura. O que já foi indexado fica.
    private struct SemAcesso: FonteDeConhecimento {
        let nome: String
        func origens() async throws -> [Origem] { throw FonteIndisponivel("o Keychain não liberou o acesso desta conta") }
        func documentos(de origem: Origem) async throws -> [Documento] { [] }
    }
}
#endif
