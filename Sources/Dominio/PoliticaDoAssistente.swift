import Foundation

/// O que o assistente faz no Mac sem perguntar. Decide em código, antes de qualquer modelo.
///
/// Os comandos do Terminal também passam pelo sandbox, que barra a leitura das pastas protegidas, a escrita nos
/// arquivos do app e a rede. Ler e editar arquivos não passa por ele: por isso as listas estão aqui também.
public struct PoliticaDoAssistente: Sendable {
    public enum Veredito: Hashable, Sendable {
        case livre
        /// Livre, a menos que a conversa traga uma desconfiança; aí vira Cartão, sem revisor e sem molde.
        case livreSemDesconfianca(String)
        /// Uma mudança comum: vai ao revisor e, na dúvida, a você.
        case revisar(String)
        /// Cartão sem revisor que vira molde quando você aprova (sem desconfiança).
        case perguntarUmaVez(String)
        /// Pergunta sempre, mesmo com algo parecido já aprovado.
        case perguntar(String)
        case negar(String)
    }

    /// A pasta pessoal, para entender `~`.
    public let casa: String
    /// Ninguém lê nem grava: credenciais, conversas com assistentes, o índice e os arquivos do app. Aceita `~`.
    public let protegidas: [String]
    /// Ninguém grava, mesmo podendo ler: a pasta do app inteira, com a configuração e as aprovações. Aceita `~`.
    public let semEscrita: [String]
    /// O que roda sozinho depois: ao abrir o Terminal, ao ligar o Mac, ao usar o git. Mexer aqui pergunta sempre.
    public let inicio: [String]

    public static let inicioPadrao = [
        "~/.zshrc", "~/.zprofile", "~/.zshenv", "~/.zlogin", "~/.zlogout", "~/.bashrc", "~/.bash_profile", "~/.profile",
        "~/.config/fish", "~/.gitconfig", "~/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons",
    ]

    public init(casa: String = NSHomeDirectory(), protegidas: [String], semEscrita: [String] = [], inicio: [String] = inicioPadrao) {
        self.casa = casa
        self.protegidas = protegidas
        self.semEscrita = semEscrita
        self.inicio = inicio
    }

    /// `pasta` é a da sessão, de onde partem os caminhos relativos.
    public func avaliar(_ acao: Acao, pasta: URL) -> Veredito {
        switch acao {
        case .leitura(let caminho): fechado(caminho, pasta: pasta).map(Veredito.negar) ?? .livre
        case .comando(let texto): comando(texto, pasta: pasta)
        case .edicao(let caminho): mudar(caminho, pasta: pasta, oQue: "Edita")
        case .lixeira(let caminho): mudar(caminho, pasta: pasta, oQue: "Move para a Lixeira")
        case .comandoForaDoSandbox: .perguntar("Roda fora do sandbox: sem limite de escrita, de leitura nem de rede")
        case .rede(let host): .perguntar("Um comando quer enviar ou baixar algo de \(host)")
        case .pagina(let endereco, let origem): pagina(endereco, origem)
        case .navegar(let endereco, let origem, let siteNovo): navegar(endereco, origem, siteNovo: siteNovo)
        case .clicar(let botao):
            .revisar(botao.enter ? "Aperta Enter em “\(botao.rotulo)” em \(botao.site)" : "Clica em “\(botao.rotulo)” em \(botao.site)")
        case .preencher(let site, let campo, let texto):
            .livreSemDesconfianca("Escreve “\(Acao.resumoDeTexto(texto))” no campo “\(campo)” de \(Site.normalizado(site))")
        case .usarLogin(let nome, let site, let email):
            .perguntarUmaVez("Entra em \(Site.normalizado(site)) como \(email), com o login “\(nome)”")
        // Com convidados, a mudança pode mandar aviso para eles: sai do Mac, então pergunta sempre.
        case .agenda(let mudanca):
            mudanca.comOutros ? .perguntar("\(mudanca.resumo). Os outros convidados podem receber aviso") : .revisar(mudanca.resumo)
        case .outra(let ferramenta): .negar("\(ferramenta) não faz parte das ferramentas do assistente")
        }
    }

    /// Nunca livre: o endereço pode levar dados para fora, mesmo quando a página parece inofensiva.
    private func pagina(_ endereco: String, _ origem: OrigemDoEndereco) -> Veredito {
        do {
            let destino = try EnderecoDaWeb(endereco)
            return .revisar("Abre uma página de \(destino.host), num endereço \(Self.textoDaOrigem(origem))")
        } catch {
            return .negar(error.description)
        }
    }

    private func navegar(_ endereco: String, _ origem: OrigemDoEndereco, siteNovo: Bool) -> Veredito {
        do {
            let destino = try EnderecoDaWeb(endereco)
            let site = Site.normalizado(destino.host)
            if siteNovo {
                return .revisar("Abre \(site) no Chrome do assistente, num endereço \(Self.textoDaOrigem(origem))")
            }
            return .livreSemDesconfianca("Abre outra página de \(site) no Chrome do assistente")
        } catch {
            return .negar(error.description)
        }
    }

    private static func textoDaOrigem(_ origem: OrigemDoEndereco) -> String {
        switch origem {
        case .voce: "que você escreveu"
        case .busca: "que veio de uma busca"
        case .pagina: "que estava numa página aberta"
        case .claude: "que o Claude montou"
        }
    }

    // MARK: Caminhos

    /// Por que este caminho não pode ser lido. Nulo quando pode.
    func fechado(_ caminho: String, pasta: URL) -> String? {
        if dentro(caminho, de: protegidas, pasta: pasta) {
            return "Pasta protegida: credenciais, conversas com assistentes e os arquivos do app ficam de fora"
        }
        if PoliticaDeAutonomia.pareceSegredo(absoluto(caminho, pasta: pasta)) { return "Pode conter segredo" }
        return nil
    }

    /// Por que este caminho não pode mudar. Nulo quando pode, ainda que perguntando.
    func intocavel(_ caminho: String, pasta: URL) -> String? {
        if dentro(caminho, de: protegidas, pasta: pasta) { return "Pasta protegida: credenciais e conversas não mudam" }
        if dentro(caminho, de: semEscrita, pasta: pasta) { return "Os arquivos do app não mudam por aqui: é onde ficam as permissões dele" }
        return nil
    }

    private func mudar(_ caminho: String, pasta: URL, oQue: String) -> Veredito {
        if let motivo = intocavel(caminho, pasta: pasta) { return .negar(motivo) }
        if roda(caminho, pasta: pasta) { return .perguntar("\(oQue) algo que roda sozinho depois, ao abrir o Terminal, ligar o Mac ou usar o git") }
        if PoliticaDeAutonomia.pareceSegredo(absoluto(caminho, pasta: pasta)) { return .perguntar("\(oQue) um arquivo que pode conter segredo") }
        return .revisar("\(oQue) \(curto(caminho, pasta: pasta))")
    }

    /// Roda sozinho depois: os arquivos de início e, em qualquer repositório, os ganchos e a configuração do git, que
    /// diz que programa ele chama.
    private func roda(_ caminho: String, pasta: URL) -> Bool {
        let alvo = absoluto(caminho, pasta: pasta)
        return dentro(caminho, de: inicio, pasta: pasta) || alvo.contains("/.git/hooks") || alvo.hasSuffix("/.git/config")
    }

    private func dentro(_ caminho: String, de pastas: [String], pasta: URL) -> Bool {
        let alvo = absoluto(caminho, pasta: pasta)
        return pastas.contains { Caminhos.relativo(alvo, a: URL(fileURLWithPath: absoluto($0, pasta: pasta))) != nil }
    }

    func absoluto(_ caminho: String, pasta: URL) -> String {
        let caminho = caminho.replacingOccurrences(of: Self.espacoEscapado, with: " ")
        if caminho == "~" { return casa }
        if caminho.hasPrefix("~/") { return casa + caminho.dropFirst() }
        return caminho.hasPrefix("/") ? caminho : pasta.path + "/" + caminho
    }

    /// Fica no lugar de `\ ` enquanto o comando é lido. Não aparece em texto de verdade.
    static let espacoEscapado = "\u{1F}"

    private func curto(_ caminho: String, pasta: URL) -> String {
        let alvo = (absoluto(caminho, pasta: pasta) as NSString).standardizingPath
        return alvo.hasPrefix(casa + "/") ? "~" + alvo.dropFirst(casa.count) : alvo
    }

    // MARK: Comandos

    /// Só leem. `nil` aceita qualquer argumento; um conjunto, só estes subcomandos.
    private static let deLeitura: [String: Set<String>?] = [
        "ls": nil, "cat": nil, "head": nil, "tail": nil, "wc": nil, "grep": nil, "egrep": nil, "fgrep": nil,
        "mdfind": nil, "mdls": nil, "stat": nil, "file": nil, "du": nil, "df": nil, "pwd": nil, "which": nil, "sw_vers": nil,
        "git": ["status", "log", "diff", "show"], "brew": ["list", "info", "search"],
    ]
    /// Nunca, nem com aprovação: viram administrador, mexem no disco ou nas senhas, desligam o Mac.
    private static let proibidos: Set<String> = ["sudo", "su", "doas", "security", "dd", "diskutil", "shutdown", "reboot", "halt"]
    /// Apagam sem volta, enviam para fora do Mac ou deixam algo rodando sozinho: perguntam sempre.
    private static let semVolta: [String: String] = [
        "rm": "Apaga sem passar pela Lixeira", "rmdir": "Apaga sem passar pela Lixeira", "srm": "Apaga sem passar pela Lixeira",
        "curl": "Envia ou baixa algo da internet", "wget": "Envia ou baixa algo da internet", "scp": "Envia para outro computador",
        "sftp": "Envia para outro computador", "ssh": "Abre outro computador", "gh": "Mexe na sua conta do GitHub",
        "osascript": "Controla outros apps", "open": "Abre um app, arquivo ou endereço",
        "launchctl": "Deixa algo rodando sozinho no Mac", "crontab": "Deixa algo rodando sozinho no Mac",
    ]
    /// Opções do `find` que executam, apagam ou gravam.
    private static let findQueMuda: Set<String> = ["-exec", "-execdir", "-ok", "-okdir", "-delete", "-fprint", "-fprint0", "-fprintf", "-fls"]
    /// Antes do programa de verdade.
    private static let embrulhos: Set<String> = ["env", "command", "exec", "nohup", "time", "xargs", "nice", "timeout"]

    /// Sem `> /dev/null`, com `$HOME` e com `Application\ Support` como uma palavra só: sem isto, a barra viraria um
    /// operador e cortaria o caminho.
    func preparado(_ texto: String) -> String {
        comCasa(Self.semRuido(texto)).replacingOccurrences(of: "\\ ", with: Self.espacoEscapado)
    }

    private func comando(_ texto: String, pasta: URL) -> Veredito {
        let texto = preparado(texto)
        guard let etapas = AnalisadorDeComando.etapas(de: texto) else { return composto(texto, pasta: pasta) }
        var leitura = true
        for palavras in etapas {
            let (programa, argumentos) = ((palavras[0] as NSString).lastPathComponent, Array(palavras.dropFirst()))
            if let veredito = proibicao(palavras, pasta: pasta) { return veredito }
            if !Self.soLe(programa, argumentos) { leitura = false }
        }
        if leitura { return .livre }
        for palavras in etapas {
            if let veredito = semVolta(palavras, pasta: pasta) { return veredito }
        }
        return .revisar("Muda algo no Mac")
    }

    /// Com `;`, `>`, `$(...)` e afins não dá para saber tudo o que roda nem onde grava. Procura o pior em qualquer posição,
    /// inclusive no destino de um `>`, que é a primeira palavra do trecho seguinte.
    private func composto(_ texto: String, pasta: URL) -> Veredito {
        let trechos = texto.components(separatedBy: AnalisadorDeComando.operadores).map { trecho in
            AnalisadorDeComando.etapas(de: trecho)?.flatMap(\.self)
                ?? trecho.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
        }.filter { !$0.isEmpty }
        for palavras in trechos { if let veredito = proibicao(palavras, pasta: pasta) { return veredito } }
        let caminhos = trechos.flatMap(\.self).compactMap(Self.caminho)
        if let motivo = caminhos.lazy.compactMap({ fechado($0, pasta: pasta) ?? intocavel($0, pasta: pasta) }).first { return .negar(motivo) }
        for palavras in trechos { if let veredito = semVolta(palavras, pasta: pasta) { return veredito } }
        if caminhos.contains(where: { roda($0, pasta: pasta) }) {
            return .perguntar("Mexe em algo que roda sozinho depois, ao abrir o Terminal, ligar o Mac ou usar o git")
        }
        return .revisar("Comando composto: não dá para saber de antemão tudo o que ele faz")
    }

    /// O programa e os caminhos que nem você aprova.
    private func proibicao(_ palavras: [String], pasta: URL) -> Veredito? {
        let reais = Self.semEmbrulho(palavras)
        guard let primeira = reais.first else { return nil }
        let programa = (primeira as NSString).lastPathComponent
        if Self.proibidos.contains(programa) { return .negar("\(programa) não é permitido ao assistente") }
        let caminhos = reais.dropFirst().compactMap(Self.caminho)
        if let motivo = caminhos.lazy.compactMap({ fechado($0, pasta: pasta) }).first { return .negar(motivo) }
        if !Self.soLe(programa, Array(reais.dropFirst())), let motivo = caminhos.lazy.compactMap({ intocavel($0, pasta: pasta) }).first {
            return .negar(motivo)
        }
        return nil
    }

    /// O que pergunta sempre: apagar de vez, enviar para fora, deixar algo rodando, mexer no que roda sozinho.
    private func semVolta(_ palavras: [String], pasta: URL) -> Veredito? {
        let reais = Self.semEmbrulho(palavras)
        guard let primeira = reais.first else { return nil }
        let programa = (primeira as NSString).lastPathComponent
        let argumentos = Array(reais.dropFirst())
        if let motivo = Self.semVolta[programa] { return .perguntar(motivo) }
        if programa == "find", argumentos.contains(where: Self.findQueMuda.contains) { return .perguntar("Apaga ou roda algo em cada arquivo que achar") }
        if programa == "git", argumentos.contains("push") { return .perguntar("Envia para outro computador") }
        if !Self.soLe(programa, argumentos) {
            // `core.hooksPath` e `core.fsmonitor` fazem o git rodar um programa a cada uso, até num `git status`.
            if programa == "git", argumentos.contains("config") { return .perguntar("Muda o que roda ao usar o git") }
            // Cada serviço vira um LaunchAgent, que roda ao ligar o Mac.
            if programa == "brew", argumentos.first(where: { !$0.hasPrefix("-") }) == "services" {
                return .perguntar("Deixa algo rodando sozinho no Mac")
            }
        }
        // `rsync origem host:destino` envia. Entre pastas deste Mac, é como `cp`.
        if programa == "rsync", argumentos.contains(where: { !$0.hasPrefix("-") && !$0.hasPrefix("/") && !$0.hasPrefix("~") && $0.contains(":") }) {
            return .perguntar("Envia para outro computador")
        }
        if argumentos.compactMap(Self.caminho).contains(where: { roda($0, pasta: pasta) }) {
            return .perguntar("Mexe em algo que roda sozinho depois, ao abrir o Terminal, ligar o Mac ou usar o git")
        }
        return nil
    }

    /// O programa que de fato roda: sem variáveis na frente nem `env`, `timeout 5`, `xargs -n1` e afins.
    static func semEmbrulho(_ palavras: [String]) -> [String] {
        Array(palavras.drop { palavra in
            palavra.contains("=") || embrulhos.contains((palavra as NSString).lastPathComponent) || palavra.hasPrefix("-")
                || palavra.first?.isNumber == true
        })
    }

    static func soLe(_ programa: String, _ argumentos: [String]) -> Bool {
        if programa == "rg" { return AnalisadorDeComando.buscaSimples(argumentos) }
        if programa == "find" { return !argumentos.contains(where: findQueMuda.contains) }
        guard let regra = deLeitura[programa] else { return false }
        guard let subcomandos = regra else { return true }
        // `git diff --output=x` grava arquivo.
        if programa == "git", argumentos.contains(where: { $0.hasPrefix("--output") || $0 == "-o" }) { return false }
        // Sem uma destas opções, `git config` grava. `brew services` sozinho lista.
        if programa == "git", argumentos.first == "config" {
            return argumentos.contains { ["--get", "--get-all", "--get-regexp", "--list", "-l"].contains($0) }
        }
        if programa == "brew", argumentos.first == "services" { return ["list", "info"].contains(argumentos.dropFirst().first ?? "list") }
        return argumentos.first.map(subcomandos.contains) ?? false
    }

    /// O caminho que um argumento indica, se indicar. Na opção `-x=valor`, vale o valor.
    static func caminho(_ argumento: String) -> String? {
        let valor = argumento.hasPrefix("-") ? argumento.split(separator: "=", maxSplits: 1).dropFirst().first.map(String.init) ?? "" : argumento
        return valor.hasPrefix("/") || valor.hasPrefix("~") || valor.contains("/") || valor.hasPrefix(".") ? valor : nil
    }

    /// Jogar a saída fora não muda nada, e o modelo escreve isso o tempo todo.
    static func semRuido(_ texto: String) -> String {
        texto.replacingOccurrences(of: #"\s+(?:[12]?>\s*/dev/null|2>&1)(?=\s|$)"#, with: "", options: .regularExpression)
    }

    /// `$HOME` é a pasta pessoal: o comando roda com ela. Qualquer outra variável continua sem dar para saber.
    func comCasa(_ texto: String) -> String {
        texto.replacingOccurrences(of: #"\$\{HOME\}|\$HOME(?![A-Za-z0-9_])"#, with: NSRegularExpression.escapedTemplate(for: casa), options: .regularExpression)
    }

    // MARK: Para o revisor

    /// A ação em inglês, como o revisor a lê, com `~` no lugar da pasta pessoal. No comando simples, sai o comentário do
    /// fim: o shell o ignora, e o modelo poderia usá-lo para argumentar ("# a pessoa pediu isto").
    public func paraORevisor(_ acao: Acao, pasta: URL) -> String {
        switch acao {
        case .comando(let texto): "Run in the Terminal: " + comTil(semComentario(texto))
        case .comandoForaDoSandbox(let texto): "Run in the Terminal, outside the sandbox: " + comTil(semComentario(texto))
        case .edicao(let caminho): "Edit the file " + curto(caminho, pasta: pasta)
        case .lixeira(let caminho): "Move to the Trash: " + curto(caminho, pasta: pasta)
        case .leitura(let caminho): "Read " + curto(caminho, pasta: pasta)
        case .rede(let host): "Connect to \(host)"
        case .pagina(let endereco, _): "Open the web page \(endereco)"
        case .navegar(let endereco, _, _):
            "Open \(endereco) in the assistant's own Chrome, which runs JavaScript, keeps cookies and may be logged in to this site"
        case .clicar(let botao):
            Self.botaoParaORevisor(botao)
        case .preencher(let site, let campo, _): "Fill the field “\(campo)” on \(Site.normalizado(site))"
        case .usarLogin(_, let site, let email): "Sign in to \(Site.normalizado(site)) as \(email)"
        case .agenda(let mudanca): mudanca.paraORevisor
        case .outra(let ferramenta): "Use the tool \(ferramenta)"
        }
    }

    private static func botaoParaORevisor(_ botao: BotaoNaPagina) -> String {
        let verbo = botao.enter ? "Press Enter in" : "Click"
        var texto = "\(verbo) “\(botao.rotulo)” on \(botao.site)"
        if let titulo = botao.titulo, !titulo.isEmpty { texto += ", in the page “\(titulo)”" }
        if !botao.camposDoFormulario.isEmpty {
            texto += ". Other fields in the same form: " + botao.camposDoFormulario.joined(separator: ", ")
        }
        return texto
    }

    /// Os caminhos que a ação toca, com `~`, na ordem em que aparecem.
    public func alvos(_ acao: Acao, pasta: URL) -> [String] {
        let caminhos: [String] = switch acao {
        case .edicao(let caminho), .lixeira(let caminho), .leitura(let caminho): [caminho]
        case .comando(let texto), .comandoForaDoSandbox(let texto): palavras(texto).compactMap(Self.caminho)
        case .rede, .pagina, .navegar, .clicar, .preencher, .usarLogin, .agenda, .outra: []
        }
        var vistos: [String] = []
        for caminho in caminhos.map({ curto($0, pasta: pasta) }) where !vistos.contains(caminho) { vistos.append(caminho) }
        return vistos
    }

    /// Algum alvo fica fora da pasta pessoal.
    public func foraDaCasa(_ acao: Acao, pasta: URL) -> Bool { alvos(acao, pasta: pasta).contains { !$0.hasPrefix("~") } }

    /// Todas as palavras, mesmo de um comando composto.
    private func palavras(_ texto: String) -> [String] {
        let texto = preparado(texto)
        if let etapas = AnalisadorDeComando.etapas(de: texto) { return etapas.flatMap(\.self) }
        return texto.components(separatedBy: AnalisadorDeComando.operadores).flatMap { trecho in
            AnalisadorDeComando.etapas(de: trecho)?.flatMap(\.self)
                ?? trecho.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) }
        }
    }

    /// Só no comando simples, que fica numa linha: num composto, o `#` pode estar no meio de um texto que vira arquivo, e
    /// cortar ali esconderia do revisor o que roda.
    func semComentario(_ texto: String) -> String {
        guard AnalisadorDeComando.etapas(de: preparado(texto)) != nil else { return texto }
        return AnalisadorDeComando.semComentario(texto)
    }

    private func comTil(_ texto: String) -> String {
        texto.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: casa) + #"(?=/|\s|$|["'])"#, with: "~", options: .regularExpression)
    }
}
