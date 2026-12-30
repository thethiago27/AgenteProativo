import Dominio
import Foundation

/// Onde o Caderno de hipóteses fica guardado (`conhecimento/hipoteses.json`, 0600).
public protocol ArquivoDeHipoteses: Sendable {
    /// Vazio quando não existe; lança quando o arquivo está estragado.
    func carregar() throws -> Hipoteses
    func salvar(_ hipoteses: Hipoteses) throws
}

/// Guarda e muda as Hipóteses, um pedido de cada vez. Poda a cada gravação e recusa gravar por cima de um arquivo estragado.
public actor CadernoDeHipoteses {
    private let arquivo: any ArquivoDeHipoteses
    private let agora: @Sendable () -> Date
    private var cache: Hipoteses?

    public nonisolated let mudancas: AsyncStream<Hipoteses>
    private let avisar: AsyncStream<Hipoteses>.Continuation

    public init(arquivo: any ArquivoDeHipoteses, agora: @escaping @Sendable () -> Date = { .now }) {
        self.arquivo = arquivo
        self.agora = agora
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    @discardableResult
    public func ler() throws -> Hipoteses {
        if let cache { return cache }
        let lidas = try arquivo.carregar()
        cache = lidas
        avisar.yield(lidas)
        return lidas
    }

    public func registrar(_ pedido: PedidoDeHipotese, pessoal: Bool, procedencia: Procedencia) throws -> ResultadoDoRegistro {
        try mudar {
            try $0.registrar(
                texto: pedido.texto, comoConfirmar: pedido.comoConfirmar, projeto: pedido.projeto, pessoas: pedido.pessoas,
                pessoal: pessoal, procedencia: procedencia, em: agora()
            )
        }
    }

    public func concluir(_ id: UUID, como: Hipotese.Situacao, evidencias: [ReferenciaDeEvidencia]) throws -> Hipotese {
        try mudar { try $0.concluir(id, como: como, evidencias: evidencias, em: agora()) }
    }

    public func reabrir(_ id: UUID) throws -> Hipotese { try mudar { try $0.reabrir(id) } }

    @discardableResult
    public func esquecer(_ id: UUID) throws -> Bool { try mudar { $0.esquecer(id) } }

    /// Só apaga se a Hipótese ainda está como nasceu.
    @discardableResult
    public func desfazer(_ registrada: Hipotese) throws -> Bool { try mudar { $0.desfazer(registrada) } }

    /// Sem mudança nenhuma, nada é gravado.
    private func mudar<T>(_ mudanca: (inout Hipoteses) throws -> T) throws -> T {
        var atual = try ler()
        let antes = atual
        let resultado = try mudanca(&atual)
        guard atual != antes else { return resultado }
        atual.podar(em: agora())
        try arquivo.salvar(atual)
        cache = atual
        avisar.yield(atual)
        return resultado
    }
}
