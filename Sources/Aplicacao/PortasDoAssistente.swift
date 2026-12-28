import Dominio
import Foundation

/// Tira das suas falas o que você contou sobre você.
///
/// Só recebe o que você escreveu: nada do Claude nem do que as ferramentas trouxeram. Assim um e-mail ou uma página
/// não conseguem plantar "fatos" sobre você.
public protocol Aprendiz: Sendable {
    /// `falas` são suas, da mais antiga para a mais nova, e só a última é nova. `pergunta` é a do app, na apresentação.
    func aprender(de falas: [String], pergunta: String?, perfil: Perfil) async throws -> [Perfil.Fato]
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

/// Onde o perfil fica guardado.
public protocol ArquivoDoPerfil: Sendable {
    /// Vazio quando ainda não há perfil.
    func carregar() throws -> Perfil
    func salvar(_ perfil: Perfil) throws
    /// Apaga o perfil e o que sobrou das versões antigas dele.
    func apagar() throws
}
