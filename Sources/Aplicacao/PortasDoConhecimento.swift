import Dominio
import Foundation

/// Um lugar de onde vem conhecimento: notas, regras, sessões, repositórios.
public protocol FonteDeConhecimento: Sendable {
    /// Estável entre execuções. Serve para saber o que apagar quando um arquivo some.
    var nome: String { get }
    /// Tem de ser barato: só diz o que existe e se mudou.
    func origens() async throws -> [Origem]
    /// Só é chamado para o que mudou.
    func documentos(de origem: Origem) async throws -> [Documento]
    /// Perguntado sobre uma origem que saiu da lista: o que já foi indexado dela fica?
    /// O Claude Code apaga sessões antigas, mas o que se aprendeu nelas vale.
    func guarda(_ origemSumida: String) -> Bool
    /// Quantas origens reler de cada vez. O resto fica para a próxima passada. Nulo é sem limite.
    var porPassada: Int? { get }
}

extension FonteDeConhecimento {
    public func guarda(_ origemSumida: String) -> Bool { false }
    public var porPassada: Int? { nil }
}

/// A fonte inteira parou de responder: não adianta tentar as outras origens agora.
public struct FonteIndisponivel: Error, CustomStringConvertible {
    public let description: String
    public init(_ motivo: String) { description = motivo }
}

/// Transforma texto em vetor. Trocar de modelo é escrever outro destes.
public protocol Codificador: Sendable {
    /// Muda sempre que os vetores deixam de ser comparáveis com os anteriores.
    var nome: String { get }
    /// Para o texto que vai ser guardado.
    func codificar(_ texto: String) async throws -> [Float]
    /// Para a pergunta. Há modelos que tratam os dois de jeitos diferentes.
    func codificarPergunta(_ pergunta: String) async throws -> [Float]
}

extension Codificador {
    public func codificarPergunta(_ pergunta: String) async throws -> [Float] { try await codificar(pergunta) }
}

/// Quem responde perguntas sobre o que já se sabe.
public protocol Buscador: Sendable {
    func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado]
}

public struct TrechoCodificado: Sendable {
    public let trecho: Trecho
    public let vetor: [Float]

    public init(trecho: Trecho, vetor: [Float]) {
        self.trecho = trecho
        self.vetor = vetor
    }
}

/// Nada aqui apaga em massa: parte do que está no índice pode não existir mais em lugar nenhum.
public protocol Indice: Sendable {
    /// Assinatura gravada de cada origem de uma fonte.
    func assinaturas(fonte: String) async throws -> [String: String]
    /// Troca, de uma vez, todos os trechos de uma origem. `modelo` é quem gerou os vetores.
    func substituir(_ origem: Origem, fonte: String, modelo: String, por trechos: [TrechoCodificado]) async throws
    func remover(origem: String, fonte: String) async throws
    /// O que está gravado de uma origem, para refazer os vetores quando o arquivo não existe mais.
    func guardados(origem: String, fonte: String) async throws -> [Trecho]
    /// Apaga o que veio destas pastas, inclusive o que não tem mais arquivo.
    func esquecer(pastas: [String]) async throws
    /// Apaga tudo de uma fonte, inclusive o registro do que já foi lido.
    func esquecer(fonte: String) async throws
    /// Vetores já calculados para textos idênticos, para não recalcular o que não mudou.
    func vetoresConhecidos(_ textos: [String], modelo: String) async throws -> [String: [Float]]
    /// Só compara com vetores do mesmo modelo.
    func porSentido(_ vetor: [Float], modelo: String, filtro: Filtro, limite: Int) async throws -> [Int64]
    func porPalavras(_ termos: [String], filtro: Filtro, limite: Int) async throws -> [Int64]
    func trechos(_ ids: [Int64]) async throws -> [Int64: Trecho]
    /// Os trechos destes tipos com data no período, do mais antigo para o mais novo.
    func noPeriodo(_ periodo: DateInterval, tipos: Set<TipoDeTrecho>, limite: Int) async throws -> [Trecho]
    /// Os trechos destes tipos com data a partir de `desde`, do mais novo para o mais antigo.
    func recentes(desde: Date, tipos: Set<TipoDeTrecho>, limite: Int) async throws -> [Trecho]
    func total() async throws -> Int
    /// Para destilar: tudo destas fontes e tipos, do mais novo para o mais antigo.
    func maisNovos(fontes: [String], tipos: Set<TipoDeTrecho>) async throws -> [Trecho]
}
