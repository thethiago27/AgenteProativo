import Dominio
import Foundation

/// Tira das suas falas o que você contou sobre você.
///
/// Só recebe o que você escreveu: nada do Claude nem do que as ferramentas trouxeram. Assim um e-mail ou uma página
/// não conseguem plantar "fatos" sobre você.
public protocol Aprendiz: Sendable {
    /// `falas` são suas, da mais antiga para a mais nova, e só a última é nova. `pergunta` é a do app, na apresentação.
    func aprender(de falas: [String], pergunta: String?, memoria: DocumentoMarkdown) async throws -> [Perfil.Fato]
}

/// Os moldes que você aprovou. Fica fora do alcance do assistente: ele não consegue se dar permissão.
public protocol MemoriaDeAprovacoes: Sendable {
    /// Vazio quando ainda não há nada.
    func carregar() throws -> [Aprovacao]
    func salvar(_ aprovacoes: [Aprovacao]) throws
}

/// A Lixeira do Mac: dá para recuperar o que foi parar nela.
public protocol Lixeira: Sendable {
    func mover(_ arquivo: URL) throws
}

/// O arquivo no disco mudou desde que foi aberto no editor: a gravação foi recusada.
public struct ConflitoDeArquivo: Error, Hashable, CustomStringConvertible {
    public let description = "O arquivo mudou no disco desde que foi aberto."
    public init() {}
}

extension ArquivoDeDocumento {
    /// Para quem não cria nada ao carregar.
    public func carregarSemCriar() throws -> DocumentoMarkdown { try carregar() }
}

/// Onde o SOUL.md e o MEMORIA.md ficam guardados.
public protocol ArquivoDeDocumento: Sendable {
    /// Onde ele está, para abrir no editor da pessoa. Nulo nos falsos.
    var caminho: URL? { get }
    /// Cria o arquivo do modelo inicial, ou do que havia antes, quando ele não existe.
    func carregar() throws -> DocumentoMarkdown
    /// Como `carregar`, sem criar nem migrar arquivo nenhum.
    func carregarSemCriar() throws -> DocumentoMarkdown
    func salvar(_ documento: DocumentoMarkdown) throws
    /// Só grava se o texto no disco ainda for `esperado`. Senão, lança `ConflitoDeArquivo`.
    func salvar(_ documento: DocumentoMarkdown, seAindaFor esperado: String) throws
}
