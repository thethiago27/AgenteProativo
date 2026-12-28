/// O que nenhum comando de uma tarefa pode ler, seja qual for o motor. É o sandbox de cada um que garante.
/// O assistente também não lê: para ele, quem garante na leitura de arquivos é a `PoliticaDoAssistente`.
enum PastasProtegidas {
    static let lista = [
        "~/.ssh", "~/.aws", "~/.gnupg", "~/.config/gh", "~/.config/gcloud", "~/.netrc", "~/.npmrc", "~/.docker",
        "~/.kube", "~/Library/Keychains", "~/Library/Application Support/AgenteProativo/estado.json",
        // Com o home gravável, o sandbox deixaria de esconder estas sozinho.
        "~/.azure", "~/.okta", "~/.vault-token", "~/.terraform.d", "~/.terraformrc",
        // O que você digitou no Terminal, inclusive senhas coladas por engano.
        "~/.zsh_history", "~/.bash_history", "~/.zsh_sessions",
        // Senhas, cookies e histórico dos navegadores. E-mail e mensagens, que trancariam a conversa se lidos pelo índice.
        "~/Library/Application Support/Google/Chrome", "~/Library/Application Support/Firefox",
        "~/Library/Application Support/BraveSoftware", "~/Library/Application Support/Microsoft Edge",
        "~/Library/Application Support/Arc", "~/Library/Safari", "~/Library/Cookies", "~/Library/Mail", "~/Library/Messages",
        // Suas conversas com assistentes e o índice feito delas: código da tarefa não lê.
        "~/.claude", "~/.claude.json", "~/.codex", "~/.kiro",
        "~/Library/Application Support/AgenteProativo/conhecimento",
        // Suas conversas no app, que podem citar e-mails.
        "~/Library/Application Support/AgenteProativo/chats",
        // O login do ChatGPT usado pelos subagentes.
        "~/Library/Application Support/AgenteProativo/codex",
        // O que o assistente aprendeu que pode fazer sozinho, as rotinas e o que a iniciativa já disse.
        "~/Library/Application Support/AgenteProativo/aprovacoes.json",
        "~/Library/Application Support/AgenteProativo/rotinas.json",
        "~/Library/Application Support/AgenteProativo/iniciativa.json",
        // O que o agente roda é filho deste app e pode herdar a permissão de calendário dele.
        "~/Library/Calendars", "~/Library/Group Containers/group.com.apple.calendar",
    ]

    /// Onde o assistente não grava, nem com a sua aprovação: as protegidas e a pasta do app inteira, onde estão a
    /// configuração, o sandbox e o que ele pode fazer sozinho.
    /// As cópias em que as tarefas trabalham também: mexer nelas mudaria o que vira PR.
    static let semEscrita = lista + ["~/Library/Application Support/AgenteProativo", "~/Library/Caches/AgenteProativo/tarefas"]
}
