import Foundation

struct ErroDeComando: Error, CustomStringConvertible {
    let comando: String
    let codigo: Int32
    let saida: String
    var description: String { "\(comando) falhou (\(codigo)): \(saida.suffix(400))" }
}

enum Comando {
    /// Roda até o fim e devolve a saída padrão.
    static func rodar(_ executavel: String, _ argumentos: [String], ambiente: [String: String]) async throws -> String {
        // Arquivos no lugar de pipes: saída grande não trava o processo.
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("comando-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        let (saida, erros) = (pasta.appendingPathComponent("saida"), pasta.appendingPathComponent("erros"))
        for arquivo in [saida, erros] { try Data().write(to: arquivo) }

        let processo = Process()
        processo.executableURL = URL(fileURLWithPath: executavel)
        processo.arguments = argumentos
        processo.environment = ambiente
        processo.standardInput = FileHandle.nullDevice
        processo.standardOutput = try FileHandle(forWritingTo: saida)
        processo.standardError = try FileHandle(forWritingTo: erros)

        let codigo: Int32 = try await withCheckedThrowingContinuation { retorno in
            processo.terminationHandler = { retorno.resume(returning: $0.terminationStatus) }
            do {
                try processo.run()
            } catch {
                processo.terminationHandler = nil
                retorno.resume(throwing: error)
            }
        }
        guard codigo == 0 else {
            let texto = String(decoding: (try? Data(contentsOf: erros)) ?? Data(), as: UTF8.self)
            let nome = argumentos.first { !$0.hasPrefix("-") && !$0.contains("=") && !$0.contains("/") } ?? ""
            throw ErroDeComando(comando: "\((executavel as NSString).lastPathComponent) \(nome)", codigo: codigo, saida: texto)
        }
        return String(decoding: try Data(contentsOf: saida), as: UTF8.self)
    }
}
