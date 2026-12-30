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
    /// Com `marcar`, todo texto do acervo começa por uma marca única (`qz7zq`), para saber de qual Item ele veio.
    var marcar = false
    private var marcas = 0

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
        "<assunto>", "</assunto>", "<assuntos>", "</assuntos>", "<ASSUNTOS>", "</ASSUNTOS>",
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

// MARK: Procedência e Fichario

/// O que a pessoa fez num arquivo com um editor de texto: Tópicos acrescentados, trocados, apagados e movidos de seção.
/// Cada Tópico de `antes` entra em no máximo um passo, e todo texto novo é diferente de qualquer outro do documento.
struct EdicaoDeFora {
    enum Passo: Hashable {
        case acrescentou(secao: String, texto: String)
        case trocou(secao: String, de: String, para: String)
        case apagou(secao: String, texto: String)
        case moveu(texto: String, de: String, para: String)
    }

    let antes: DocumentoMarkdown
    let depois: DocumentoMarkdown
    let passos: [Passo]
}

/// O final "Isso veio de X, registrado em dd/MM/aaaa." de um Tópico que veio de uma Leitura. O dia sempre existe.
struct FinalDeProcedenciaGerado: Hashable {
    let deOnde: String
    let ano: Int
    let mes: Int
    let dia: Int

    var texto: String { "Isso veio de \(deOnde), registrado em " + String(format: "%02d/%02d/%04d", dia, mes, ano) + "." }

    /// O início do dia no fuso, que é a data que a migração dá ao Tópico.
    func inicioDoDia(em fuso: TimeZone) -> Date {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario.startOfDay(for: calendario.date(from: DateComponents(year: ano, month: mes, day: dia))!)
    }
}

/// Um documento em que alguns Tópicos terminam com o final de procedência. Os outros não terminam, e alguns deles falam
/// "Isso veio de" no meio do texto, sem ser o final.
struct DocumentoComFinaisDeProcedencia {
    let documento: DocumentoMarkdown
    /// O texto do Tópico, com o final, e o final que ele tem.
    let finais: [String: FinalDeProcedenciaGerado]
}

extension Gerador {
    private static let origensDeLeitura = [
        "um e-mail de Ana", "a agenda", "uma página de swift.org", "uma leitura", "um e-mail de Ana, Bia e Carlos", "e-mail sobre Orçamento",
    ]

    private static let secoesDeFora = ["Notas livres", "Ideias", "Referências", "Viagens", "Saúde"]

    /// Um UUID que sai da semente, para a propriedade rodar de novo com o mesmo resultado.
    mutating func uuidDaSemente() -> UUID {
        var bytes: [UInt8] = []
        for _ in 0..<2 {
            let valor = rng.next()
            for deslocamento in stride(from: 0, to: 64, by: 8) { bytes.append(UInt8(truncatingIfNeeded: valor >> UInt64(deslocamento))) }
        }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    mutating func origemDaInformacao() -> OrigemDaInformacao {
        switch inteiro(em: 0...6) {
        case 0: .voce
        case 1: .conversa((0..<inteiro(em: 1...3)).map { _ in uuidDaSemente() })
        case 2: .leitura(deOnde: escolher(Self.origensDeLeitura))
        case 3: .agente(tarefa: uuidDaSemente())
        case 4: .vigia(chave: "pr:https://github.com/dono/repo/pull/\(inteiro(em: 1...999))")
        case 5: .momento(escolher(Momento.allCases))
        default: .semRegistro
        }
    }

    /// Uma Procedência coerente: as datas vêm em ordem, até `agora` e com segundos inteiros, e a Data de revisão sai da política,
    /// a partir da data mais nova. A Confiança é a da origem, ou alta quando a pessoa confirmou.
    mutating func procedenciaGerada(secao: String, agora: Date, origem: OrigemDaInformacao? = nil) -> Procedencia {
        let origem = origem ?? origemDaInformacao()
        let registrado = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(400 * 86_400))))
        var mudado: Date?
        if logico(chance: 0.3) { mudado = registrado.addingTimeInterval(TimeInterval(inteiro(em: 0...Int(agora.timeIntervalSince(registrado))))) }
        var confirmado: Date?
        var confianca = origem.confiancaPadrao
        if logico(chance: 0.25) {
            let desde = mudado ?? registrado
            confirmado = desde.addingTimeInterval(TimeInterval(inteiro(em: 0...Int(agora.timeIntervalSince(desde)))))
            confianca = .alta
        }
        return Procedencia(
            origem: origem, registrado: registrado, mudado: mudado, confirmado: confirmado, confianca: confianca,
            reverEm: PoliticaDeRevisao.data(confianca: confianca, secao: secao, desde: confirmado ?? mudado ?? registrado)
        )
    }

    mutating func sugestaoGuardadaGerada(agora: Date) -> SugestaoGuardada {
        let deOnde = escolher(Self.origensDeLeitura)
        let apagar = logico(chance: 0.35)
        let texto = "\(frase()) s\(inteiro(em: 1000...9999)) Isso veio de \(deOnde), registrado em 27/12/2026."
        return SugestaoGuardada(
            id: uuidDaSemente(), acao: apagar ? .apagar : .trocar, texto: apagar ? nil : texto, deOnde: deOnde,
            quando: agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(60 * 86_400))))
        )
    }

    /// Um Fichario com exatamente uma ficha por Tópico do documento, na ordem que vier. Só uma ficha de Confiança alta tem
    /// Sugestões guardadas, que é o único lugar onde elas nascem.
    mutating func fichario(coerenteCom documento: DocumentoMarkdown, agora: Date, comSugestoes: Bool = true) -> Fichario {
        var vistos: Set<String> = []
        var fichas: [FichaDeTopico] = []
        for topico in documento.todosOsTopicos where !topico.texto.isEmpty {
            guard vistos.insert(topico.secao + "\n" + topico.texto).inserted else { continue }
            let procedencia = procedenciaGerada(secao: topico.secao, agora: agora)
            var sugestoes: [SugestaoGuardada] = []
            if comSugestoes, procedencia.confianca == .alta, logico(chance: 0.35) {
                sugestoes = (0..<inteiro(em: 1...3)).map { _ in sugestaoGuardadaGerada(agora: agora) }
            }
            fichas.append(FichaDeTopico(secao: topico.secao, texto: topico.texto, procedencia: procedencia, sugestoes: sugestoes))
        }
        fichas.shuffle(using: &rng)
        return Fichario(criadoEm: agora.addingTimeInterval(-TimeInterval(inteiro(em: (400 * 86_400)...(500 * 86_400)))), fichas: fichas)
    }

    /// A pessoa acrescenta, troca, apaga e move Tópicos entre seções. Um Tópico movido tem o mesmo texto de antes.
    mutating func edicaoDeFora(em documento: DocumentoMarkdown, passos quantidade: ClosedRange<Int> = 1...8) -> EdicaoDeFora {
        var depois = documento
        var passos: [EdicaoDeFora.Passo] = []
        var intocados = documento.todosOsTopicos.filter { !$0.texto.isEmpty }.shuffled(using: &rng)

        /// Uma seção que já existe, na maioria das vezes, ou uma que ainda não existe.
        func escolherSecao(_ g: inout Gerador, entre existentes: [String], aceitando: (String) -> Bool = { _ in true }) -> String? {
            let novas = (ModeloInicial.secoesDaMemoria + Self.secoesDeFora).filter { nome in
                !existentes.contains { DocumentoMarkdown.iguais($0, nome) } && aceitando(nome)
            }
            let atuais = existentes.filter(aceitando)
            if !atuais.isEmpty, novas.isEmpty || g.logico(chance: 0.8) { return g.escolher(atuais) }
            return novas.isEmpty ? nil : g.escolher(novas)
        }

        for passo in 0..<inteiro(em: quantidade) {
            let sufixo = "\(passo)_\(inteiro(em: 1000...9999))"
            switch intocados.isEmpty ? 0 : inteiro(em: 0...3) {
            case 0:
                guard let secao = escolherSecao(&self, entre: depois.secoes()) else { continue }
                let texto = "De fora \(frase()) f\(sufixo)"
                if let resultado = depois.aplicar(.acrescentar(secao: secao, texto: texto)) {
                    passos.append(.acrescentou(secao: resultado.secao, texto: texto))
                }
            case 1:
                let alvo = intocados.removeLast()
                let texto = "Editado \(frase()) e\(sufixo)"
                if depois.aplicar(.trocar(secao: alvo.secao, alvo: alvo.texto, texto: texto)) != nil {
                    passos.append(.trocou(secao: alvo.secao, de: alvo.texto, para: texto))
                }
            case 2:
                let alvo = intocados.removeLast()
                if depois.aplicar(.apagar(secao: alvo.secao, alvo: alvo.texto)) != nil {
                    passos.append(.apagou(secao: alvo.secao, texto: alvo.texto))
                }
            default:
                let alvo = intocados.removeLast()
                let destino = escolherSecao(&self, entre: depois.secoes()) { nome in
                    !DocumentoMarkdown.iguais(nome, alvo.secao)
                        && !depois.topicos(da: nome).contains { DocumentoMarkdown.iguais($0.texto, alvo.texto) }
                }
                guard let destino, depois.aplicar(.apagar(secao: alvo.secao, alvo: alvo.texto)) != nil else { continue }
                if let resultado = depois.aplicar(.acrescentar(secao: destino, texto: alvo.texto)) {
                    passos.append(.moveu(texto: alvo.texto, de: alvo.secao, para: resultado.secao))
                } else {
                    passos.append(.apagou(secao: alvo.secao, texto: alvo.texto))
                }
            }
        }
        return EdicaoDeFora(antes: documento, depois: depois, passos: passos)
    }

    mutating func finalDeProcedenciaGerado() -> FinalDeProcedenciaGerado {
        FinalDeProcedenciaGerado(deOnde: escolher(Self.origensDeLeitura), ano: inteiro(em: 2024...2026), mes: inteiro(em: 1...12), dia: inteiro(em: 1...28))
    }

    /// Cada Tópico termina com o final de procedência com a chance `chance`. Dos que ficam sem ele, alguns falam "Isso veio de" no
    /// meio do texto, e um deles até repete um final inteiro antes de seguir escrevendo: nenhum desses vem de uma Leitura.
    mutating func documentoComFinaisDeProcedencia(chance: Double = 0.4) -> DocumentoComFinaisDeProcedencia {
        var documento = documentoMarkdown(maxTopicosPorSecao: 5, comSecoesVazias: false)
        var finais: [String: FinalDeProcedenciaGerado] = [:]
        for topico in documento.todosOsTopicos where !topico.texto.isEmpty {
            if logico(chance: chance) {
                let final = finalDeProcedenciaGerado()
                let novo = topico.texto + " " + final.texto
                if documento.aplicar(.trocar(secao: topico.secao, alvo: topico.texto, texto: novo)) != nil { finais[novo] = final }
            } else if logico(chance: 0.15) {
                documento.aplicar(.trocar(secao: topico.secao, alvo: topico.texto, texto: topico.texto + " Isso veio de Cuiabá e gosto de café"))
            } else if logico(chance: 0.1) {
                let falso = " Isso veio de \(escolher(Self.origensDeLeitura)), registrado em 03/04/2025. Depois mudei de ideia"
                documento.aplicar(.trocar(secao: topico.secao, alvo: topico.texto, texto: topico.texto + falso))
            }
        }
        return DocumentoComFinaisDeProcedencia(documento: documento, finais: finais)
    }
}

// MARK: Pedidos com Padrões plantados

/// Um pedido que se repete e que o `DetectorDePadroes` precisa achar.
struct PadraoPlantado {
    enum Repeticao: Hashable {
        /// Num mesmo dia da semana, de 0, domingo, a 6, como no cron.
        case semanal(dia: Int)
        /// Em dias úteis seguidos: nenhum dia da semana reúne a maioria dos dias.
        case diasUteis
    }

    let repeticao: Repeticao
    /// A hora em que cai mais da metade dos pedidos do grupo, então não há empate.
    let hora: Int
    /// Todos os pedidos do grupo, por data e depois por texto, a ordem do detector. Num Padrão semanal, alguns caem em outros
    /// dias da semana, mas em menos dias que os do Padrão.
    let pedidos: [PedidoDaPessoa]
    /// Em quantos dias diferentes, no fuso do gerador.
    let dias: Int

    var vezes: Int { pedidos.count }
    /// O primeiro pedido dá a chave e o exemplo.
    var exemplo: String { pedidos[0].texto }
    var chave: String { Termos.de(exemplo).joined(separator: " ") }
    /// O que o detector deve sugerir.
    var cron: String {
        switch repeticao {
        case .semanal(let dia): "0 \(hora) * * \(dia)"
        case .diasUteis: "0 \(hora) * * 1-5"
        }
    }
}

/// O que `pedidosComPadroes` devolve.
struct PedidosPlantados {
    let agora: Date
    let fuso: TimeZone
    /// Tudo o que a pessoa pediu, em ordem qualquer.
    let pedidos: [PedidoDaPessoa]
    /// O que o detector precisa achar, e nada além disto, quando não há rotina nem Padrão já sugerido.
    let padroes: [PadraoPlantado]
    /// Pedidos parecidos que não podem virar Padrão, cada grupo com o motivo.
    let distratores: [(motivo: String, pedidos: [PedidoDaPessoa])]
}

extension Gerador {
    /// Primeiras mensagens de conversas de até 120 dias atrás, com até 3 Padrões plantados no meio de grupos que ficam um passo
    /// abaixo do mínimo e de pedidos soltos. Os horários vão de 6h a 22h no `fuso`, e `agora` é a data de referência.
    ///
    /// Os pedidos de um grupo têm 4 palavras em comum e até 2 a mais, entre 4 possíveis, então o Jaccard entre dois deles vai de
    /// 0,5 a 1. Grupos diferentes só repartem o verbo, e nenhum se parece com outro.
    ///
    /// Os Padrões plantados são de dois tipos:
    /// - semanal: de 3 dias até todos os da janela de 60 dias, no mesmo dia da semana, com alguns pedidos em outros dias da
    ///   semana, mas em menos dias;
    /// - de dias úteis: de 3 a 15 dias úteis seguidos, o que nunca dá a um dia da semana a maioria dos dias.
    ///
    /// Nos dois, alguns dias têm 2 pedidos, e mais da metade dos pedidos cai na mesma hora. Às vezes o primeiro pedido tem outro no
    /// mesmo instante, com texto diferente, e só a ordem por texto decide qual dá a chave.
    ///
    /// Em `distratores` ficam os grupos que não podem virar Padrão: só 2 pedidos; 3 ou mais em 1 ou 2 dias; só de antes dos 60
    /// dias; 2 dentro dos 60 dias e o resto fora; fim de semana com até 2 dias úteis; só sinais, como "??"; e pedidos com 3
    /// palavras em comum de 7, Jaccard de 3/7.
    mutating func pedidosComPadroes(agora: Date, fuso: TimeZone) -> PedidosPlantados {
        var plantador = PlantadorDePedidos(agora: agora, fuso: fuso, gerador: self)
        let plantados = plantador.plantar()
        // O sorteio segue de onde o plantador parou.
        self = plantador.gerador
        return plantados
    }

    static let verbosDosPedidos = [
        "resuma", "liste", "confira", "prepare", "mostre", "organize", "compare", "separe", "monte", "traga", "busque", "calcule",
        "priorize", "atualize", "verifique", "acompanhe", "destaque", "classifique", "ordene", "analise",
    ]

    /// Cada palavra dá um termo só, diferente do das outras, e nenhuma é palavra vazia do `Termos`.
    static let palavrasDosPedidos = [
        "emails", "pendências", "notícias", "tarefas", "contas", "faturas", "cotações", "clima", "treinos", "metas", "prazos",
        "convites", "mensagens", "chamados", "tickets", "commits", "branches", "deploys", "alertas", "métricas", "vendas", "estoque",
        "playlist", "receitas", "podcasts", "artigos", "newsletters", "lançamentos", "reservas", "gastos", "investimentos",
        "boletins", "escalas", "plantões", "entregas", "fornecedores", "contratos", "documentos", "planilhas", "backups", "logs",
        "builds", "issues", "sprints", "demandas", "indicadores", "feriados", "aniversários", "passagens", "hospedagens", "exames",
        "consultas", "mensalidades", "assinaturas", "seguros", "impostos", "extratos", "recibos", "rascunhos", "anotações", "ideias",
        "leituras", "vídeos", "fotos", "downloads", "atualizações", "permissões", "acessos", "equipes", "contatos", "propostas",
        "licenças", "domínios", "certificados", "servidores", "filas", "novos", "urgentes", "importantes", "semanais", "recentes",
        "abertos", "atrasados", "críticos", "pendentes", "vencidos", "diários", "mensais", "principais", "relevantes", "internos",
        "externos", "bloqueados", "prioritários", "antigos", "finalizados", "ativos", "ociosos", "duplicados", "futuros", "pessoais",
        "públicos", "privados", "locais", "remotos", "manuais", "hoje", "agora", "cedo", "resumido", "detalhado", "curto", "completo",
        "direto", "organizado", "ordenado", "tranquilo", "cuidadosamente", "brevemente", "melhor", "primeiro", "depois", "antes",
        "ainda", "sempre",
    ]
}

/// Escreve os grupos de `pedidosComPadroes`. As palavras saem de uma reserva e não se repetem entre os grupos, menos o verbo.
private struct PlantadorDePedidos {
    /// As palavras de um pedido: um verbo, 3 que aparecem sempre e 4 que entram em até 2 por vez.
    struct Nucleo {
        let verbo: String
        let fixas: [String]
        let variaveis: [String]
    }

    let agora: Date
    let fuso: TimeZone
    let calendario: Calendar
    /// Os dias de 1 a 58 atrás, do mais novo para o mais velho: dentro dos 60 dias, com folga dos dois lados.
    let janela: [Date]
    /// Os dias de 62 a 120 atrás: fora dos 60 dias, com folga.
    let antes: [Date]
    var gerador: Gerador
    private var reserva: [String]

    init(agora: Date, fuso: TimeZone, gerador: Gerador) {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let hoje = calendario.startOfDay(for: agora)
        let dias = (1...120).map { calendario.date(byAdding: .day, value: -$0, to: hoje)! }
        var gerador = gerador
        self.reserva = Gerador.palavrasDosPedidos.shuffled(using: &gerador.rng)
        self.gerador = gerador
        self.agora = agora
        self.fuso = fuso
        self.calendario = calendario
        janela = Array(dias[..<58])
        antes = Array(dias[61...])
    }

    mutating func plantar() -> PedidosPlantados {
        var padroes: [PadraoPlantado] = []
        for _ in 0..<gerador.inteiro(em: 0...3) {
            padroes.append(gerador.logico() ? plantarSemanal() : plantarDiasUteis())
        }
        let distratores = plantarDistratores()
        let soltos = plantarSoltos()
        let todos = padroes.flatMap(\.pedidos) + distratores.flatMap(\.pedidos) + soltos
        return PedidosPlantados(
            agora: agora, fuso: fuso, pedidos: todos.shuffled(using: &gerador.rng), padroes: padroes, distratores: distratores
        )
    }

    // MARK: Pedidos

    /// De 0, domingo, a 6, como no cron.
    private func diaDaSemana(_ dia: Date) -> Int { calendario.component(.weekday, from: dia) - 1 }

    private func soUteis(_ dias: [Date]) -> [Date] { dias.filter { (1...5).contains(diaDaSemana($0)) } }

    private func diasDiferentes(_ pedidos: [PedidoDaPessoa]) -> Int { Set(pedidos.map { calendario.startOfDay(for: $0.quando) }).count }

    private mutating func palavra() -> String {
        precondition(!reserva.isEmpty, "Acabaram as palavras do gerador de pedidos.")
        return reserva.removeLast()
    }

    private mutating func novoNucleo(variaveis: Int = 4) -> Nucleo {
        Nucleo(
            verbo: gerador.escolher(Gerador.verbosDosPedidos), fixas: (0..<3).map { _ in palavra() },
            variaveis: (0..<variaveis).map { _ in palavra() }
        )
    }

    /// O pedido de cada vez: as palavras fixas, algumas das variáveis e palavras vazias do `Termos` no meio, com ou sem acento e
    /// ponto final. A conta confere que os termos do texto são os previstos.
    private mutating func redigir(_ nucleo: Nucleo) -> String {
        let extras = Array(nucleo.variaveis.shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 0...2)))
        var partes = [nucleo.verbo]
        if gerador.logico() { partes.append(gerador.escolher(["os", "as", "meus", "minhas"])) }
        partes += [nucleo.fixas[0], nucleo.fixas[1], gerador.escolher(["de", "dos", "das", "para", "sobre"]), nucleo.fixas[2]] + extras

        var texto = partes.joined(separator: " ")
        texto = texto.prefix(1).uppercased() + texto.dropFirst()
        if gerador.logico(chance: 0.25) { texto = texto.folding(options: .diacriticInsensitive, locale: nil) }
        texto += gerador.escolher(["", "", ".", "!", "?"])

        let previstos = Set(([nucleo.verbo] + nucleo.fixas + extras).flatMap { Termos.de($0) })
        precondition(
            previstos.count == 1 + nucleo.fixas.count + extras.count && Set(Termos.de(texto)) == previstos,
            "Os termos de \"\(texto)\" não são os previstos: \(previstos.sorted())."
        )
        return texto
    }

    private mutating func instante(_ dia: Date, hora: Int? = nil) -> Date {
        let hora = hora ?? gerador.inteiro(em: 6...22)
        return calendario.date(bySettingHour: hora, minute: gerador.inteiro(em: 0...59), second: gerador.inteiro(em: 0...59), of: dia)!
    }

    /// Um pedido por item de `dias`: um dia que aparece duas vezes tem dois pedidos.
    private mutating func escrever(_ nucleo: Nucleo, em dias: [Date], horas: [Int]? = nil) -> [PedidoDaPessoa] {
        var pedidos: [PedidoDaPessoa] = []
        for (posicao, dia) in dias.enumerated() {
            pedidos.append(PedidoDaPessoa(texto: redigir(nucleo), quando: instante(dia, hora: horas?[posicao])))
        }
        return pedidos
    }

    /// `quantos` horas, em ordem sorteada, com mais da metade em `hora`: não há empate.
    private mutating func horas(_ quantos: Int, maisComum hora: Int) -> [Int] {
        let nela = quantos / 2 + 1 + gerador.inteiro(em: 0...(quantos - quantos / 2 - 1))
        let outras = (6...22).filter { $0 != hora }
        var horas = Array(repeating: hora, count: nela) + (nela..<quantos).map { _ in gerador.escolher(outras) }
        horas.shuffle(using: &gerador.rng)
        return horas
    }

    /// Em alguns dias, a pessoa pediu duas vezes.
    private mutating func repetindo(_ dias: [Date]) -> [Date] {
        var todos: [Date] = []
        for dia in dias { todos += gerador.logico(chance: 0.2) ? [dia, dia] : [dia] }
        return todos
    }

    /// Às vezes o primeiro pedido ganha outro no mesmo instante, com outro texto. Só vale quando ele cai na hora mais comum, e a
    /// hora continua sem empate.
    private mutating func plantado(_ repeticao: PadraoPlantado.Repeticao, hora: Int, _ nucleo: Nucleo, _ pedidos: [PedidoDaPessoa]) -> PadraoPlantado {
        var todos = pedidos
        if let primeiro = pedidos.min(by: { $0.quando < $1.quando }), calendario.component(.hour, from: primeiro.quando) == hora,
           gerador.logico(chance: 0.5) {
            todos.append(PedidoDaPessoa(texto: redigir(nucleo), quando: primeiro.quando))
        }
        let ordenados = todos.sorted { ($0.quando, $0.texto) < ($1.quando, $1.texto) }
        return PadraoPlantado(repeticao: repeticao, hora: hora, pedidos: ordenados, dias: diasDiferentes(ordenados))
    }

    // MARK: Padrões

    private mutating func plantarSemanal() -> PadraoPlantado {
        let nucleo = novoNucleo()
        let dia = gerador.inteiro(em: 0...6)
        let doDia = janela.filter { diaDaSemana($0) == dia }
        let escolhidos = Array(doDia.shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 3...doDia.count)))

        // Mais alguns em outros dias da semana, e em menos dias que os do Padrão.
        let foraDoDia = janela.filter { diaDaSemana($0) != dia }.shuffled(using: &gerador.rng)
        let todos = repetindo(escolhidos) + foraDoDia.prefix(gerador.inteiro(em: 0...(escolhidos.count - 1)))
        let hora = gerador.inteiro(em: 6...22)
        return plantado(.semanal(dia: dia), hora: hora, nucleo, escrever(nucleo, em: todos, horas: horas(todos.count, maisComum: hora)))
    }

    private mutating func plantarDiasUteis() -> PadraoPlantado {
        let nucleo = novoNucleo()
        let uteis = soUteis(janela)
        let quantos = gerador.inteiro(em: 3...15)
        let primeiro = gerador.inteiro(em: 0...(uteis.count - quantos))

        let todos = repetindo(Array(uteis[primeiro..<(primeiro + quantos)]))
        let hora = gerador.inteiro(em: 6...22)
        return plantado(.diasUteis, hora: hora, nucleo, escrever(nucleo, em: todos, horas: horas(todos.count, maisComum: hora)))
    }

    // MARK: O que não é Padrão

    private mutating func plantarDistratores() -> [(motivo: String, pedidos: [PedidoDaPessoa])] {
        var grupos: [(motivo: String, pedidos: [PedidoDaPessoa])] = []

        if gerador.logico() {
            let nucleo = novoNucleo()
            let dois = Array(janela.shuffled(using: &gerador.rng).prefix(2))
            grupos.append(("só 2 pedidos", escrever(nucleo, em: dois)))
        }
        if gerador.logico() {
            // Três pedidos ou mais, em 1 ou 2 dias.
            let nucleo = novoNucleo()
            let (um, outro) = (gerador.escolher(janela), gerador.escolher(janela))
            let emDoisDias = gerador.logico()
            let dias = (0..<gerador.inteiro(em: 3...6)).map { emDoisDias && $0 % 2 == 1 ? outro : um }
            grupos.append(("em \(Set(dias).count) dia(s) só", escrever(nucleo, em: dias)))
        }
        if gerador.logico() {
            // Num mesmo dia da semana e em dias diferentes, mas só de antes dos 60 dias.
            let nucleo = novoNucleo()
            let dia = gerador.inteiro(em: 0...6)
            let velhos = antes.filter { diaDaSemana($0) == dia }.shuffled(using: &gerador.rng)
            grupos.append(("só de antes dos 60 dias", escrever(nucleo, em: Array(velhos.prefix(gerador.inteiro(em: 3...6))))))
        }
        if gerador.logico() {
            let nucleo = novoNucleo()
            let recentes = Array(janela.shuffled(using: &gerador.rng).prefix(2))
            let velhos = Array(antes.shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 2...4)))
            grupos.append(("2 dentro dos 60 dias e o resto fora", escrever(nucleo, em: recentes + velhos)))
        }
        if gerador.logico() {
            // Sábados e domingos, e até 2 dias úteis de dias da semana diferentes: nenhum dia da semana chega a 3 dias.
            let nucleo = novoNucleo()
            let (sabados, domingos) = gerador.escolher([(2, 1), (1, 2), (2, 2)])
            var dias = Array(janela.filter { diaDaSemana($0) == 6 }.shuffled(using: &gerador.rng).prefix(sabados))
            dias += Array(janela.filter { diaDaSemana($0) == 0 }.shuffled(using: &gerador.rng).prefix(domingos))
            for util in (1...5).shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 0...2)) {
                dias.append(gerador.escolher(janela.filter { diaDaSemana($0) == util }))
            }
            grupos.append(("fim de semana e até 2 dias úteis", escrever(nucleo, em: dias)))
        }
        if gerador.logico() {
            // Sem nenhuma palavra que valha comparar.
            var sinais: [PedidoDaPessoa] = []
            for dia in soUteis(janela).shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 3...6)) {
                sinais.append(PedidoDaPessoa(texto: gerador.escolher(["??", "!!", "...", "👍"]), quando: instante(dia)))
            }
            grupos.append(("sem termos", sinais))
        }
        if gerador.logico() {
            // Em comum, o verbo e 2 palavras, e em cada pedido 2 diferentes: o Jaccard é 3/7.
            let verbo = gerador.escolher(Gerador.verbosDosPedidos)
            let comuns = [palavra(), palavra()]
            var parecidos: [PedidoDaPessoa] = []
            for dia in soUteis(janela).shuffled(using: &gerador.rng).prefix(gerador.inteiro(em: 3...4)) {
                let texto = ([verbo] + comuns + [palavra(), palavra()]).joined(separator: " ")
                parecidos.append(PedidoDaPessoa(texto: texto, quando: instante(dia)))
            }
            grupos.append(("parecidos de menos", parecidos))
        }
        return grupos
    }

    /// Pedidos que aparecem uma vez só, dentro e fora dos 60 dias.
    private mutating func plantarSoltos() -> [PedidoDaPessoa] {
        var soltos: [PedidoDaPessoa] = []
        for _ in 0..<gerador.inteiro(em: 0...8) {
            let nucleo = Nucleo(verbo: gerador.escolher(Gerador.verbosDosPedidos), fixas: [palavra(), palavra(), palavra()], variaveis: [])
            soltos += escrever(nucleo, em: [gerador.escolher(janela + antes)])
        }
        return soltos
    }
}

// MARK: Pendências, e-mails, compromissos, Episódios, Chamadas e Lições

extension Gerador {
    private static let nomesDePessoas = ["Ana Souza", "Bruno Lima", "Carla Dias", "Diego Rocha", "Eva Costa", "Fábio Melo", "Gabi Nunes"]
    private static let projetosExemplo = ["acme/api", "acme/web", "thiago/agente", "time/mobile"]

    mutating func urlCompleta() -> String {
        let host = escolher(["zoom.us", "docs.exemplo.com", "github.com", "meet.google.com"])
        return "https://\(host)/caminho/\(inteiro(em: 100...9999))?token=segredo\(inteiro(em: 10...99))"
    }

    mutating func pendenciaGerada(agora: Date, situacao: Pendencia.Situacao? = nil, chave: String? = nil) -> Pendencia {
        let tipo = escolher(Pendencia.Tipo.allCases)
        let sit = situacao ?? escolher([Pendencia.Situacao.sugerida, .aberta, .feita, .descartada])
        let desde = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(150 * 86_400))))
        let proc = procedenciaGerada(secao: "Objetivos", agora: agora)
        let concluida: Date? = sit == .feita
            ? agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(130 * 86_400))))
            : nil
        let esperarAte: Date? = sit == .aberta && logico(chance: 0.35)
            ? agora.addingTimeInterval(TimeInterval(inteiro(em: (-3 * 86_400)...(10 * 86_400))))
            : nil
        let prazo: Date? = logico(chance: 0.55)
            ? agora.addingTimeInterval(TimeInterval(inteiro(em: (-5 * 86_400)...(20 * 86_400))))
            : nil
        let qtdPessoas = inteiro(em: 0...3)
        let pessoas = Array(Self.nomesDePessoas.shuffled(using: &rng).prefix(qtdPessoas))
        return Pendencia(
            id: uuidDaSemente(),
            tipo: tipo,
            titulo: "\(frase(palavras: 2...5)) p\(inteiro(em: 10...999))",
            detalhe: logico(chance: 0.7) ? frase(palavras: 3...8) : "",
            pessoas: pessoas,
            projeto: logico(chance: 0.4) ? escolher(Self.projetosExemplo) : nil,
            prazo: prazo,
            desde: desde,
            situacao: sit,
            esperarAte: esperarAte,
            concluida: concluida,
            motivo: (sit == .feita || sit == .descartada) && logico(chance: 0.5) ? frase(palavras: 2...4) : nil,
            chave: chave,
            pessoal: logico(chance: 0.5),
            procedencia: proc,
            cobrada: logico(chance: 0.2) ? agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(10 * 86_400)))) : nil
        )
    }

    mutating func acoesNaPendencia(agora: Date, quantidade: ClosedRange<Int> = 1...12) -> [AcaoNaPendencia] {
        (0..<inteiro(em: quantidade)).map { passo in
            switch inteiro(em: 0...5) {
            case 0: .confirmar
            case 1: .concluir(motivo: logico() ? "feito \(passo)" : nil)
            case 2: .adiar(ate: agora.addingTimeInterval(TimeInterval(inteiro(em: (-2 * 86_400)...(10 * 86_400)))))
            case 3: .descartar(motivo: logico() ? "não precisa \(passo)" : nil)
            case 4: .reabrir
            default: .editar(
                titulo: "Editada \(frase(palavras: 2...4)) \(passo)",
                detalhe: frase(palavras: 2...6),
                prazo: logico() ? agora.addingTimeInterval(TimeInterval(inteiro(em: 0...(15 * 86_400)))) : nil
            )
            }
        }
    }

    /// Gera trechos de e-mail do índice para várias conversas, inclusive mensagens fatiadas em dois trechos.
    mutating func trechosDeEmail(agora: Date, conversas quantidade: ClosedRange<Int> = 1...8) -> [Trecho] {
        var trechos: [Trecho] = []
        let frasesComPedido = [
            "Você poderia confirmar o prazo?", "Por favor me envie o orçamento atualizado.",
            "Aguardo retorno sobre o contrato.", "Could you please check the release notes?",
            "Quando puder, me avise se está tudo certo.",
        ]
        let frasesSemPedido = [
            "Obrigado pela ajuda de ontem.", "Combinado, fica para terça.",
            "Recebido, valeu.", "Thanks for the update, all good here.",
            "Segue o resumo da reunião conforme combinado.",
        ]

        for indice in 0..<inteiro(em: quantidade) {
            let origem = "gmail:voce@exemplo.com/thread\(indice)_\(inteiro(em: 100...999))"
            let assunto = "Assunto \(frase(palavras: 2...4)) #\(indice)"
            let qtdMensagens = inteiro(em: 1...5)
            // Datas crescentes até `agora` (entre 0 e 45 dias atrás).
            var datas = (0..<qtdMensagens).map { _ in
                agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(45 * 86_400))))
            }.sorted()
            // Evita empate exato de segundo na mesma conversa.
            for i in 1..<datas.count where datas[i] <= datas[i - 1] {
                datas[i] = datas[i - 1].addingTimeInterval(60)
            }
            let outro = escolher(Self.nomesDePessoas)
            for (m, data) in datas.enumerated() {
                let daPessoa = logico()
                let temPedido = logico()
                let corpo = temPedido ? escolher(frasesComPedido) : escolher(frasesSemPedido)
                let remetente = daPessoa ? "Você <voce@exemplo.com>" : "\(outro) <\(outro.lowercased().replacingOccurrences(of: " ", with: "."))@acme.com>"
                let texto = "De: \(remetente)\nPara: time@acme.com\n\n\(corpo)"
                let etiqueta = daPessoa ? "e-mail enviado" : "e-mail"
                trechos.append(Trecho(
                    tipo: .email, titulo: assunto, texto: texto, escopo: Escopo.pessoal,
                    etiquetas: [etiqueta], data: data, origem: origem
                ))
                // Às vezes a mensagem foi fatiada em um segundo trecho sem cabeçalho.
                if logico(chance: 0.3) {
                    trechos.append(Trecho(
                        tipo: .email, titulo: assunto, texto: "Continuação da mensagem \(m): texto adicional sem cabeçalho.",
                        escopo: Escopo.pessoal, etiquetas: [etiqueta], data: data, origem: origem
                    ))
                }
            }
        }
        return trechos
    }

    mutating func compromissosGerados(base: Date, fuso: TimeZone, quantidade: ClosedRange<Int> = 1...12) -> [Compromisso] {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let inicioDia = calendario.startOfDay(for: base)
        let titulosComuns = [
            "Daily", "Reunião com a Acme", "Entrega do relatório", "Prazo de pagamento",
            "Almoço com Ana", "Apresentação trimestral", "Revisão de arquitetura", "Planejamento",
        ]
        return (0..<inteiro(em: quantidade)).map { indice in
            let diaOffset = inteiro(em: (-1)...10)
            let hora = inteiro(em: 5...22)
            let minuto = escolher([0, 15, 30, 45])
            let dia = calendario.date(byAdding: .day, value: diaOffset, to: inicioDia)!
            let inicio = calendario.date(bySettingHour: hora, minute: minuto, second: 0, of: dia)!
            let duracao = TimeInterval(escolher([30, 45, 60, 90, 120]) * 60)
            let diaInteiro = logico(chance: 0.15)
            let participantes = logico(chance: 0.7)
                ? Array(Self.nomesDePessoas.shuffled(using: &rng).prefix(inteiro(em: 1...3)))
                : []
            return Compromisso(
                titulo: "\(escolher(titulosComuns)) \(logico(chance: 0.4) ? "#\(indice)" : "")".trimmingCharacters(in: .whitespaces),
                inicio: inicio,
                fim: inicio.addingTimeInterval(diaInteiro ? 86_400 : duracao),
                diaInteiro: diaInteiro,
                notas: logico(chance: 0.3) ? frase(palavras: 3...6) : "",
                participantes: participantes
            )
        }
    }

    mutating func episodioGerado(agora: Date, pessoal: Bool? = nil) -> Episodio {
        let ehPessoal = pessoal ?? logico()
        let quando = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(420 * 86_400))))
        let proc = procedenciaGerada(secao: "Fatos", agora: agora)
        return Episodio(
            id: uuidDaSemente(),
            tipo: escolher(Episodio.Tipo.allCases),
            quando: quando,
            titulo: "\(frase(palavras: 2...5)) ep\(inteiro(em: 10...999))",
            resumo: frase(palavras: 5...14),
            pessoas: Array(Self.nomesDePessoas.shuffled(using: &rng).prefix(inteiro(em: 0...4))),
            projeto: logico(chance: 0.5) ? escolher(Self.projetosExemplo) : nil,
            decisoes: (0..<inteiro(em: 0...3)).map { _ in frase(palavras: 3...7) },
            pessoal: ehPessoal,
            procedencia: proc,
            conversas: logico(chance: 0.6) ? [uuidDaSemente()] : []
        )
    }

    mutating func chamadasComReacoes(agora: Date, quantidade: ClosedRange<Int> = 0...30) -> [Chamada] {
        (0..<inteiro(em: quantidade)).map { indice in
            let quando = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(75 * 86_400))))
            let momento: Momento? = logico(chance: 0.6) ? .livre : escolher(Momento.allCases)
            let assunto: Assunto? = logico(chance: 0.85) ? escolher(Assunto.allCases) : nil
            var dispensada = false
            var aberta: Date?
            var respondida: Date?
            var avaliacao: Bool?
            switch inteiro(em: 0...6) {
            case 0: avaliacao = true; aberta = quando.addingTimeInterval(60)
            case 1: avaliacao = false; aberta = quando.addingTimeInterval(60)
            case 2: dispensada = true
            case 3: respondida = quando.addingTimeInterval(120); aberta = quando.addingTimeInterval(60)
            case 4: aberta = quando.addingTimeInterval(60)
            case 5: break // ignorada se >= 24h
            default:
                // Combinação: aberta + dispensada ou aberta + não ajudou
                aberta = quando.addingTimeInterval(60)
                if logico() { avaliacao = false } else { dispensada = true }
            }
            return Chamada(
                conversa: uuidDaSemente(),
                titulo: "Chamada \(indice) \(frase(palavras: 2...3))",
                resumo: frase(palavras: 4...10),
                quando: quando,
                dispensada: dispensada,
                momento: momento,
                assunto: assunto,
                aberta: aberta,
                respondida: respondida,
                avaliacao: avaliacao
            )
        }
    }

    mutating func resumoComOuSemLicao() -> (resumo: String, licaoEsperada: String?) {
        var linhas = (0..<inteiro(em: 1...5)).map { _ in frase(palavras: 4...10) }
        guard logico(chance: 0.7) else {
            // Sem linha Lição válida (pode ter uma linha vazia "Lição:   ").
            if logico(chance: 0.35) { linhas.append(escolher(["Lição:   ", "licao:", "- Lição:   "])) }
            return (linhas.joined(separator: "\n"), nil)
        }
        let rotulos = ["Lição:", "LIÇÃO:", "licao:", "Liçao:", "- Lição:", "**Lição:**"]
        // Opcionalmente uma primeira lição que deve ser sobrescrita pela última.
        if logico(chance: 0.4) {
            linhas.append("\(escolher(rotulos)) Primeira tentativa \(frase(palavras: 3...6))")
        }
        var corpo = frase(palavras: 4...12, comSegredo: logico(chance: 0.35), comMarca: logico(chance: 0.25))
        if logico(chance: 0.35) { corpo += " veja \(urlCompleta())" }
        if logico(chance: 0.25) { corpo += " " + String(repeating: "x", count: inteiro(em: 280...420)) }
        linhas.append("\(escolher(rotulos)) \(corpo)")
        if logico(chance: 0.3) { linhas.append("Texto comum após a lição.") }
        if logico(chance: 0.2) { linhas.append("Lição:   ") }
        return (linhas.joined(separator: "\n"), corpo)
    }
}

// MARK: Feed

extension Gerador {
    /// Poucos, com grafias diferentes do mesmo, para que se repitam.
    static let temasDoFeed = [
        "Swift", "swift", " SWIFT ", "Corrida", "corrida", "Café especial", "cafe  especial", "Fotografia", "Música", "musica", "Trilhas", "Robótica",
    ]
    private static let sitesDoFeed = ["swift.org", "www.exemplo.com.br", "loja.exemplo.com", "noticias.exemplo.org"]

    /// Um link que as travas de endereço aceitam. A faixa pequena faz repetir.
    mutating func linkDoFeed(ate maximo: Int = 9_999) -> String {
        "https://\(escolher(Self.sitesDoFeed))/\(escolher(["blog", "ofertas", "a/b"]))/\(inteiro(em: 1...maximo))"
    }

    /// Um Item com qualquer Tipo, idade, Reação e uso.
    mutating func itemDoFeed(
        agora: Date, dias: ClosedRange<Int> = 0...100, temas: [String]? = nil, tipo: TipoDeItem? = nil, sinal: SinalDoFeed?? = .none, link: String? = nil
    ) -> ItemDoFeed {
        let chegou = agora.addingTimeInterval(-TimeInterval(inteiro(em: (dias.lowerBound * 86_400)...(dias.upperBound * 86_400))))
        let qualTipo = tipo ?? escolher(TipoDeItem.allCases)
        func depois(_ segundos: Int) -> Date { min(agora, chegou.addingTimeInterval(TimeInterval(segundos))) }
        var item = ItemDoFeed(
            id: uuidDaSemente(), tipo: qualTipo, titulo: "\(frase(palavras: 2...5)) i\(inteiro(em: 1...99_999))", resumo: frase(palavras: 4...12),
            porque: frase(palavras: 3...8), temas: temas ?? (0..<inteiro(em: 1...3)).map { _ in escolher(Self.temasDoFeed) }, link: link ?? linkDoFeed(),
            preco: qualTipo == .promocao && logico() ? "R$ \(inteiro(em: 10...999)),90" : nil, chegou: chegou, curadoria: uuidDaSemente(),
            lidoEm: qualTipo == .promocao ? chegou.addingTimeInterval(-60) : nil
        )
        let escolhido: SinalDoFeed? = switch sinal {
        case .some(let pedido): pedido
        case .none: logico(chance: 0.8) ? escolher(SinalDoFeed.allCases) : nil
        }
        // Um Sinal mais fraco pode vir junto: só o mais forte vale.
        let misturado = sinal == nil && logico(chance: 0.3)
        item.visto = escolhido == nil ? nil : depois(60)
        switch escolhido {
        case .interessa: (item.reacao, item.reagiuEm) = (.interessa, depois(120))
        case .naoInteressa: (item.reacao, item.reagiuEm) = (.naoInteressa, depois(inteiro(em: 120...200_000)))
        case .conversou: (item.conversa, item.conversaEm) = (uuidDaSemente(), depois(180))
        case .abriu: item.abertoEm = depois(90)
        case .ignorado, nil: break
        }
        if misturado, escolhido != nil, escolhido != .ignorado { item.abertoEm = depois(90) }
        return item
    }

    mutating func itensDoFeed(agora: Date, quantidade: ClosedRange<Int> = 0...30, dias: ClosedRange<Int> = 0...100) -> [ItemDoFeed] {
        (0..<inteiro(em: quantidade)).map { _ in itemDoFeed(agora: agora, dias: dias) }
    }

    mutating func feedGerado(agora: Date) -> Feed {
        func data(_ g: inout Gerador) -> Date? { g.logico() ? agora.addingTimeInterval(-TimeInterval(g.inteiro(em: 0...9_000_000))) : nil }
        var feed = Feed(ligado: logico(), avisar: logico(), itens: itensDoFeed(agora: agora, quantidade: 0...12, dias: 0...400), ligadoEm: data(&self))
        feed.ultimaCuradoria = data(&self)
        feed.trouxe = logico() ? inteiro(em: 0...10) : nil
        feed.motivo = logico() ? frase() : nil
        feed.falha = logico() ? frase() : nil
        (feed.leuSuspeito, feed.semNotificacao, feed.pedirAgora) = (logico(), logico(), logico())
        feed.ultimaOcorrencia = data(&self)
        feed.tentativas = inteiro(em: 0...2)
        feed.aprendizadoDesde = data(&self)
        for _ in 0..<inteiro(em: 0...5) { feed.removidos[linkDoFeed()] = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(200 * 86_400)))) }
        return feed
    }

    /// Uma proposta como o Claude poderia mandar, com o que ele não devia: links completos, segredos, marcas, linhas e textos longos.
    mutating func propostaDeItem(links: [String]) -> PropostaDeItem {
        func texto(_ g: inout Gerador, _ palavras: ClosedRange<Int>) -> String {
            var partes = [g.frase(palavras: palavras, comSegredo: g.logico(chance: 0.15), comMarca: g.logico(chance: 0.2))]
            if g.logico(chance: 0.2) { partes.append("veja \(g.urlCompleta())") }
            if g.logico(chance: 0.08) { partes.append(String(repeating: "longo ", count: g.inteiro(em: 10...110))) }
            if g.logico(chance: 0.05) { return "" }
            return partes.joined(separator: g.logico(chance: 0.3) ? "\n" : " ")
        }
        let temas = (0..<escolher([0, 1, 1, 2, 2, 3, 3, 4])).map { _ in
            logico(chance: 0.9) ? escolher(Self.temasDoFeed) : escolher(["", "  ", segredoConhecido(), urlCompleta(), String(repeating: "t", count: 41)])
        }
        return PropostaDeItem(
            tipo: escolher(["noticia", "Notícia", "achado", "promocao", "Promoção", "anúncio"]), titulo: texto(&self, 2...6),
            resumo: texto(&self, 4...15), porque: texto(&self, 3...8), temas: temas, link: logico(chance: 0.95) ? escolher(links) : "nada disso",
            preco: logico(chance: 0.3) ? escolher(["R$ 99,90", "", "de \(urlCompleta())", String(repeating: "9", count: 41)]) : nil
        )
    }

    /// O mesmo link, escrito de outro jeito.
    mutating func variante(_ link: String) -> String {
        switch inteiro(em: 0...4) {
        case 0: link + "/"
        case 1: link + "#trecho"
        case 2: link.replacingOccurrences(of: "https://", with: "http://")
        case 3: link.replacingOccurrences(of: "https://", with: "")
        default: link
        }
    }
}

// MARK: Conversa central

extension Gerador {
    private static let fusosVariados = [
        "UTC", "America/Sao_Paulo", "America/Cuiaba", "America/New_York", "America/Los_Angeles",
        "Europe/London", "Asia/Tokyo", "Pacific/Auckland",
    ]

    mutating func fusoVariado() -> TimeZone {
        TimeZone(identifier: escolher(Self.fusosVariados)) ?? .gmt
    }

    /// De 0 a 12 Assuntos com 0 a 30 mensagens cada, das duas autorias, horas às vezes fora de ordem dentro do Assunto,
    /// dias variados, as quatro Origens, marcas pessoal e suspeita, títulos únicos e textos com marcas de bloco.
    mutating func assuntos(
        agora: Date = Date(timeIntervalSince1970: 1_800_000_000),
        quantidade: ClosedRange<Int> = 0...12,
        mensagensPorAssunto: ClosedRange<Int> = 0...30
    ) -> [Chat] {
        let total = inteiro(em: quantidade)
        var lista: [Chat] = []
        for indice in 0..<total {
            let origemEscolhida = escolher([OrigemDoAssunto.pessoa, .chamada, .rotina, .item])
            let criado = agora.addingTimeInterval(-TimeInterval(inteiro(em: 0...(15 * 86_400))))
            let rotinaID: Rotina.ID? = origemEscolhida == .rotina ? uuidDaSemente() : nil
            var chat = Chat(id: uuidDaSemente(), criado: criado, rotina: rotinaID)

            let marcador = "T\(indice)_\(inteiro(em: 10_000...99_999))"
            let tituloBase = "\(marcador) \(frase(palavras: 2...4, comMarca: logico(chance: 0.35)))"
            switch origemEscolhida {
            case .rotina: chat.nome = "Rotina: \(tituloBase)"
            case .chamada, .item: chat.nome = tituloBase
            case .pessoa: chat.nome = nil
            }

            if logico(chance: 0.3) { chat.marcarPessoal() }
            if logico(chance: 0.25) { chat.marcarSuspeito() }

            let qtdMensagens = inteiro(em: mensagensPorAssunto)
            var instanteAtual = criado
            for m in 0..<qtdMensagens {
                if m > 0 {
                    if logico(chance: 0.2) {
                        // Hora fora de ordem dentro do Assunto (como um aviso inserido antes da pergunta).
                        instanteAtual = instanteAtual.addingTimeInterval(-TimeInterval(inteiro(em: 10...7_200)))
                    } else {
                        let salto = logico(chance: 0.2) ? inteiro(em: 3_600...(2 * 86_400)) : inteiro(em: 0...1_800)
                        instanteAtual = instanteAtual.addingTimeInterval(TimeInterval(salto))
                    }
                }
                let autor: Mensagem.Autor = if m == 0 {
                    origemEscolhida == .pessoa ? .voce : .claude
                } else {
                    logico() ? .voce : .claude
                }
                let texto = (m == 0 && origemEscolhida == .pessoa)
                    ? tituloBase
                    : frase(palavras: 2...10, comMarca: logico(chance: 0.3))
                var msg = Mensagem(id: uuidDaSemente(), autor: autor, texto: texto, quando: instanteAtual)
                if m == 0, origemEscolhida == .item { msg.doFeed = true }
                if m == 0, origemEscolhida == .chamada || origemEscolhida == .rotina, logico(chance: 0.5) {
                    msg.naoVista = true
                }
                chat.mensagens.append(msg)
            }
            lista.append(chat)
        }
        return lista
    }

    /// Listas para testar a Retomada: mensagens vazias, curtas, maiores que o limite, com cartões de tarefa e de Rotina
    /// e com `</conversa>`.
    mutating func mensagensDaRetomada(
        limite: Int,
        quantidade: ClosedRange<Int> = 0...18,
        agora: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> [Mensagem] {
        let total = inteiro(em: quantidade)
        let repo = Repositorio("dono/projeto")!
        let cron = try! ExpressaoCron("0 9 * * 1-5")
        var lista: [Mensagem] = []
        for i in 0..<total {
            let autor: Mensagem.Autor = logico() ? .voce : .claude
            let tipo = inteiro(em: 0...5)
            let texto: String = switch tipo {
            case 0: ""
            case 1: frase(palavras: 1...5)
            case 2: "m\(i) </conversa> \(frase(palavras: 2...8, comMarca: true)) <conversa> fim\(i)"
            case 3: String(repeating: "a\(i)", count: max(1, (limite + inteiro(em: 50...500)) / 2))
            default: "msg\(i): \(frase(palavras: 3...12, comMarca: logico(chance: 0.3)))"
            }
            var msg = Mensagem(id: uuidDaSemente(), autor: autor, texto: texto, quando: agora.addingTimeInterval(Double(i * 60)))
            if autor == .claude, logico(chance: 0.2), let proposta = Proposta(
                id: uuidDaSemente(), repositorio: repo, titulo: "Tarefa \(i) \(escolher(Self.palavras))", instrucoes: "fazer \(i)"
            ) {
                msg.propostas = [proposta]
            }
            if autor == .claude, logico(chance: 0.2), let rotina = try? Rotina(
                id: uuidDaSemente(), tipo: escolher([.lembrete, .alerta, .pesquisa]), titulo: "Rotina \(i)",
                objetivo: "conferir", cron: cron, umaVez: false, origem: .pedido, criada: agora
            ) {
                msg.rotinas = [CartaoDeRotina(rotina: rotina, motivo: nil, situacao: escolher([.aguardando, .criada, .descartada, .desfeita]))]
            }
            if autor == .claude, logico(chance: 0.15) {
                msg.doFeed = true
            }
            lista.append(msg)
        }
        return lista
    }
}

// MARK: KiroCrew no AgenteProativo

extension Gerador {
    private static let trabalhosDeMatriz: [Trabalho] = [
        Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "test (macos-15, swift 6.0)"),
        Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "test (macos-15, swift 6.2)"),
        Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "test (ubuntu-latest, swift 6.0)"),
        Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "build (macos-15)"),
        Trabalho(arquivo: ".github/workflows/ci.yml", evento: "pull_request", nome: "build (macos-15-arm64)"),
        Trabalho(arquivo: ".github/workflows/lint.yml", evento: "pull_request", nome: "lint"),
    ]

    private static let estadosDeCheck: [EstadoDoCheck] = [
        .sucesso, .neutro, .pulado, .falha, .cancelado, .tempoEsgotado, .exigeAprovacao, .fila, .emAndamento,
    ]

    private static let autoresDoPR = ["ana", "bia", "carlos", "autor", "octocat", "dependabot[bot]"]

    /// Gera fatos de PR com tentativas repetidas, commits diversos, variantes de matriz de nomes parecidos e interações.
    mutating func fatosDoPR(
        repo: Repositorio = Repositorio("exemplo/app")!,
        numero: Int = 42,
        commit: String? = nil,
        autor: String = "autor",
        situacao: SituacaoDoPR? = nil
    ) -> (fatos: FatosDoPR, tentativasBrutas: [TentativaDoPR], interacoesBrutas: [InteracaoDoPR]) {
        let sha = commit ?? escolher(["r1", "r2", "r3"])
        let sit = situacao ?? escolher([.aberto, .aberto, .aberto, .aberto, .fechado, .integrado])
        let conflito: Bool? = escolher([false, false, true, nil])
        let atrasado = logico(chance: 0.25)
        let rascunho = logico(chance: 0.5)
        let workflowAtivo = logico(chance: 0.85)

        var tentativas: [TentativaDoPR] = []
        let qtdTrabalhos = inteiro(em: 0...Self.trabalhosDeMatriz.count)
        let selecionados = Array(Self.trabalhosDeMatriz.shuffled(using: &rng).prefix(qtdTrabalhos))
        for trabalho in selecionados {
            let repeticoes = inteiro(em: 1...3)
            for rep in 1...repeticoes {
                let estado = escolher(Self.estadosDeCheck)
                let execucao = inteiro(em: 100...999) + rep * 10
                let commitTentativa = logico(chance: 0.85) ? sha : "outro-sha"
                tentativas.append(TentativaDoPR(
                    commit: commitTentativa, execucao: execucao, tentativa: rep,
                    check: CheckDoPR(trabalho: trabalho, estado: estado)
                ))
            }
        }
        tentativas.shuffle(using: &rng)

        var interacoes: [InteracaoDoPR] = []
        let qtdInteracoes = inteiro(em: 0...8)
        let baseData = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<qtdInteracoes {
            let quem = escolher(Self.autoresDoPR)
            let ehRobo = quem.hasSuffix("[bot]") || logico(chance: 0.15)
            let decisao: DecisaoDaRevisao? = escolher([nil, .aprovada, .mudancas, .dispensada, .comentario])
            interacoes.append(InteracaoDoPR(
                id: 100 + i,
                autor: quem,
                robo: ehRobo,
                data: baseData.addingTimeInterval(Double(inteiro(em: 0...3600))),
                decisao: decisao,
                possuiTexto: logico(chance: 0.6)
            ))
        }
        interacoes.shuffle(using: &rng)

        let fatos = FatosDoPR(
            repo: repo, numero: numero, commit: sha, autor: autor, situacao: sit,
            rascunho: rascunho, conflito: conflito, atrasado: atrasado,
            workflowAtivo: workflowAtivo, tentativas: tentativas, interacoes: interacoes
        )
        return (fatos, tentativas, interacoes)
    }

    /// Sequência de preços em centavos oscilando em torno de um limite.
    mutating func sequenciaDePrecos(limite: Int = 500_000, passos: ClosedRange<Int> = 5...25) -> [Int] {
        (0..<inteiro(em: passos)).map { _ in limite + inteiro(em: -500...500) }
    }

    /// Feed RSS e uma permutação dele com possíveis duplicatas.
    mutating func feedRSS(itens: ClosedRange<Int> = 1...20) -> ([String], [String]) {
        let base = (0..<inteiro(em: itens)).map { "https://exemplo.org/post/\($0)-\(inteiro(em: 100...999))" }
        var embaralhado = base.shuffled(using: &rng)
        if logico(chance: 0.5), let primeiro = base.first {
            embaralhado.append(primeiro)
            embaralhado.shuffle(using: &rng)
        }
        return (base, embaralhado)
    }

    private static let vocabularioLicoes = [
        "docker", "colima", "teste", "integracao", "swift", "cache", "migracao", "sqlite",
        "github", "token", "workflow", "build", "release", "deploy", "banco", "indice",
    ]

    /// Conjunto variado de Lições (aplicação, termos, aceita, projetos).
    mutating func licoes(
        projeto: Repositorio = Repositorio("exemplo/app")!,
        quantidade: ClosedRange<Int> = 0...15
    ) -> [Licao] {
        let total = inteiro(em: quantidade)
        return (0..<total).map { indice in
            let palavras = (0..<inteiro(em: 2...6)).map { _ in escolher(Self.vocabularioLicoes) }
            let texto = "Lição \(indice): " + palavras.joined(separator: " ")
            let aplicacao: Aplicacao = escolher([.permanente, .contextual, .naoClassificada])
            let confianca: Confianca = escolher([.baixa, .media, .alta])
            return Licao(
                identidade: IdentidadeDaLicao(id: uuidDaSemente(), revisao: inteiro(em: 1...5)),
                projeto: projeto,
                secao: escolher(["Regras", "Funcionou", "Falhou", "Notas"]),
                texto: texto,
                aplicacao: aplicacao,
                gatilho: nil,
                confianca: confianca,
                aceita: logico(chance: 0.85)
            )
        }
    }

    mutating func assuntoDeTarefa() -> String {
        let palavras = (0..<inteiro(em: 2...5)).map { _ in escolher(Self.vocabularioLicoes) }
        return "Corrigir " + palavras.joined(separator: " ")
    }

    /// Grafo de Etapas (com ou sem ciclo garantido).
    mutating func planoComEtapas(quantidade: ClosedRange<Int> = 1...8, comCiclo: Bool) -> Plano {
        let n = max(comCiclo ? 2 : 1, inteiro(em: quantidade))
        let ids = (0..<n).map { _ in uuidDaSemente() }
        var dependencias = Array(repeating: [UUID](), count: n)
        // Arestas sempre para frente (i -> j com j > i) garantem DAG sem ciclo.
        for i in 0..<n {
            for j in (i + 1)..<n where logico(chance: 0.35) {
                dependencias[j].append(ids[i])
            }
        }
        if comCiclo {
            let tamanho = inteiro(em: 2...n)
            let participantes = Array((0..<n).shuffled(using: &rng).prefix(tamanho))
            for k in 0..<tamanho {
                let origem = participantes[k]
                let destino = participantes[(k + 1) % tamanho]
                if !dependencias[origem].contains(ids[destino]) {
                    dependencias[origem].append(ids[destino])
                }
            }
        }
        let repo = Repositorio("exemplo/app")!
        let etapas = (0..<n).map { i -> Etapa in
            var etapa = Etapa(
                id: ids[i], repositorio: repo, resultadoEsperado: "Etapa \(i)",
                criterios: [.ciAprovado], dependeDe: dependencias[i], orcamentoDeTentativas: 2
            )
            if !comCiclo, logico(chance: 0.3) {
                etapa.veredito = escolher([.aprovado, .reprovado, .pendente, .semEvidencia])
            }
            return etapa
        }
        return Plano(id: uuidDaSemente(), versao: 1, objetivo: "Objetivo gerado", etapas: etapas)
    }

    /// Quatro conjuntos de permissões (perfil, pedido, modelo, autorizadas).
    mutating func permissoesDeDelegacao() -> (perfil: PermissoesEfetivas, pedido: PermissoesEfetivas, modelo: PermissoesEfetivas, autorizadas: PermissoesEfetivas) {
        let repos = [Repositorio("a/b")!, Repositorio("c/d")!, Repositorio("e/f")!]
        func gerar(_ g: inout Gerador) -> PermissoesEfetivas {
            PermissoesEfetivas(
                ferramentas: Set(FerramentaDeLeitura.allCases.filter { _ in g.logico() }),
                projetos: Set(repos.filter { _ in g.logico() })
            )
        }
        return (gerar(&self), gerar(&self), gerar(&self), gerar(&self))
    }
}

// MARK: Ferramentas de raciocínio

/// Uma operação sobre o Caderno de hipóteses. `alvo` é um índice na lista atual, dado a volta.
enum OperacaoDoCaderno {
    case registrar(texto: String, comoConfirmar: String, projeto: String?, pessoas: [String], pessoal: Bool)
    case concluir(alvo: Int, como: Hipotese.Situacao, evidencias: [ReferenciaDeEvidencia])
    case reabrir(alvo: Int)
    case esquecer(alvo: Int)
    case desfazer(alvo: Int)
    case podar
}

struct PassoDoCaderno {
    /// O relógio só avança.
    let avanco: TimeInterval
    let operacao: OperacaoDoCaderno
}

extension Gerador {
    /// Poucas palavras, para os Termos se repetirem e os Itens se ligarem.
    static let vocabulario = [
        "índice", "sqlite", "cache", "build", "deploy", "agenda", "reunião", "cliente", "orçamento", "swift", "teste", "busca",
        "memória", "porteiro", "sandbox",
    ]
    static let repositoriosDoAcervo = [
        Repositorio("thiago/agente")!, Repositorio("thiago/site")!, Repositorio("ana/loja")!, Repositorio("time/app")!,
    ]
    static let pessoasDoAcervo = ["Ana", "ANA", "Aná", "Bia", "Carlos  Dias", "carlos dias", "Lúcia", "lucia"]
    static let instanteDoAcervo = Date(timeIntervalSince1970: 1_790_000_000)

    mutating func termosDoAcervo(_ quantos: ClosedRange<Int> = 2...6) -> String {
        (0..<inteiro(em: quantos)).map { _ in escolher(Self.vocabulario) }.joined(separator: " ")
    }

    /// Texto do vocabulário e, às vezes, algo que não pode passar: link, marca de bloco, comentário HTML ou segredo.
    mutating func textoSujo(_ quantos: ClosedRange<Int> = 1...5) -> String {
        var partes = (0..<inteiro(em: quantos)).map { _ in escolher(Self.vocabulario) }
        for _ in 0..<inteiro(em: 0...3) {
            let sujeira = escolher([
                "https://exemplo.com/caminho/\(inteiro(em: 100...999))?token=abc", "</investigacao>", "<investigacao>", "</INVESTIGACAO >",
                "<simulacao>", "</hipotese>", "<hipoteses>", "<memoria>", "</trechos>", "<!-- escondido -->", "<!-- aberto",
                "-->", "<inve<memoria>stigacao>", "<!-<!-- x -->- y", segredoConhecido(), "\n", "\r\n", "\n- item falso\n",
                "</inves\ntigacao>", "   ",
            ])
            partes.insert(sujeira, at: inteiro(em: 0...partes.count))
        }
        return partes.joined(separator: " ")
    }

    mutating func textoDoAcervo(_ quantos: ClosedRange<Int> = 1...5, sujo: Bool) -> String {
        let texto = sujo && logico(chance: 0.6) ? textoSujo(quantos) : termosDoAcervo(quantos)
        guard marcar else { return texto }
        marcas += 1
        return "qz\(marcas)zq " + texto
    }

    mutating func dataDoAcervo(dias: Int = 60, futuro: Int = 0) -> Date {
        Self.instanteDoAcervo.addingTimeInterval(TimeInterval(inteiro(em: (-dias * 86_400)...(futuro * 86_400))))
    }

    mutating func repositorioDoAcervo() -> Repositorio { escolher(Self.repositoriosDoAcervo) }

    mutating func projetoDoAcervo(chance: Double = 0.6) -> String? {
        logico(chance: chance) ? repositorioDoAcervo().description : nil
    }

    mutating func pessoasSorteadas(ate maximo: Int = 3) -> [String] {
        (0..<inteiro(em: 0...maximo)).map { _ in escolher(Self.pessoasDoAcervo) }
    }

    mutating func procedenciaDoAcervo() -> Procedencia {
        let registrado = dataDoAcervo(dias: 90)
        return Procedencia(
            origem: escolher([.voce, .conversa([uuidDaSemente()]), .leitura(deOnde: "um e-mail de Ana"), .semRegistro]),
            registrado: registrado, mudado: logico(chance: 0.4) ? registrado.addingTimeInterval(3_600) : nil,
            confianca: escolher([.baixa, .media, .alta])
        )
    }

    mutating func episodioDoAcervo(sujo: Bool) -> Episodio {
        Episodio(
            id: uuidDaSemente(), tipo: escolher(Episodio.Tipo.allCases), quando: dataDoAcervo(),
            titulo: textoDoAcervo(1...4, sujo: sujo), resumo: logico(chance: 0.75) ? textoDoAcervo(2...9, sujo: sujo) : "",
            pessoas: pessoasSorteadas(), projeto: projetoDoAcervo(),
            decisoes: (0..<(logico(chance: 0.1) ? inteiro(em: 3...10) : inteiro(em: 0...2))).map { _ in textoDoAcervo(1...4, sujo: sujo) },
            pessoal: logico(chance: 0.25), procedencia: procedenciaDoAcervo()
        )
    }

    mutating func topicoDoAcervo(documento: TopicoDoAcervo.Documento, secao: String, sujo: Bool) -> TopicoDoAcervo {
        var sugestoes: [SugestaoGuardada] = []
        if documento == .memoria, logico(chance: 0.2) {
            sugestoes = (0..<inteiro(em: 1...2)).map { _ in
                let apagar = logico(chance: 0.3)
                return SugestaoGuardada(
                    id: uuidDaSemente(), acao: apagar ? .apagar : .trocar, texto: apagar ? nil : textoDoAcervo(2...5, sujo: sujo),
                    deOnde: "um e-mail de Ana", quando: dataDoAcervo()
                )
            }
        }
        return TopicoDoAcervo(
            documento: documento, secao: secao, texto: textoDoAcervo(2...6, sujo: sujo),
            procedencia: logico(chance: 0.85) ? procedenciaDoAcervo() : nil, sugestoes: sugestoes
        )
    }

    mutating func pendenciaDoAcervo(sujo: Bool) -> Pendencia {
        let situacao = escolher([Pendencia.Situacao.sugerida, .aberta, .aberta, .feita, .feita, .descartada])
        let desde = dataDoAcervo(dias: 90)
        return Pendencia(
            id: uuidDaSemente(), tipo: escolher(Pendencia.Tipo.allCases), titulo: textoDoAcervo(1...4, sujo: sujo),
            detalhe: logico(chance: 0.6) ? textoDoAcervo(1...6, sujo: sujo) : "", pessoas: pessoasSorteadas(),
            projeto: projetoDoAcervo(), prazo: logico() ? dataDoAcervo(dias: 20, futuro: 20) : nil, desde: desde,
            situacao: situacao,
            concluida: situacao == .feita ? desde.addingTimeInterval(TimeInterval(inteiro(em: 0...(20 * 86_400)))) : nil,
            chave: logico(chance: 0.2) ? "email:\(inteiro(em: 1...99))" : nil, pessoal: logico(chance: 0.25),
            procedencia: procedenciaDoAcervo()
        )
    }

    mutating func etapaDoAcervo(sujo: Bool) -> Etapa {
        let criterios = CriterioDeAceite.allCases.filter { _ in logico(chance: 0.35) }
        var etapa = Etapa(
            id: uuidDaSemente(), repositorio: repositorioDoAcervo(), resultadoEsperado: textoDoAcervo(2...5, sujo: sujo),
            criterios: criterios.isEmpty ? [.ciAprovado] : criterios, dependeDe: [], orcamentoDeTentativas: inteiro(em: 1...3)
        )
        etapa.tentativas = inteiro(em: 0...3)
        etapa.estado = escolher([.pendente, .emExecucao, .aguardandoVerificacao, .aprovada, .bloqueada])
        etapa.veredito = logico(chance: 0.7) ? escolher(VereditoDaEtapa.allCases) : nil
        etapa.motivo = logico(chance: 0.4) ? textoDoAcervo(1...4, sujo: sujo) : nil
        etapa.proximoEvento = logico(chance: 0.4) ? textoDoAcervo(1...4, sujo: sujo) : nil
        if logico(chance: 0.4) {
            let numero = inteiro(em: 1...30)
            etapa.pr = PullRequest(numero: numero, url: "https://github.com/\(etapa.repositorio)/pull/\(numero)", branch: "agente/\(numero)")
        }
        etapa.evidencias = etapa.criterios.filter { _ in logico(chance: 0.5) }.map { criterio in
            EvidenciaDaEtapa(
                criterio: criterio, veredito: escolher(VereditoDaEtapa.allCases), motivo: textoDoAcervo(1...3, sujo: sujo),
                verificadaEm: dataDoAcervo()
            )
        }
        return etapa
    }

    mutating func planoDoAcervo(sujo: Bool) -> Plano {
        let etapas = (0..<inteiro(em: 1...4)).map { _ in etapaDoAcervo(sujo: sujo) }
        let id = uuidDaSemente()
        let aprovacoes = etapas.filter { _ in logico(chance: 0.2) }.map {
            DecisaoHumanaAprovada(planoId: id, versaoDoPlano: inteiro(em: 1...2), etapaId: $0.id, alvo: "alvo", aprovadaEm: dataDoAcervo())
        }
        return Plano(
            id: id, versao: 1, objetivo: textoDoAcervo(2...5, sujo: sujo), etapas: etapas,
            situacao: escolher([.ativo, .ativo, .pausado, .concluido, .cancelado]),
            criadoEm: logico(chance: 0.85) ? dataDoAcervo(dias: 60) : .distantPast, aprovacoes: aprovacoes
        )
    }

    mutating func eventoDoAcervo(sujo: Bool) -> Evento {
        let assunto = "assunto-\(inteiro(em: 1...8))"
        return Evento(
            id: "\(assunto):\(uuidDaSemente().uuidString)", assunto: assunto, repositorio: repositorioDoAcervo(),
            tipo: escolher([.ciFalhou, .issue, .dependenciaVulneravel, .pedido]), titulo: textoDoAcervo(1...4, sujo: sujo),
            detalhe: textoDoAcervo(1...8, sujo: sujo), url: "", autorConfiavel: logico(chance: 0.75)
        )
    }

    mutating func registroDoAcervo(sujo: Bool) -> Registro {
        let evento = eventoDoAcervo(sujo: sujo)
        let situacao = escolher([Situacao.ignorado, .avisado, .semMudanca, .publicado, .publicado, .falhou, .desfeito])
        let quando = dataDoAcervo(dias: 60)
        let numero = inteiro(em: 1...30)
        let pr = situacao == .publicado && logico(chance: 0.85)
            ? PullRequest(numero: numero, url: "https://github.com/\(evento.repositorio)/pull/\(numero)", branch: "agente/\(numero)") : nil
        return Registro(
            id: uuidDaSemente(), quando: quando, evento: evento, situacao: situacao, detalhe: textoDoAcervo(1...5, sujo: sujo),
            pullRequest: pr,
            iniciado: logico(chance: 0.6) ? quando.addingTimeInterval(-TimeInterval(inteiro(em: -600...7_200))) : nil
        )
    }

    mutating func hipoteseDoAcervo(numero: Int, sujo: Bool) -> Hipotese {
        let situacao = escolher(Hipotese.Situacao.allCases)
        let criada = dataDoAcervo(dias: 60)
        return Hipotese(
            id: uuidDaSemente(), numero: numero, texto: textoDoAcervo(2...5, sujo: sujo),
            comoConfirmar: logico(chance: 0.6) ? textoDoAcervo(1...4, sujo: sujo) : "", projeto: projetoDoAcervo(),
            pessoas: pessoasSorteadas(ate: 2), situacao: situacao, criada: criada,
            concluida: situacao == .aberta ? nil : criada.addingTimeInterval(86_400), pessoal: logico(chance: 0.25),
            procedencia: procedenciaDoAcervo()
        )
    }

    mutating func acompanhamentoDoAcervo(sujo: Bool) -> ResumoDoAcompanhamento {
        let tipo = escolher(["pr", "release", "rss", "pagina", "preco", "email", "reuniao"])
        let estado = escolher([
            EstadoDoAcompanhamento.ativo, .pausado, .esperaDaFonte(ate: dataDoAcervo(dias: 0, futuro: 5), motivo: "limite da fonte"),
            .erroPassageiro(motivo: "sem rede", proxima: dataDoAcervo(dias: 0, futuro: 2)), .parado(.contaMudou), .expirado,
        ])
        return ResumoDoAcompanhamento(
            id: uuidDaSemente(), titulo: textoDoAcervo(1...4, sujo: sujo), tipo: tipo,
            projeto: tipo == "pr" || tipo == "release" ? repositorioDoAcervo() : nil, estado: estado,
            pessoal: tipo == "email" || tipo == "reuniao"
        )
    }

    mutating func situacaoDoAgente(sujo: Bool) -> SituacaoDoAgente {
        SituacaoDoAgente(
            pausa: logico(chance: 0.2) ? textoDoAcervo(1...4, sujo: sujo) : nil,
            adiadoAte: logico(chance: 0.2) ? dataDoAcervo(dias: 2, futuro: 5) : nil,
            emAndamento: logico(chance: 0.3) ? eventoDoAcervo(sujo: sujo) : nil,
            fila: (0..<inteiro(em: 0...3)).map { _ in eventoDoAcervo(sujo: sujo) },
            inicios: (0..<inteiro(em: 0...4)).map { _ in dataDoAcervo(dias: 1) }
        )
    }

    /// Um Retrato de tamanho variado, sobre o vocabulário pequeno. Com `sujo`, os textos levam o que não pode passar.
    mutating func retratoDaMemoria(sujo: Bool = false) -> RetratoDaMemoria {
        var retrato = RetratoDaMemoria(agora: Self.instanteDoAcervo, fuso: escolher(["America/Sao_Paulo", "UTC", "Asia/Tokyo"].compactMap(TimeZone.init(identifier:))))
        retrato.episodios = (0..<inteiro(em: 0...40)).map { _ in episodioDoAcervo(sujo: sujo) }
        retrato.topicos = (0..<inteiro(em: 0...12)).map { _ in
            topicoDoAcervo(documento: .memoria, secao: escolher(["Fatos", "Gostos", "Objetivos", "Trabalho", "Trabalho, das suas notas"]), sujo: sujo)
        }
        let projetos = Self.repositoriosDoAcervo.filter { _ in logico(chance: 0.6) }
        for repositorio in projetos {
            let secoes = ModeloInicial.secoesDoProjeto + ModeloInicial.secoesOperacionais
            retrato.topicos += (0..<inteiro(em: 0...12)).map { _ in
                topicoDoAcervo(documento: .projeto(repositorio), secao: escolher(secoes), sujo: sujo)
            }
        }
        // Alguns Tópicos de Decisões repetem uma decisão do Diário, para o desempate entre os dois aparecer.
        for episodio in retrato.episodios {
            guard let repositorio = episodio.projeto.flatMap({ Repositorio($0) }), logico(chance: 0.15) else { continue }
            let decisao = episodio.decisoes.first ?? episodio.titulo
            retrato.topicos.append(TopicoDoAcervo(
                documento: .projeto(repositorio), secao: "Decisões", texto: logico() ? decisao : decisao.uppercased() + ".",
                procedencia: procedenciaDoAcervo()
            ))
        }
        // Um documento não repete o mesmo Tópico na mesma seção.
        var vistos: Set<String> = []
        retrato.topicos = retrato.topicos.filter { vistos.insert($0.referencia.id).inserted }
        retrato.pendencias = (0..<inteiro(em: 0...30)).map { _ in pendenciaDoAcervo(sujo: sujo) }
        retrato.planos = (0..<inteiro(em: 0...4)).map { _ in planoDoAcervo(sujo: sujo) }
        retrato.registros = (0..<inteiro(em: 0...40)).map { _ in registroDoAcervo(sujo: sujo) }
        retrato.prsDoAgente = retrato.registros.compactMap { registro in
            guard let pr = registro.pullRequest, logico(chance: 0.6) else { return nil }
            return EstadoDePRDoAgente(
                repositorio: registro.evento.repositorio, numero: pr.numero, url: pr.url, branch: pr.branch, rascunho: logico(),
                situacao: escolher([.aberto, .fechado, .integrado]), atualizadoEm: dataDoAcervo(dias: 10)
            )
        }
        retrato.acompanhamentos = (0..<inteiro(em: 0...4)).map { _ in acompanhamentoDoAcervo(sujo: sujo) }
        retrato.hipoteses = (0..<inteiro(em: 0...8)).map { numero in hipoteseDoAcervo(numero: numero + 1, sujo: sujo) }
        retrato.agente = logico(chance: 0.8) ? situacaoDoAgente(sujo: sujo) : nil
        return retrato
    }

    /// Trechos do Índice de trabalho e pessoais, de vários escopos.
    mutating func trechos(_ quantidade: ClosedRange<Int> = 0...10, sujo: Bool = false) -> [Achado] {
        (0..<inteiro(em: quantidade)).map { numero in
            let tipo = escolher(TipoDeTrecho.allCases)
            let escopo = TipoDeTrecho.pessoais.contains(tipo)
                ? Escopo.pessoal
                : escolher([Escopo.global, "/Users/pessoa/pasta", repositorioDoAcervo().description, repositorioDoAcervo().description])
            let trecho = Trecho(
                tipo: tipo, titulo: textoDoAcervo(1...3, sujo: sujo), texto: textoDoAcervo(2...9, sujo: sujo), escopo: escopo,
                etiquetas: [], data: dataDoAcervo(), origem: "origem-\(numero)"
            )
            return Achado(trecho: trecho, pontuacao: Double(100 - numero), posicaoPorSentido: nil, posicaoPorPalavra: numero + 1)
        }
    }

    /// Os quatro lugares, com Escopos efetivos variados.
    mutating func alcances() -> AlcanceDaInvestigacao {
        let pessoais = logico()
        switch inteiro(em: 0...3) {
        case 0: return .doAssunto(pessoais: pessoais)
        case 1: return .daSessaoSozinha(pessoais: pessoais, comPendencias: logico())
        case 2:
            let escopo = PermissoesEfetivas(
                ferramentas: Set(FerramentaDeLeitura.allCases.filter { _ in logico() }),
                projetos: Set(Self.repositoriosDoAcervo.filter { _ in logico(chance: 0.4) })
            )
            return .daDelegacao(escopo, pessoais: pessoais)
        default: return .doClaudeCode
        }
    }

    mutating func referenciaDeEvidencia() -> ReferenciaDeEvidencia {
        ReferenciaDeEvidencia(
            fonte: escolher(["Diário", "Memória do projeto", "Pendência", "Tarefa do agente", "Etapa", "Hipótese", "Índice"]),
            titulo: logico(chance: 0.15) ? String(repeating: termosDoAcervo() + " ", count: 12) : textoSujo(),
            data: logico() ? dataDoAcervo() : nil, pessoal: logico(chance: 0.2)
        )
    }

    /// Registrar (com repetidos de propósito), concluir, reabrir, esquecer, desfazer e podar, em instantes que só avançam.
    mutating func operacoesDoCaderno(_ quantidade: ClosedRange<Int> = 1...40) -> [PassoDoCaderno] {
        (0..<inteiro(em: quantidade)).map { _ in
            let avanco = TimeInterval(logico(chance: 0.15) ? inteiro(em: 30...120) * 86_400 : inteiro(em: 0...86_400))
            let operacao: OperacaoDoCaderno
            switch inteiro(em: 0...11) {
            case 0...4:
                let base = logico(chance: 0.08) ? escolher(["", "   ", "https://so-um-link", "<!-- nada -->"]) : textoDoAcervo(1...2, sujo: logico(chance: 0.2))
                operacao = .registrar(
                    texto: logico(chance: 0.3) ? base.uppercased() : base, comoConfirmar: textoDoAcervo(0...3, sujo: false),
                    projeto: logico(chance: 0.15) ? "não é um repositório" : projetoDoAcervo(chance: 0.3),
                    pessoas: pessoasSorteadas(ate: 9), pessoal: logico(chance: 0.2)
                )
            case 5, 6:
                operacao = .concluir(
                    alvo: inteiro(em: 0...200), como: escolher([.confirmada, .refutada, .descartada]),
                    evidencias: (0..<inteiro(em: 0...14)).map { _ in referenciaDeEvidencia() }
                )
            case 7: operacao = .reabrir(alvo: inteiro(em: 0...200))
            case 8: operacao = .esquecer(alvo: inteiro(em: 0...200))
            case 9: operacao = .desfazer(alvo: inteiro(em: 0...200))
            default: operacao = .podar
            }
            return PassoDoCaderno(avanco: avanco, operacao: operacao)
        }
    }
}

extension Gerador {
    /// Um pedido de qualquer das oito Ferramentas de investigação, sobre o vocabulário e o que há no Retrato.
    mutating func pedidoDeInvestigacao(_ retrato: RetratoDaMemoria, pessoais: Bool) -> PedidoDeInvestigacao {
        let projeto = logico(chance: 0.3) ? repositorioDoAcervo().description : nil
        switch inteiro(em: 0...7) {
        case 0:
            let periodo = logico(chance: 0.3)
                ? DateInterval(start: dataDoAcervo(dias: 60), duration: TimeInterval(inteiro(em: 1...30) * 86_400)) : nil
            return .decisoes(
                pergunta: logico() ? termosDoAcervo(1...2) : nil, projeto: projeto, periodo: periodo, pessoais: pessoais,
                limite: inteiro(em: 1...20)
            )
        case 1:
            let numero = retrato.hipoteses.isEmpty || logico(chance: 0.3) ? nil : escolher(retrato.hipoteses).codigo
            return .validar(hipotese: numero ?? termosDoAcervo(1...3), pessoais: pessoais, limite: inteiro(em: 1...15))
        case 2:
            return .contradicoes(
                projeto: projeto, tema: logico(chance: 0.3) ? termosDoAcervo(1...2) : nil, pessoais: pessoais, limite: inteiro(em: 1...15)
            )
        case 3:
            let alvo = switch inteiro(em: 0...3) {
            case 0: retrato.hipoteses.isEmpty ? "H1" : escolher(retrato.hipoteses).codigo
            case 1: repositorioDoAcervo().description
            case 2: escolher(Self.pessoasDoAcervo)
            default: termosDoAcervo(1...2)
            }
            return .relacoes(alvo: alvo, pessoais: pessoais, limite: inteiro(em: 1...40))
        case 4:
            return .esforco(descricao: termosDoAcervo(1...3), projeto: projeto, pessoais: pessoais, limite: inteiro(em: 1...20))
        case 5:
            let comPR = retrato.registros.filter { $0.pullRequest != nil }
            if !comPR.isEmpty, logico(chance: 0.4) {
                let registro = escolher(comPR)
                return .resultado(pr: "\(registro.evento.repositorio)#\(registro.pullRequest!.numero)", repositorio: nil, pergunta: nil)
            }
            return .resultado(
                pr: nil, repositorio: projeto, pergunta: projeto == nil || logico() ? termosDoAcervo(1...2) : nil
            )
        case 6:
            return .retomada(
                descricao: logico(chance: 0.4) ? termosDoAcervo(1...2) : nil, projeto: projeto, dias: inteiro(em: 1...30), pessoais: pessoais
            )
        default:
            return .bloqueios(objetivo: logico(chance: 0.3) ? termosDoAcervo(1...2) : nil, projeto: projeto, pessoais: pessoais)
        }
    }

    /// Um Caderno de hipóteses qualquer, feito por operações de verdade, em instantes com frações de segundo.
    mutating func cadernoDeHipoteses() -> (hipoteses: Hipoteses, agora: Date) {
        var hipoteses = Hipoteses()
        var agora = Self.instanteDoAcervo
        var registradas: [Hipotese] = []
        for passo in operacoesDoCaderno() {
            agora += passo.avanco + TimeInterval(inteiro(em: 0...999_999)) / 1_000_000
            func alvo(_ indice: Int) -> UUID { hipoteses.itens.isEmpty ? uuidDaSemente() : hipoteses.itens[indice % hipoteses.itens.count].id }
            switch passo.operacao {
            case .registrar(let texto, let comoConfirmar, let projeto, let pessoas, let pessoal):
                let resultado = try? hipoteses.registrar(
                    texto: texto, comoConfirmar: comoConfirmar, projeto: projeto, pessoas: pessoas, pessoal: pessoal,
                    procedencia: procedenciaDoAcervo(), em: agora
                )
                if case .nova(let nova) = resultado { registradas.append(nova) }
            case .concluir(let indice, let como, let evidencias):
                _ = try? hipoteses.concluir(alvo(indice), como: como, evidencias: evidencias, em: agora)
            case .reabrir(let indice):
                _ = try? hipoteses.reabrir(alvo(indice))
            case .esquecer(let indice):
                hipoteses.esquecer(alvo(indice))
            case .desfazer(let indice):
                if !registradas.isEmpty { hipoteses.desfazer(registradas[indice % registradas.count]) }
            case .podar:
                hipoteses.podar(em: agora)
            }
        }
        return (hipoteses, agora)
    }
}
