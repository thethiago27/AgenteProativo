struct PrazoEsgotado: Error {}

/// Cancela a operação se ela passar do prazo.
func comPrazo<T: Sendable>(_ prazo: Duration, _ operacao: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { grupo in
        grupo.addTask(operation: operacao)
        grupo.addTask {
            try await Task.sleep(for: prazo)
            throw PrazoEsgotado()
        }
        defer { grupo.cancelAll() }
        guard let primeiro = try await grupo.next() else { throw CancellationError() }
        return primeiro
    }
}
