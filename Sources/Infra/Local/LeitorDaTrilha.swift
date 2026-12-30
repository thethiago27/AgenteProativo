import Dominio
import Foundation

public struct LeitorDaTrilha: Sendable {
    public struct Lida: Hashable, Sendable {
        public let passo: PassoDaTrilha
        public let linha: Data

        public init(passo: PassoDaTrilha, linha: Data) {
            self.passo = passo
            self.linha = linha
        }
    }

    public let pasta: URL
    private let agora: @Sendable () -> Date

    public init(pasta: URL, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.pasta = pasta
        self.agora = agora
    }

    public var existe: Bool {
        FileManager.default.fileExists(atPath: pasta.path)
    }

    public func url(dia: String, protocolo: Bool = false) -> URL {
        let dir = protocolo ? pasta.appendingPathComponent("protocolo") : pasta
        return dir.appendingPathComponent("\(dia).jsonl")
    }

    public func dias() throws -> [(dia: String, bytes: Int, bytesDoProtocolo: Int)] {
        guard existe else { return [] }
        var porDia: [String: (bytes: Int, proto: Int)] = [:]

        func varrer(_ dir: URL, protocolo: Bool) throws {
            guard FileManager.default.fileExists(atPath: dir.path) else { return }
            let itens = try FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
            )
            for item in itens {
                let nome = item.lastPathComponent
                guard nome.hasSuffix(".jsonl") else { continue }
                let dia = String(nome.dropLast(".jsonl".count))
                guard TrilhaEmArquivo.ehDiaValido(dia) else { continue }
                let vals = try item.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard vals.isRegularFile == true else { continue }
                let tam = vals.fileSize ?? 0
                var atual = porDia[dia] ?? (0, 0)
                if protocolo { atual.proto += tam } else { atual.bytes += tam }
                porDia[dia] = atual
            }
        }

        try varrer(pasta, protocolo: false)
        try varrer(pasta.appendingPathComponent("protocolo"), protocolo: true)

        return porDia
            .map { (dia: $0.key, bytes: $0.value.bytes, bytesDoProtocolo: $0.value.proto) }
            .sorted { $0.dia > $1.dia }
    }

    /// Só leitura: pula a última linha quando não termina em `\n` e as que não decodificam.
    public func ler(dia: String, protocolo: Bool = false) throws -> [Lida] {
        let arquivo = url(dia: dia, protocolo: protocolo)
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return [] }
        let dados = try Data(contentsOf: arquivo)
        return Self.decodificarCompletas(dados).lidas
    }

    public func tamanho(dia: String, protocolo: Bool = false) -> UInt64 {
        let arquivo = url(dia: dia, protocolo: protocolo)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: arquivo.path),
              let size = attrs[.size] as? NSNumber
        else { return 0 }
        return size.uint64Value
    }

    /// Lê o que foi acrescentado desde `posicao` e passa para o arquivo do dia seguinte quando o dia vira.
    public func seguir(
        desde dia: String,
        posicao: UInt64,
        protocolo: Bool = false,
        fuso: TimeZone = .autoupdatingCurrent,
        intervalo: Duration = .milliseconds(500)
    ) -> AsyncStream<Lida> {
        let pasta = self.pasta
        let agora = self.agora
        return AsyncStream { continuacao in
            let tarefa = Task.detached(priority: .utility) {
                let leitor = LeitorDaTrilha(pasta: pasta, agora: agora)
                var diaAtual = dia
                var offset = posicao
                var pendente = Data()

                func drenar(dia: String) {
                    let arquivo = leitor.url(dia: dia, protocolo: protocolo)
                    guard let handle = try? FileHandle(forReadingFrom: arquivo) else { return }
                    defer { try? handle.close() }
                    let tamanho = (try? handle.seekToEnd()) ?? 0
                    if tamanho < offset {
                        // Arquivo foi truncado ou recriado
                        offset = 0
                        pendente.removeAll(keepingCapacity: true)
                    }
                    guard tamanho > offset else { return }
                    do {
                        try handle.seek(toOffset: offset)
                        if let lido = try handle.readToEnd(), !lido.isEmpty {
                            offset += UInt64(lido.count)
                            pendente.append(lido)
                            let (lidas, resto) = Self.decodificarCompletas(pendente)
                            pendente = resto
                            for item in lidas {
                                continuacao.yield(item)
                            }
                        }
                    } catch {
                        return
                    }
                }

                while !Task.isCancelled {
                    drenar(dia: diaAtual)
                    let hoje = LinhaDaTrilha.dia(de: agora(), fuso: fuso)
                    if hoje != diaAtual {
                        // Drena mais uma vez antes de virar o dia
                        drenar(dia: diaAtual)
                        diaAtual = hoje
                        offset = 0
                        pendente.removeAll(keepingCapacity: true)
                        drenar(dia: diaAtual)
                    }
                    try? await Task.sleep(for: intervalo)
                }
                continuacao.finish()
            }
            continuacao.onTermination = { _ in
                tarefa.cancel()
            }
        }
    }

    private static func decodificarCompletas(_ dados: Data) -> (lidas: [Lida], resto: Data) {
        var lidas: [Lida] = []
        var inicio = dados.startIndex
        while inicio < dados.endIndex {
            guard let fim = dados[inicio...].firstIndex(of: 0x0A) else {
                return (lidas, Data(dados[inicio..<dados.endIndex]))
            }
            let linha = Data(dados[inicio...fim])
            if let passo = LinhaDaTrilha.decodificar(linha) {
                lidas.append(Lida(passo: passo, linha: linha))
            }
            inicio = dados.index(after: fim)
        }
        return (lidas, Data())
    }
}
