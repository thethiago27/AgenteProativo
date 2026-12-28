/// O que nenhum comando de uma tarefa pode ler, seja qual for o motor. É o sandbox de cada um que garante.
enum PastasProtegidas {
    static let lista = [
        "~/.ssh", "~/.aws", "~/.gnupg", "~/.config/gh", "~/.config/gcloud", "~/.netrc", "~/.npmrc", "~/.docker",
        "~/.kube", "~/Library/Keychains", "~/Library/Application Support/AgenteProativo/estado.json",
        // Suas conversas com assistentes e o índice feito delas: código da tarefa não lê.
        "~/.claude", "~/.claude.json", "~/.codex", "~/.kiro",
        "~/Library/Application Support/AgenteProativo/conhecimento",
        // Suas conversas no app, que podem citar e-mails.
        "~/Library/Application Support/AgenteProativo/chats",
        // O login do ChatGPT usado pelos subagentes.
        "~/Library/Application Support/AgenteProativo/codex",
        // O que o agente roda é filho deste app e pode herdar a permissão de calendário dele.
        "~/Library/Calendars", "~/Library/Group Containers/group.com.apple.calendar",
    ]
}
