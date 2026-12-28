import Foundation

/// A linha "Lição: …" com que o Agente encerra o resumo quando aprendeu algo útil para a próxima tarefa no repositório.
public enum Licao {
    public static let maximo = 300

    /// A última linha "Lição: …" com conteúdo, em uma linha, sem links completos nem segredos, até 300 caracteres.
    public static func extrair(de resumo: String) -> String? {
        let linhas = resumo.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var ultima: String?
        for linha in linhas {
            guard let conteudo = conteudoDaLicao(linha) else { continue }
            let limpa = Pendencia.limparTexto(conteudo, maximo: maximo, umaLinha: true)
            guard !limpa.isEmpty, Segredos.ocultar(limpa) == limpa, Links.soSite(limpa) == limpa else { continue }
            ultima = limpa
        }
        return ultima
    }

    private static func conteudoDaLicao(_ linha: String) -> String? {
        var texto = linha.trimmingCharacters(in: .whitespaces)
        // Aceita marcador de lista ou negrito na frente: "- Lição:", "**Lição:**".
        while texto.hasPrefix("- ") || texto.hasPrefix("* ") {
            texto = String(texto.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        let tinhaNegrito = texto.hasPrefix("**")
        if tinhaNegrito { texto = String(texto.dropFirst(2)).trimmingCharacters(in: .whitespaces) }

        guard let doisPontos = texto.firstIndex(of: ":") else { return nil }
        let rotulo = String(texto[..<doisPontos])
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        guard rotulo == "licao" else { return nil }

        var resto = String(texto[texto.index(after: doisPontos)...]).trimmingCharacters(in: .whitespaces)
        if tinhaNegrito {
            if resto.hasPrefix("**") { resto = String(resto.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
            if resto.hasSuffix("**") { resto = String(resto.dropLast(2)).trimmingCharacters(in: .whitespaces) }
        }
        return resto.isEmpty ? nil : resto
    }
}

/// Regras puras das Seções operacionais (Funcionou, Falhou, Precisou de você) na Memória de projeto.
public enum Operacional {
    public static let maximoPorSecao = 20

    public static let secaoFuncionou = "Funcionou"
    public static let secaoFalhou = "Falhou"
    public static let secaoPrecisouDeVoce = "Precisou de você"

    /// `publicado` e `semMudanca` vão para Funcionou; `falhou` vai para Falhou.
    public static func secao(para situacao: Situacao) -> String? {
        switch situacao {
        case .publicado, .semMudanca: secaoFuncionou
        case .falhou: secaoFalhou
        case .ignorado, .avisado, .desfeito: nil
        }
    }

    /// Os Tópicos que passam dos 20 mais novos pela data de registro da Procedência.
    public static func excedentes(
        em documento: DocumentoMarkdown, _ fichario: Fichario, secao: String
    ) -> [DocumentoMarkdown.Mudanca] {
        let topicos = documento.topicos(da: secao).filter { !$0.texto.isEmpty }
        guard topicos.count > maximoPorSecao else { return [] }

        let ordenados = topicos.enumerated().sorted { um, outro in
            let dataUm = fichario.ficha(da: um.element.secao, um.element.texto)?.procedencia.registrado ?? .distantPast
            let dataOutro = fichario.ficha(da: outro.element.secao, outro.element.texto)?.procedencia.registrado ?? .distantPast
            if dataUm != dataOutro { return dataUm > dataOutro }
            return um.offset > outro.offset
        }
        return ordenados.dropFirst(maximoPorSecao).map { .apagar(secao: $0.element.secao, alvo: $0.element.texto) }
    }
}
