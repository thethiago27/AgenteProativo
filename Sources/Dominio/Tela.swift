import Foundation

/// O que dá para dizer de uma janela sem copiar o que está escrito nela.
public enum AtividadeNaTela: String, Codable, CaseIterable, Sendable {
    case programando, escrevendo, lendo, conversando, reuniao, planilha, desenhando, navegando, video, outra

    public var rotulo: String {
        switch self {
        case .programando: "programando"
        case .escrevendo: "escrevendo"
        case .lendo: "lendo"
        case .conversando: "conversando"
        case .reuniao: "em reunião"
        case .planilha: "em uma planilha"
        case .desenhando: "desenhando"
        case .navegando: "navegando"
        case .video: "vendo um vídeo"
        case .outra: "usando"
        }
    }

    /// Para "entre escrever e programar".
    var verbo: String {
        switch self {
        case .programando: "programar"
        case .escrevendo: "escrever"
        case .lendo: "ler"
        case .conversando: "conversar"
        case .reuniao: "fazer reuniões"
        case .planilha: "mexer em planilhas"
        case .desenhando: "desenhar"
        case .navegando: "navegar"
        case .video: "ver vídeos"
        case .outra: "fazer outras coisas"
        }
    }
}

/// A janela em uso, antes de olhar para ela. O título decide se dá para olhar e nunca é guardado.
public struct JanelaDaFrente: Hashable, Sendable {
    /// O número da janela no sistema. É esta que se captura, mesmo que outra venha para a frente nesse meio-tempo.
    public let id: UInt32
    public let app: String
    public let pacote: String
    public let titulo: String
    /// Há quantos segundos ninguém mexe no teclado nem no mouse.
    public let parada: TimeInterval
    public let bloqueada: Bool
    public let poucaEnergia: Bool

    public init(id: UInt32, app: String, pacote: String, titulo: String, parada: TimeInterval = 0, bloqueada: Bool = false, poucaEnergia: Bool = false) {
        self.id = id
        self.app = app
        self.pacote = pacote
        self.titulo = titulo
        self.parada = parada
        self.bloqueada = bloqueada
        self.poucaEnergia = poucaEnergia
    }
}

/// O que o modelo do Mac disse de uma janela, já limpo. É tudo o que sai de quem captura: a imagem não vem junto.
public struct LeituraDaTela: Hashable, Sendable {
    public static let maximoDoAssunto = 48
    public static let maximoDoResumo = 140

    public let atividade: AtividadeNaTela
    public let assunto: String
    public let resumo: String
    /// A pessoa parece presa num erro.
    public let travada: Bool

    public init(atividade: AtividadeNaTela, assunto: String, resumo: String, travada: Bool) {
        self.atividade = atividade
        self.assunto = Self.limpar(assunto, Self.maximoDoAssunto)
        self.resumo = Self.limpar(resumo, Self.maximoDoResumo)
        self.travada = travada
    }

    /// O filtro da Apple não quis descrever a janela. Fica só o app.
    public static func soOApp(_ app: String) -> LeituraDaTela {
        LeituraDaTela(atividade: .outra, assunto: "", resumo: "Usando \(app).", travada: false)
    }

    // 5 dígitos ou mais, mesmo com pontos e traços no meio: documento, conta, telefone, valor grande. Um ano passa.
    private static let numeros = try! NSRegularExpression(pattern: #"\d(?:[\s.,/-]?\d){4,}"#)
    private static let emails = try! NSRegularExpression(pattern: #"[^\s@<>"']+@[^\s@<>"']+\.[^\s@<>"']+"#)

    /// O modelo é instruído a não copiar nada disto. Aqui é a rede embaixo dele.
    static func limpar(_ texto: String, _ maximo: Int) -> String {
        var limpo = Segredos.ocultar(Links.soSite(texto))
        for (expressao, marca) in [(emails, "[e-mail]"), (numeros, "[número]")] {
            limpo = expressao.stringByReplacingMatches(in: limpo, range: NSRange(limpo.startIndex..., in: limpo), withTemplate: marca)
        }
        limpo = limpo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return limpo.count <= maximo ? limpo : String(limpo.prefix(maximo - 1)) + "…"
    }
}

/// Quando não olhar. Só regras em código, conferidas antes de qualquer captura.
public enum DiscricaoDaTela {
    public enum Motivo: Hashable, Sendable {
        case bloqueada, parada, poucaEnergia, janelaPrivada
        case appFechado(String)

        public var texto: String {
            switch self {
            case .bloqueada: "A tela está bloqueada."
            case .parada: "Ninguém mexeu no Mac nos últimos minutos."
            case .poucaEnergia: "O Mac está no Modo Pouca Energia."
            case .janelaPrivada: "A janela da frente é privada."
            case .appFechado(let app): "\(app) está na lista do que ele não olha."
            }
        }
    }

    /// Depois disto sem teclado nem mouse, a pessoa saiu.
    public static let paradaDemais: TimeInterval = 180

    /// Senhas e chaves. Não dá para tirar da lista.
    public static let sempreFechados: Set<String> = [
        "com.apple.passwords", "com.apple.keychainaccess", "com.apple.loginwindow", "com.apple.securityagent",
        "com.apple.screensaver.engine", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
        "com.dashlane.dashlanephonefinal", "com.lastpass.lastpassmacdesktop", "org.keepassxc.keepassxc", "me.proton.pass.electron",
        "com.apple.wallet",
        // O próprio app: o que está nas conversas ele já tem, e olhá-las faria dele parte da sua rotina.
        "io.github.thethiago27.agente-proativo",
    ]

    /// Nem todo navegador põe isto no título. É uma ajuda, e não uma garantia: o guia diz isso.
    private static let marcasDePrivada = ["navegação privada", "private browsing", "anônima", "anônimo", "incognito", "inprivate"]

    public static func fechado(_ pacote: String, _ naoOlhar: Set<String>) -> Bool {
        let pacote = pacote.lowercased()
        return sempreFechados.contains(pacote) || naoOlhar.contains { $0.lowercased() == pacote }
    }

    /// Nulo quando dá para olhar.
    public static func motivo(para janela: JanelaDaFrente, naoOlhar: Set<String>) -> Motivo? {
        if janela.bloqueada { return .bloqueada }
        if janela.parada >= paradaDemais { return .parada }
        if janela.poucaEnergia { return .poucaEnergia }
        if fechado(janela.pacote, naoOlhar) { return .appFechado(janela.app) }
        let titulo = janela.titulo.lowercased()
        return marcasDePrivada.contains(where: titulo.contains) ? .janelaPrivada : nil
    }
}
