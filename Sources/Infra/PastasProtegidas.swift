import Foundation


/// O que nenhum comando de uma tarefa pode ler, seja qual for o motor. É o sandbox de cada um que garante.
/// O assistente também não lê: para ele, quem garante na leitura de arquivos é a `PoliticaDoAssistente`.
enum PastasProtegidas {
    /// Tudo o que o app guarda: conversas, índice, memória, alma, configuração, aprovações, rotinas, logs e o login do ChatGPT.
    /// Fechada inteira, e não arquivo por arquivo: assim um arquivo novo já nasce protegido.
    static let doApp = "~/Library/Application Support/AgenteProativo"

    /// Os arquivos de alma, memória, histórico e estado do consolidador. Já estão sob `doApp`, mas ficam listados aqui
    /// também para deixar explícito na leitura protegida e na escrita negada.
    static let daAlmaEMemoria = [
        doApp + "/conhecimento/MEMORIA.md",
        doApp + "/conhecimento/SOUL.md",
        doApp + "/conhecimento/historico",
        doApp + "/conhecimento/consolidador.json",
    ]

    /// Os arquivos das camadas novas da memória (pendências, diário, memórias de projeto, procedência e hipóteses), o Feed, o diário da tela e o Espaço.
    static let daMemoriaQueEvolui = [
        doApp + "/conhecimento/pendencias.json",
        doApp + "/conhecimento/diario.json",
        doApp + "/conhecimento/projetos",
        doApp + "/conhecimento/MEMORIA.procedencia.json",
        doApp + "/conhecimento/feed.json",
        doApp + "/conhecimento/hipoteses.json",
        doApp + "/conhecimento/tela.json",
        doApp + "/conhecimento/mundo.json",
    ]

    /// O perfil do Chrome do assistente: cookies, sessões logadas e dados dos sites ficam fora do alcance do Terminal.
    static let doNavegador = doApp + "/navegador"

    static let lista = [doApp, doNavegador] + daAlmaEMemoria + daMemoriaQueEvolui + [
        "~/.ssh", "~/.aws", "~/.gnupg", "~/.config/gh", "~/.config/gcloud", "~/.netrc", "~/.npmrc", "~/.docker",
        "~/.kube", "~/Library/Keychains",
        // Com o home gravável, o sandbox deixaria de esconder estas sozinho.
        "~/.azure", "~/.okta", "~/.vault-token", "~/.terraform.d", "~/.terraformrc",
        // O que você digitou no Terminal, inclusive senhas coladas por engano.
        "~/.zsh_history", "~/.bash_history", "~/.zsh_sessions",
        // Senhas, cookies e histórico dos navegadores. E-mail e mensagens, que precisariam marcar a conversa se lidos pelo índice.
        "~/Library/Application Support/Google/Chrome", "~/Library/Application Support/Firefox",
        "~/Library/Application Support/BraveSoftware", "~/Library/Application Support/Microsoft Edge",
        "~/Library/Application Support/Arc", "~/Library/Safari", "~/Library/Cookies", "~/Library/Mail", "~/Library/Messages",
        // Suas conversas com assistentes e o índice feito delas: código da tarefa não lê.
        "~/.claude", "~/.claude.json", "~/.codex", "~/.kiro",
        // O que o agente roda é filho deste app e pode herdar a permissão de calendário dele.
        "~/Library/Calendars", "~/Library/Group Containers/group.com.apple.calendar",
    ]

    /// Onde o assistente não grava, nem com a sua aprovação: as protegidas, as cópias em que as tarefas trabalham, porque
    /// mexer nelas mudaria o que vira PR, e o próprio app, que tem todas estas travas.
    static let semEscrita = lista + ["~/Library/Caches/AgenteProativo/tarefas"] + pacote(Bundle.main.bundleURL)

    /// Vazio quando o programa não é um app empacotado, como nos testes.
    static func pacote(_ url: URL) -> [String] { url.pathExtension == "app" ? [url.path] : [] }
}
