import Darwin
import Foundation
import Synchronization

struct ErroDeProcessoComPipe: Error, CustomStringConvertible {
    let description: String
}

/// Abre um processo filho com dois pipes nos descritores 3 (entrada do filho) e 4 (saída do filho),
/// `/dev/null` em 0..2 e `POSIX_SPAWN_CLOEXEC_DEFAULT`, para não herdar nenhum outro descritor do App.
final class ProcessoComPipe: Sendable {
    let pid: pid_t
    /// O App escreve aqui; o Chrome lê no descritor 3.
    let escrita: FileHandle
    /// O App lê aqui; o Chrome escreve no descritor 4.
    let leitura: FileHandle

    private let fonteDeSaida: Mutex<(any DispatchSourceProcess)?>
    private let vivo: Mutex<Bool>

    init(
        executavel: URL,
        argumentos: [String],
        ambiente: [String: String] = Ambiente.semCredenciais(ProcessInfo.processInfo.environment),
        aoTerminar: @escaping @Sendable () -> Void = {}
    ) throws {
        signal(SIGPIPE, SIG_IGN)

        var paraFilho: [Int32] = [-1, -1]
        var doFilho: [Int32] = [-1, -1]
        guard pipe(&paraFilho) == 0 else {
            throw ErroDeProcessoComPipe(description: "Não consegui abrir o pipe de envio (errno \(errno)).")
        }
        guard pipe(&doFilho) == 0 else {
            close(paraFilho[0]); close(paraFilho[1])
            throw ErroDeProcessoComPipe(description: "Não consegui abrir o pipe de resposta (errno \(errno)).")
        }

        // Leva as quatro pontas para descritores a partir de 5, todas com close-on-exec. Se `pipe()` devolver 3 ou 4
        // (num processo com poucos arquivos abertos), `dup2(3, 3)` não tira o CLOEXEC e o filho nasce sem o
        // descritor, ou um `dup2` apaga a ponta do outro pipe antes de copiá-la. O Chrome então sai na hora com
        // "Remote debugging pipe file descriptors are not open".
        for ponta in [0, 1] {
            guard Self.acimaDe4(&paraFilho[ponta]), Self.acimaDe4(&doFilho[ponta]) else {
                let erro = errno
                for fd in paraFilho + doFilho { close(fd) }
                throw ErroDeProcessoComPipe(description: "Não consegui preparar os pipes (errno \(erro)).")
            }
        }

        var acoes: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&acoes)
        defer { posix_spawn_file_actions_destroy(&acoes) }

        posix_spawn_file_actions_addopen(&acoes, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&acoes, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&acoes, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_adddup2(&acoes, paraFilho[0], 3)
        posix_spawn_file_actions_adddup2(&acoes, doFilho[1], 4)

        var atributos: posix_spawnattr_t?
        posix_spawnattr_init(&atributos)
        defer { posix_spawnattr_destroy(&atributos) }
        posix_spawnattr_setflags(&atributos, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT))

        let argvStrings = [executavel.path] + argumentos
        var argv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        defer { for ptr in argv { free(ptr) } }

        let envStrings = ambiente.map { "\($0.key)=\($0.value)" }
        var envp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer { for ptr in envp { free(ptr) } }

        var filho: pid_t = 0
        let resultado = posix_spawn(&filho, executavel.path, &acoes, &atributos, &argv, &envp)

        // Fecha no pai as pontas que só o filho usa.
        close(paraFilho[0])
        close(doFilho[1])

        guard resultado == 0 else {
            close(paraFilho[1])
            close(doFilho[0])
            let msg = String(cString: strerror(resultado))
            throw ErroDeProcessoComPipe(description: "Falha ao abrir \(executavel.lastPathComponent): \(msg)")
        }

        self.pid = filho
        self.escrita = FileHandle(fileDescriptor: paraFilho[1], closeOnDealloc: true)
        self.leitura = FileHandle(fileDescriptor: doFilho[0], closeOnDealloc: true)
        self.vivo = Mutex(true)
        self.fonteDeSaida = Mutex(nil)

        let fonte = DispatchSource.makeProcessSource(identifier: filho, eventMask: .exit, queue: .global(qos: .utility))
        fonte.setEventHandler { [weak self] in
            var status: Int32 = 0
            _ = waitpid(filho, &status, WNOHANG)
            self?.vivo.withLock { $0 = false }
            aoTerminar()
        }
        self.fonteDeSaida.withLock { $0 = fonte }
        fonte.resume()
    }

    /// Troca `fd` por uma cópia com close-on-exec num descritor 5 ou maior e fecha o original.
    /// Devolve falso, com `fd` intacto, se a cópia falhar.
    private static func acimaDe4(_ fd: inout Int32) -> Bool {
        let copia = fcntl(fd, F_DUPFD_CLOEXEC, 5)
        guard copia >= 5 else { return false }
        close(fd)
        fd = copia
        return true
    }

    var emExecucao: Bool { vivo.withLock { $0 } }

    func encerrar() {
        guard emExecucao else { return }
        _ = kill(pid, SIGTERM)
    }

    func matar() {
        guard emExecucao else { return }
        _ = kill(pid, SIGKILL)
    }

    deinit {
        fonteDeSaida.withLock { $0?.cancel(); $0 = nil }
    }
}
