import Foundation

/// Uma tabela no formato do GitHub (`| a | b |` seguida de `|---|---|`), já separada em células.
/// As células guardam o Markdown de dentro da linha (negrito, código, links) para a tela formatar.
public struct TabelaDoChat: Hashable, Sendable {
    public enum Alinhamento: Hashable, Sendable { case esquerda, centro, direita }

    public let cabecalho: [String]
    public let alinhamentos: [Alinhamento]
    /// Cada linha tem exatamente uma célula por coluna do cabeçalho.
    public let linhas: [[String]]

    public init(cabecalho: [String], alinhamentos: [Alinhamento], linhas: [[String]]) {
        self.cabecalho = cabecalho
        self.alinhamentos = alinhamentos
        self.linhas = linhas
    }
}

public enum BlocoDoChat: Hashable, Sendable {
    /// Parágrafos, listas e títulos: a tela formata o que há dentro da linha.
    case texto(String)
    case codigo(String)
    case tabela(TabelaDoChat)
    /// `---`, `***` ou `___` sozinhos na linha.
    case divisoria
}

/// Divide uma resposta do Claude nos blocos que a conversa desenha, sem depender de uma biblioteca de Markdown.
/// Funciona com a resposta pela metade: um bloco de código ainda sem fim já é código, e uma tabela só vira tabela
/// quando chega a linha `|---|`.
public enum MarkdownDoChat {
    public static func blocos(_ texto: String) -> [BlocoDoChat] {
        let linhas = texto.split(separator: "\n", omittingEmptySubsequences: false).map { linha in
            linha.hasSuffix("\r") ? String(linha.dropLast()) : String(linha)
        }
        var blocos: [BlocoDoChat] = []
        var texto: [String] = []
        func fecharTexto() {
            let junto = texto.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if junto.contains(where: { !$0.isWhitespace }) { blocos.append(.texto(junto)) }
            texto = []
        }

        var i = 0
        while i < linhas.count {
            let linha = linhas[i]
            if ehCerca(linha) {
                fecharTexto()
                var codigo: [String] = []
                i += 1
                while i < linhas.count, !ehCerca(linhas[i]) {
                    codigo.append(linhas[i])
                    i += 1
                }
                let junto = codigo.joined(separator: "\n")
                if junto.contains(where: { !$0.isWhitespace }) { blocos.append(.codigo(junto)) }
                i += 1
                continue
            }
            if i + 1 < linhas.count, let cabecalho = celulas(linhas[i]),
               let alinhamentos = divisao(linhas[i + 1]), alinhamentos.count == cabecalho.count {
                fecharTexto()
                var corpo: [[String]] = []
                i += 2
                while i < linhas.count, !ehCerca(linhas[i]), let linha = celulas(linhas[i]) {
                    let completa = linha.count < cabecalho.count
                        ? linha + Array(repeating: "", count: cabecalho.count - linha.count)
                        : Array(linha.prefix(cabecalho.count))
                    corpo.append(completa)
                    i += 1
                }
                blocos.append(.tabela(TabelaDoChat(cabecalho: cabecalho, alinhamentos: alinhamentos, linhas: corpo)))
                continue
            }
            if ehDivisoria(linha) {
                fecharTexto()
                blocos.append(.divisoria)
            } else {
                texto.append(linha)
            }
            i += 1
        }
        fecharTexto()
        return blocos
    }

    private static func ehCerca(_ linha: String) -> Bool {
        linha.drop(while: { $0 == " " }).hasPrefix("```")
    }

    private static func ehDivisoria(_ linha: String) -> Bool {
        let sem = linha.filter { !$0.isWhitespace }
        guard sem.count >= 3, let primeiro = sem.first, "-*_".contains(primeiro) else { return false }
        return sem.allSatisfy { $0 == primeiro } && linha.prefix(while: { $0 == " " }).count <= 3
    }

    /// As células de uma linha com pelo menos uma `|` sem escape; as barras das pontas são opcionais.
    private static func celulas(_ linha: String) -> [String]? {
        var celulas: [String] = []
        var atual = ""
        var temBarra = false
        var escape = false
        for caractere in linha.trimmingCharacters(in: .whitespaces) {
            if escape {
                if caractere != "|" { atual.append("\\") }
                atual.append(caractere)
                escape = false
            } else if caractere == "\\" {
                escape = true
            } else if caractere == "|" {
                temBarra = true
                celulas.append(atual)
                atual = ""
            } else {
                atual.append(caractere)
            }
        }
        if escape { atual.append("\\") }
        celulas.append(atual)
        guard temBarra else { return nil }
        let aparadas = linha.trimmingCharacters(in: .whitespaces)
        if aparadas.hasPrefix("|") { celulas.removeFirst() }
        if aparadas.hasSuffix("|") && !aparadas.hasSuffix("\\|") && !celulas.isEmpty { celulas.removeLast() }
        return celulas.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Os alinhamentos de uma linha como `| :--- | :---: | ---: |`, ou nulo se ela não for a linha de divisão.
    private static func divisao(_ linha: String) -> [TabelaDoChat.Alinhamento]? {
        guard let celulas = celulas(linha), !celulas.isEmpty else { return nil }
        var alinhamentos: [TabelaDoChat.Alinhamento] = []
        for celula in celulas {
            guard celula.wholeMatch(of: /:?-+:?/) != nil else { return nil }
            switch (celula.hasPrefix(":"), celula.hasSuffix(":")) {
            case (true, true): alinhamentos.append(.centro)
            case (false, true): alinhamentos.append(.direita)
            default: alinhamentos.append(.esquerda)
            }
        }
        return alinhamentos
    }
}
