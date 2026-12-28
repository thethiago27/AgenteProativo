import Dominio
import Foundation

/// Onde o Diário guarda os Episódios (`conhecimento/diario.json`, 0600).
public protocol ArquivoDoDiario: Sendable {
    /// Vazio quando não existe; lança quando está estragado.
    func carregar() throws -> Episodios
    func salvar(_ episodios: Episodios) throws
}

/// Guarda e mantém os Episódios (memória episódica), podando a cada gravação e sem sobrescrever arquivo estragado.
public actor Diario {
    private let arquivo: any ArquivoDoDiario
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private var cache: Episodios?

    public nonisolated let mudancas: AsyncStream<Episodios>
    private let avisar: AsyncStream<Episodios>.Continuation

    public init(
        arquivo: any ArquivoDoDiario,
        agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivo = arquivo
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    @discardableResult
    public func ler() throws -> Episodios {
        if let cache { return cache }
        let lidos = try arquivo.carregar()
        cache = lidos
        avisar.yield(lidos)
        return lidos
    }

    public func registrar(_ novos: [Episodio]) throws {
        guard !novos.isEmpty else { return }
        var atual = try ler()
        let antes = atual.itens
        atual.registrar(novos, fuso: fuso())
        guard atual.itens != antes else { return }
        try gravar(atual)
    }

    /// Troca título e resumo com origem "você" e Confiança alta.
    @discardableResult
    public func corrigir(_ id: Episodio.ID, titulo: String, resumo: String) throws -> Bool {
        var atual = try ler()
        guard atual.corrigir(id, titulo: titulo, resumo: resumo, agora: agora()) else { return false }
        try gravar(atual)
        return true
    }

    @discardableResult
    public func esquecer(_ id: Episodio.ID) throws -> Bool {
        var atual = try ler()
        guard atual.esquecer(id) else { return false }
        try gravar(atual)
        return true
    }

    public func noPeriodo(_ periodo: DateInterval) throws -> [Episodio] {
        let atual = try ler()
        return atual.itens
            .filter { $0.quando >= periodo.start && $0.quando <= periodo.end }
            .sorted { $0.quando > $1.quando }
    }

    private func gravar(_ episodios: Episodios) throws {
        var podados = episodios
        podados.podar(em: agora())
        try arquivo.salvar(podados)
        cache = podados
        avisar.yield(podados)
    }
}
