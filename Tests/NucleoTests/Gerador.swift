import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

/// RNG determinístico (SplitMix64) para rodar propriedades com semente reproduzível, sem dependências novas.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var estado: UInt64

    init(semente: UInt64) { estado = semente }

    mutating func next() -> UInt64 {
        estado &+= 0x9E37_79B9_7F4A_7C15
        var z = estado
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Roda uma propriedade por pelo menos 100 iterações com sementes distintas e imprime a semente se alguma falhar.
func verificarPropriedade(
    _ nome: String, iteracoes: Int = 100, sementeInicial: UInt64 = 0xA11A_C0DE,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ corpo: (inout Gerador) throws -> Void
) rethrows {
    for passo in 0..<iteracoes {
        let semente = sementeInicial &+ UInt64(passo) &* 0x9E37_79B9
        var gerador = Gerador(semente: semente)
        do {
            try corpo(&gerador)
        } catch {
            Issue.record("Propriedade \"\(nome)\" falhou na iteração \(passo) (semente: \(semente)): \(error)", sourceLocation: sourceLocation)
            throw error
        }
    }
}

func verificarPropriedadeAsync(
    _ nome: String, iteracoes: Int = 100, sementeInicial: UInt64 = 0xA11A_C0DE,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ corpo: (inout Gerador) async throws -> Void
) async rethrows {
    for passo in 0..<iteracoes {
        let semente = sementeInicial &+ UInt64(passo) &* 0x9E37_79B9
        var gerador = Gerador(semente: semente)
        do {
            try await corpo(&gerador)
        } catch {
            Issue.record("Propriedade \"\(nome)\" falhou na iteração \(passo) (semente: \(semente)): \(error)", sourceLocation: sourceLocation)
            throw error
        }
    }
}

/// Geradores usados pelas propriedades de Domínio e Aplicação.
struct Gerador {
    let semente: UInt64
    var rng: SeededRandomNumberGenerator

    init(semente: UInt64) {
        self.semente = semente
        rng = SeededRandomNumberGenerator(semente: semente)
    }

    mutating func inteiro(em faixa: ClosedRange<Int>) -> Int { Int.random(in: faixa, using: &rng) }

    mutating func logico(chance: Double = 0.5) -> Bool { Double.random(in: 0..<1, using: &rng) < chance }

    mutating func escolher<T>(_ lista: [T]) -> T { lista[inteiro(em: 0...(lista.count - 1))] }

    private static let palavras = [
        "café", "reunião", "manhã", "código", "Swift", "projeto", "almoço", "férias", "estudo", "corrida",
        "música", "livro", "agenda", "viagem", "cliente", "relatório", "saúde", "orçamento", "revisão", "teste",
        "ação", "coração", "atenção", "padrão", "solução", "informação", "último", "próximo", "rápido", "simples",
        "Cuiabá", "São Paulo", "Lúcia", "Ângelo", "Bia", "Carlos", "arquitetura", "terminal", "silêncio", "detalhe",
    ]

    private static let marcasDeBloco = [
        "<alma>", "</alma>", "<perfil>", "</perfil>", "<memoria>", "</memoria>",
        "<evento>", "</evento>", "<conversa>", "</conversa>", "<web>", "</web>",
        "<ALMA>", "</ALMA>", "<Perfil >", "</perfil >", "<trechos>", "</trechos>",
    ]

    private static let secoesExtras = ["Notas livres", "Ideias", "Referências", "Viagens", "Saúde"]

    /// Segredos em formatos reconhecidos por `Segredos.ocultar`.
    mutating func segredoConhecido() -> String {
        let sufixo = (0..<24).map { _ in escolher(Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")) }
        let cauda = String(sufixo)
        return escolher([
            "ghp_\(cauda)",
            "sk-\(cauda)",
            "AKIA\(String((0..<16).map { _ in escolher(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")) }))",
            "AIza\(cauda)abcdef12",
            "Bearer \(cauda)",
            "senha: \"Segredo\(inteiro(em: 1000...9999))\"",
        ])
    }

    mutating func frase(palavras quantidade: ClosedRange<Int> = 2...7, comSegredo: Bool = false, comMarca: Bool = false) -> String {
        var partes = (0..<inteiro(em: quantidade)).map { _ in escolher(Self.palavras) }
        if comSegredo { partes.append(segredoConhecido()) }
        if comMarca { partes.append(escolher(Self.marcasDeBloco)) }
        let pontuacao = logico(chance: 0.35) ? escolher([".", "!", "?"]) : ""
        return partes.joined(separator: " ") + pontuacao
    }

    /// Produz um documento Markdown variado com seções, tópicos distintos, continuações, comentários, linhas em branco e marcas.
    mutating func documentoMarkdown(
        secoes: [String]? = nil,
        maxTopicosPorSecao: Int = 5,
        comComentarios: Bool = true,
        comContinuacao: Bool = true,
        comMarcasDeBloco: Bool = false,
        comSegredos: Bool = false,
        comSecoesVazias: Bool = true,
        comParagrafos: Bool = true
    ) -> DocumentoMarkdown {
        var linhas: [String] = []
        if comComentarios, logico(chance: 0.7) {
            if logico(chance: 0.5) {
                linhas.append("<!-- Comentário de topo \(inteiro(em: 1...99)) -->")
            } else {
                linhas += ["<!--", "Comentário em várias linhas", "## Falsa seção no comentário", "- Falso tópico", "-->"]
            }
            linhas.append("")
        }
        let listaSecoes: [String]
        if let secoes {
            listaSecoes = secoes
        } else {
            var escolhidas = ModeloInicial.secoesDaMemoria.filter { _ in logico(chance: 0.55) }
            if logico(chance: 0.4) { escolhidas.append(escolher(Self.secoesExtras)) }
            if escolhidas.isEmpty { escolhidas = ["Fatos", "Gostos", "Trabalho"] }
            listaSecoes = escolhidas
        }

        for (indice, titulo) in listaSecoes.enumerated() {
            linhas.append("## \(titulo)")
            if comComentarios, logico(chance: 0.25) {
                linhas.append("<!-- nota na seção \(titulo) -->")
            }
            if comParagrafos, logico(chance: 0.2) {
                linhas.append("Parágrafo livre sobre \(escolher(Self.palavras)) \(inteiro(em: 1...999)).")
            }
            let minimo = comSecoesVazias ? 0 : 1
            let qtd = inteiro(em: minimo...max(minimo, maxTopicosPorSecao))
            var usados: [String] = []
            for k in 0..<qtd {
                let texto = "\(frase(comSegredo: comSegredos && logico(chance: 0.35), comMarca: comMarcasDeBloco && logico(chance: 0.4))) #\(indice)_\(k)"
                guard !usados.contains(where: { DocumentoMarkdown.iguais($0, texto) }) else { continue }
                usados.append(texto)
                linhas.append("- \(texto)")
                if comContinuacao, logico(chance: 0.25) {
                    linhas.append("  continuação \(escolher(Self.palavras)) \(inteiro(em: 1...50))")
                }
            }
            if logico(chance: 0.8) { linhas.append("") }
        }
        let texto = linhas.joined(separator: "\n") + (logico(chance: 0.6) ? "\n" : "")
        return DocumentoMarkdown(texto)
    }

    mutating func documentoAlma(maxTopicosPorSecao: Int = 4, comComentarios: Bool = true, comMarcasDeBloco: Bool = false) -> DocumentoMarkdown {
        documentoMarkdown(
            secoes: ModeloInicial.secoesDaAlma, maxTopicosPorSecao: maxTopicosPorSecao,
            comComentarios: comComentarios, comContinuacao: false, comMarcasDeBloco: comMarcasDeBloco,
            comSegredos: false, comSecoesVazias: true, comParagrafos: false
        )
    }

    mutating func mudancasValidas(para documento: DocumentoMarkdown, quantidade: ClosedRange<Int> = 1...5) -> [DocumentoMarkdown.Mudanca] {
        var atual = documento
        var lista: [DocumentoMarkdown.Mudanca] = []
        let secoes = atual.secoes()
        for passo in 0..<inteiro(em: quantidade) {
            let topicos = atual.todosOsTopicos
            let escolha = topicos.isEmpty ? 0 : inteiro(em: 0...2)
            let mudanca: DocumentoMarkdown.Mudanca
            switch escolha {
            case 0:
                let secao = secoes.isEmpty || logico(chance: 0.2) ? escolher(ModeloInicial.secoesDaMemoria + Self.secoesExtras) : escolher(secoes)
                mudanca = .acrescentar(secao: secao, texto: "Novo \(frase()) n\(passo)_\(inteiro(em: 100...9999))")
            case 1:
                let alvo = escolher(topicos)
                mudanca = .trocar(secao: alvo.secao, alvo: alvo.texto, texto: "Trocado \(frase()) t\(passo)_\(inteiro(em: 100...9999))")
            default:
                let alvo = escolher(topicos)
                mudanca = .apagar(secao: alvo.secao, alvo: alvo.texto)
            }
            if atual.aplicar(mudanca) != nil { lista.append(mudanca) }
        }
        return lista
    }

    mutating func itensDePerfil(quantidade: ClosedRange<Int> = 0...25) -> [Perfil.Item] {
        let base = Date(timeIntervalSince1970: 1_750_000_000)
        let origens: [Perfil.Origem] = [.conversaInicial, .conversa(id: UUID()), .doMac(fonte: "agenda"), .destilado, .voce]
        return (0..<inteiro(em: quantidade)).map { indice in
            Perfil.Item(
                categoria: escolher(Perfil.Categoria.allCases),
                texto: "\(frase()) item\(indice)",
                origem: escolher(origens),
                criado: base.addingTimeInterval(Double(indice * 60))
            )
        }
    }

    mutating func propostas(
        quantidade: ClosedRange<Int> = 1...30, paraMemoria: Bool, mensagensDaPessoa: [String] = [], comSegredos: Bool = true
    ) -> [MudancaProposta] {
        let secoes = paraMemoria
            ? ModeloInicial.secoesDaMemoria + ["trabalho, das suas notas.", "TRABALHO", "Notas extras"]
            : ModeloInicial.secoesDaAlma + ["fixo", "FIXO.", "Outro"]
        return (0..<inteiro(em: quantidade)).map { indice in
            let acao = escolher([MudancaProposta.Acao.acrescentar, .trocar, .apagar])
            let secao = escolher(secoes)
            let fonte: MudancaProposta.Fonte? = paraMemoria ? escolher([.pessoa, .leitura, nil]) : nil
            let ancorada = !mensagensDaPessoa.isEmpty && logico(chance: 0.45)
            var textoBase = ancorada
                ? "\(escolher(mensagensDaPessoa)) \(frase(comSegredo: comSegredos && logico(chance: 0.3)))"
                : "Externo xyz\(indice) \(frase(comSegredo: comSegredos && logico(chance: 0.3)))"
            if logico(chance: 0.25) { textoBase += "\nsegunda linha \(inteiro(em: 1...99))" }
            if logico(chance: 0.2) { textoBase += " " + String(repeating: "a", count: inteiro(em: 350...1000)) }
            let alvo = acao == .acrescentar ? nil : "Tópico alvo \(indice) \(escolher(Self.palavras))"
            let texto = acao == .apagar ? nil : textoBase
            let deOnde = fonte == .leitura || logico(chance: 0.3) ? escolher(["um e-mail de Ana", "a agenda", "página swift.org", "", "e-mail com \(segredoConhecido())"]) : nil
            return MudancaProposta(acao: acao, secao: secao, alvo: alvo, texto: texto, fonte: fonte, deOnde: deOnde)
        }
    }

    mutating func leituras(quantidade: ClosedRange<Int> = 1...20) -> [Leitura] {
        let inicio = Date(timeIntervalSince1970: 1_800_000_000)
        return (0..<inteiro(em: quantidade)).map { indice in
            let tamanho = inteiro(em: 10...6_000)
            let prefixo = "L\(indice)-"
            let corpo = prefixo + String(repeating: String(escolher(Array("abcdefghij"))), count: max(0, tamanho - prefixo.count))
            return Leitura(fonte: "fonte-\(indice)", texto: corpo, quando: inicio.addingTimeInterval(Double(indice)))
        }
    }

    mutating func textoJSONInvalido() -> String {
        escolher([
            "",
            "   \n  ",
            "Aqui estão as mudanças sugeridas: nenhuma.",
            "{",
            "{ \"mudancas\": [ }",
            "[]",
            "\"apenas texto\"",
            "{\"outraChave\": []}",
            "{\"mudancas\": \"nao e lista\"}",
            "{\"mudancas\": [{\"acao\": \"inventada\", \"secao\": \"Fatos\", \"texto\": \"x\"}]}",
            "{\"mudancas\": [{\"acao\": \"acrescentar\"}]}",
            "```json\n{\"mudancas\": [123]}\n```",
            "Texto antes {\"mudancas\": []} texto depois",
            "{\"mudancas\": [{\"acao\": \"acrescentar\", \"secao\": 42, \"texto\": \"x\"}]}",
        ])
    }
}
