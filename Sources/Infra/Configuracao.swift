import Aplicacao
import Dominio
import Foundation

struct SemConfiguracao: Error, CustomStringConvertible {
    let description = "Ainda não configurado. Rode scripts/instalar.sh dono/repo."
}

/// `config.json`, criado por `scripts/instalar.sh`.
public struct Configuracao: Codable, Sendable {
    public struct Adaptador: Codable, Sendable {
        public var executavel: String
        public var argumentos: [String]
        /// Um app aberto pelo Finder não herda o PATH do Terminal.
        public var path: String
    }

    public struct AjustesDoConhecimento: Codable, Sendable {
        /// Pastas que nunca são indexadas. Aceita `~`.
        public var pastasExcluidas: [String]?
        /// O perfil só usa notas e conversas do Claude Code. Acrescente `codex`, `kiro` ou `workplace` para liberar.
        public var liberadosNoPerfil: [String]?
    }

    /// Tudo opcional: `"assistente": {}` liga com os valores de fábrica.
    public struct AjustesDoAssistente: Codable, Sendable {
        public struct Revisor: Codable, Sendable {
            /// Modelo do Gemini Decisions que confere cada ação.
            public var modelo: String?
            /// De 0 a 1. Abaixo disto, quem decide é você.
            public var limiar: Double?
        }

        public struct Iniciativa: Codable, Sendable {
            public var intervaloEmMinutos: Int?
            /// "08:00"
            public var de: String?
            public var ate: String?
            public var chamadasPorDia: Int?
        }

        public struct Rotinas: Codable, Sendable {
            public var intervaloMinimoEmMinutos: Int?
            public var execucoesPorDia: Int?
            public var expiraEmDias: Int?
        }

        public var revisor: Revisor?
        /// Os únicos domínios que os comandos do Terminal alcançam: os dos instaladores.
        public var dominiosDoTerminal: [String]?
        public var iniciativa: Iniciativa?
        public var rotinas: Rotinas?
    }

    /// Sem este bloco no `config.json`, o agente trabalha sozinho.
    public struct AjustesDosSubagentes: Codable, Sendable {
        /// Caminho do `codex`. Sem ele, só os modelos do Claude concorrem.
        public var codex: String?
        public var aoMesmoTempo: Int?
        public var porTarefa: Int?
        /// Modelo do Gemini que escolhe quem faz cada subtarefa.
        public var decisor: String?
        /// Abaixo desta confiança, de 0 a 1, vale a dificuldade e não a escolha.
        public var confiancaMinima: Double?
        /// Troca a lista de modelos que vem no app.
        public var modelos: [ModeloDeSubagente]?
    }

    /// Tudo opcional: sem este bloco, tanto a memória quanto a personalidade se atualizam com os padrões de fábrica.
    public struct AjustesDaPersonalidade: Codable, Hashable, Sendable {
        public var atualizarMemoria: Bool?
        public var mudarAlma: Bool?
        public var intervaloDaAlmaEmHoras: Int?

        public init(atualizarMemoria: Bool? = nil, mudarAlma: Bool? = nil, intervaloDaAlmaEmHoras: Int? = nil) {
            self.atualizarMemoria = atualizarMemoria
            self.mudarAlma = mudarAlma
            self.intervaloDaAlmaEmHoras = intervaloDaAlmaEmHoras
        }
    }

    public var repositorios: [Repositorio]
    public var adaptador: Adaptador
    public var modelo: String
    public var intervaloEmMinutos: Int
    public var usoMaximoDoPlano: Double
    public var limites: Limites
    public var sandbox: Bool
    public var dominiosLiberados: [String]
    public var conhecimento: AjustesDoConhecimento?
    public var subagentes: AjustesDosSubagentes?
    /// Sem este bloco, o chat não alcança o Mac nem a internet, como antes.
    public var assistente: AjustesDoAssistente?
    /// Sem este bloco, a memória e a personalidade se atualizam com os valores de fábrica (ligadas, alma a cada 24h).
    public var personalidade: AjustesDaPersonalidade?

    public static var pasta: URL {
        if let outra = ProcessInfo.processInfo.environment["AGENTE_PASTA"] { return URL(fileURLWithPath: outra) }
        return URL(fileURLWithPath: (PastasProtegidas.doApp as NSString).expandingTildeInPath)
    }

    /// Clones descartáveis e cache do npm. O caminho não tem espaços, que quebram alguns scripts de build.
    static var temporarios: URL {
        if ProcessInfo.processInfo.environment["AGENTE_PASTA"] != nil { return pasta.appendingPathComponent("temporarios") }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/AgenteProativo")
    }

    public static var arquivo: URL { pasta.appendingPathComponent("config.json") }

    public static func carregar() throws -> Configuracao {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { throw SemConfiguracao() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: arquivo))
    }

    // MARK: Montagem

    public var github: ClienteGitHub { ClienteGitHub(token: CofreDeToken.github) }
    public var fonte: FonteGitHub { FonteGitHub(github: github, repositorios: repositorios) }
    public var oficina: OficinaGit { OficinaGit(github: github, raiz: Self.temporarios.appendingPathComponent("tarefas")) }
    public var memoria: MemoriaEmArquivo { MemoriaEmArquivo(arquivo: Self.pasta.appendingPathComponent("estado.json")) }

    /// Um motor só para um pedido sem ferramentas, numa pasta vazia, encerrado no fim.
    public func comMotorAvulso<T: Sendable>(_ operacao: @Sendable (MotorACP, URL) async throws -> T) async throws -> T {
        let motor = motor
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("avulso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        do {
            let resultado = try await operacao(motor, pasta)
            await motor.encerrar()
            return resultado
        } catch {
            await motor.encerrar()
            throw error
        }
    }

    public var chats: ChatsEmArquivo { ChatsEmArquivo(pasta: Self.pasta.appendingPathComponent("chats")) }

    /// O motor das conversas pede uma pasta. Esta fica vazia, e nenhuma ferramenta do chat a alcança.
    public static func pastaDoChat() throws -> URL {
        let pasta = temporarios.appendingPathComponent("chat")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta
    }

    /// O sandbox bloqueia ~/.npm e ~/.npmrc. Sem cache próprio, `npm ci` falha.
    private static var npm: URL {
        let pasta = temporarios.appendingPathComponent("npm")
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta
    }

    private var ambiente: [String: String] {
        var ambiente = Ambiente.semCredenciais(ProcessInfo.processInfo.environment)
        ambiente["PATH"] = adaptador.path
        ambiente["NPM_CONFIG_CACHE"] = Self.npm.path
        ambiente["NPM_CONFIG_USERCONFIG"] = "/dev/null"
        return ambiente
    }

    public var motor: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "adaptador.log") }

    /// Sem o teto do plano, que existe para o agente não gastar a cota sozinho. No chat, quem pede é você.
    public var motorDoChat: MotorACP { motor(usoMaximo: 100, log: "chat.log") }

    /// Para as rotinas e a iniciativa: aqui quem pede é o relógio, então o teto do plano volta a valer. Tem conexão própria, que não disputa
    /// a da conversa nem a das tarefas.
    public var motorDoAssistente: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "assistente.log") }

    /// Para o Consolidador e o Lapidador: respeita o teto do plano, sempre pelo Claude, com conexão própria.
    public var motorDaPersonalidade: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "personalidade.log") }

    public var atualizarMemoria: Bool { personalidade?.atualizarMemoria ?? true }
    public var mudarAlma: Bool { personalidade?.mudarAlma ?? true }
    public var intervaloDaAlmaEmHoras: Int { max(1, personalidade?.intervaloDaAlmaEmHoras ?? 24) }
    public var arquivoDoConsolidador: ConsolidadorEmArquivo { ConsolidadorEmArquivo(arquivo: ConhecimentoLocal.estadoDoConsolidador) }

    private func motor(usoMaximo: Double, log: String) -> MotorACP {
        MotorACP(.init(
            executavel: URL(fileURLWithPath: adaptador.executavel), argumentos: adaptador.argumentos, ambiente: ambiente,
            modelo: modelo, usoMaximo: usoMaximo, sandbox: sandbox, dominiosLiberados: dominiosLiberados,
            pastasGravaveis: [Self.npm], log: Self.pasta.appendingPathComponent(log)
        ))
    }

    /// Nulo quando o `config.json` não aponta para o `codex`.
    public var codex: MotorCodex? {
        guard let executavel = subagentes?.codex else { return nil }
        var ambiente = ambiente
        // Comandos do Codex podem gravar no TMPDIR. O seu guarda arquivos de outros apps.
        let temporaria = Self.temporarios.appendingPathComponent("codex")
        try? FileManager.default.createDirectory(at: temporaria, withIntermediateDirectories: true)
        ambiente["TMPDIR"] = temporaria.path
        return MotorCodex(.init(
            executavel: URL(fileURLWithPath: (executavel as NSString).expandingTildeInPath), ambiente: ambiente,
            casa: CasaDoCodex(pasta: Self.pasta.appendingPathComponent("codex"), pastasGravaveis: [Self.npm]),
            usoMaximo: usoMaximoDoPlano, log: Self.pasta.appendingPathComponent("codex.log")
        ))
    }

    // MARK: Assistente

    /// Homebrew, npm e PyPI. Mais nada sai do Terminal do assistente.
    public static let dominiosDoTerminal = [
        "formulae.brew.sh", "ghcr.io", "pkg-containers.githubusercontent.com", "registry.npmjs.org", "pypi.org", "files.pythonhosted.org",
    ]

    /// Sem `Grep` e `Glob`, que leem fora do sandbox: procurar na pasta pessoal entraria nas pastas protegidas. Quem procura
    /// é o `grep` e o `find` do Terminal.
    static let ferramentasDoMac = ["Read", "Bash", "Edit", "Write"]

    /// Nulo sem o bloco `assistente`, ou com o sandbox desligado: sem ele, um comando alcançaria o Mac inteiro.
    /// `aprovador` é quem leva os cartões até você.
    public func acessoAoMac(aprovador: any Aprovador) -> AcessoAoMac? {
        guard let assistente, sandbox else { return nil }
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        // O Homebrew grava fora da pasta pessoal.
        let homebrew = ["/opt/homebrew", "/usr/local"].filter { FileManager.default.fileExists(atPath: $0) }
        let porteiro = Porteiro(
            politica: politica, aprovador: aprovador, memoria: AprovacoesEmArquivo(arquivo: Self.pasta.appendingPathComponent("aprovacoes.json")),
            revisor: revisor
        )
        return AcessoAoMac(
            porteiro: porteiro,
            nativas: Self.ferramentasDoMac,
            sandbox: SandboxDaSessao(
                // O que roda ao abrir o Terminal ou ligar o Mac muda só pelo Edit, que pergunta sempre. Sem isto, um
                // comando liberado por molde, ou um script que ele chama, gravaria ali sem você ver.
                gravaveis: ["~"] + homebrew, semEscrita: PastasProtegidas.semEscrita + PoliticaDoAssistente.inicioPadrao,
                dominios: assistente.dominiosDoTerminal ?? Self.dominiosDoTerminal,
                // Cada saída do sandbox é perguntada a você, e nunca fica aprovada.
                podeSair: true
            ),
            casa: NSHomeDirectory(), lixeira: LixeiraDoMac()
        )
    }

    /// A internet do assistente. Usa o porteiro do `acessoAoMac`, então falta quando ele falta. Sem o `codex`, só abre páginas.
    /// `comTeto` é para as rotinas e a iniciativa, que pesquisam sem você pedir na hora.
    public func navegador(codex: MotorCodex?, comTeto: Bool = false) -> Navegador? {
        guard assistente != nil, sandbox else { return nil }
        let busca = codex.map { BuscaCodex(motor: $0, pasta: Self.temporarios.appendingPathComponent("busca"), comTeto: comTeto) }
        return Navegador(busca: busca, leitor: LeitorHTTP(), revisor: revisor)
    }

    /// Nulo quando falta o `acessoAoMac`, que tem o porteiro. `notificar` é quem mostra a notificação.
    public func agendador(notificar: @escaping @Sendable (_ titulo: String, _ texto: String) async -> Bool) -> Agendador? {
        guard assistente != nil, sandbox else { return nil }
        return Agendador(
            arquivo: RotinasEmArquivo(arquivo: Self.pasta.appendingPathComponent("rotinas.json")),
            limites: limitesDasRotinas, notificar: notificar
        )
    }

    public var limitesDasRotinas: LimitesDasRotinas {
        LimitesDasRotinas(
            intervaloMinimo: assistente?.rotinas?.intervaloMinimoEmMinutos ?? 30, expiraEmDias: assistente?.rotinas?.expiraEmDias ?? 30,
            execucoesPorDia: assistente?.rotinas?.execucoesPorDia ?? 24
        )
    }

    public var arquivoDaIniciativa: IniciativaEmArquivo { IniciativaEmArquivo(arquivo: Self.pasta.appendingPathComponent("iniciativa.json")) }

    /// Nulo quando falta o `acessoAoMac`. Lança quando um horário do `config.json` não existe.
    public func ajustesDaIniciativa() throws -> AjustesDaIniciativa? {
        guard let assistente, sandbox else { return nil }
        let iniciativa = assistente.iniciativa
        return try AjustesDaIniciativa(
            intervaloEmMinutos: iniciativa?.intervaloEmMinutos ?? 30, de: iniciativa?.de ?? "08:00", ate: iniciativa?.ate ?? "20:00",
            chamadasPorDia: iniciativa?.chamadasPorDia ?? 3
        )
    }

    /// Sem a chave no Keychain, cada mudança de molde novo pergunta a você, dizendo que falta a chave.
    public var revisor: RevisorGemini {
        RevisorGemini(
            modelo: assistente?.revisor?.modelo ?? RevisorGemini.padrao, limiar: assistente?.revisor?.limiar ?? RevisorGemini.limiarPadrao,
            chave: CofreDeToken.gemini
        )
    }

    public var catalogo: [ModeloDeSubagente] { subagentes?.modelos ?? ModeloDeSubagente.catalogo }
    public var confiancaMinima: Double { subagentes?.confiancaMinima ?? 0.5 }
    public var decisor: DecisorGemini { DecisorGemini(modelo: subagentes?.decisor ?? DecisorGemini.padrao, chave: CofreDeToken.gemini) }

    /// O motor do Claude é o mesmo do agente principal: uma conexão só, com uma sessão para cada um.
    public func equipe(claude: MotorACP, codex: MotorCodex?) -> Subagentes? {
        guard let subagentes else { return nil }
        var motores: [Provedor: any MotorDeSubagentes] = [.claude: claude]
        motores[.gpt] = codex
        return Subagentes(
            roteador: Roteador(catalogo: catalogo, reserva: modelo, decisor: decisor, motores: motores, confiancaMinima: confiancaMinima),
            limites: LimitesDaEquipe(aoMesmoTempo: subagentes.aoMesmoTempo ?? 3, porTarefa: subagentes.porTarefa ?? 6)
        )
    }
}
