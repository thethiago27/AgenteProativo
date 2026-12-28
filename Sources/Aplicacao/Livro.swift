import Dominio
import Foundation

/// Onde o Livro guarda as Pendências (`conhecimento/pendencias.json`, 0600).
public protocol ArquivoDePendencias: Sendable {
    /// Vazio quando não existe; lança quando o arquivo está estragado.
    func carregar() throws -> Pendencias
    func salvar(_ pendencias: Pendencias) throws
}

/// Guarda e muda as Pendências, um pedido de cada vez. Poda a cada gravação e recusa gravar por cima de um arquivo estragado.
public actor Livro {
    private let arquivo: any ArquivoDePendencias
    private let agora: @Sendable () -> Date
    private var cache: Pendencias?

    public nonisolated let mudancas: AsyncStream<Pendencias>
    private let avisar: AsyncStream<Pendencias>.Continuation

    public init(arquivo: any ArquivoDePendencias, agora: @escaping @Sendable () -> Date = { .now }) {
        self.arquivo = arquivo
        self.agora = agora
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    @discardableResult
    public func ler() throws -> Pendencias {
        if let cache { return cache }
        let lidas = try arquivo.carregar()
        cache = lidas
        avisar.yield(lidas)
        return lidas
    }

    @discardableResult
    public func abrir(_ nova: Pendencia) throws -> Pendencia? {
        var atual = try ler()
        guard let aberta = atual.abrir(nova) else { return nil }
        try gravar(atual)
        return aberta
    }

    public func aplicar(_ acao: AcaoNaPendencia, em id: Pendencia.ID) throws -> MudancaNaPendencia {
        var atual = try ler()
        let (antes, depois) = try atual.aplicar(acao, em: id, agora: agora())
        try gravar(atual)
        return MudancaNaPendencia(antes: antes, depois: depois)
    }

    /// Volta atrás a mudança se a Pendência ainda está exatamente como a mudança deixou.
    @discardableResult
    public func desfazer(_ mudanca: MudancaNaPendencia) throws -> Bool {
        var atual = try ler()
        guard atual.restaurar(antes: mudanca.antes, depois: mudanca.depois) else { return false }
        try gravar(atual)
        return true
    }

    @discardableResult
    public func sincronizar(_ leitura: LeituraDoVigia) throws -> BalancoDaSincronizacao {
        var atual = try ler()
        let balanco = atual.sincronizar(leitura, em: agora())
        try gravar(atual)
        return balanco
    }

    public func acompanhar(_ sim: Bool) throws {
        var atual = try ler()
        guard atual.acompanhar != sim else { return }
        atual.acompanhar = sim
        try gravar(atual)
    }

    private func gravar(_ pendencias: Pendencias) throws {
        var podadas = pendencias
        podadas.podar(em: agora())
        try arquivo.salvar(podadas)
        cache = podadas
        avisar.yield(podadas)
    }
}
