import Foundation

/// Deixa de um e-mail só o que foi escrito nele: sem a mensagem respondida, a assinatura, o endereço
/// completo dos links e os códigos de verificação.
public enum LimpezaDeEmail {
    public static let codigo = "[código]"
    /// Um boletim enorme não pode ocupar o índice sozinho.
    private static let maximo = 20_000

    public static func assunto(_ texto: String) -> String {
        semCodigos(Links.soSite(visivel(texto)), contexto: texto).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// O assunto entra porque é nele que costuma estar escrito que o número do corpo é um código.
    public static func corpo(_ texto: String, assunto: String) -> String {
        let linhas = visivel(texto).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let proprio = semAssinatura(semCitacao(linhas)).joined(separator: "\n")
        let limpo = semCodigos(semEnderecos(proprio), contexto: assunto)
            .replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return String(limpo.prefix(maximo))
    }

    // MARK: Caracteres

    /// Boletins enchem a prévia com caracteres que não aparecem na tela.
    private static let invisiveis: Set<Unicode.Scalar> = [
        "\u{00AD}", "\u{034F}", "\u{061C}", "\u{180E}", "\u{200B}", "\u{200C}", "\u{200E}", "\u{200F}", "\u{2060}", "\u{FEFF}",
    ]

    private static func visivel(_ texto: String) -> String {
        var escalares = String.UnicodeScalarView()
        for escalar in texto.replacing("\r\n", with: "\n").unicodeScalars where !invisiveis.contains(escalar) {
            escalares.append(escalar == "\u{00A0}" ? " " : escalar == "\r" ? "\n" : escalar)
        }
        return String(escalares)
    }

    // MARK: Mensagem respondida

    private static let atribuicao = regra(#"^(?:Em|On|El|Le)\b.{5,300}\b(?:escreveu|wrote|escribió|a écrit)\s*:$"#)
    private static let original = regra(#"^-{2,}\s*(?:Mensagem original|Original Message)\s*-{2,}$"#)
    private static let encaminhada = regra(#"^-{2,}\s*(?:Mensagem encaminhada|Forwarded message)\s*-{2,}$"#)
    private static let remetente = regra(#"^[*_]*(?:De|From)\s*:"#)
    private static let envio = regra(#"^[*_]*(?:Enviad[ao](?: em)?|Sent|Data|Date)\s*:"#)

    private static func semCitacao(_ linhas: [String]) -> [String] {
        var resto: [String] = []
        var i = 0
        while i < linhas.count {
            if let depois = fimDaAtribuicao(linhas, em: i) {
                // Com ">" dá para tirar só a citação: há quem responda embaixo dela.
                guard linhas[depois...].first(where: { !$0.isEmpty })?.hasPrefix(">") == true else { break }
                i = depois
                continue
            }
            if bate(original, linhas[i]) || comecaCitacaoDoOutlook(linhas, em: i, antes: resto) { break }
            if !linhas[i].hasPrefix(">") { resto.append(linhas[i]) }
            i += 1
        }
        // Só havia citação: melhor ela do que nada.
        guard resto.contains(where: { !$0.isEmpty }) else {
            return linhas.map { String($0.drop { $0 == ">" || $0 == " " }) }
        }
        return resto
    }

    /// "Em qui., 3 de dez. de 2026, Ana <ana@x.com> escreveu:" costuma vir quebrado em duas ou três linhas.
    private static func fimDaAtribuicao(_ linhas: [String], em i: Int) -> Int? {
        for quantas in 1...3 where i + quantas <= linhas.count {
            if bate(atribuicao, linhas[i..<(i + quantas)].joined(separator: " ")) { return i + quantas }
        }
        return nil
    }

    private static func comecaCitacaoDoOutlook(_ linhas: [String], em i: Int, antes: [String]) -> Bool {
        guard bate(remetente, linhas[i]), linhas[(i + 1)...].prefix(4).contains(where: { bate(envio, $0) }) else { return false }
        // Num encaminhamento, o que interessa é justamente o que vem depois.
        return antes.last(where: { !$0.isEmpty }).map { !bate(encaminhada, $0) } ?? false
    }

    // MARK: Assinatura

    private static let aparelho = regra(
        #"^(?:Enviad[ao] d[eo] (?:meu|minha|Outlook|Yahoo|Gmail|Mail)\b.{0,60}|Sent from (?:my|Outlook|Yahoo|Mail)\b.{0,60}|(?:Obter o|Obtenha o|Get) Outlook (?:para|for) .{2,20})$"#
    )

    private static func semAssinatura(_ linhas: [String]) -> [String] {
        var linhas = linhas.filter { !bate(aparelho, $0) }
        if let corte = linhas.lastIndex(of: "--"), linhas[..<corte].contains(where: { !$0.isEmpty }),
           // Um "--" seguido de muito texto é um separador, não uma assinatura.
           linhas[corte...].count(where: { !$0.isEmpty }) <= 12 {
            linhas = Array(linhas[..<corte])
        }
        return linhas
    }

    // MARK: Links

    private static let imagem = regra(#"!\[[^\]]*\]\([^)]*\)"#)
    private static let ligacao = regra(#"\[([^\]]*)\]\((?:https?:|mailto:|www\.)[^)]*\)"#)

    private static func semEnderecos(_ texto: String) -> String {
        Links.soSite(trocar(ligacao, em: trocar(imagem, em: texto, por: ""), por: "$1"))
    }

    // MARK: Códigos de verificação

    private static let falaDeCodigo = regra([
        #"c[óo]digo\s+(?:\w+\s+){0,3}(?:verifica|seguran|acesso|login|autentica|autoriza|ativa|uso)\w*"#,
        #"(?:verification|security|login|log-in|sign-in|access|authentication|one-time|single-use|activation|2fa|mfa)\s+(?:\w+\s+)?(?:code|pin|password|passcode)\b"#,
        #"\b(?:otp|passcode)\b"#,
        #"(?:senha|password|pin)\s+(?:tempor[áa]ri|provis[óo]ri|de uso [úu]nico)"#,
        #"(?:temporary|one-time)\s+(?:password|pin)"#,
        #"\b(?:seu|your)\s+(?:\w+\s+){0,3}(?:c[óo]digo|code|pin)\b"#,
    ].joined(separator: "|"))
    /// Reservas também têm "código de confirmação", só que com letras. Desses, saem apenas os números.
    private static let falaDeConfirmacao = regra(#"c[óo]digo\s+(?:\w+\s+){0,2}confirma\w*|confirmation\s+code"#)

    private static let numero = regra(#"(?<![\w/.,:$-])(?:[A-Z]{1,3}-)?(?:\d{3}[ -]\d{3}|\d{4,8})(?![\w/-]|[.,:]\d)"#, [])
    private static let comLetras = regra(
        #"(?<![\w/.@-])(?=[A-Z0-9-]*\d)(?=[A-Z0-9-]*[A-Z])(?:[A-Z0-9]{5,10}|[A-Z0-9]{3,5}-[A-Z0-9]{3,5})(?![\w/@-])"#, []
    )

    private static func semCodigos(_ texto: String, contexto: String) -> String {
        let linhas = texto.components(separatedBy: "\n")
        let escritas = linhas.indices.filter { !linhas[$0].isEmpty }
        var saida = linhas
        for (posicao, i) in escritas.enumerated() {
            // O código costuma vir sozinho, uma ou duas linhas depois da frase que fala dele.
            let vizinhas = escritas[max(0, posicao - 2)...min(escritas.count - 1, posicao + 2)].map { linhas[$0] } + [contexto]
            let forte = vizinhas.contains { bate(falaDeCodigo, $0) }
            guard forte || vizinhas.contains(where: { bate(falaDeConfirmacao, $0) }) else { continue }
            saida[i] = trocar(numero, em: saida[i], por: codigo)
            if forte { saida[i] = trocar(comLetras, em: saida[i], por: codigo) }
        }
        return saida.joined(separator: "\n")
    }

    // MARK: Expressões

    private static func regra(_ padrao: String, _ opcoes: NSRegularExpression.Options = .caseInsensitive) -> NSRegularExpression {
        try! NSRegularExpression(pattern: padrao, options: opcoes)
    }

    private static func bate(_ expressao: NSRegularExpression, _ texto: String) -> Bool {
        expressao.firstMatch(in: texto, range: NSRange(texto.startIndex..., in: texto)) != nil
    }

    private static func trocar(_ expressao: NSRegularExpression, em texto: String, por modelo: String) -> String {
        expressao.stringByReplacingMatches(in: texto, range: NSRange(texto.startIndex..., in: texto), withTemplate: modelo)
    }
}
