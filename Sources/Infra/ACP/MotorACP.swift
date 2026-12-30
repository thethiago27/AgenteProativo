import Aplicacao
import Dominio
import Foundation

/// Conta e consumo que o adaptador informou.
public struct Diagnostico: Sendable {
    public let conta: String
    public let uso: [JanelaDoPlano]
}

/// Uma cota do plano, como a de 5 horas ou a semanal.
public struct JanelaDoPlano: Hashable, Sendable {
    public let nome: String
    public let percentual: Double
    public let renova: Date?
}

/// Fala com o Claude pelo `claude-agent-acp`, usando o login do Claude Code nesta máquina.
public actor MotorACP: MotorDeSubagentes, MotorDeConversa {
    public struct Ajustes: Sendable {
        public var executavel: URL
        public var argumentos: [String]
        /// Use `Ambiente.semCredenciais`. O que estiver aqui chega ao agente.
        public var ambiente: [String: String]
        public var modelo: String
        /// Não começa uma tarefa se alguma janela do plano já passou deste percentual.
        public var usoMaximo: Double
        /// Recusa chave de API, para nunca gerar cobrança por token sem querer.
        public var exigirAssinatura: Bool
        public var sandbox: Bool
        public var dominiosLiberados: [String]
        /// Além da pasta da tarefa. Serve para o cache do npm.
        public var pastasGravaveis: [URL]
        public var log: URL?
        /// Quanto esperar um cancelamento ser obedecido antes de derrubar o processo.
        public var tolerancia: Duration

        public init(
            executavel: URL, argumentos: [String], ambiente: [String: String], modelo: String = "sonnet",
            usoMaximo: Double = 60, exigirAssinatura: Bool = true, sandbox: Bool = true,
            dominiosLiberados: [String] = [], pastasGravaveis: [URL] = [], log: URL? = nil, tolerancia: Duration = .seconds(15)
        ) {
            self.executavel = executavel
            self.argumentos = argumentos
            self.ambiente = ambiente
            self.modelo = modelo
            self.usoMaximo = usoMaximo
            self.exigirAssinatura = exigirAssinatura
            self.sandbox = sandbox
            self.dominiosLiberados = dominiosLiberados
            self.pastasGravaveis = pastasGravaveis
            self.log = log
            self.tolerancia = tolerancia
        }
    }

    private struct Sessao {
        let autorizar: @Sendable (Acao) async -> Bool
        /// As ferramentas do app nesta sessão. Não viram pergunta: quem as limita é o código delas.
        let doApp: Set<String>
        /// Nulo nas conversas, que podem falar de qualquer projeto.
        var repositorio: Repositorio?
        var texto = ""
        /// Só nas conversas, enquanto uma resposta está chegando.
        var aoReceber: (@Sendable (Novidade) -> Void)?
        /// Só nas conversas: por onde ela foi aberta e o servidor das ferramentas dela.
        var conversa: (conexao: ConexaoJSONRPC, servidor: String)?
        /// Último `usage_update` recebido do adaptador nesta sessão.
        var contexto: UsoDoContexto?
        /// Escopo estável da sessão para a Guarda de lições (Req 15.10–15.12).
        var escopoDeGuarda: UUID = UUID()
        var turnoAtual: UUID = UUID()
    }

    private let ajustes: Ajustes
    private let guardaDeLicoes: GuardaDeLicoes?
    private let aoConfirmarEnvio: (@Sendable (_ sessaoId: String) async -> Void)?
    private var conexao: ConexaoJSONRPC?
    private var sessoes: [String: Sessao] = [:]
    /// Um por sessão com ferramentas do app, pelo id que o adaptador usa em `mcp/message`.
    private var servidores: [String: any ServidorEmbutido] = [:]
    /// Os prompts ainda sem resposta.
    private var emCurso: Set<UUID> = []

    public init(
        _ ajustes: Ajustes,
        guardaDeLicoes: GuardaDeLicoes? = nil,
        aoConfirmarEnvio: (@Sendable (_ sessaoId: String) async -> Void)? = nil
    ) {
        self.ajustes = ajustes
        self.guardaDeLicoes = guardaDeLicoes
        self.aoConfirmarEnvio = aoConfirmarEnvio
    }

    // MARK: Tarefa

    public func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
        do {
            let conexao = try await conectar()
            _ = try await conferirConta(conexao)
            // Registrado antes de abrir: o adaptador já pergunta pelas ferramentas durante a abertura.
            let servidor = UUID().uuidString
            servidores[servidor] = tarefa.equipe.map { ServidorDaEquipe(equipe: $0) }
            defer { servidores[servidor] = nil }
            let id = try await abrirSessao(conexao, tarefa, servidor: tarefa.equipe == nil ? nil : (servidor, ServidorDaEquipe.nome))
            sessoes[id] = Sessao(autorizar: autorizar, doApp: tarefa.equipe == nil ? [] : ServidorDaEquipe.ferramentas, repositorio: tarefa.repositorio)
            let pedido = UUID()
            emCurso.insert(pedido)
            defer {
                sessoes[id] = nil
                emCurso.remove(pedido)
            }

            try await conferirUso(conexao)
            let resposta = try await enviar(tarefa.instrucoes, sessao: id, pedido: pedido, por: conexao)
            let texto = (sessoes[id]?.texto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try? await conexao.pedir("session/close", ["sessionId": .texto(id)])

            try Self.conferirFim(resposta)
            return texto.isEmpty ? "O agente terminou sem resumo." : texto
        } catch let erro as ErroRPC {
            throw Self.traduzir(erro)
        }
    }

    private static func conferirFim(_ resposta: JSON) throws {
        switch resposta["stopReason"].comoTexto {
        case "end_turn": return
        case "cancelled": throw CancellationError()
        case let motivo: throw ErroDoMotor.falhou("O Claude parou antes do fim: \(motivo ?? "sem motivo")")
        }
    }

    /// Os limites do Claude valem para todos os modelos do plano.
    public func livres(_ modelos: [String]) async -> [String] {
        do {
            let conexao = try await conectar()
            _ = try await conferirConta(conexao)
            try await conferirUso(conexao)
            return modelos
        } catch {
            return []
        }
    }

    /// Confere tudo sem enviar nenhum prompt, portanto sem gastar limite.
    public func diagnosticar(pasta: URL) async throws -> Diagnostico {
        do {
            let conexao = try await conectar()
            let conta = try await conferirConta(conexao)
            let id = try await abrirSessao(conexao, Tarefa(instrucoes: "", pasta: pasta))
            let uso = try await janelas(conexao)
            _ = try? await conexao.pedir("session/close", ["sessionId": .texto(id)])
            return Diagnostico(conta: conta, uso: uso)
        } catch let erro as ErroRPC {
            throw Self.traduzir(erro)
        }
    }

    public func encerrar() async {
        await conexao?.encerrar()
        conexao = nil
        for (id, sessao) in sessoes where sessao.conversa != nil { esquecer(id) }
    }

    // MARK: Conversa

    static let buscaDeFerramentas = "ToolSearch"

    public func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String {
        do {
            let conexao = try await conectar()
            _ = try await conferirConta(conexao)
            try await conferirUso(conexao)
            let servidor = UUID().uuidString
            let escopoDeGuarda = UUID()
            let doChat = ServidorDoChat(
                ferramentas: ferramentas,
                guardaDeLicoes: guardaDeLicoes,
                sessaoDeGuarda: escopoDeGuarda
            )
            servidores[servidor] = doChat
            do {
                // A busca só carrega o esquema das ferramentas desta sessão: não lê nem muda nada.
                let busca = doChat.temEscondidas ? [Self.buscaDeFerramentas] : []
                let tarefa = Tarefa(
                    instrucoes: "", pasta: pasta, ferramentas: (alcance?.nativas ?? []) + busca, guardarSessao: false, sandbox: alcance?.sandbox
                )
                let id = try await abrirSessao(conexao, tarefa, servidor: (servidor, ServidorDoChat.nome), sistema: instrucoes)
                let autorizar: @Sendable (Acao) async -> Bool = alcance?.autorizar ?? { @Sendable _ in false }
                sessoes[id] = Sessao(
                    autorizar: autorizar, doApp: doChat.nomesNaSessao,
                    conversa: (conexao, servidor), escopoDeGuarda: escopoDeGuarda
                )
                return id
            } catch {
                servidores[servidor] = nil
                throw error
            }
        } catch let erro as ErroRPC {
            throw Self.traduzir(erro)
        }
    }

    public func dizer(_ texto: String, em id: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {
        guard let conexao = sessoes[id]?.conversa?.conexao, await conexao.aberta else {
            esquecer(id)
            throw SessaoPerdida()
        }
        let pedido = UUID()
        emCurso.insert(pedido)
        sessoes[id]?.aoReceber = aoReceber
        defer {
            emCurso.remove(pedido)
            // O que chegar atrasado não pode cair na resposta seguinte.
            sessoes[id]?.aoReceber = nil
        }
        do {
            try Self.conferirFim(try await enviar(texto, sessao: id, pedido: pedido, por: conexao))
        } catch let erro as ErroRPC {
            // O processo que não obedeceu ao cancelamento foi derrubado: para quem pediu, é só uma interrupção.
            try Task.checkCancellation()
            throw Self.traduzir(erro)
        }
    }

    public func fechar(_ id: String) async {
        let conexao = sessoes[id]?.conversa?.conexao
        esquecer(id)
        _ = try? await conexao?.pedir("session/close", ["sessionId": .texto(id)])
    }

    public func contexto(_ id: String) async -> UsoDoContexto? {
        sessoes[id]?.contexto
    }

    private func esquecer(_ id: String) {
        if let removida = sessoes.removeValue(forKey: id) {
            if let servidor = removida.conversa?.servidor { servidores[servidor] = nil }
            if let guardaDeLicoes {
                let escopo = removida.escopoDeGuarda
                Task { await guardaDeLicoes.limparSessao(escopo) }
            }
        }
    }

    // MARK: Protocolo

    private func conectar() async throws -> ConexaoJSONRPC {
        if let conexao, await conexao.aberta { return conexao }
        let nova = try ConexaoJSONRPC(
            executavel: ajustes.executavel, argumentos: ajustes.argumentos,
            ambiente: ajustes.ambiente, log: ajustes.log,
            aoPedido: { [weak self] metodo, parametros in
                guard let self else { throw ErroRPC.encerrada }
                return try await self.atender(metodo, parametros)
            },
            aoAviso: { [weak self] metodo, parametros in await self?.anotar(metodo, parametros) }
        )
        let resposta = try await nova.pedir("initialize", [
            "protocolVersion": 1,
            "clientInfo": ["name": "agente-proativo", "version": "0.1.0"],
            "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
        ])
        guard resposta["protocolVersion"].comoNumero == 1 else {
            await nova.encerrar()
            throw ErroDoMotor.precisaDeVoce("O adaptador não fala ACP v1.")
        }
        conexao = nova
        return nova
    }

    private func conferirConta(_ conexao: ConexaoJSONRPC) async throws -> String {
        let status = try await conexao.pedir("auth/status", [:])
        let conta = status["accounts"].comoLista.first ?? .nulo
        let rotulo = conta["label"].comoTexto ?? "desconhecida"
        guard ajustes.exigirAssinatura else { return rotulo }

        guard status["state"].comoTexto == "authenticated" else {
            throw ErroDoMotor.precisaDeVoce("Entre na sua conta: rode `claude` no Terminal e use /login.")
        }
        guard conta["_meta"]["claudeCode"]["kind"].comoTexto == "account" else {
            throw ErroDoMotor.precisaDeVoce("O Claude Code está usando \(rotulo), não a sua assinatura.")
        }
        return rotulo
    }

    private func abrirSessao(_ conexao: ConexaoJSONRPC, _ tarefa: Tarefa, servidor: (id: String, nome: String)? = nil, sistema: String? = nil) async throws -> String {
        var extras: [String: JSON] = ["claudeCode": ["options": opcoes(tarefa)]]
        // Um texto aqui toma o lugar da instrução do Claude Code, que é sobre programar.
        if let sistema { extras["systemPrompt"] = .texto(sistema) }
        let resposta = try await conexao.pedir("session/new", [
            "cwd": .texto(tarefa.pasta.path),
            "mcpServers": .lista(servidor.map { [["type": "acp", "name": .texto($0.nome), "serverId": .texto($0.id)]] } ?? []),
            "_meta": .objeto(extras),
        ])
        guard let id = resposta["sessionId"].comoTexto else { throw ErroDoMotor.falhou("O adaptador não abriu a sessão.") }
        // O adaptador abre em "auto", em que o Claude aprova as próprias permissões e a política
        // nunca é consultada. Só seguimos se a troca para o modo manual for confirmada.
        do {
            _ = try await conexao.pedir("session/set_mode", ["sessionId": .texto(id), "modeId": "default"])
        } catch {
            _ = try? await conexao.pedir("session/close", ["sessionId": .texto(id)])
            throw ErroDoMotor.precisaDeVoce("O adaptador recusou o modo manual. Sem ele, a política de autonomia é ignorada.")
        }
        return id
    }

    private func opcoes(_ tarefa: Tarefa) -> JSON {
        // Sem Bash, quem só lê não tem como escrever.
        let ferramentas = tarefa.ferramentas ?? (tarefa.somenteLeitura ? ["Read", "Glob", "Grep"] : ["Bash", "Read", "Edit", "Write", "Glob", "Grep"])
        var opcoes: [String: JSON] = [
            // Ignora regras "allow", hooks e servidores MCP das suas configurações e do repositório.
            "settingSources": [],
            "strictMcpConfig": true,
            "tools": .lista(ferramentas.map(JSON.texto)),
            "model": .texto(tarefa.modelo ?? ajustes.modelo),
            "maxTurns": 80,
        ]
        // Só conversa: pode ter trecho de e-mail, e o Claude Code guardaria uma cópia em ~/.claude/projects.
        if ferramentas.isEmpty || !tarefa.guardarSessao { opcoes["persistSession"] = false }
        if let esforco = tarefa.esforco { opcoes["effort"] = .texto(esforco.rawValue) }
        if ajustes.sandbox {
            let daSessao = tarefa.sandbox
            var arquivos: [String: JSON] = [
                "denyRead": .lista(PastasProtegidas.lista.map(JSON.texto)),
                "allowWrite": .lista((ajustes.pastasGravaveis.map(\.path) + (daSessao?.gravaveis ?? [])).map(JSON.texto)),
            ]
            if let semEscrita = daSessao?.semEscrita, !semEscrita.isEmpty { arquivos["denyWrite"] = .lista(semEscrita.map(JSON.texto)) }
            opcoes["sandbox"] = [
                "enabled": true,
                "failIfUnavailable": true,
                "autoAllowBashIfSandboxed": false,
                "allowUnsandboxedCommands": .logico(daSessao?.podeSair ?? false),
                "network": [
                    "allowedDomains": .lista((daSessao?.dominios ?? ajustes.dominiosLiberados).map(JSON.texto)),
                    "allowLocalBinding": true,
                ],
                "filesystem": .objeto(arquivos),
            ]
        }
        return .objeto(opcoes)
    }

    private func janelas(_ conexao: ConexaoJSONRPC) async throws -> [JanelaDoPlano] {
        let status = try await conexao.pedir("quota/status", [:])
        let plano = status["pools"].comoLista.first { $0["poolId"].comoTexto == "plan" } ?? .nulo
        return plano["meters"].comoLista.compactMap { medidor in
            guard let percentual = medidor["usedPercent"].comoNumero else { return nil }
            return JanelaDoPlano(
                nome: medidor["label"].comoTexto ?? "Limite", percentual: percentual, renova: Self.data(medidor["resetsAt"])
            )
        }
    }

    private func conferirUso(_ conexao: ConexaoJSONRPC) async throws {
        // Leitura experimental no adaptador. Sem ela, resta o teto de tarefas por dia.
        guard let uso = try? await janelas(conexao) else { return }
        let cheias = uso.filter { $0.percentual >= ajustes.usoMaximo }
        if !cheias.isEmpty { throw ErroDoMotor.limiteDoPlano(ate: cheias.compactMap(\.renova).max()) }
    }

    private func enviar(_ texto: String, sessao id: String, pedido: UUID, por conexao: ConexaoJSONRPC) async throws -> JSON {
        sessoes[id]?.turnoAtual = UUID()
        let resposta = try await withTaskCancellationHandler {
            try await conexao.pedir("session/prompt", [
                "sessionId": .texto(id), "prompt": [["type": "text", "text": .texto(texto)]],
            ])
        } onCancel: {
            Task { [tolerancia = ajustes.tolerancia] in
                await conexao.avisar("session/cancel", ["sessionId": .texto(id)])
                // Se o adaptador não obedecer, derruba o processo para não ficar preso.
                try? await Task.sleep(for: tolerancia)
                if await self.esperando(pedido) { await conexao.encerrar() }
            }
        }
        // Req 16.4: confirma envio ao adaptador somente após a entrega ser aceita.
        await aoConfirmarEnvio?(id)
        return resposta
    }

    /// Pelo pedido, não pela sessão: uma conversa continua aberta depois de interrompida.
    private func esperando(_ pedido: UUID) -> Bool { emCurso.contains(pedido) }

    // MARK: Mensagens do adaptador

    private func anotar(_ metodo: String, _ parametros: JSON) {
        guard metodo == "session/update", let id = parametros["sessionId"].comoTexto else { return }
        let novidade = parametros["update"]
        switch novidade["sessionUpdate"].comoTexto {
        case "agent_message_chunk":
            let pedaco = novidade["content"]["text"].comoTexto ?? ""
            sessoes[id]?.texto += pedaco
            if !pedaco.isEmpty { sessoes[id]?.aoReceber?(.texto(pedaco)) }
        case "tool_call":
            // Só o texto depois da última ferramenta é o resumo.
            sessoes[id]?.texto = ""
            let nome = novidade["_meta"]["claudeCode"]["toolName"].comoTexto ?? ""
            sessoes[id]?.aoReceber?(.ferramenta(nome.components(separatedBy: "__").last ?? nome, titulo: novidade["title"].comoTexto))
        case "tool_call_update":
            // O primeiro aviso sai com a entrada ainda chegando. O título completo vem depois.
            guard let titulo = novidade["title"].comoTexto, let nome = novidade["_meta"]["claudeCode"]["toolName"].comoTexto else { return }
            sessoes[id]?.aoReceber?(.ferramenta(nome.components(separatedBy: "__").last ?? nome, titulo: titulo))
        case "usage_update":
            if let uso = Self.uso(de: novidade) { sessoes[id]?.contexto = uso }
        default: break
        }
    }

    static func uso(de novidade: JSON) -> UsoDoContexto? {
        guard let used = novidade["used"].comoNumero, used.isFinite, used >= 0, used < Double(Int.max) else { return nil }
        let size = novidade["size"].comoNumero.flatMap { $0.isFinite && $0 >= 0 && $0 < Double(Int.max) ? Int($0) : nil }
        return UsoDoContexto(usados: Int(used), tamanho: size)
    }

    private func atender(_ metodo: String, _ parametros: JSON) async throws -> JSON {
        if metodo == "mcp/message", let servidor = parametros["serverId"].comoTexto.flatMap({ servidores[$0] }) {
            return await servidor.responder(parametros["method"].comoTexto ?? "", parametros["params"])
        }
        guard metodo == "session/request_permission" else {
            throw ErroRPC(codigo: -32601, mensagem: "Método não suportado: \(metodo)", dados: .nulo)
        }
        var permitido = false
        if let id = parametros["sessionId"].comoTexto, let sessao = sessoes[id] {
            let acao = Self.acao(de: parametros["toolCall"])
            // Despachar não mexe em nada: o que o subagente fizer passa pela política. As do chat só leem ou propõem.
            if case .outra(let ferramenta) = acao, sessao.doApp.contains(ferramenta) {
                permitido = true
            } else {
                // Req 15.12: ferramentas nativas são apenas observadas pela Guarda (nunca interceptadas).
                if let guardaDeLicoes {
                    let toolCall = parametros["toolCall"]
                    let nomeNativa = toolCall["_meta"]["claudeCode"]["toolName"].comoTexto ?? toolCall["name"].comoTexto ?? ""
                    var argsTexto: [String: String] = [:]
                    if case .objeto(let entrada) = toolCall["rawInput"] {
                        for (k, v) in entrada {
                            if let s = v.comoTexto { argsTexto[k] = s }
                        }
                    }
                    _ = await guardaDeLicoes.avaliar(
                        escopoSessao: sessao.escopoDeGuarda,
                        canal: sessao.conversa == nil ? .tarefa : .sessaoDeAssunto,
                        turno: sessao.turnoAtual,
                        repositorio: sessao.repositorio,
                        ferramenta: nomeNativa,
                        argumentos: argsTexto,
                        nativa: true
                    )
                }
                permitido = await sessao.autorizar(acao)
            }
        }
        // Só "uma vez". Quem lembra aprovações é o app, não o Claude Code.
        let tipo = permitido ? "allow_once" : "reject_once"
        guard let opcao = parametros["options"].comoLista.first(where: { $0["kind"].comoTexto == tipo })?["optionId"] else {
            return ["outcome": ["outcome": "cancelled"]]
        }
        return ["outcome": ["outcome": "selected", "optionId": opcao]]
    }

    static func acao(de chamada: JSON) -> Acao {
        let ferramenta = chamada["_meta"]["claudeCode"]["toolName"].comoTexto ?? chamada["name"].comoTexto ?? "desconhecida"
        let entrada = chamada["rawInput"]
        let caminho = entrada["file_path"].comoTexto ?? entrada["path"].comoTexto
        switch ferramenta {
        case "Bash":
            guard let comando = entrada["command"].comoTexto else { return .outra(ferramenta: "Bash sem comando") }
            return entrada["dangerouslyDisableSandbox"].comoLogico == true ? .comandoForaDoSandbox(comando) : .comando(comando)
        // O sandbox pergunta antes de um comando alcançar um domínio fora da lista.
        case "SandboxNetworkAccess": return entrada["host"].comoTexto.map { .rede(host: $0) } ?? .outra(ferramenta: ferramenta)
        case "Edit", "Write": return caminho.map { .edicao(caminho: $0) } ?? .outra(ferramenta: ferramenta)
        case "Read", "Glob", "Grep": return .leitura(caminho: caminho ?? ".")
        default: return .outra(ferramenta: ferramenta)
        }
    }

    /// O adaptador manda milissegundos, que o formato ISO padrão não aceita.
    static func data(_ valor: JSON) -> Date? {
        guard let texto = valor.comoTexto else { return nil }
        return (try? Date(texto, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(texto, strategy: .iso8601))
    }

    private static func traduzir(_ erro: ErroRPC) -> ErroDoMotor {
        switch erro.codigo {
        case -32003: .limiteDoPlano(ate: data(erro.dados["resetsAt"]))
        case -32000: .precisaDeVoce("O Claude pediu login: rode `claude` no Terminal e use /login.")
        default: .falhou(erro.mensagem)
        }
    }
}
