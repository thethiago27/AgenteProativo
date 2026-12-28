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
public actor MotorACP: MotorDeSubagentes {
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

        public init(
            executavel: URL, argumentos: [String], ambiente: [String: String], modelo: String = "sonnet",
            usoMaximo: Double = 60, exigirAssinatura: Bool = true, sandbox: Bool = true,
            dominiosLiberados: [String] = [], pastasGravaveis: [URL] = [], log: URL? = nil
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
        }
    }

    private struct Sessao {
        let autorizar: @Sendable (Acao) async -> Bool
        let temEquipe: Bool
        var texto = ""
    }

    private let ajustes: Ajustes
    private var conexao: ConexaoJSONRPC?
    private var sessoes: [String: Sessao] = [:]
    /// Um por sessão que tem equipe, pelo id que o adaptador usa em `mcp/message`.
    private var servidores: [String: ServidorDaEquipe] = [:]

    public init(_ ajustes: Ajustes) { self.ajustes = ajustes }

    // MARK: Tarefa

    public func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
        do {
            let conexao = try await conectar()
            _ = try await conferirConta(conexao)
            // Registrado antes de abrir: o adaptador já pergunta pelas ferramentas durante a abertura.
            let servidor = UUID().uuidString
            servidores[servidor] = tarefa.equipe.map { ServidorDaEquipe(equipe: $0) }
            defer { servidores[servidor] = nil }
            let id = try await abrirSessao(conexao, tarefa, servidor: tarefa.equipe == nil ? nil : servidor)
            sessoes[id] = Sessao(autorizar: autorizar, temEquipe: tarefa.equipe != nil)
            defer { sessoes[id] = nil }

            try await conferirUso(conexao)
            let resposta = try await enviar(tarefa.instrucoes, sessao: id, por: conexao)
            let texto = (sessoes[id]?.texto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try? await conexao.pedir("session/close", ["sessionId": .texto(id)])

            switch resposta["stopReason"].comoTexto {
            case "end_turn": return texto.isEmpty ? "O agente terminou sem resumo." : texto
            case "cancelled": throw CancellationError()
            case let motivo: throw ErroDoMotor.falhou("O Claude parou antes do fim: \(motivo ?? "sem motivo")")
            }
        } catch let erro as ErroRPC {
            throw Self.traduzir(erro)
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

    private func abrirSessao(_ conexao: ConexaoJSONRPC, _ tarefa: Tarefa, servidor: String? = nil) async throws -> String {
        let resposta = try await conexao.pedir("session/new", [
            "cwd": .texto(tarefa.pasta.path),
            "mcpServers": .lista(servidor.map { [["type": "acp", "name": .texto(ServidorDaEquipe.nome), "serverId": .texto($0)]] } ?? []),
            "_meta": ["claudeCode": ["options": opcoes(tarefa)]],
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
        if let esforco = tarefa.esforco { opcoes["effort"] = .texto(esforco.rawValue) }
        if ajustes.sandbox {
            opcoes["sandbox"] = [
                "enabled": true,
                "failIfUnavailable": true,
                "autoAllowBashIfSandboxed": false,
                "allowUnsandboxedCommands": false,
                "network": [
                    "allowedDomains": .lista(ajustes.dominiosLiberados.map(JSON.texto)),
                    "allowLocalBinding": true,
                ],
                "filesystem": [
                    "denyRead": .lista(PastasProtegidas.lista.map(JSON.texto)),
                    "allowWrite": .lista(ajustes.pastasGravaveis.map { .texto($0.path) }),
                ],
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

    private func enviar(_ texto: String, sessao id: String, por conexao: ConexaoJSONRPC) async throws -> JSON {
        try await withTaskCancellationHandler {
            try await conexao.pedir("session/prompt", [
                "sessionId": .texto(id), "prompt": [["type": "text", "text": .texto(texto)]],
            ])
        } onCancel: {
            Task {
                await conexao.avisar("session/cancel", ["sessionId": .texto(id)])
                // Se o adaptador não obedecer, derruba o processo para não ficar preso.
                try? await Task.sleep(for: .seconds(15))
                if await self.emCurso(id) { await conexao.encerrar() }
            }
        }
    }

    private func emCurso(_ id: String) -> Bool { sessoes[id] != nil }

    // MARK: Mensagens do adaptador

    private func anotar(_ metodo: String, _ parametros: JSON) {
        guard metodo == "session/update", let id = parametros["sessionId"].comoTexto else { return }
        let novidade = parametros["update"]
        switch novidade["sessionUpdate"].comoTexto {
        case "agent_message_chunk": sessoes[id]?.texto += novidade["content"]["text"].comoTexto ?? ""
        // Só o texto depois da última ferramenta é o resumo.
        case "tool_call": sessoes[id]?.texto = ""
        default: break
        }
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
            // Despachar não mexe em nada: o que o subagente fizer passa pela política.
            if sessao.temEquipe, case .outra(let ferramenta) = acao, ServidorDaEquipe.ferramentas.contains(ferramenta) {
                permitido = true
            } else {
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
        case "Bash": return entrada["command"].comoTexto.map(Acao.comando) ?? .outra(ferramenta: "Bash sem comando")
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
