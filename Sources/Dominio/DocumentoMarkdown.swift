import Foundation

/// Um dos dois arquivos Markdown, SOUL.md ou MEMORIA.md, visto como uma lista de linhas com seções (`## Título`) e
/// tópicos (`- texto`, com linhas de continuação recuadas).
///
/// A fonte de verdade é o texto: mudar um tópico mexe só nas linhas dele e deixa todo o resto do arquivo igual, byte a byte.
public struct DocumentoMarkdown: Hashable, Sendable {
    /// O que cabe do MEMORIA.md num prompt de conversa. São uns 24 mil tokens, 2% do que o Sonnet aceita: o teto existe pelo gasto do
    /// plano, não pelo modelo.
    public static let maximoParaOAssistente = 60_000
    /// O que cabe da parte de trabalho num prompt de tarefa de repositório.
    public static let maximoParaTarefa = 15_000
    /// O que cabe do SOUL.md.
    public static let maximoDaAlma = 6_000
    public static let avisoDeCorte = "(O restante foi omitido por passar do limite.)"

    private var linhas: [String]

    public init(_ texto: String) { linhas = Self.dividir(texto) }

    public var texto: String { linhas.joined(separator: "\n") }

    // MARK: Tipos

    public struct Topico: Hashable, Sendable {
        public let secao: String
        public let texto: String
        /// As linhas do tópico: a primeira e as de continuação.
        public let faixa: Range<Int>

        public init(secao: String, texto: String, faixa: Range<Int>) {
            self.secao = secao
            self.texto = texto
            self.faixa = faixa
        }
    }

    public enum Mudanca: Hashable, Sendable {
        case acrescentar(secao: String, texto: String)
        case trocar(secao: String, alvo: String, texto: String)
        case apagar(secao: String, alvo: String)
    }

    /// O que uma mudança fez, com o que falta para voltar atrás.
    public struct ResultadoDaMudanca: Codable, Hashable, Sendable {
        public let secao: String
        /// Nulo quando o tópico é novo.
        public let antes: String?
        /// Nulo quando o tópico foi apagado.
        public let depois: String?
        public let linhasAntes: [String]?
        public let posicaoNaSecao: Int?
        public let criouSecao: Bool
        public let separadorCriado: Bool
        public let documentoEstavaVazio: Bool

        public init(
            secao: String, antes: String?, depois: String?, linhasAntes: [String]? = nil, posicaoNaSecao: Int? = nil,
            criouSecao: Bool = false, separadorCriado: Bool = false, documentoEstavaVazio: Bool = false
        ) {
            self.secao = secao
            self.antes = antes
            self.depois = depois
            self.linhasAntes = linhasAntes
            self.posicaoNaSecao = posicaoNaSecao
            self.criouSecao = criouSecao
            self.separadorCriado = separadorCriado
            self.documentoEstavaVazio = documentoEstavaVazio
        }
    }

    public struct ResultadoDoDesfazer: Hashable, Sendable {
        public let revertidos: Int
        /// Os que mudaram depois e ficaram como estão.
        public let mantidos: Int

        public init(revertidos: Int, mantidos: Int) {
            self.revertidos = revertidos
            self.mantidos = mantidos
        }
    }

    public struct TextoCortado: Hashable, Sendable {
        public let texto: String
        public let cortado: Bool
        /// Quantos caracteres passaram do teto.
        public let excedente: Int

        public init(texto: String, cortado: Bool, excedente: Int) {
            self.texto = texto
            self.cortado = cortado
            self.excedente = excedente
        }
    }

    // MARK: Leitura

    private struct Secao {
        var titulo: String
        var cabecalho: Int
        var fim: Int
        var topicos: [Topico]
    }

    public func secoes() -> [String] { analisar().map(\.titulo) }

    public func topicos(da secao: String) -> [Topico] { Self.achar(secao, em: analisar())?.topicos ?? [] }

    public var todosOsTopicos: [Topico] { analisar().flatMap(\.topicos) }

    /// Falso quando o arquivo não tem nenhum tópico.
    public var temTopicos: Bool { analisar().contains { secao in secao.topicos.contains { !$0.texto.isEmpty } } }

    /// Para o Consolidador: as seções com os tópicos numerados, em linhas únicas e sem segredos.
    public func numeradoPorTopicos() -> String {
        var numero = 0
        var partes: [String] = []
        for secao in analisar() {
            var bloco = "## \(Self.sanearLinha(secao.titulo))"
            for topico in secao.topicos where !topico.texto.isEmpty {
                numero += 1
                bloco += "\n[\(numero)] \(Self.sanearLinha(topico.texto))"
            }
            partes.append(bloco)
        }
        return partes.joined(separator: "\n\n")
    }

    /// Para o Lapidador: as linhas com conteúdo numeradas, sem comentários nem segredos.
    public func numeradoPorLinhas() -> String {
        var numero = 0
        return Self.dividir(Self.sanear(texto)).map { linha in
            let aparada = Self.aparar(linha)
            guard !aparada.isEmpty else { return "" }
            numero += 1
            return "[\(numero)] \(aparada)"
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Igualdade

    /// Sem diferença de maiúsculas, acentos e pontuação final.
    public static func iguais(_ um: String, _ outro: String) -> Bool {
        chaveDeComparacao(um) == chaveDeComparacao(outro)
    }

    /// O que `iguais` compara: sem maiúsculas, acentos e a pontuação das pontas.
    static func chaveDeComparacao(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
    }

    public static func emUmaLinha(_ texto: String) -> String {
        texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Mudar

    /// Nulo quando nada mudou: texto vazio, tópico repetido ou alvo que não está mais no arquivo.
    @discardableResult
    public mutating func aplicar(_ mudanca: Mudanca) -> ResultadoDaMudanca? {
        switch mudanca {
        case .acrescentar(let secao, let texto):
            let novo = Self.emUmaLinha(texto)
            let titulo = Self.emUmaLinha(secao)
            guard !novo.isEmpty, !titulo.isEmpty else { return nil }
            if let existente = Self.achar(titulo, em: analisar()), existente.topicos.contains(where: { Self.iguais($0.texto, novo) }) { return nil }
            return inserir(secao: titulo, texto: novo)
        case .trocar(let secao, let alvo, let texto):
            let novo = Self.emUmaLinha(texto)
            guard !novo.isEmpty, let (existente, topico) = localizar(secao, alvo) else { return nil }
            guard topico.texto != novo,
                  !existente.topicos.contains(where: { $0.faixa != topico.faixa && Self.iguais($0.texto, novo) })
            else { return nil }
            let antes = Array(linhas[topico.faixa])
            let fim = (antes.first?.hasSuffix("\r") ?? false) ? "\r" : ""
            linhas.replaceSubrange(topico.faixa, with: ["- \(novo)\(fim)"])
            return ResultadoDaMudanca(
                secao: existente.titulo, antes: topico.texto, depois: novo, linhasAntes: antes,
                posicaoNaSecao: topico.faixa.lowerBound - existente.cabecalho
            )
        case .apagar(let secao, let alvo):
            guard let (existente, topico) = localizar(secao, alvo) else { return nil }
            let antes = Array(linhas[topico.faixa])
            linhas.removeSubrange(topico.faixa)
            return ResultadoDaMudanca(
                secao: existente.titulo, antes: topico.texto, depois: nil, linhasAntes: antes,
                posicaoNaSecao: topico.faixa.lowerBound - existente.cabecalho
            )
        }
    }

    /// A cópia com as mudanças aplicadas. Com `limiteDeCaracteres`, se o resultado passar dele nenhuma mudança vale.
    public func comAplicadas(_ mudancas: [Mudanca], limiteDeCaracteres: Int? = nil) -> (DocumentoMarkdown, [ResultadoDaMudanca]) {
        var copia = self
        var resultados: [ResultadoDaMudanca] = []
        for mudanca in mudancas { if let resultado = copia.aplicar(mudanca) { resultados.append(resultado) } }
        if let limite = limiteDeCaracteres, copia.texto.count > limite { return (self, []) }
        return (copia, resultados)
    }

    /// Troca todos os tópicos de uma seção pelos novos. O que já está lá e continua fica onde está.
    @discardableResult
    public mutating func substituirTopicos(da secao: String, por novos: [String]) -> [ResultadoDaMudanca] {
        let desejados = novos.map(Self.emUmaLinha).filter { !$0.isEmpty }
        var resultados: [ResultadoDaMudanca] = []
        for topico in topicos(da: secao) where !desejados.contains(where: { Self.iguais($0, topico.texto) }) {
            if let resultado = aplicar(.apagar(secao: secao, alvo: topico.texto)) { resultados.append(resultado) }
        }
        for texto in desejados {
            if let resultado = aplicar(.acrescentar(secao: secao, texto: texto)) { resultados.append(resultado) }
        }
        return resultados
    }

    // MARK: Voltar atrás

    /// Falso quando o tópico mudou depois da mudança: ele fica como está.
    @discardableResult
    public mutating func reverter(_ resultado: ResultadoDaMudanca) -> Bool {
        let secoes = analisar()
        switch (resultado.antes, resultado.depois) {
        case (nil, let depois?):
            guard let secao = Self.achar(resultado.secao, em: secoes), let topico = secao.topicos.first(where: { $0.texto == depois }) else { return false }
            linhas.removeSubrange(topico.faixa)
            if resultado.criouSecao { desfazerSecaoCriada(resultado) }
            return true
        case (let antes?, let depois?):
            guard let secao = Self.achar(resultado.secao, em: secoes), let topico = secao.topicos.first(where: { $0.texto == depois }) else { return false }
            linhas.replaceSubrange(topico.faixa, with: resultado.linhasAntes ?? ["- \(antes)"])
            return true
        case (let antes?, nil):
            guard let secao = Self.achar(resultado.secao, em: secoes), !secao.topicos.contains(where: { Self.iguais($0.texto, antes) }) else { return false }
            let posicao = min(secao.cabecalho + (resultado.posicaoNaSecao ?? 1), secao.fim)
            linhas.insert(contentsOf: resultado.linhasAntes ?? ["- \(antes)"], at: max(posicao, secao.cabecalho + 1))
            return true
        case (nil, nil):
            return false
        }
    }

    /// Volta da última mudança para a primeira.
    @discardableResult
    public mutating func reverter(_ resultados: [ResultadoDaMudanca]) -> ResultadoDoDesfazer {
        var (revertidos, mantidos) = (0, 0)
        for resultado in resultados.reversed() {
            if reverter(resultado) { revertidos += 1 } else { mantidos += 1 }
        }
        return ResultadoDoDesfazer(revertidos: revertidos, mantidos: mantidos)
    }

    private mutating func desfazerSecaoCriada(_ resultado: ResultadoDaMudanca) {
        guard let secao = Self.achar(resultado.secao, em: analisar()) else { return }
        let sobrou = ((secao.cabecalho + 1)..<secao.fim).contains { !Self.aparar(linhas[$0]).isEmpty }
        guard !sobrou else { return }
        if resultado.documentoEstavaVazio {
            linhas = [""]
            return
        }
        let separador = resultado.separadorCriado && secao.cabecalho > 0 && Self.aparar(linhas[secao.cabecalho - 1]).isEmpty
        linhas.removeSubrange((separador ? secao.cabecalho - 1 : secao.cabecalho)...secao.cabecalho)
    }

    private mutating func inserir(secao titulo: String, texto: String) -> ResultadoDaMudanca {
        if let secao = Self.achar(titulo, em: analisar()) {
            let posicao: Int
            if let ultimo = secao.topicos.last {
                posicao = ultimo.faixa.upperBound
            } else {
                var ultima = secao.cabecalho
                for indice in secao.cabecalho..<secao.fim where !Self.aparar(linhas[indice]).isEmpty { ultima = indice }
                posicao = ultima + 1
            }
            let fim = linhas[secao.cabecalho].hasSuffix("\r") ? "\r" : ""
            linhas.insert("- \(texto)\(fim)", at: posicao)
            return ResultadoDaMudanca(secao: secao.titulo, antes: nil, depois: texto, posicaoNaSecao: posicao - secao.cabecalho)
        }
        if linhas == [""] {
            linhas = ["## \(titulo)", "- \(texto)", ""]
            return ResultadoDaMudanca(secao: titulo, antes: nil, depois: texto, criouSecao: true, documentoEstavaVazio: true)
        }
        let temFinal = linhas.last == ""
        let posicao = temFinal ? linhas.count - 1 : linhas.count
        let separador = posicao > 0 && !Self.aparar(linhas[posicao - 1]).isEmpty
        var novas = separador ? [""] : []
        novas += ["## \(titulo)", "- \(texto)"]
        linhas.insert(contentsOf: novas, at: posicao)
        return ResultadoDaMudanca(secao: titulo, antes: nil, depois: texto, criouSecao: true, separadorCriado: separador)
    }

    private func localizar(_ secao: String, _ alvo: String) -> (Secao, Topico)? {
        let alvo = Self.emUmaLinha(alvo)
        guard !alvo.isEmpty, let existente = Self.achar(secao, em: analisar()) else { return nil }
        guard let topico = existente.topicos.first(where: { $0.texto == alvo }) ?? existente.topicos.first(where: { Self.iguais($0.texto, alvo) })
        else { return nil }
        return (existente, topico)
    }

    // MARK: Migração

    /// Cada item do `perfil.json` antigo vira um tópico na seção da categoria dele. O que o `memoria perfil` destilou vai
    /// para "Trabalho, das suas notas". Nenhum item se perde.
    public static func de(perfil: Perfil) -> DocumentoMarkdown {
        var documento = DocumentoMarkdown(ModeloInicial.memoria)
        for item in perfil.itens {
            let texto = emUmaLinha(item.texto)
            guard !texto.isEmpty else { continue }
            let secao = item.categoria == .trabalho && item.origem == .destilado ? ModeloInicial.secaoNotas : item.categoria.titulo
            _ = documento.inserir(secao: secao, texto: texto)
        }
        return documento
    }

    /// O `perfil.md` de antes: os tópicos vão para "Trabalho, das suas notas".
    public static func de(perfilMarkdownAntigo markdown: String) -> DocumentoMarkdown {
        var documento = DocumentoMarkdown(ModeloInicial.memoria)
        for texto in Perfil.importarTopicos(markdown) { _ = documento.inserir(secao: ModeloInicial.secaoNotas, texto: texto) }
        return documento
    }

    // MARK: Para o prompt

    private static let nomesDosBlocos = "evento|memoria|conversas?|agente|perfil|alma|web|avisos?|panorama|trechos|leituras?|material"
        + "|mensagens?|cartoes|pendencias|episodios|projetos?|preferencias|feed|assuntos?|investigacao|simulacao|hipoteses?|espaco|visitas?"

    private static let marcasDeBloco = "(?i)<\\s*/?\\s*(\(nomesDosBlocos))\\b[^>]*>"

    /// Tira as marcas dos blocos, para o conteúdo não conseguir sair de dentro deles.
    public static func removerMarcasDeBloco(_ texto: String) -> String {
        var atual = texto
        while true {
            let novo = atual.replacingOccurrences(of: marcasDeBloco, with: "", options: .regularExpression)
            if novo == atual { return atual }
            atual = novo
        }
    }

    /// Tira os comentários HTML, inclusive um que ficou aberto.
    public static func removerComentariosHTML(_ texto: String) -> String {
        texto.replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"<!--[\s\S]*$"#, with: "", options: .regularExpression)
    }

    /// Sem comentários, sem marcas de bloco e sem segredos de formato conhecido. Repete até estabilizar, porque tirar
    /// uma marca pode juntar outra.
    public static func sanear(_ texto: String) -> String {
        var atual = texto
        while true {
            let novo = removerMarcasDeBloco(removerComentariosHTML(atual))
            if novo == atual { break }
            atual = novo
        }
        return Segredos.ocultar(atual)
    }

    /// `sanear`, e uma marca de bloco que ficou sem fechar também perde o `<`: num texto montado, ela poderia se juntar
    /// ao que venha depois. O mesmo vale para um `<` no fim.
    public static func paraBloco(_ texto: String) -> String {
        sanear(texto).replacingOccurrences(
            of: "<(?=\\s*/?\\s*(?:$|(?:\(nomesDosBlocos))\\b))", with: "‹", options: [.regularExpression, .caseInsensitive]
        )
    }

    private static func sanearLinha(_ texto: String) -> String { emUmaLinha(sanear(texto)) }

    private struct Bloco {
        var titulo: String?
        var unidades: [String]

        var texto: String { (titulo.map { "## \($0)\n" } ?? "") + unidades.joined(separator: "\n") }
    }

    private func blocosLimpos(porTopico: Bool) -> [Bloco] {
        let limpo = DocumentoMarkdown(Self.sanear(texto))
        let secoes = limpo.analisar()
        var blocos: [Bloco] = []
        let preambulo = limpo.linhas[0..<(secoes.first?.cabecalho ?? limpo.linhas.count)].map(Self.aparar).filter { !$0.isEmpty && $0 != "-" }
        if !preambulo.isEmpty { blocos.append(Bloco(titulo: nil, unidades: preambulo)) }
        for secao in secoes {
            var unidades: [String] = []
            var indice = secao.cabecalho + 1
            while indice < secao.fim {
                if let topico = secao.topicos.first(where: { $0.faixa.lowerBound == indice }) {
                    let aparadas = limpo.linhas[topico.faixa].map(Self.aparar)
                    if porTopico {
                        if !topico.texto.isEmpty { unidades.append(aparadas.joined(separator: "\n")) }
                    } else {
                        unidades += aparadas.filter { !$0.isEmpty && $0 != "-" }
                    }
                    indice = topico.faixa.upperBound
                } else {
                    let linha = Self.aparar(limpo.linhas[indice])
                    if !linha.isEmpty, linha != "-" { unidades.append(linha) }
                    indice += 1
                }
            }
            if !unidades.isEmpty { blocos.append(Bloco(titulo: secao.titulo, unidades: unidades)) }
        }
        return blocos
    }

    /// Sem comentários HTML, sem marcas de bloco, sem segredos e sem seções vazias.
    public func limpoParaPrompt() -> String {
        blocosLimpos(porTopico: true).map(\.texto).joined(separator: "\n\n")
    }

    /// O texto limpo, cortado no teto por tópico inteiro (`porTopico`) ou por linha inteira. Corta em prefixo: assim que uma
    /// unidade não cabe, as seguintes também ficam de fora. Com corte, o texto termina com o aviso.
    public func paraPrompt(maximo: Int, porTopico: Bool) -> TextoCortado {
        let blocos = blocosLimpos(porTopico: porTopico)
        let inteiro = blocos.map(\.texto).joined(separator: "\n\n")
        guard inteiro.count > maximo else { return TextoCortado(texto: inteiro, cortado: false, excedente: 0) }

        let aviso = Self.avisoDeCorte
        let teto = maximo >= aviso.count + 2 ? maximo - aviso.count - 2 : 0
        var resultado = ""
        parar: for bloco in blocos {
            for (posicao, unidade) in bloco.unidades.enumerated() {
                var acrescimo = ""
                if posicao == 0 {
                    acrescimo = (resultado.isEmpty ? "" : "\n\n") + (bloco.titulo.map { "## \($0)\n" } ?? "") + unidade
                } else {
                    acrescimo = "\n" + unidade
                }
                guard resultado.count + acrescimo.count <= teto else { break parar }
                resultado += acrescimo
            }
        }
        let texto = resultado.isEmpty ? String(aviso.prefix(max(0, maximo))) : resultado + "\n\n" + aviso
        return TextoCortado(texto: texto, cortado: true, excedente: inteiro.count - maximo)
    }

    /// O que vai para o Claude: nas tarefas de repositório, só os tópicos das seções de trabalho, até `maximoParaTarefa`.
    public func texto(para destino: Perfil.Destino) -> String {
        switch destino {
        case .assistente:
            return limpoParaPrompt()
        case .tarefa:
            var linhas: [String] = []
            var total = 0
            for topico in todosOsTopicos where ModeloInicial.ehSecaoDeTrabalho(topico.secao) {
                let texto = Self.sanearLinha(topico.texto)
                guard !texto.isEmpty else { continue }
                let linha = "- " + texto
                let custo = linha.count + (linhas.isEmpty ? 0 : 1)
                guard total + custo <= Self.maximoParaTarefa else { break }
                total += custo
                linhas.append(linha)
            }
            return linhas.joined(separator: "\n")
        }
    }

    // MARK: Análise

    private static func dividir(_ texto: String) -> [String] {
        var linhas: [String] = []
        var atual = String.UnicodeScalarView()
        for escalar in texto.unicodeScalars {
            if escalar == "\n" {
                linhas.append(String(atual))
                atual = String.UnicodeScalarView()
            } else {
                atual.append(escalar)
            }
        }
        linhas.append(String(atual))
        return linhas
    }

    /// Sem espaço, quebra de linha nem `\r` no fim.
    private static func aparar(_ linha: String) -> String {
        var texto = linha
        while let ultimo = texto.last, ultimo.isWhitespace { texto.removeLast() }
        return texto
    }

    /// Como fica o estado de um comentário `<!-- -->` depois desta linha.
    private static func comentarioAberto(depoisDe linha: String, estava aberto: Bool) -> Bool {
        var aberto = aberto
        var resto = Substring(linha)
        while true {
            if aberto {
                guard let fecho = resto.range(of: "-->") else { return true }
                resto = resto[fecho.upperBound...]
                aberto = false
            } else {
                guard let abertura = resto.range(of: "<!--") else { return false }
                resto = resto[abertura.upperBound...]
                aberto = true
            }
        }
    }

    private static func continuacao(_ linha: String) -> Bool {
        (linha.hasPrefix(" ") || linha.hasPrefix("\t")) && !aparar(linha).trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func analisar() -> [Secao] {
        let total = linhas.count
        var dentro = [Bool](repeating: false, count: total)
        var aberto = false
        for indice in 0..<total {
            dentro[indice] = aberto
            aberto = Self.comentarioAberto(depoisDe: linhas[indice], estava: aberto)
        }
        var secoes: [Secao] = []
        var indice = 0
        while indice < total {
            let linha = Self.aparar(linhas[indice])
            if !dentro[indice], linha.hasPrefix("## ") {
                let titulo = String(linha.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if !titulo.isEmpty {
                    secoes.append(Secao(titulo: titulo, cabecalho: indice, fim: total, topicos: []))
                    indice += 1
                    continue
                }
            }
            if !secoes.isEmpty, !dentro[indice], linha.hasPrefix("- ") {
                var fim = indice + 1
                var partes = [String(linha.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)]
                while fim < total, !dentro[fim], Self.continuacao(linhas[fim]) {
                    partes.append(linhas[fim].trimmingCharacters(in: .whitespacesAndNewlines))
                    fim += 1
                }
                let ultima = secoes.count - 1
                secoes[ultima].topicos.append(Topico(
                    secao: secoes[ultima].titulo, texto: partes.filter { !$0.isEmpty }.joined(separator: " "), faixa: indice..<fim
                ))
                indice = fim
                continue
            }
            indice += 1
        }
        for posicao in secoes.indices { secoes[posicao].fim = posicao + 1 < secoes.count ? secoes[posicao + 1].cabecalho : total }
        return secoes
    }

    private static func achar(_ titulo: String, em secoes: [Secao]) -> Secao? {
        secoes.first { $0.titulo == titulo } ?? secoes.first { iguais($0.titulo, titulo) }
    }
}
