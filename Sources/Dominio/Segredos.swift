import Foundation

/// Apaga o que parece credencial antes de qualquer texto entrar no índice.
///
/// É uma rede por padrões, não uma garantia: segredo sem formato conhecido e sem um nome do
/// lado (`senha`, `token`...) passa. Por isso o índice continua sendo um arquivo local e protegido.
public enum Segredos {
    public static let marca = "[segredo]"

    public static func ocultar(_ texto: String) -> String {
        regras.reduce(texto) { atual, regra in
            regra.expressao.stringByReplacingMatches(
                in: atual, range: NSRange(atual.startIndex..., in: atual), withTemplate: regra.substituto
            )
        }
    }

    private struct Regra: @unchecked Sendable {
        let expressao: NSRegularExpression
        let substituto: String

        init(_ padrao: String, _ substituto: String = Segredos.marca, opcoes: NSRegularExpression.Options = []) {
            expressao = try! NSRegularExpression(pattern: padrao, options: opcoes)
            self.substituto = substituto
        }
    }

    private static let nomes = "(?:password|passwd|senha|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authorization|pwd)\\w*"

    private static let regras: [Regra] = [
        // Chave privada em PEM, inclusive cortada no meio.
        Regra(#"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?(?:-----END [A-Z0-9 ]*PRIVATE KEY-----|\z)"#, opcoes: .dotMatchesLineSeparators),
        // Formatos com prefixo conhecido.
        Regra(#"\bgh[pousr]_[A-Za-z0-9]{20,}"#),
        Regra(#"\bgithub_pat_[A-Za-z0-9_]{20,}"#),
        Regra(#"\bsk-[A-Za-z0-9_-]{20,}"#),
        Regra(#"\b(?:sk|rk|pk)_(?:live|test)_[A-Za-z0-9]{16,}"#),
        Regra(#"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
        Regra(#"\bAIza[0-9A-Za-z_-]{30,}"#),
        Regra(#"\bxox[abprs]-[A-Za-z0-9-]{10,}"#),
        Regra(#"\bnpm_[A-Za-z0-9]{30,}"#),
        Regra(#"\b\d{8,10}:AA[A-Za-z0-9_-]{30,}"#),
        Regra(#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}"#),
        // Cabeçalho, URL com usuário e senha, opções de linha de comando.
        Regra(#"\b(bearer\s+)[A-Za-z0-9._~+/-]{16,}=*"#, "$1\(marca)", opcoes: .caseInsensitive),
        Regra(#"\b([a-z][a-z0-9+.-]*://[^\s/:@]+:)[^\s/@]+(@)"#, "$1\(marca)$2", opcoes: .caseInsensitive),
        Regra(#"(--(?:token|password|secret|api-key)(?:\s+|=))[^\s\[]+"#, "$1\(marca)", opcoes: .caseInsensitive),
        Regra(#"(\s-u\s+[^\s:]+:)[^\s\[]+"#, "$1\(marca)"),
        // Linhas de `.env`.
        Regra(
            #"^(\s*(?:export\s+)?[A-Z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD|PASS|PWD|DSN|DATABASE_URL)[A-Z0-9_]*\s*=\s*)[^\s\[].*$"#,
            "$1\(marca)", opcoes: .anchorsMatchLines
        ),
        // `senha: "..."` entre aspas, `token=abc123...` sem aspas e "a senha é ...".
        Regra(#"(\#(nomes)["']?\s*[:=]\s*)(["'])[^"'\n\[]{6,}(["'])"#, "$1$2\(marca)$3", opcoes: .caseInsensitive),
        Regra(#"(\#(nomes)["']?\s*[:=]\s*)(?=[^\s"',;()]*\d)[^\s"',;()\[]{8,}"#, "$1\(marca)", opcoes: .caseInsensitive),
        Regra(#"\b((?:senha|password)\s+(?:é|is)\s+)[^\s\[]{4,}"#, "$1\(marca)", opcoes: .caseInsensitive),
    ]
}
