import Aplicacao
import Dominio
import Foundation

struct ErroRPC: Error, Hashable {
    let codigo: Int
    let mensagem: String
    let dados: JSON

    static let encerrada = ErroRPC(codigo: 0, mensagem: "O processo do agente encerrou", dados: .nulo)
}

enum SentidoNoProtocolo: String, Sendable {
    case saiu, chegou
}

/// JSON-RPC 2.0 por stdio, uma mensagem por linha, com pedidos nos dois sentidos.
actor ConexaoJSONRPC {
    typealias TratarPedido = @Sendable (_ metodo: String, _ parametros: JSON) async throws -> JSON
    typealias TratarAviso = @Sendable (_ metodo: String, _ parametros: JSON) async -> Void
    typealias Escuta = @Sendable (_ sentido: SentidoNoProtocolo, _ linha: Data, _ mensagem: JSON?) -> Void

    private let processo = Process()
    private let escrita: FileHandle
    private let aoPedido: TratarPedido
    private let aoAviso: TratarAviso
    private let aoEncerrar: @Sendable () async -> Void
    private let escuta: Escuta?
    private var pendentes: [Int: CheckedContinuation<JSON, any Error>] = [:]
    private var ultimoId = 0
    private(set) var aberta = true

    init(
        executavel: URL, argumentos: [String], ambiente: [String: String], log: URL?,
        rotulo: String = "processo",
        anotador: (any Anotador)? = nil,
        escuta: Escuta? = nil,
        aoPedido: @escaping TratarPedido, aoAviso: @escaping TratarAviso, aoEncerrar: @escaping @Sendable () async -> Void = {}
    ) throws {
        // Escrever num processo que morreu não pode derrubar o app.
        signal(SIGPIPE, SIG_IGN)
        self.aoPedido = aoPedido
        self.aoAviso = aoAviso
        self.aoEncerrar = aoEncerrar
        self.escuta = escuta

        let entrada = Pipe()
        let saida = Pipe()
        escrita = entrada.fileHandleForWriting
        processo.executableURL = executavel
        processo.arguments = argumentos
        processo.environment = ambiente
        processo.standardInput = entrada
        processo.standardOutput = saida
        processo.standardError = log.flatMap(Self.abrirLog) ?? FileHandle.nullDevice

        let inicio = Date()
        if let anotador {
            processo.terminationHandler = { proc in
                let porSinal = proc.terminationReason == .uncaughtSignal
                let codigo = proc.terminationStatus
                anotador.anotar(
                    .processo,
                    "Processo \(rotulo) encerrou (código \(codigo))",
                    campos: [
                        "processo": rotulo,
                        "acao": "encerrou",
                        "codigo": "\(codigo)",
                        "sinal": porSinal ? "sim" : "nao",
                    ],
                    duracao: max(0, Date().timeIntervalSince(inicio)),
                    falhou: codigo != 0 || porSinal,
                    rastro: Rastro(origem: .app, quem: rotulo)
                )
            }
        }

        let (blocos, produtor) = AsyncStream<Data>.makeStream()
        saida.fileHandleForReading.readabilityHandler = { leitura in
            let bloco = leitura.availableData
            if bloco.isEmpty {
                leitura.readabilityHandler = nil
                produtor.finish()
            } else {
                produtor.yield(bloco)
            }
        }
        try processo.run()
        anotador?.anotar(
            .processo,
            "Processo \(rotulo) abriu (pid \(processo.processIdentifier))",
            campos: [
                "processo": rotulo,
                "acao": "abriu",
                "executavel": executavel.path,
                "pid": "\(processo.processIdentifier)",
            ],
            rastro: Rastro(origem: .app, quem: rotulo)
        )

        Task { [weak self] in
            // Não herda o Rastro de quem abriu o processo.
            await ContextoDaTrilha.$rastro.withValue(nil) {
                var resto = Data()
                for await bloco in blocos {
                    resto.append(bloco)
                    while let fim = resto.firstIndex(of: 0x0A) {
                        let linha = Data(resto[resto.startIndex..<fim])
                        resto = Data(resto[resto.index(after: fim)...])
                        await self?.receber(linha)
                    }
                }
                await self?.encerrar()
            }
        }
    }

    func pedir(_ metodo: String, _ parametros: JSON) async throws -> JSON {
        guard aberta else { throw ErroRPC.encerrada }
        ultimoId += 1
        let id = ultimoId
        return try await withCheckedThrowingContinuation { retorno in
            pendentes[id] = retorno
            enviar(["jsonrpc": "2.0", "id": .numero(Double(id)), "method": .texto(metodo), "params": parametros])
        }
    }

    func avisar(_ metodo: String, _ parametros: JSON) {
        enviar(["jsonrpc": "2.0", "method": .texto(metodo), "params": parametros])
    }

    func encerrar() {
        guard aberta else { return }
        aberta = false
        if processo.isRunning { processo.terminate() }
        let abandonados = pendentes.values
        pendentes = [:]
        for retorno in abandonados { retorno.resume(throwing: ErroRPC.encerrada) }
        Task { [aoEncerrar] in await aoEncerrar() }
    }

    private func enviar(_ mensagem: JSON) {
        guard aberta, let linhaSemNL = try? JSONEncoder().encode(mensagem) else { return }
        escuta?(.saiu, linhaSemNL, mensagem)
        var dados = linhaSemNL
        dados.append(0x0A)
        do { try escrita.write(contentsOf: dados) } catch { encerrar() }
    }

    private func receber(_ linha: Data) async {
        let mensagem = try? JSONDecoder().decode(JSON.self, from: linha)
        escuta?(.chegou, linha, mensagem)
        // O adaptador pode escrever texto solto. Só JSON interessa.
        guard let mensagem else { return }

        guard let metodo = mensagem["method"].comoTexto else {
            guard let id = mensagem["id"].comoNumero, let retorno = pendentes.removeValue(forKey: Int(id)) else { return }
            if let codigo = mensagem["error"]["code"].comoNumero {
                let texto = mensagem["error"]["message"].comoTexto ?? "erro \(Int(codigo))"
                retorno.resume(throwing: ErroRPC(codigo: Int(codigo), mensagem: texto, dados: mensagem["error"]["data"]))
            } else {
                retorno.resume(returning: mensagem["result"])
            }
            return
        }
        if mensagem["id"] == .nulo {
            // Em ordem: o texto do agente chega em pedaços.
            await aoAviso(metodo, mensagem["params"])
        } else {
            // Em paralelo: uma aprovação pode levar minutos e não pode travar a leitura.
            Task { await self.responder(metodo, mensagem) }
        }
    }

    private func responder(_ metodo: String, _ mensagem: JSON) async {
        do {
            let resultado = try await aoPedido(metodo, mensagem["params"])
            enviar(["jsonrpc": "2.0", "id": mensagem["id"], "result": resultado])
        } catch {
            let codigo = (error as? ErroRPC)?.codigo ?? -32603
            let texto = (error as? ErroRPC)?.mensagem ?? "\(error)"
            enviar([
                "jsonrpc": "2.0", "id": mensagem["id"],
                "error": ["code": .numero(Double(codigo)), "message": .texto(texto)],
            ])
        }
    }

    /// Só você lê: um erro do adaptador pode citar a conversa. Vazio a cada vez que o processo abre.
    static func abrirLog(_ arquivo: URL) -> FileHandle? {
        try? ArquivoSoSeu.gravar(Data(), em: arquivo)
        return try? FileHandle(forWritingTo: arquivo)
    }
}
