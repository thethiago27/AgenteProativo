enum Ambiente {
    /// Repassa só o necessário. Uma `ANTHROPIC_API_KEY` herdada trocaria a assinatura por cobrança por token,
    /// e um `GITHUB_TOKEN` daria ao agente o que só o app deve ter.
    static func semCredenciais(_ ambiente: [String: String]) -> [String: String] {
        let permitidas: Set<String> = ["PATH", "HOME", "USER", "LOGNAME", "SHELL", "LANG", "LC_ALL", "TMPDIR"]
        return ambiente.filter { permitidas.contains($0.key) }
    }
}
