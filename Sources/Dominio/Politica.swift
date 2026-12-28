import Foundation

/// Um botão ou Enter numa página do Chrome do assistente, sem nenhum valor de campo.
public struct BotaoNaPagina: Hashable, Sendable {
    public static let maximoDoRotulo = 120
    public static let maximoDoTitulo = 200
    public static let maximoDeCampos = 10
    public static let maximoDoCampo = 60

    public let rotulo: String
    public let site: String
    public let titulo: String?
    public let camposDoFormulario: [String]
    public let enter: Bool

    public init(rotulo: String, site: String, titulo: String? = nil, camposDoFormulario: [String] = [], enter: Bool = false) {
        self.rotulo = String(rotulo.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.maximoDoRotulo))
        self.site = Site.normalizado(site)
        let tituloLimpo = titulo.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") } ?? ""
        self.titulo = tituloLimpo.isEmpty ? nil : String(tituloLimpo.prefix(Self.maximoDoTitulo))
        self.camposDoFormulario = camposDoFormulario
            .map { String($0.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.maximoDoCampo)) }
            .filter { !$0.isEmpty }
            .prefix(Self.maximoDeCampos)
            .map { $0 }
        self.enter = enter
    }
}

/// O que o Claude pediu para fazer.
public enum Acao: Hashable, Sendable {
    case comando(String)
    /// O comando pediu para rodar sem o sandbox: sem limite de escrita nem de rede.
    case comandoForaDoSandbox(String)
    /// Um comando, dentro do sandbox, quer alcançar um domínio fora da lista.
    case rede(host: String)
    case leitura(caminho: String)
    case edicao(caminho: String)
    /// Mover para a Lixeira, de onde dá para recuperar. Só o assistente faz.
    case lixeira(caminho: String)
    /// Abrir uma página da internet pelo app. Só o assistente faz.
    case pagina(endereco: String, origem: OrigemDoEndereco)
    /// Abrir um endereço no Chrome do assistente. Só o assistente faz.
    case navegar(endereco: String, origem: OrigemDoEndereco, siteNovo: Bool)
    /// Clicar num botão ou apertar Enter no Chrome do assistente. Só o assistente faz.
    case clicar(BotaoNaPagina)
    /// Preencher um campo no Chrome do assistente. Só o assistente faz.
    case preencher(site: String, campo: String, texto: String)
    /// Entrar num site com um login salvo pela pessoa. Só o assistente faz.
    case usarLogin(nome: String, site: String, email: String)
    /// Criar, mudar ou apagar um evento no Calendário do Mac. Só o assistente faz.
    case agenda(MudancaNaAgenda)
    case outra(ferramenta: String)

    /// Texto exato usado para lembrar aprovações. Comandos parecidos contam separado.
    public var assinatura: String {
        switch self {
        case .comando(let texto): "comando:\(texto)"
        case .comandoForaDoSandbox(let texto): "fora:\(texto)"
        case .rede(let host): "rede:\(host)"
        case .leitura(let caminho): "leitura:\(caminho)"
        case .edicao(let caminho): "edicao:\(caminho)"
        case .lixeira(let caminho): "lixeira:\(caminho)"
        case .pagina(let endereco, _): "pagina:\(endereco)"
        case .navegar(let endereco, _, _): "navegar:\(endereco)"
        case .clicar(let botao): "clicar:\(botao.site):\(botao.enter ? "enter:" : "")\(botao.rotulo)"
        case .preencher(let site, let campo, let texto): "preencher:\(Site.normalizado(site)):\(campo):\(texto)"
        case .usarLogin(_, let site, let email): "login:\(Site.normalizado(site)):\(email)"
        case .agenda(let mudanca): "agenda:\(mudanca.tipo.rawValue):\(mudanca.resumo)"
        case .outra(let ferramenta): "ferramenta:\(ferramenta)"
        }
    }

    public var descricao: String {
        switch self {
        case .comando(let texto): texto
        case .comandoForaDoSandbox(let texto): "\(texto) (fora do sandbox)"
        case .rede(let host): "Acessar \(host)"
        case .leitura(let caminho): "Ler \(caminho)"
        case .edicao(let caminho): "Editar \(caminho)"
        case .lixeira(let caminho): "Mover \(caminho) para a Lixeira"
        case .pagina(let endereco, _): "Abrir \(endereco)"
        case .navegar(let endereco, _, _): "Abrir \(endereco) no Chrome do assistente"
        case .clicar(let botao):
            botao.enter ? "Apertar Enter em “\(botao.rotulo)” em \(botao.site)" : "Clicar em “\(botao.rotulo)” em \(botao.site)"
        case .preencher(let site, let campo, let texto):
            "Escrever “\(Self.resumoDeTexto(texto))” no campo “\(campo)” de \(Site.normalizado(site))"
        case .usarLogin(let nome, let site, let email):
            "Entrar em \(Site.normalizado(site)) como \(email), com o login “\(nome)”"
        case .agenda(let mudanca): mudanca.resumo
        case .outra(let ferramenta): "Usar \(ferramenta)"
        }
    }

    static func resumoDeTexto(_ texto: String) -> String {
        let limpo = texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return limpo.count > 80 ? String(limpo.prefix(80)) + "…" : limpo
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
        // O sandbox é a barreira da tarefa: sem ele, nem com aprovação.
        case .comandoForaDoSandbox: Veredito.negar("Comando fora do sandbox não é permitido ao agente")
        case .rede(let host): Veredito.negar("\(host) não está nos domínios liberados")
        case .leitura(let caminho): avaliarLeitura(caminho, pasta: pasta)
        case .edicao(let caminho): avaliarEdicao(caminho, pasta: pasta)
        case .lixeira: Veredito.negar("A Lixeira não faz parte das ferramentas do agente")
        case .pagina: Veredito.negar("A internet não faz parte das ferramentas do agente")
        case .navegar, .clicar, .preencher, .usarLogin: Veredito.negar("O navegador do assistente não faz parte das ferramentas do agente")
        case .agenda: Veredito.negar("A agenda não faz parte das ferramentas do agente")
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

    static func pareceSegredo(_ caminho: String) -> Bool {
        let nome = (caminho as NSString).lastPathComponent.lowercased()
        if [".env.example", ".env.sample", ".env.template"].contains(nome) { return false }
        return nome == ".env" || nome.hasPrefix(".env.") || nome.hasSuffix(".pem") || nome.hasSuffix(".p12")
            || nome.hasPrefix("id_rsa") || nome.hasPrefix("id_ed25519")
    }
}
