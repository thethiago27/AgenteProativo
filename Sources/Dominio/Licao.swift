import Foundation

public enum Aplicacao: String, Codable, Sendable { case permanente, contextual, naoClassificada }
public enum ModoDoGatilho: String, Codable, Sendable { case desligado, observacao, apresentacao }
public enum DecisaoDoGatilho: Sendable { case nada, registrar, apresentar }

public struct IdentidadeDaLicao: Hashable, Sendable, Codable {
    public let id: UUID
    public let revisao: Int

    public init(id: UUID, revisao: Int) {
        self.id = id
        self.revisao = revisao
    }
}

public struct GatilhoDaLicao: Hashable, Sendable, Codable {
    public let ferramenta: String
    public let campo: String
    public let comparacao: Comparacao
    public let texto: String
    public var modo: ModoDoGatilho

    public init(ferramenta: String, campo: String, comparacao: Comparacao, texto: String, modo: ModoDoGatilho) {
        self.ferramenta = ferramenta
        self.campo = campo
        self.comparacao = comparacao
        self.texto = texto
        self.modo = modo
    }

    public enum Comparacao: String, Codable, Sendable { case prefixo, conteudo }
    public static let maximoDoTexto = 120

    public func invalidez(ferramentas: [String: Set<String>]) -> String? {
        guard let campos = ferramentas[ferramenta] else { return "Ferramenta desconhecida" }
        guard campos.contains(campo) else { return "Campo desconhecido" }
        guard !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              texto.count <= Self.maximoDoTexto else { return "Informe entre 1 e 120 caracteres" }
        return nil
    }

    public func combina(valor: String) -> Bool {
        func normalizar(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        }
        let alvo = normalizar(valor), busca = normalizar(texto)
        guard !busca.isEmpty else { return false }
        return comparacao == .prefixo ? alvo.hasPrefix(busca) : alvo.contains(busca)
    }

    public func decidir(ferramenta: String, argumentos: [String: String], nativa: Bool,
                        apresentada: Bool) -> DecisaoDoGatilho {
        guard modo != .desligado, self.ferramenta == ferramenta,
              invalidez(ferramentas: [ferramenta: Set(argumentos.keys)]) == nil,
              let valor = argumentos[campo], combina(valor: valor) else { return .nada }
        if modo == .observacao || nativa { return .registrar }
        return apresentada ? .nada : .apresentar
    }
}

public struct Licao: Hashable, Sendable, Codable {
    public let identidade: IdentidadeDaLicao
    public let projeto: Repositorio
    public let secao: String
    public let texto: String
    public let aplicacao: Aplicacao
    public let gatilho: GatilhoDaLicao?
    public let confianca: Confianca
    public let aceita: Bool

    public init(identidade: IdentidadeDaLicao, projeto: Repositorio, secao: String, texto: String, aplicacao: Aplicacao, gatilho: GatilhoDaLicao?, confianca: Confianca, aceita: Bool) {
        self.identidade = identidade
        self.projeto = projeto
        self.secao = secao
        self.texto = texto
        self.aplicacao = aplicacao
        self.gatilho = gatilho
        self.confianca = confianca
        self.aceita = aceita
    }
}

extension Licao {
    /// A linha de aprendizado no fim do resumo do Agente.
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
