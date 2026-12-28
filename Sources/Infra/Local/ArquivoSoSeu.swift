import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Grava de uma vez e só para você: o arquivo nasce com permissão 0600, e quem lê no meio nunca vê metade.
enum ArquivoSoSeu {
    static func gravar(_ dados: Data, em destino: URL) throws {
        let pasta = destino.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temporario = pasta.appendingPathComponent(".\(destino.lastPathComponent).\(UUID().uuidString)")
        // Com `Data.write`, o arquivo passaria um instante com a permissão padrão, que outros usuários leem.
        let descritor = open(temporario.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descritor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let saida = FileHandle(fileDescriptor: descritor, closeOnDealloc: true)
        do {
            try saida.write(contentsOf: dados)
            try saida.close()
        } catch {
            try? FileManager.default.removeItem(at: temporario)
            throw error
        }
        guard rename(temporario.path, destino.path) == 0 else {
            let codigo = errno
            try? FileManager.default.removeItem(at: temporario)
            throw POSIXError(POSIXErrorCode(rawValue: codigo) ?? .EIO)
        }
    }
}
