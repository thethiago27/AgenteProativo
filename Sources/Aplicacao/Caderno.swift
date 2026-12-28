import Dominio
import Foundation

/// O perfil em uso no app. Cada mudança passa por aqui, uma de cada vez, e só aparece depois de gravada.
///
/// Toda mudança relê o arquivo antes: o `memoria perfil aceitar` pode ter mexido nele com o app aberto.
public actor Caderno {
    private let arquivo: any ArquivoDoPerfil
    private let agora: @Sendable () -> Date

    /// O perfil a cada mudança.
    public nonisolated let mudancas: AsyncStream<Perfil>
    private let avisar: AsyncStream<Perfil>.Continuation

    public init(arquivo: any ArquivoDoPerfil, agora: @escaping @Sendable () -> Date = { .now }) {
        self.arquivo = arquivo
        self.agora = agora
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Lê do disco e avisa quem acompanha.
    @discardableResult
    public func ler() throws -> Perfil {
        let perfil = try arquivo.carregar()
        avisar.yield(perfil)
        return perfil
    }

    /// Como está no disco, sem avisar ninguém.
    public func atual() throws -> Perfil { try arquivo.carregar() }

    /// Nulo sem nada para contar. Uma falha ao ler conta como perfil vazio: a conversa segue sem ele.
    public func texto(para destino: Perfil.Destino) -> String? {
        let texto = (try? arquivo.carregar())?.texto(para: destino) ?? ""
        return texto.isEmpty ? nil : texto
    }

    @discardableResult
    public func acrescentar(_ texto: String, em categoria: Perfil.Categoria, origem: Perfil.Origem = .voce) throws -> Perfil.Item? {
        try mudar { [agora] perfil in try perfil.acrescentar(texto, em: categoria, origem: origem, quando: agora()) }
    }

    public func editar(_ id: Perfil.Item.ID, texto: String, categoria: Perfil.Categoria? = nil) throws {
        try mudar { [agora] perfil in try perfil.editar(id, texto: texto, categoria: categoria, quando: agora()) }
    }

    public func apagar(_ id: Perfil.Item.ID) throws {
        try mudar { perfil in perfil.apagar(id) }
    }

    public func apagarTudo() throws {
        try arquivo.apagar()
        avisar.yield(Perfil())
    }

    /// Devolve o que de fato mudou.
    public func anotar(_ fatos: [Perfil.Fato], origem: Perfil.Origem) throws -> [Perfil.Anotacao] {
        try mudar { [agora] perfil in perfil.anotar(fatos, origem: origem, quando: agora()) }
    }

    /// Falso quando você já mexeu no item depois da anotação: ele fica como está.
    @discardableResult
    public func desfazer(_ anotacao: Perfil.Anotacao) throws -> Bool {
        try mudar { perfil in perfil.desfazer(anotacao) }
    }

    /// Lê, muda e grava de uma vez. O que der errado não chega ao disco.
    func mudar<T>(_ mudanca: (inout Perfil) throws -> T) throws -> T {
        let antes = try arquivo.carregar()
        var perfil = antes
        let resultado = try mudanca(&perfil)
        if perfil != antes { try arquivo.salvar(perfil) }
        avisar.yield(perfil)
        return resultado
    }
}
