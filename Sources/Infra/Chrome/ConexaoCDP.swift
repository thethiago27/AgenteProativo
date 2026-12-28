import Foundation

/// Enquadramento puro do CDP por pipe: cada mensagem JSON termina num byte `0x00`.
struct Enquadramento: Sendable {
    private var resto = Data()

    init() {}

    mutating func alimentar(_ pedaco: Data) -> [Data] {
        guard !pedaco.isEmpty else { return [] }
        resto.append(pedaco)
        var mensagens: [Data] = []
        while let fim = resto.firstIndex(of: 0x00) {
            let mensagem = Data(resto[resto.startIndex..<fim])
            resto = Data(resto[resto.index(after: fim)...])
            if !mensagem.isEmpty { mensagens.append(mensagem) }
        }
        return mensagens
    }

    static func enquadrar(_ dados: Data) -> Data {
        var quadro = dados
        quadro.append(0x00)
        return quadro
    }
}

struct ErroCDP: Error, Hashable, CustomStringConvertible {
    let codigo: Int
    let mensagem: String

    var description: String { mensagem }

    static let prazo = ErroCDP(codigo: -1, mensagem: "O Chrome não respondeu.")
    static let encerrada = ErroCDP(codigo: -2, mensagem: "A conexão com o Chrome foi encerrada.")
}

/// Cliente Chrome DevTools Protocol sobre um par de pipes (byte `0x00` entre mensagens).
/// Não grava nenhum registro em disco nem no console, porque senhas passam por aqui.
actor ConexaoCDP {
    typealias TratarEvento = @Sendable (_ metodo: String, _ parametros: JSON, _ sessao: String?) async -> Void

    private let escrita: FileHandle
    private let leitura: FileHandle
    private let prazoPadrao: Duration
    private let aoEncerrar: @Sendable () async -> Void

    private var pendentes: [Int: CheckedContinuation<JSON, any Error>] = [:]
    private var ultimoId = 0
    private(set) var aberta = true

    private let produtorEventos: AsyncStream<(String, JSON, String?)>.Continuation

    init(
        escrita: FileHandle,
        leitura: FileHandle,
        prazo: Duration = .seconds(15),
        aoEvento: @escaping TratarEvento = { _, _, _ in },
        aoEncerrar: @escaping @Sendable () async -> Void = {}
    ) {
        signal(SIGPIPE, SIG_IGN)
        self.escrita = escrita
        self.leitura = leitura
        self.prazoPadrao = prazo
        self.aoEncerrar = aoEncerrar

        let (fluxoEventos, produtorEventos) = AsyncStream<(String, JSON, String?)>.makeStream()
        self.produtorEventos = produtorEventos

        // Os eventos rodam numa fila própria fora do laço de leitura para poderem enviar pedidos CDP sem travar.
        Task {
            for await (metodo, parametros, sessao) in fluxoEventos {
                await aoEvento(metodo, parametros, sessao)
            }
        }

        let (blocos, produtorBlocos) = AsyncStream<Data>.makeStream()
        leitura.readabilityHandler = { handle in
            let pedaco = handle.availableData
            if pedaco.isEmpty {
                handle.readabilityHandler = nil
                produtorBlocos.finish()
            } else {
                produtorBlocos.yield(pedaco)
            }
        }

        Task { [weak self] in
            var quadro = Enquadramento()
            for await bloco in blocos {
                for mensagem in quadro.alimentar(bloco) {
                    await self?.receber(mensagem)
                }
            }
            await self?.encerrar()
        }
    }

    func pedir(_ metodo: String, _ parametros: JSON = .objeto([:]), sessao: String? = nil, prazo: Duration? = nil) async throws -> JSON {
        guard aberta else { throw ErroCDP.encerrada }
        ultimoId += 1
        let id = ultimoId
        let tempo = prazo ?? prazoPadrao

        var objeto: [String: JSON] = [
            "id": .numero(Double(id)),
            "method": .texto(metodo),
            "params": parametros,
        ]
        if let sessao, !sessao.isEmpty {
            objeto["sessionId"] = .texto(sessao)
        }

        let relogio = Task { [weak self] in
            try? await Task.sleep(for: tempo)
            guard !Task.isCancelled else { return }
            await self?.expirar(id)
        }
        defer { relogio.cancel() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { retorno in
                guard aberta else {
                    retorno.resume(throwing: ErroCDP.encerrada)
                    return
                }
                pendentes[id] = retorno
                enviar(.objeto(objeto))
                if Task.isCancelled {
                    if let pendente = pendentes.removeValue(forKey: id) {
                        pendente.resume(throwing: CancellationError())
                    }
                }
            }
        } onCancel: {
            Task { await self.cancelar(id) }
        }
    }

    func encerrar() {
        guard aberta else { return }
        aberta = false
        leitura.readabilityHandler = nil
        try? escrita.close()
        try? leitura.close()
        produtorEventos.finish()
        let abandonados = pendentes.values
        pendentes = [:]
        for retorno in abandonados { retorno.resume(throwing: ErroCDP.encerrada) }
        Task { [aoEncerrar] in await aoEncerrar() }
    }

    private func expirar(_ id: Int) {
        guard let retorno = pendentes.removeValue(forKey: id) else { return }
        retorno.resume(throwing: ErroCDP.prazo)
    }

    private func cancelar(_ id: Int) {
        guard let retorno = pendentes.removeValue(forKey: id) else { return }
        retorno.resume(throwing: CancellationError())
    }

    private func enviar(_ mensagem: JSON) {
        guard aberta, let dados = try? JSONEncoder().encode(mensagem) else { return }
        do {
            try escrita.write(contentsOf: Enquadramento.enquadrar(dados))
        } catch {
            encerrar()
        }
    }

    private func receber(_ dados: Data) {
        guard let mensagem = try? JSONDecoder().decode(JSON.self, from: dados) else { return }
        if let metodo = mensagem["method"].comoTexto {
            produtorEventos.yield((metodo, mensagem["params"], mensagem["sessionId"].comoTexto))
            return
        }
        guard let idNumero = mensagem["id"].comoNumero,
              let retorno = pendentes.removeValue(forKey: Int(idNumero)) else { return }
        if case .objeto(let erro) = mensagem["error"] {
            let codigo = Int(erro["code"]?.comoNumero ?? -32000)
            let texto = erro["message"]?.comoTexto ?? "erro CDP \(codigo)"
            retorno.resume(throwing: ErroCDP(codigo: codigo, mensagem: texto))
        } else {
            retorno.resume(returning: mensagem["result"])
        }
    }
}
