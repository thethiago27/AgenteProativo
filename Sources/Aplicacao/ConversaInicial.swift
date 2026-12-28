import Dominio
import Foundation

/// Um item que o Mac sugere para o perfil. Só entra se você marcar.
public struct Sugestao: Hashable, Identifiable, Sendable {
    public let categoria: Perfil.Categoria
    public let texto: String
    /// De onde, no Mac: "agenda" ou "notas".
    public let fonte: String

    public init(categoria: Perfil.Categoria, texto: String, fonte: String) {
        self.categoria = categoria
        self.texto = texto
        self.fonte = fonte
    }

    public var id: String { "\(fonte)|\(categoria.rawValue)|\(texto)" }

    /// Os tópicos que o `Destilador` tirou das suas notas e conversas com o Claude Code.
    public static func doDestilador(_ markdown: String) -> [Sugestao] {
        Perfil.importar(markdown, em: .now).map { Sugestao(categoria: .trabalho, texto: $0.texto, fonte: "notas") }
    }
}

/// A apresentação: cinco perguntas curtas do app e, depois, o que o Mac já sabe, para você marcar.
public struct ConversaInicial: Sendable {
    public struct Pergunta: Hashable, Identifiable, Sendable {
        public let texto: String
        /// Onde a resposta entra quando não há quem a entenda.
        public let categoria: Perfil.Categoria

        public var id: String { texto }
    }

    public static let perguntas = [
        Pergunta(texto: "Como prefere que eu te chame?", categoria: .gostos),
        Pergunta(texto: "Como é um dia típico seu?", categoria: .rotina),
        Pergunta(texto: "Quem são as pessoas importantes para você?", categoria: .pessoas),
        Pergunta(texto: "Quais são os seus objetivos agora?", categoria: .objetivos),
        Pergunta(texto: "O que te irrita, no trabalho ou fora dele?", categoria: .irritacoes),
    ]

    private let caderno: Caderno
    private let aprendiz: (any Aprendiz)?

    public init(caderno: Caderno, aprendiz: (any Aprendiz)?) {
        self.caderno = caderno
        self.aprendiz = aprendiz
    }

    /// Devolve o que entrou no perfil.
    public func responder(_ pergunta: Pergunta, com resposta: String) async throws -> [Perfil.Anotacao] {
        let resposta = resposta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !resposta.isEmpty else { return [] }
        var fatos: [Perfil.Fato] = []
        if let aprendiz {
            do {
                fatos = try await aprendiz.aprender(de: [resposta], pergunta: pergunta.texto, perfil: caderno.atual())
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                fatos = []
            }
        }
        // Você respondeu a uma pergunta direta: sem quem entenda a resposta, ela vale como você escreveu.
        if fatos.isEmpty { fatos = [Perfil.Fato(categoria: pergunta.categoria, texto: resposta)] }
        return try await caderno.anotar(fatos, origem: .conversaInicial)
    }

    /// Só o que você marcou. Devolve quantos entraram: o que o perfil já tinha fica de fora.
    public func aceitar(_ sugestoes: [Sugestao]) async throws -> Int {
        var entraram = 0
        for sugestao in sugestoes {
            do {
                if try await caderno.acrescentar(sugestao.texto, em: sugestao.categoria, origem: .doMac(fonte: sugestao.fonte)) != nil {
                    entraram += 1
                }
            } catch is Perfil.ItemGrande {
                continue
            }
        }
        return entraram
    }
}

/// O que se repete na sua agenda vira sugestão de rotina, e quem aparece com frequência, de pessoa.
public enum SugestoesDaAgenda {
    public static let dias = 90
    /// Sem a marca de repetição, um título precisa aparecer isso tudo para contar como rotina.
    static let vezesParaRotina = 4
    static let vezesParaPessoa = 3
    static let maximoPorTipo = 8

    public static func sugerir(_ compromissos: [Compromisso], calendario: Calendar = .current) -> [Sugestao] {
        rotina(compromissos, calendario) + pessoas(compromissos)
    }

    private static func rotina(_ compromissos: [Compromisso], _ calendario: Calendar) -> [Sugestao] {
        let porTitulo = Dictionary(grouping: compromissos.filter { !limpo($0.titulo).isEmpty }) { chave($0.titulo) }
        let repetidos = porTitulo.values.filter { grupo in grupo.contains(where: \.repete) || grupo.count >= vezesParaRotina }
        return repetidos.sorted { ($0.count, chave($1[0].titulo)) > ($1.count, chave($0[0].titulo)) }.prefix(maximoPorTipo).map { grupo in
            let dias = Set(grupo.map { calendario.component(.weekday, from: $0.inicio) })
            let horas = grupo.filter { !$0.diaInteiro }.map { hora($0.inicio, calendario) }
            let horario = maisComum(horas).map { " às \($0)" } ?? ""
            return Sugestao(categoria: .rotina, texto: "\(quando(dias))\(horario): \(limpo(grupo[0].titulo))", fonte: "agenda")
        }
    }

    private static func pessoas(_ compromissos: [Compromisso]) -> [Sugestao] {
        var vezes: [String: (nome: String, titulos: [String])] = [:]
        for compromisso in compromissos {
            for nome in Set(compromisso.participantes.map(limpo)) where !nome.isEmpty {
                vezes[chave(nome), default: (nome, [])].titulos.append(limpo(compromisso.titulo))
            }
        }
        return vezes.values.filter { $0.titulos.count >= vezesParaPessoa }
            .sorted { ($0.titulos.count, $1.nome) > ($1.titulos.count, $0.nome) }
            .prefix(maximoPorTipo)
            .map { pessoa in
                let como = maisComum(pessoa.titulos.filter { !$0.isEmpty }).map { ", como \"\($0)\"" } ?? ""
                return Sugestao(categoria: .pessoas, texto: "\(pessoa.nome): aparece em \(pessoa.titulos.count) compromissos\(como)", fonte: "agenda")
            }
    }

    /// Os dias da semana do Calendar: 1 é domingo.
    private static func quando(_ dias: Set<Int>) -> String {
        let nomes = [1: "domingo", 2: "segunda", 3: "terça", 4: "quarta", 5: "quinta", 6: "sexta", 7: "sábado"]
        if dias.count >= 6 { return "Todo dia" }
        if dias == [2, 3, 4, 5, 6] { return "De segunda a sexta" }
        if dias.count == 1, let dia = dias.first, let nome = nomes[dia] { return (dia == 1 || dia == 7 ? "Todo " : "Toda ") + nome }
        let plurais = dias.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.compactMap { nomes[$0].map { $0 + "s" } }
        return "Às " + (plurais.count > 1 ? plurais.dropLast().joined(separator: ", ") + " e " + plurais.last! : plurais.joined())
    }

    private static func hora(_ data: Date, _ calendario: Calendar) -> String {
        let partes = calendario.dateComponents([.hour, .minute], from: data)
        let (hora, minuto) = (partes.hour ?? 0, partes.minute ?? 0)
        return minuto == 0 ? "\(hora)h" : String(format: "%dh%02d", hora, minuto)
    }

    private static func maisComum(_ valores: [String]) -> String? {
        Dictionary(grouping: valores, by: { $0 }).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }

    /// Convites são escritos por outras pessoas: sem endereço completo, sem segredo, em uma linha.
    private static func limpo(_ texto: String) -> String {
        Segredos.ocultar(Links.soSite(texto)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func chave(_ texto: String) -> String {
        limpo(texto).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
    }
}
