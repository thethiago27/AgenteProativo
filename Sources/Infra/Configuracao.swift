import Aplicacao
import Dominio
import Foundation

struct ConfiguracaoInvalida: Error, CustomStringConvertible {
    let motivo: String
    var description: String { "O config.json tem um erro, e não mudei nada nele: \(motivo)" }
}

/// Os ajustes de fábrica, com o que o `config.json` mudar. Quem escreve nele é a aba Conexões, ou você.
public struct Configuracao: Sendable {
    public struct Adaptador: Codable, Sendable {
        public var executavel: String
        public var argumentos: [String]
        /// Um app aberto pelo Finder não herda o PATH do Terminal.
        public var path: String

        /// O que o app instala na pasta dele.
        static func daCasa(node: URL) -> Adaptador {
            Adaptador(
                executavel: node.path, argumentos: [PacoteNpm.adaptador.arquivo("dist/index.js").path],
                path: "\(node.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            )
        }
    }

    public struct AjustesDoConhecimento: Codable, Sendable {
        /// Pastas que nunca são indexadas. Aceita `~`.
        public var pastasExcluidas: [String]?
        /// O perfil só usa notas e conversas do Claude Code. Acrescente `codex`, `kiro` ou `workplace` para liberar.
        public var liberadosNoPerfil: [String]?
    }

    /// Tudo opcional. Vem ligado: só `"ligado": false` o desliga.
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
            /// Cron de 5 campos do resumo da manhã. Padrão: "30 8 * * 1-5".
            public var manha: String?
            /// Cron de 5 campos do fechamento do dia. Padrão: "0 18 * * 1-5".
            public var fimDoDia: String?
            /// Cron de 5 campos da revisão da semana. Padrão: "0 17 * * 5".
            public var semana: String?
            /// Quantos minutos antes de uma reunião a preparação roda. Padrão: 60.
            public var antecedenciaEmMinutos: Int?
            /// Quantas preparações de reunião rodam por dia. Padrão: 4.
            public var preparacoesPorDia: Int?
        }

        public struct Rotinas: Codable, Sendable {
            public var intervaloMinimoEmMinutos: Int?
            public var execucoesPorDia: Int?
            public var expiraEmDias: Int?
        }

        public struct Feed: Codable, Sendable {
            /// Cron de 5 campos de quando montar o feed. Padrão: "0 9 * * *".
            public var horario: String?
            /// Quantos itens entram de cada vez, de 1 a 10. Padrão: 5.
            public var itensPorVez: Int?
        }

        public struct Espaco: Codable, Sendable {
            /// Cron de 5 campos de quando o assistente visita o Espaço. Padrão: "0 18 * * *".
            public var horario: String?
        }

        public struct Tela: Codable, Sendable {
            /// De quanto em quanto tempo ele olha a janela da frente, de 1 a 30. Padrão: 1.
            public var intervaloEmMinutos: Int?
        }

        public struct Acompanhamentos: Codable, Hashable, Sendable {
            public var errosSeguidos: Int?
            public var analises: Int?
            public var esperaPelosChecksEmMinutos: Int?

            public init(errosSeguidos: Int? = nil, analises: Int? = nil, esperaPelosChecksEmMinutos: Int? = nil) {
                self.errosSeguidos = errosSeguidos
                self.analises = analises
                self.esperaPelosChecksEmMinutos = esperaPelosChecksEmMinutos
            }
        }

        public var ligado: Bool?
        public var navegador: Bool?
        public var revisor: Revisor?
        /// Os únicos domínios que os comandos do Terminal alcançam: os dos instaladores.
        public var dominiosDoTerminal: [String]?
        public var iniciativa: Iniciativa?
        public var rotinas: Rotinas?
        public var feed: Feed?
        public var acompanhamentos: Acompanhamentos?
        public var tela: Tela?
        public var espaco: Espaco?
    }

    /// Sem este bloco no `config.json`, ou com `"ligado": false`, o agente trabalha sozinho.
    public struct AjustesDosSubagentes: Codable, Sendable {
        public var ligado: Bool?
        /// Caminho do `codex`, que também faz a pesquisa na internet. Sem ele, o app procura nos lugares de costume.
        public var codex: String?
        /// O código que um subagente do GPT lê vai para a OpenAI, então entrar no ChatGPT para pesquisar não basta: é preciso ligar
        /// aqui. Sem isto, vale o jeito antigo, em que apontar o `codex` já os incluía.
        public var gpt: Bool?
        public var comGPT: Bool { gpt ?? (codex != nil) }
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

    /// Ajustes do acompanhamento de pendências.
    public struct AjustesDePendencias: Codable, Hashable, Sendable {
        public var seguimentoEmDias: Int?

        public init(seguimentoEmDias: Int? = nil) {
            self.seguimentoEmDias = seguimentoEmDias
        }
    }

    /// Ajustes opcionais da Conversa central.
    public struct AjustesDaConversaNoArquivo: Codable, Hashable, Sendable {
        public var novoAssuntoEmMinutos: Int?
        public var caracteresAoRetomar: Int?
        public var tokensPorSessao: Int?

        public init(novoAssuntoEmMinutos: Int? = nil, caracteresAoRetomar: Int? = nil, tokensPorSessao: Int? = nil) {
            self.novoAssuntoEmMinutos = novoAssuntoEmMinutos
            self.caracteresAoRetomar = caracteresAoRetomar
            self.tokensPorSessao = tokensPorSessao
        }
    }

    /// Ajustes opcionais das Lições e Exposições (Req 26.4).
    public struct AjustesDeLicoes: Codable, Hashable, Sendable {
        public var exposicoesEmDias: Int?

        public init(exposicoesEmDias: Int? = nil) {
            self.exposicoesEmDias = exposicoesEmDias
        }
    }

    /// Ajustes opcionais da Trilha no `config.json`.
    public struct AjustesDaTrilhaNoArquivo: Codable, Hashable, Sendable {
        public var nivel: String?
        public var dias: Int?
        public var maximoEmMB: Int?
        public var protocolo: Bool?

        public init(nivel: String? = nil, dias: Int? = nil, maximoEmMB: Int? = nil, protocolo: Bool? = nil) {
            self.nivel = nivel
            self.dias = dias
            self.maximoEmMB = maximoEmMB
            self.protocolo = protocolo
        }
    }

    public var repositorios: [Repositorio] = []
    /// Nulo usa o que o app instala. Quem prepara é o `preparar`.
    public var adaptador: Adaptador?
    public var modelo = "sonnet"
    public var intervaloEmMinutos = 10
    public var usoMaximoDoPlano = 60.0
    public var limites = Limites()
    public var sandbox = true
    public var dominiosLiberados = ["registry.npmjs.org", "pypi.org", "files.pythonhosted.org", "repo.packagist.org"]
    public var conhecimento: AjustesDoConhecimento?
    /// Nulo com os subagentes desligados.
    public var subagentes: AjustesDosSubagentes?
    /// Nulo com o assistente desligado: o chat não alcança o Mac nem a internet.
    public var assistente: AjustesDoAssistente? = AjustesDoAssistente()
    /// Sem este bloco, a memória e a personalidade se atualizam com os valores de fábrica (ligadas, alma a cada 24h).
    public var personalidade: AjustesDaPersonalidade?
    /// Sem este bloco, um e-mail sem resposta vira seguimento depois de 3 dias úteis.
    public var pendencias: AjustesDePendencias?
    /// Ajustes da Conversa central (tempo para novo assunto, retomada e teto da sessão).
    public var conversa: AjustesDaConversaNoArquivo?
    /// Ajustes das Lições (prazo das Exposições, 7 a 365 dias, padrão 90 — Req 26.4).
    public var licoes: AjustesDeLicoes?
    /// Ajustes da Trilha (nível, retenção e protocolo).
    public var trilha: AjustesDaTrilhaNoArquivo?
    /// Fica fora da decodificação: o Painel liga a Trilha aqui ao montar o app.
    public var anotador: (any Anotador)?
    /// Fica fora de `subagentes` porque a pesquisa também o usa, com eles desligados.
    var executavelDoCodex: String?

    public init() {}

    public static var pasta: URL {
        if let outra = ProcessInfo.processInfo.environment["AGENTE_PASTA"] { return URL(fileURLWithPath: outra) }
        return URL(fileURLWithPath: (PastasProtegidas.doApp as NSString).expandingTildeInPath)
    }

    public static var pastaDaTrilha: URL { pasta.appendingPathComponent("trilha") }

    /// Com o aviso quando `trilha.nivel` não é um Nível da Trilha.
    public var ajustesDaTrilha: (ajustes: AjustesDaTrilha, aviso: String?) {
        let nivel: NivelDaTrilha
        var aviso: String?
        if let texto = trilha?.nivel {
            if let lido = NivelDaTrilha(rawValue: texto) {
                nivel = lido
            } else {
                nivel = .resumo
                aviso = "Valor desconhecido em trilha.nivel (\"\(texto)\"); usando Resumo."
            }
        } else {
            nivel = .resumo
        }
        let ajustes = AjustesDaTrilha(
            nivel: nivel,
            dias: RetencaoDaTrilha.dias(trilha?.dias),
            maximoEmBytes: RetencaoDaTrilha.maximoEmBytes(trilha?.maximoEmMB),
            protocolo: trilha?.protocolo ?? false
        )
        return (ajustes, aviso)
    }

    /// Clones descartáveis e cache do npm. O caminho não tem espaços, que quebram alguns scripts de build.
    static var temporarios: URL {
        if ProcessInfo.processInfo.environment["AGENTE_PASTA"] != nil { return pasta.appendingPathComponent("temporarios") }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/AgenteProativo")
    }

    public static var arquivo: URL { pasta.appendingPathComponent("config.json") }

    public static func carregar() throws -> Configuracao { try carregar(de: arquivo) }

    static func carregar(de arquivo: URL) throws -> Configuracao {
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return Configuracao() }
        do { return try JSONDecoder().decode(Self.self, from: Data(contentsOf: arquivo)) } catch { throw ConfiguracaoInvalida(motivo: motivo(error)) }
    }

    /// A configuração pronta para usar: com o Node achado e o adaptador do Claude instalado. `passo` conta o que demora.
    @concurrent public static func preparar(passo: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Configuracao {
        var configuracao = try carregar()
        let doArquivo = configuracao.adaptador.map { URL(fileURLWithPath: $0.executavel) }
        // Um Node que saiu do Mac, como ao trocar a versão no nvm, não pode parar o app.
        let node = try doArquivo.flatMap { try? Programas.node(entre: [$0]) } ?? Programas.node()
        let daCasa = Adaptador.daCasa(node: node)
        if doArquivo?.path != node.path { configuracao.adaptador = daCasa }
        // Quem aponta para outro adaptador cuida dele.
        if configuracao.adaptador?.argumentos == daCasa.argumentos {
            try await PacoteNpm.adaptador.garantir(node: node) { passo("Instalando o conector do Claude. É só na primeira vez e leva alguns minutos.") }
        }
        return configuracao
    }

    // MARK: Guardar

    public static func guardar(repositorios: [Repositorio]) throws { try guardar(repositorios: repositorios, em: arquivo) }
    public static func guardar(assistente ligado: Bool) throws { try guardar(assistente: ligado, em: arquivo) }
    public static func guardar(subagentes ligados: Bool) throws { try guardar(subagentes: ligados, em: arquivo) }

    public static func guardar(gptNosSubagentes sim: Bool) throws { try guardar(gptNosSubagentes: sim, em: arquivo) }
    public static func guardar(nivelDaTrilha nivel: NivelDaTrilha) throws { try guardar(nivelDaTrilha: nivel, em: arquivo) }

    static func guardar(repositorios: [Repositorio], em arquivo: URL) throws {
        try mudar(arquivo) { $0["repositorios"] = .lista(repositorios.map { .texto($0.description) }) }
    }
    static func guardar(assistente ligado: Bool, em arquivo: URL) throws { try mudar(arquivo) { ligar("assistente", "ligado", ligado, em: &$0) } }
    static func guardar(subagentes ligados: Bool, em arquivo: URL) throws { try mudar(arquivo) { ligar("subagentes", "ligado", ligados, em: &$0) } }
    static func guardar(gptNosSubagentes sim: Bool, em arquivo: URL) throws { try mudar(arquivo) { ligar("subagentes", "gpt", sim, em: &$0) } }
    static func guardar(nivelDaTrilha nivel: NivelDaTrilha, em arquivo: URL) throws {
        try mudar(arquivo) { campos in
            var bloco: [String: JSON] = if case .objeto(let atuais) = campos["trilha"] { atuais } else { [:] }
            bloco["nivel"] = .texto(nivel.rawValue)
            campos["trilha"] = .objeto(bloco)
        }
    }

    /// Só o botão muda. Os outros ajustes do bloco ficam para quando você ligar de novo.
    private static func ligar(_ bloco: String, _ botao: String, _ ligado: Bool, em campos: inout [String: JSON]) {
        var ajustes: [String: JSON] = if case .objeto(let atuais) = campos[bloco] { atuais } else { [:] }
        ajustes[botao] = .logico(ligado)
        campos[bloco] = .objeto(ajustes)
    }

    /// Mexe só no campo pedido: o que o app não conhece continua no arquivo. Um arquivo com erro não é tocado.
    private static func mudar(_ arquivo: URL, _ mudanca: (inout [String: JSON]) -> Void) throws {
        _ = try carregar(de: arquivo)
        var campos: [String: JSON] = [:]
        if let dados = try? Data(contentsOf: arquivo), case .objeto(let atuais) = try JSONDecoder().decode(JSON.self, from: dados) { campos = atuais }
        mudanca(&campos)
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try ArquivoSoSeu.gravar(codificador.encode(JSON.objeto(campos)) + Data("\n".utf8), em: arquivo)
    }

    private static func motivo(_ erro: any Error) -> String {
        guard let erro = erro as? DecodingError else { return erro.localizedDescription }
        let contexto: DecodingError.Context? = switch erro {
        case .dataCorrupted(let contexto), .keyNotFound(_, let contexto), .typeMismatch(_, let contexto), .valueNotFound(_, let contexto): contexto
        @unknown default: nil
        }
        let campo = contexto?.codingPath.map(\.stringValue).joined(separator: ".") ?? ""
        // O arquivo inteiro não abriu. O texto do sistema vem em inglês e não diz onde, mas uma vírgula a mais é o caso comum.
        if campo.isEmpty, case .dataCorrupted = erro { return "não é um JSON válido. Confira as vírgulas, as aspas e as chaves." }
        return (campo.isEmpty ? "" : "\(campo): ") + (contexto?.debugDescription ?? "\(erro)")
    }

    // MARK: Montagem

    public var github: ClienteGitHub { ClienteGitHub(token: CofreDeToken.github, anotador: anotador) }
    public var leitorDePR: LeitorDePR { LeitorDePR(github: github) }
    public var fontesDoPilotoDePR: FontesDoPilotoDePR { FontesDoPilotoDePR(leitorDePR: leitorDePR) }
    public func fontesDeAcompanhamento(
        emails: @escaping @Sendable (_ desde: Date) async throws -> [Trecho] = { _ in [] },
        agenda: @escaping @Sendable (DateInterval) async throws -> [Compromisso] = { _ in [] }
    ) -> FontesDeAcompanhamentoCompletas {
        FontesDeAcompanhamentoCompletas(
            github: github, leitorDePR: leitorDePR,
            leitorDePaginas: LeitorDePaginasWeb(leitorHTTP: LeitorHTTP(maximoDeTexto: LeitorDePaginasWeb.maximoDeTexto, anotador: anotador)),
            emails: emails, agenda: agenda
        )
    }
    public var acompanhamentos: AcompanhamentosEmArquivo {
        AcompanhamentosEmArquivo(pasta: Self.pasta.appendingPathComponent("acompanhamentos"))
    }
    public var consumoGlobal: ConsumoGlobalEmArquivo {
        ConsumoGlobalEmArquivo(arquivo: Self.pasta.appendingPathComponent("consumo-24h.json"))
    }
    public var arquivoDePlanos: PlanosEmArquivo {
        PlanosEmArquivo(pasta: Self.pasta.appendingPathComponent("planos"))
    }
    public var arquivoDeEspecialistas: EspecialistasEmArquivo {
        EspecialistasEmArquivo(arquivo: Self.pasta.appendingPathComponent("especialistas.json"))
    }
    public var arquivoDeExposicoes: ExposicoesEmArquivo {
        ExposicoesEmArquivo(arquivo: Self.pasta.appendingPathComponent("exposicoes.json"))
    }
    public var evidenciasNoGitHub: EvidenciasNoGitHub {
        EvidenciasNoGitHub(github: github, leitorDePR: leitorDePR, oficina: oficina)
    }
    /// Limites dos Acompanhamentos, limitados conforme Req 26.1–26.3.
    public var limitesDeAcompanhamento: LimitesDoAcompanhamento {
        LimitesDoAcompanhamento(
            errosSeguidos: assistente?.acompanhamentos?.errosSeguidos ?? 3,
            analises: assistente?.acompanhamentos?.analises ?? 10,
            esperaPelosChecksEmMinutos: assistente?.acompanhamentos?.esperaPelosChecksEmMinutos ?? 15
        )
    }
    /// Prazo de retenção das Exposições em dias, limitado de 7 a 365 (padrão 90 — Req 26.4).
    public var prazoDeExposicoesEmDias: Int {
        min(365, max(7, licoes?.exposicoesEmDias ?? 90))
    }
    public var prsNoGitHub: PRsNoGitHub { PRsNoGitHub(github: github) }
    public var fonte: FonteGitHub { FonteGitHub(github: github, repositorios: repositorios) }
    public var oficina: OficinaGit { OficinaGit(github: github, raiz: Self.temporarios.appendingPathComponent("tarefas"), anotador: anotador) }
    public var memoria: MemoriaEmArquivo { MemoriaEmArquivo(arquivo: Self.pasta.appendingPathComponent("estado.json")) }

    /// Um motor só para um pedido sem ferramentas, numa pasta vazia, encerrado no fim.
    public func comMotorAvulso<T: Sendable>(_ operacao: @Sendable (MotorACP, URL) async throws -> T) async throws -> T {
        let motor = motor
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("avulso-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        return try await ContextoDaTrilha.$rastro.withValue(Rastro(origem: .avulso)) {
            do {
                let resultado = try await operacao(motor, pasta)
                await motor.encerrar()
                return resultado
            } catch {
                await motor.encerrar()
                throw error
            }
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

    /// Sem o `preparar`, como nas ferramentas de linha de comando, vale o primeiro Node que servir.
    private var adaptadorEmUso: Adaptador {
        adaptador ?? .daCasa(node: (try? Programas.node()) ?? URL(fileURLWithPath: "/usr/local/bin/node"))
    }

    private func ambiente(_ adaptador: Adaptador) -> [String: String] {
        var ambiente = Ambiente.semCredenciais(ProcessInfo.processInfo.environment)
        ambiente["PATH"] = adaptador.path
        ambiente["NPM_CONFIG_CACHE"] = Self.npm.path
        ambiente["NPM_CONFIG_USERCONFIG"] = "/dev/null"
        return ambiente
    }

    public var motor: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "adaptador.log", rotulo: "tarefas") }

    /// Sem o teto do plano, que existe para o agente não gastar a cota sozinho. No chat, quem pede é você.
    public var motorDoChat: MotorACP { motor(usoMaximo: 100, log: "chat.log", rotulo: "conversas") }

    public func motorDoChat(guarda: GuardaDeLicoes?) -> MotorACP {
        motor(usoMaximo: 100, log: "chat.log", rotulo: "conversas", guarda: guarda)
    }

    public func motorDoAgente(guarda: GuardaDeLicoes?) -> MotorACP {
        motor(usoMaximo: usoMaximoDoPlano, log: "adaptador.log", rotulo: "tarefas", guarda: guarda)
    }

    /// Para as rotinas e a iniciativa: aqui quem pede é o relógio, então o teto do plano volta a valer. Tem conexão própria, que não disputa
    /// a da conversa nem a das tarefas.
    public var motorDoAssistente: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "assistente.log", rotulo: "assistente") }

    /// Para o Consolidador e o Lapidador: respeita o teto do plano, sempre pelo Claude, com conexão própria.
    public var motorDaPersonalidade: MotorACP { motor(usoMaximo: usoMaximoDoPlano, log: "personalidade.log", rotulo: "personalidade") }

    public var atualizarMemoria: Bool { personalidade?.atualizarMemoria ?? true }
    public var mudarAlma: Bool { personalidade?.mudarAlma ?? true }
    public var intervaloDaAlmaEmHoras: Int { max(1, personalidade?.intervaloDaAlmaEmHoras ?? 24) }
    public var arquivoDoConsolidador: ConsolidadorEmArquivo { ConsolidadorEmArquivo(arquivo: ConhecimentoLocal.estadoDoConsolidador) }

    private func motor(usoMaximo: Double, log: String, rotulo: String = "tarefas", guarda: GuardaDeLicoes? = nil) -> MotorACP {
        let adaptador = adaptadorEmUso
        return MotorACP(.init(
            executavel: URL(fileURLWithPath: adaptador.executavel), argumentos: adaptador.argumentos, ambiente: ambiente(adaptador),
            modelo: modelo, usoMaximo: usoMaximo, sandbox: sandbox, dominiosLiberados: dominiosLiberados,
            pastasGravaveis: [Self.npm], log: Self.pasta.appendingPathComponent(log),
            rotulo: rotulo, anotador: anotador
        ), guardaDeLicoes: guarda)
    }

    /// O `codex` do `config.json` ou o que houver no Mac. Nulo sem nenhum dos dois.
    public var codex: MotorCodex? { executavelDoCodex.map { motorCodex(URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) } }

    /// Para as ferramentas e o app, que rodam num Mac de verdade. Os testes usam só o que está no arquivo.
    public mutating func acharCodex() {
        if let atual = executavelDoCodex, FileManager.default.isExecutableFile(atPath: (atual as NSString).expandingTildeInPath) { return }
        executavelDoCodex = Programas.codex()?.path
    }

    /// Instala o Codex na pasta do app, para quem não o tem.
    @concurrent public static func instalarCodex() async throws {
        guard Programas.codex() == nil else { return }
        try await PacoteNpm.codex.garantir(node: Programas.node()) {}
    }

    private func motorCodex(_ executavel: URL) -> MotorCodex {
        var ambiente = ambiente(adaptadorEmUso)
        // Comandos do Codex podem gravar no TMPDIR. O seu guarda arquivos de outros apps.
        let temporaria = Self.temporarios.appendingPathComponent("codex")
        try? FileManager.default.createDirectory(at: temporaria, withIntermediateDirectories: true)
        ambiente["TMPDIR"] = temporaria.path
        return MotorCodex(.init(
            executavel: executavel, ambiente: ambiente,
            casa: CasaDoCodex(pasta: Self.pasta.appendingPathComponent("codex"), pastasGravaveis: [Self.npm]),
            usoMaximo: usoMaximoDoPlano, log: Self.pasta.appendingPathComponent("codex.log"),
            anotador: anotador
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

    /// Nulo com o assistente ou o sandbox desligado: sem ele, um comando alcançaria o Mac inteiro.
    /// `aprovador` é quem leva os cartões até você.
    public func acessoAoMac(aprovador: any Aprovador) -> AcessoAoMac? {
        guard let assistente, sandbox else { return nil }
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        // O Homebrew grava fora da pasta pessoal.
        let homebrew = ["/opt/homebrew", "/usr/local"].filter { FileManager.default.fileExists(atPath: $0) }
        let porteiro = Porteiro(
            politica: politica, aprovador: aprovador, memoria: AprovacoesEmArquivo(arquivo: Self.pasta.appendingPathComponent("aprovacoes.json")),
            revisor: revisor, anotador: anotador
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
        return Navegador(busca: busca, leitor: LeitorHTTP(anotador: anotador), revisor: revisor, anotador: anotador)
    }

    /// O Chrome do assistente. Nulo sem assistente, sem sandbox, com `assistente.navegador: false` ou sem o Chrome instalado.
    /// Só o `Atendente` o recebe; `Preparador` nunca.
    public func piloto(revisor: (any Revisor)? = nil, navegador: Navegador) -> Piloto? {
        guard let assistente, sandbox, assistente.navegador != false, Programas.chrome() != nil else { return nil }
        let chrome = ChromePorPipe(pasta: Self.pasta.appendingPathComponent("navegador"))
        return Piloto(chrome: chrome, logins: CofreDeLogins(), revisor: revisor ?? self.revisor, navegador: navegador)
    }

    /// Nulo quando falta o `acessoAoMac`, que tem o porteiro. `notificar` é quem mostra a notificação.
    public func agendador(notificar: @escaping @Sendable (_ titulo: String, _ texto: String) async -> Bool) -> Agendador? {
        guard assistente != nil, sandbox else { return nil }
        return Agendador(
            arquivo: RotinasEmArquivo(arquivo: Self.pasta.appendingPathComponent("rotinas.json")),
            arquivoDeConsumo: consumoGlobal,
            limites: limitesDasRotinas, notificar: notificar, anotador: anotador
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

    public var seguimentoEmDias: Int { max(1, pendencias?.seguimentoEmDias ?? 3) }

    public var ajustesDaConversa: AjustesDaConversa {
        AjustesDaConversa(
            novoAssuntoEmMinutos: conversa?.novoAssuntoEmMinutos,
            caracteresAoRetomar: conversa?.caracteresAoRetomar,
            tokensPorSessao: conversa?.tokensPorSessao
        )
    }

    /// Nulo quando falta o `acessoAoMac`. Lança quando um cron dos Momentos no `config.json` é inválido.
    public func ajustesDosMomentos() throws -> AjustesDosMomentos? {
        guard let assistente, sandbox else { return nil }
        let iniciativa = assistente.iniciativa
        func lerCron(_ valor: String?, nome: String, padrao: ExpressaoCron) throws -> ExpressaoCron {
            guard let valor else { return padrao }
            do {
                return try ExpressaoCron(valor)
            } catch {
                throw ConfiguracaoInvalida(motivo: "assistente.iniciativa.\(nome): \(error)")
            }
        }
        return AjustesDosMomentos(
            manha: try lerCron(iniciativa?.manha, nome: "manha", padrao: AjustesDosMomentos.manhaPadrao),
            fimDoDia: try lerCron(iniciativa?.fimDoDia, nome: "fimDoDia", padrao: AjustesDosMomentos.fimDoDiaPadrao),
            semana: try lerCron(iniciativa?.semana, nome: "semana", padrao: AjustesDosMomentos.semanaPadrao),
            antecedenciaEmMinutos: iniciativa?.antecedenciaEmMinutos ?? 60,
            preparacoesPorDia: iniciativa?.preparacoesPorDia ?? 4
        )
    }

    /// `hipoteses.json`, ao lado das outras camadas do que o assistente sabe de você.
    public static var hipoteses: HipotesesEmArquivo {
        HipotesesEmArquivo(arquivo: pasta.appendingPathComponent("conhecimento/hipoteses.json"))
    }

    /// `feed.json`, ao lado das outras camadas do que o assistente sabe de você.
    public var arquivoDoFeed: FeedEmArquivo { FeedEmArquivo(arquivo: Self.pasta.appendingPathComponent("conhecimento/feed.json")) }

    /// Nulo quando falta o `acessoAoMac`. Lança quando o cron do Feed no `config.json` é inválido. Os itens por vez fora de 1 a 10
    /// ficam no limite mais próximo.
    public func ajustesDoFeed() throws -> AjustesDoFeed? {
        guard let assistente, sandbox else { return nil }
        let itens = assistente.feed?.itensPorVez ?? AjustesDoFeed.itensPadrao
        guard let horario = assistente.feed?.horario else { return AjustesDoFeed(itensPorVez: itens) }
        do {
            return AjustesDoFeed(horario: try ExpressaoCron(horario), itensPorVez: itens)
        } catch {
            throw ConfiguracaoInvalida(motivo: "assistente.feed.horario: \(error)")
        }
    }

    /// Nulo quando falta o `acessoAoMac`. Lança quando o cron das Visitas no `config.json` é inválido.
    public func ajustesDoEspaco() throws -> AjustesDoEspaco? {
        guard let assistente, sandbox else { return nil }
        guard let horario = assistente.espaco?.horario else { return AjustesDoEspaco() }
        do {
            return AjustesDoEspaco(horario: try ExpressaoCron(horario))
        } catch {
            throw ConfiguracaoInvalida(motivo: "assistente.espaco.horario: \(error)")
        }
    }

    /// Fora de 1 a 30, fica no limite mais próximo.
    public var intervaloDaTelaEmMinutos: Int { min(30, max(1, assistente?.tela?.intervaloEmMinutos ?? 1)) }

    /// Sem a chave no Keychain, cada mudança de molde novo pergunta a você, dizendo que falta a chave.
    public var revisor: RevisorGemini {
        RevisorGemini(
            modelo: assistente?.revisor?.modelo ?? RevisorGemini.padrao, limiar: assistente?.revisor?.limiar ?? RevisorGemini.limiarPadrao,
            chave: CofreDeToken.gemini, anotador: anotador
        )
    }

    public var catalogo: [ModeloDeSubagente] { subagentes?.modelos ?? ModeloDeSubagente.catalogo }
    public var confiancaMinima: Double { subagentes?.confiancaMinima ?? 0.5 }
    public var decisor: DecisorGemini { DecisorGemini(modelo: subagentes?.decisor ?? DecisorGemini.padrao, chave: CofreDeToken.gemini, anotador: anotador) }

    /// O motor do Claude é o mesmo do agente principal: uma conexão só, com uma sessão para cada um.
    public func equipe(claude: MotorACP, codex: MotorCodex?) -> Subagentes? {
        guard let subagentes else { return nil }
        var motores: [Provedor: any MotorDeSubagentes] = [.claude: claude]
        if subagentes.comGPT { motores[.gpt] = codex }
        return Subagentes(
            roteador: Roteador(catalogo: catalogo, reserva: modelo, decisor: decisor, motores: motores, confiancaMinima: confiancaMinima, anotador: anotador),
            limites: LimitesDaEquipe(aoMesmoTempo: subagentes.aoMesmoTempo ?? 3, porTarefa: subagentes.porTarefa ?? 6)
        )
    }
}

extension Configuracao: Decodable {
    private enum CodingKeys: String, CodingKey {
        case repositorios, adaptador, modelo, intervaloEmMinutos, usoMaximoDoPlano, limites, sandbox, dominiosLiberados, conhecimento, subagentes, assistente,
             personalidade, pendencias, conversa, licoes, trilha
    }

    /// O que faltar no arquivo fica como veio de fábrica.
    public init(from decoder: any Decoder) throws {
        self.init()
        let campos = try decoder.container(keyedBy: CodingKeys.self)
        func ler<T: Decodable>(_ chave: CodingKeys, _ fabrica: T) throws -> T { try campos.decodeIfPresent(T.self, forKey: chave) ?? fabrica }
        repositorios = try ler(.repositorios, repositorios)
        adaptador = try campos.decodeIfPresent(Adaptador.self, forKey: .adaptador)
        modelo = try ler(.modelo, modelo)
        intervaloEmMinutos = try ler(.intervaloEmMinutos, intervaloEmMinutos)
        usoMaximoDoPlano = try ler(.usoMaximoDoPlano, usoMaximoDoPlano)
        limites = try ler(.limites, limites)
        sandbox = try ler(.sandbox, sandbox)
        dominiosLiberados = try ler(.dominiosLiberados, dominiosLiberados)
        conhecimento = try campos.decodeIfPresent(AjustesDoConhecimento.self, forKey: .conhecimento)
        personalidade = try campos.decodeIfPresent(AjustesDaPersonalidade.self, forKey: .personalidade)
        pendencias = try campos.decodeIfPresent(AjustesDePendencias.self, forKey: .pendencias)
        conversa = try campos.decodeIfPresent(AjustesDaConversaNoArquivo.self, forKey: .conversa)
        licoes = try campos.decodeIfPresent(AjustesDeLicoes.self, forKey: .licoes)
        trilha = try campos.decodeIfPresent(AjustesDaTrilhaNoArquivo.self, forKey: .trilha)
        let equipe = try campos.decodeIfPresent(AjustesDosSubagentes.self, forKey: .subagentes)
        executavelDoCodex = equipe?.codex
        subagentes = equipe?.ligado == false ? nil : equipe
        let chat = try ler(.assistente, AjustesDoAssistente())
        assistente = chat.ligado == false ? nil : chat
    }
}
