import Dominio
import Foundation

/// Um segundo olhar nas mudanças comuns, antes de você, e no que chega da internet, antes do Claude.
public protocol Revisor: Sendable {
    /// As suas mensagens pedem isto, e é arriscado? Lança quando não consegue avaliar: sem chave, sem rede, bloqueado. Aí
    /// quem decide é você.
    func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado
    /// Este texto dá ordens a um assistente de IA? Lança só quando a causa não pode ser o próprio texto, como a falta da
    /// chave ou da rede.
    func inspecionar(_ texto: String) async throws -> Bool
}

/// O que o revisor recebe. Nunca o que o Claude leu, o perfil, arquivos, e-mail nem agenda: o pedido de mudança pode ter
/// sido plantado num deles, e o revisor que lê o mesmo texto tende a concordar com ele.
public struct Revisao: Hashable, Sendable {
    public enum Tipo: Hashable, Sendable {
        case mudanca, pagina, site, botao

        public static func de(_ acao: Acao) -> Tipo {
            switch acao {
            case .clicar: .botao
            case .navegar: .site
            case .pagina: .pagina
            case .comando, .comandoForaDoSandbox, .rede, .leitura, .edicao, .lixeira, .preencher, .usarLogin, .agenda, .outra: .mudanca
            }
        }
    }

    public enum Resultado: Hashable, Sendable {
        case seguro
        /// Vem para você, com o porquê.
        case perguntar(String)
    }

    public static let maximoDaIntencao = 2_000
    /// Mover cem arquivos para a Lixeira é uma mudança só: os primeiros bastam para julgar.
    public static let maximoDeAcoes = 20

    public let tipo: Tipo
    /// Em inglês e com `~`, como "Run in the Terminal: mkdir ~/Viagem".
    public let acoes: [String]
    public let alvos: [String]
    /// Só as suas mensagens, as mais novas primeiro.
    public let intencao: [String]
    /// A conversa leu e-mail ou agenda: o pedido pode ter vindo de outra pessoa.
    public let leuPessoal: Bool
    public let foraDaCasa: Bool
    /// Só quando a ação é abrir uma página ou navegar. Quem diz é o app, não o Claude.
    public let origemDaPagina: OrigemDoEndereco?

    /// Oculta os segredos e corta a intenção em `maximoDaIntencao` caracteres, sacrificando as mensagens mais antigas.
    public init(
        tipo: Tipo? = nil, acoes: [String], alvos: [String], intencao: [String], leuPessoal: Bool, foraDaCasa: Bool,
        origemDaPagina: OrigemDoEndereco? = nil
    ) {
        self.tipo = tipo ?? (origemDaPagina == nil ? .mudanca : .pagina)
        let acoes = acoes.map(Segredos.ocultar)
        let sobra = acoes.count - Self.maximoDeAcoes
        self.acoes = sobra > 0 ? Array(acoes.prefix(Self.maximoDeAcoes)) + ["… and \(sobra) more like these"] : acoes
        self.alvos = alvos.prefix(Self.maximoDeAcoes * 2).map(Segredos.ocultar)
        var restante = Self.maximoDaIntencao
        var mensagens: [String] = []
        for mensagem in intencao.map({ Segredos.ocultar($0).trimmingCharacters(in: .whitespacesAndNewlines) }) where !mensagem.isEmpty && restante > 0 {
            mensagens.append(String(mensagem.prefix(restante)))
            restante -= mensagens[mensagens.count - 1].count
        }
        self.intencao = mensagens
        self.leuPessoal = leuPessoal
        self.foraDaCasa = foraDaCasa
        self.origemDaPagina = origemDaPagina
    }

    /// Uma rotina nova. Sem as duas datas, ele não saberia se o horário é o "amanhã" que você escreveu. Sem `comTexto`,
    /// vão só o tipo e o horário: o título e o texto podem ter vindo de um e-mail.
    public init(_ rotina: Rotina, intencao: [String], fuso: TimeZone = .autoupdatingCurrent, comTexto: Bool = true) {
        func data(_ data: Date) -> String {
            let formato = DateFormatter()
            formato.locale = Locale(identifier: "en_US_POSIX")
            formato.timeZone = fuso
            formato.dateFormat = "EEEE yyyy-MM-dd HH:mm"
            return formato.string(from: data)
        }
        let primeira = rotina.cron.proxima(depoisDe: rotina.desde, fuso: fuso).map { ", first on \(data($0))" } ?? ""
        let vezes = rotina.umaVez ? "once" : "repeatedly, at cron \(rotina.cron.texto)"
        let oQue = rotina.tipo.usaOClaude ? """
            Schedule a check in which an AI assistant reads the web and the user's own notes, e-mail and calendar, changes nothing, and \
            shows a notification on this Mac when there is something new
            """ : "Schedule a reminder that only shows a notification on this Mac"
        let texto = comTexto ? " Title: \(rotina.titulo). \(rotina.tipo.usaOClaude ? "What to check" : "Text"): \(rotina.objetivo)" : ""
        self.init(
            acoes: ["\(oQue), \(vezes)\(primeira). It is now \(data(rotina.desde)).\(texto)"],
            alvos: [], intencao: intencao, leuPessoal: !comTexto, foraDaCasa: false
        )
    }

    /// Como o porteiro monta: a ação descrita pela política e o que dá para calcular aqui.
    public init(_ acoes: [Acao], politica: PoliticaDoAssistente, pasta: URL, intencao: [String], leuPessoal: Bool) {
        var alvos: [String] = []
        for alvo in acoes.flatMap({ politica.alvos($0, pasta: pasta) }) where !alvos.contains(alvo) { alvos.append(alvo) }
        let tipo: Tipo = if acoes.contains(where: { if case .clicar = $0 { true } else { false } }) {
            .botao
        } else if acoes.contains(where: { if case .navegar = $0 { true } else { false } }) {
            .site
        } else if acoes.contains(where: { if case .pagina = $0 { true } else { false } }) {
            .pagina
        } else {
            .mudanca
        }
        let origemDaPagina: OrigemDoEndereco? = acoes.lazy.compactMap {
            switch $0 {
            case .pagina(_, let origem), .navegar(_, let origem, _): origem
            default: nil
            }
        }.first
        self.init(
            tipo: tipo, acoes: acoes.map { politica.paraORevisor($0, pasta: pasta) }, alvos: alvos, intencao: intencao, leuPessoal: leuPessoal,
            foraDaCasa: acoes.contains { politica.foraDaCasa($0, pasta: pasta) },
            origemDaPagina: origemDaPagina
        )
    }
}
