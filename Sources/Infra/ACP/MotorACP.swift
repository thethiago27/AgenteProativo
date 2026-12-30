import Aplicacao
import Dominio
import Foundation
import Synchronization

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
        /// Nome do processo na Trilha (conversas, tarefas, assistente, personalidade).
        public var rotulo: String
        public var anotador: (any Anotador)?

        public init(
            executavel: URL, argumentos: [String], ambiente: [String: String], modelo: String = "sonnet",
            usoMaximo: Double = 60, exigirAssinatura: Bool = true, sandbox: Bool = true,
            dominiosLiberados: [String] = [], pastasGravaveis: [URL] = [], log: URL? = nil, tolerancia: Duration = .seconds(15),
            rotulo: String = "claude", anotador: (any Anotador)? = nil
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
            self.rotulo = rotulo
            self.anotador = anotador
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
        /// Id do servidor MCP embutido desta sessão (para `mcp/message`).
        var servidorId: String?
        /// Último `usage_update` recebido do adaptador nesta sessão.
        var contexto: UsoDoContexto?
        /// Escopo estável da sessão para a Guarda de lições (Req 15.10–15.12).
        var escopoDeGuarda: UUID = UUID()
        var turnoAtual: UUID = UUID()
        var rastro: Rastro
        var coletor: ColetorDoTurno?
        var abertaEm: Date
        var turnos = 0
    }

    private let ajustes: Ajustes
    private let guardaDeLicoes: GuardaDeLicoes?
    private let aoConfirmarEnvio: (@Sendable (_ sessaoId: String) async -> Void)?
    private var conexao: ConexaoJSONRPC?
    private var sessoes: [String: Sessao] = [:]
    /// Um por sessão com ferramentas do app, pelo id que o adaptador usa em `mcp/message`.
    private var servidores: [String: any ServidorEmbutido] = [:]
    private final class MapaServidores: Sendable {
        private let mapa = Mutex<[String: String]>([:])
        func definir(_ servidor: String, sessao: String) { mapa.withLock { $0[servidor] = sessao } }
        func remover(_ servidor: String) { _ = mapa.withLock { $0.removeValue(forKey: servidor) } }
        func buscar(_ servidor: String) -> String? { mapa.withLock { $0[servidor] } }
    }

    /// Mapa servidor → sessão, acessível pela escuta de protocolo sem travar o actor.
    private let servidorParaSessao = MapaServidores()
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
            defer {
                servidores[servidor] = nil
                servidorParaSessao.remover(servidor)
            }
            let doApp: Set<String> = tarefa.equipe == nil ? [] : ServidorDaEquipe.ferramentas
            let (id, rastro) = try await abrirSessao(
                conexao, tarefa,
                servidor: tarefa.equipe == nil ? nil : (servidor, ServidorDaEquipe.nome),
                nomesDoApp: doApp
            )
            if tarefa.equipe != nil { servidorParaSessao.definir(servidor, sessao: id) }
            sessoes[id] = Sessao(
                autorizar: autorizar, doApp: doApp, repositorio: tarefa.repositorio,
                servidorId: tarefa.equipe == nil ? nil : servidor,
                rastro: rastro, abertaEm: Date()
            )
            let pedido = UUID()
            emCurso.insert(pedido)
            defer {
                if let s = sessoes.removeValue(forKey: id) {
                    anotarSessaoFechada(s)
                }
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
            let (id, _) = try await abrirSessao(conexao, Tarefa(instrucoes: "", pasta: pasta))
            let uso = try await janelas(conexao)
            _ = try? await conexao.pedir("session/close", ["sessionId": .texto(id)])
            return Diagnostico(conta: conta, uso: uso)
        } catch let erro as ErroRPC {
            throw Self.traduzir(erro)
        }
    }

    public func encerrar() async {
        for (id, sessao) in sessoes where sessao.conversa != nil {
            anotarSessaoFechada(sessao)
            esquecer(id)
        }
        await conexao?.encerrar()
        conexao = nil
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
                let (id, rastro) = try await abrirSessao(
                    conexao, tarefa, servidor: (servidor, ServidorDoChat.nome),
                    sistema: instrucoes, nomesDoApp: doChat.nomesNaSessao
                )
                servidorParaSessao.definir(servidor, sessao: id)
                let autorizar: @Sendable (Acao) async -> Bool = alcance?.autorizar ?? { @Sendable _ in false }
                sessoes[id] = Sessao(
                    autorizar: autorizar, doApp: doChat.nomesNaSessao,
                    conversa: (conexao, servidor), servidorId: servidor,
                    escopoDeGuarda: escopoDeGuarda, rastro: rastro, abertaEm: Date()
                )
                return id
            } catch {
                servidores[servidor] = nil
                servidorParaSessao.remover(servidor)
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
        let sessao = sessoes[id]
        let conexao = sessao?.conversa?.conexao
        if let sessao { anotarSessaoFechada(sessao) }
        esquecer(id)
        _ = try? await conexao?.pedir("session/close", ["sessionId": .texto(id)])
    }

    public func contexto(_ id: String) async -> UsoDoContexto? {
        sessoes[id]?.contexto
    }

    private func esquecer(_ id: String) {
        if let removida = sessoes.removeValue(forKey: id) {
            if let servidor = removida.conversa?.servidor {
                servidores[servidor] = nil
                servidorParaSessao.remover(servidor)
            }
            if let guardaDeLicoes {
                let escopo = removida.escopoDeGuarda
                Task { await guardaDeLicoes.limparSessao(escopo) }
            }
        }
    }

    private func anotarSessaoFechada(_ sessao: Sessao) {
        ajustes.anotador?.anotar(
            .sessaoFechada,
            "Sessão fechada (\(sessao.turnos) turno(s))",
            campos: ["turnos": "\(sessao.turnos)", "processo": ajustes.rotulo],
            duracao: max(0, Date().timeIntervalSince(sessao.abertaEm)),
            rastro: sessao.rastro
        )
    }

    private func aoCairConexao() {
        let perdidas = Array(sessoes.values)
        for sessao in perdidas {
            ajustes.anotador?.anotar(
                .sessaoPerdida,
                "Sessão perdida (\(ajustes.rotulo))",
                campos: ["turnos": "\(sessao.turnos)", "processo": ajustes.rotulo],
                duracao: max(0, Date().timeIntervalSince(sessao.abertaEm)),
                falhou: true,
                rastro: sessao.rastro
            )
        }
    }

    // MARK: Protocolo

    private func conectar() async throws -> ConexaoJSONRPC {
        if let conexao, await conexao.aberta { return conexao }
        let anotador = ajustes.anotador
        let rotulo = ajustes.rotulo
        let mapaServidores = self.servidorParaSessao
        let escuta: ConexaoJSONRPC.Escuta?
        if let anotador {
            escuta = { sentido, linha, mensagem in
                guard anotador.querProtocolo else { return }
                let metodo = mensagem?["method"].comoTexto
                let reqId: String? = mensagem?["id"].comoTexto ?? mensagem?["id"].comoNumero.map { "\(Int($0))" }
                var sessaoId = mensagem?["params"]["sessionId"].comoTexto
                if sessaoId == nil, metodo == "mcp/message", let srv = mensagem?["params"]["serverId"].comoTexto {
                    sessaoId = mapaServidores.buscar(srv)
                }
                var campos: [String: String] = [
                    "processo": rotulo,
                    "sentido": sentido.rawValue,
                    "json": mensagem != nil ? "sim" : "texto solto",
                ]
                if let metodo { campos["metodo"] = metodo }
                if let reqId { campos["id"] = reqId }
                let desc = "\(rotulo) \(sentido.rawValue) \(metodo ?? (mensagem == nil ? "texto solto" : "resposta"))"
                anotador.anotar(PassoDaTrilha(
                    tipo: .protocolo,
                    rastro: Rastro(origem: .app, sessao: sessaoId, motor: "claude", quem: rotulo),
                    descricao: desc,
                    campos: campos,
                    conteudo: ["linha": String(decoding: linha, as: UTF8.self)]
                ))
            }
        } else {
            escuta = nil
        }
        let nova = try ConexaoJSONRPC(
            executavel: ajustes.executavel, argumentos: ajustes.argumentos,
            ambiente: ajustes.ambiente, log: ajustes.log,
            rotulo: rotulo, anotador: anotador, escuta: escuta,
            aoPedido: { [weak self] metodo, parametros in
                guard let self else { throw ErroRPC.encerrada }
                return try await self.atender(metodo, parametros)
            },
            aoAviso: { [weak self] metodo, parametros in await self?.anotar(metodo, parametros) },
            aoEncerrar: { [weak self] in await self?.aoCairConexao() }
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
            let motivo = "Entre na sua conta: rode `claude` no Terminal e use /login."
            ajustes.anotador?.decidir(.cota, "Cota bloqueou sessão: sem login", resultado: "bloqueado", motivo: motivo, falhou: true)
            throw ErroDoMotor.precisaDeVoce(motivo)
        }
        guard conta["_meta"]["claudeCode"]["kind"].comoTexto == "account" else {
            let motivo = "O Claude Code está usando \(rotulo), não a sua assinatura."
            ajustes.anotador?.decidir(.cota, "Cota bloqueou sessão: não é assinatura", resultado: "bloqueado", motivo: motivo, falhou: true)
            throw ErroDoMotor.precisaDeVoce(motivo)
        }
        return rotulo
    }

    private func abrirSessao(
        _ conexao: ConexaoJSONRPC, _ tarefa: Tarefa, servidor: (id: String, nome: String)? = nil,
        sistema: String? = nil, nomesDoApp: Set<String> = []
    ) async throws -> (id: String, rastro: Rastro) {
        let opcoesMontadas = opcoes(tarefa)
        var extras: [String: JSON] = ["claudeCode": ["options": opcoesMontadas]]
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

        var rastro = ContextoDaTrilha.atual()
        rastro.sessao = id
        rastro.motor = "claude"
        if rastro.quem == nil { rastro.quem = ajustes.rotulo }

        if let anotador = ajustes.anotador {
            let campos = Self.camposDaSessaoAberta(
                opcoes: opcoesMontadas, processo: ajustes.rotulo, nomesDoApp: nomesDoApp
            )
            anotador.anotar(
                .sessaoAberta,
                "Sessão aberta (\(ajustes.rotulo), \(campos["modelo"] ?? ajustes.modelo))",
                campos: campos,
                rastro: rastro,
                conteudo: {
                    if let sistema { return ["sistema": sistema] }
                    return [:]
                }
            )
        }
        return (id, rastro)
    }

    static func camposDaSessaoAberta(opcoes: JSON, processo: String, nomesDoApp: Set<String>) -> [String: String] {
        var campos: [String: String] = ["processo": processo]
        if let modelo = opcoes["model"].comoTexto { campos["modelo"] = modelo }
        if let esforco = opcoes["effort"].comoTexto { campos["esforco"] = esforco }
        let nativas = opcoes["tools"].comoLista.compactMap(\.comoTexto)
        campos["nativas"] = nativas.joined(separator: ", ")
        campos["doApp"] = nomesDoApp.sorted().joined(separator: ", ")
        let sandboxLigado = opcoes["sandbox"]["enabled"].comoLogico == true
        campos["sandbox"] = sandboxLigado ? "sim" : "nao"
        let dominios = opcoes["sandbox"]["network"]["allowedDomains"].comoLista.compactMap(\.comoTexto)
        if !dominios.isEmpty { campos["dominios"] = dominios.joined(separator: ", ") }
        if let persistir = opcoes["persistSession"].comoLogico {
            campos["persistSession"] = persistir ? "sim" : "nao"
        }
        return campos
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
        if !cheias.isEmpty {
            let ate = cheias.compactMap(\.renova).max()
            var campos: [String: String] = ["usoMaximo": "\(ajustes.usoMaximo)"]
            if let ate { campos["ate"] = LinhaDaTrilha.formatarDataUTC(ate) }
            ajustes.anotador?.decidir(
                .cota,
                "Cota do plano atingida",
                resultado: "bloqueado",
                motivo: "uso do plano acima de \(Int(ajustes.usoMaximo))%",
                campos: campos,
                falhou: true
            )
            throw ErroDoMotor.limiteDoPlano(ate: ate)
        }
    }

    private func enviar(_ texto: String, sessao id: String, pedido: UUID, por conexao: ConexaoJSONRPC) async throws -> JSON {
        let turno = ContextoDaTrilha.rastro?.turno ?? UUID()
        sessoes[id]?.turnoAtual = turno
        sessoes[id]?.rastro.turno = turno
        sessoes[id]?.turnos += 1
        let rastroTurno = sessoes[id]?.rastro ?? Rastro(origem: .app, sessao: id, turno: turno, motor: "claude", quem: ajustes.rotulo)
        sessoes[id]?.coletor = ColetorDoTurno(
            rastro: rastroTurno, comeco: Date(), comConteudo: ajustes.anotador?.querConteudo == true
        )
        ajustes.anotador?.anotar(
            .pedido,
            "Pedido ao Claude (\(texto.count) caracteres)",
            campos: ["caracteres": "\(texto.count)"],
            rastro: rastroTurno,
            conteudo: { ["pedido": texto] }
        )

        do {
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
            if var coletor = sessoes[id]?.coletor {
                let stopReason = resposta["stopReason"].comoTexto
                let passos = coletor.terminar(motivo: stopReason, falhou: stopReason != "end_turn" && stopReason != nil, em: Date())
                sessoes[id]?.coletor = nil
                for p in passos { ajustes.anotador?.anotar(p) }
            }
            // Req 16.4: confirma envio ao adaptador somente após a entrega ser aceita.
            await aoConfirmarEnvio?(id)
            return resposta
        } catch let erro as ErroRPC {
            if var coletor = sessoes[id]?.coletor {
                let passos = coletor.terminar(motivo: erro.mensagem, falhou: true, em: Date())
                sessoes[id]?.coletor = nil
                for p in passos { ajustes.anotador?.anotar(p) }
            }
            let traduzido = Self.traduzir(erro)
            ajustes.anotador?.anotar(
                .falhaDoModelo,
                "Falha do adaptador (\(erro.codigo)): \(erro.mensagem)",
                campos: [
                    "codigo": "\(erro.codigo)",
                    "mensagem": erro.mensagem,
                    "erro": "\(traduzido)",
                ],
                falhou: true,
                rastro: rastroTurno
            )
            throw erro
        } catch {
            if var coletor = sessoes[id]?.coletor {
                let passos = coletor.terminar(motivo: "\(error)", falhou: true, em: Date())
                sessoes[id]?.coletor = nil
                for p in passos { ajustes.anotador?.anotar(p) }
            }
            throw error
        }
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
            if let titulo = novidade["title"].comoTexto, let nome = novidade["_meta"]["claudeCode"]["toolName"].comoTexto {
                sessoes[id]?.aoReceber?(.ferramenta(nome.components(separatedBy: "__").last ?? nome, titulo: titulo))
            }
        case "usage_update":
            if let uso = Self.uso(de: novidade) { sessoes[id]?.contexto = uso }
        default: break
        }

        guard let anotador = ajustes.anotador else { return }
        let novidades = Self.novidades(de: novidade)
        guard !novidades.isEmpty else { return }
        let agora = Date()
        if sessoes[id]?.coletor != nil {
            for nov in novidades {
                let passos = sessoes[id]?.coletor?.receber(nov, em: agora) ?? []
                for p in passos { anotador.anotar(p) }
            }
        } else {
            let rastro = sessoes[id]?.rastro ?? Rastro(origem: .app, sessao: id, motor: "claude", quem: ajustes.rotulo)
            for nov in novidades {
                if case .aviso(let tipo) = nov {
                    anotador.anotar(
                        .avisoDoAdaptador,
                        "Aviso do adaptador: \(tipo) (1×)",
                        campos: ["tipo": tipo, "vezes": "1"],
                        rastro: rastro
                    )
                }
            }
        }
    }

    static func novidades(de update: JSON) -> [ColetorDoTurno.Novidade] {
        guard let tipo = update["sessionUpdate"].comoTexto else { return [] }
        switch tipo {
        case "agent_message_chunk":
            guard let texto = update["content"]["text"].comoTexto, !texto.isEmpty else { return [] }
            return [.texto(texto)]
        case "agent_thought_chunk":
            guard let texto = update["content"]["text"].comoTexto, !texto.isEmpty else { return [] }
            return [.pensamento(texto)]
        case "tool_call":
            let id = update["toolCallId"].comoTexto ?? UUID().uuidString
            let bruto = update["_meta"]["claudeCode"]["toolName"].comoTexto ?? update["name"].comoTexto ?? "ferramenta"
            let nativa = !bruto.hasPrefix("mcp__")
            let nome = bruto.components(separatedBy: "__").last ?? bruto
            let kind = update["kind"].comoTexto
            let titulo = update["title"].comoTexto
            let entrada = Self.textoJSON(update["rawInput"])
            var lista: [ColetorDoTurno.Novidade] = [
                .ferramentaComecou(id: id, nome: nome, nativa: nativa, tipo: kind, titulo: titulo, entrada: entrada),
            ]
            if let sit = Self.situacao(de: update["status"].comoTexto),
               sit == .concluida || sit == .falhou || sit == .recusada {
                lista.append(.ferramentaMudou(
                    id: id, titulo: titulo, entrada: entrada, saida: Self.saidaDeFerramenta(de: update),
                    situacao: sit, codigoDeSaida: nil
                ))
            }
            return lista
        case "tool_call_update":
            guard let id = update["toolCallId"].comoTexto, !id.isEmpty else { return [] }
            let titulo = update["title"].comoTexto
            let entrada = Self.textoJSON(update["rawInput"])
            let saida = Self.saidaDeFerramenta(de: update)
            let sit = Self.situacao(de: update["status"].comoTexto)
            return [.ferramentaMudou(id: id, titulo: titulo, entrada: entrada, saida: saida, situacao: sit, codigoDeSaida: nil)]
        case "plan", "plan_update":
            let entradas = update["entries"].comoLista.compactMap { item -> String? in
                guard let texto = item["content"].comoTexto else { return nil }
                if let status = item["status"].comoTexto, !status.isEmpty {
                    return "[\(status)] \(texto)"
                }
                return texto
            }
            return [.plano(entradas)]
        case "usage_update":
            guard let u = Self.uso(de: update) else { return [] }
            return [.uso(usados: u.usados, tamanho: u.tamanho)]
        default:
            return [.aviso(tipo)]
        }
    }

    private static func situacao(de texto: String?) -> ColetorDoTurno.Situacao? {
        switch texto {
        case "pending": .pendente
        case "in_progress": .emAndamento
        case "completed": .concluida
        case "failed": .falhou
        case "cancelled", "rejected": .recusada
        default: nil
        }
    }

    private static func textoJSON(_ valor: JSON) -> String? {
        guard valor != .nulo else { return nil }
        if case .texto(let s) = valor { return s }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let dados = try? enc.encode(valor) else { return nil }
        return String(decoding: dados, as: UTF8.self)
    }

    private static func saidaDeFerramenta(de update: JSON) -> String? {
        let blocos = update["content"].comoLista
        if !blocos.isEmpty {
            let partes = blocos.compactMap { bloco -> String? in
                if let t = bloco["content"]["text"].comoTexto { return t }
                if let t = bloco["text"].comoTexto { return t }
                return Self.textoJSON(bloco)
            }
            if !partes.isEmpty { return partes.joined(separator: "\n") }
        }
        return Self.textoJSON(update["rawOutput"])
    }

    static func uso(de novidade: JSON) -> UsoDoContexto? {
        guard let used = novidade["used"].comoNumero, used.isFinite, used >= 0, used < Double(Int.max) else { return nil }
        let size = novidade["size"].comoNumero.flatMap { $0.isFinite && $0 >= 0 && $0 < Double(Int.max) ? Int($0) : nil }
        return UsoDoContexto(usados: Int(used), tamanho: size)
    }

    private func atender(_ metodo: String, _ parametros: JSON) async throws -> JSON {
        if metodo == "mcp/message", let serverId = parametros["serverId"].comoTexto, let servidor = servidores[serverId] {
            let mcpMetodo = parametros["method"].comoTexto ?? ""
            let mcpParams = parametros["params"]
            if let sessao = sessoes.values.first(where: { $0.servidorId == serverId }) {
                var rastro = sessao.rastro
                if mcpMetodo == "tools/call", let nome = mcpParams["name"].comoTexto {
                    rastro.chamada = sessao.coletor?.chamadaAtivaDoApp(nome: nome)
                }
                return await ContextoDaTrilha.$rastro.withValue(rastro) {
                    await servidor.responder(mcpMetodo, mcpParams)
                }
            }
            return await servidor.responder(mcpMetodo, mcpParams)
        }
        guard metodo == "session/request_permission" else {
            throw ErroRPC(codigo: -32601, mensagem: "Método não suportado: \(metodo)", dados: .nulo)
        }
        let inicio = Date()
        let toolCall = parametros["toolCall"]
        let toolCallId = toolCall["toolCallId"].comoTexto
        let ferramentaBruta = toolCall["_meta"]["claudeCode"]["toolName"].comoTexto ?? toolCall["name"].comoTexto ?? "desconhecida"
        let acao = Self.acao(de: toolCall)
        var permitido = false
        var quemDecidiu = "ninguem"
        var rastroPermissao = Rastro(origem: .app, sessao: parametros["sessionId"].comoTexto, chamada: toolCallId, motor: "claude", quem: ajustes.rotulo)

        if let id = parametros["sessionId"].comoTexto, let sessao = sessoes[id] {
            rastroPermissao = sessao.rastro
            rastroPermissao.chamada = toolCallId
            // Despachar não mexe em nada: o que o subagente fizer passa pela política. As do chat só leem ou propõem.
            if case .outra(let ferramenta) = acao, sessao.doApp.contains(ferramenta) {
                permitido = true
                quemDecidiu = "app"
            } else {
                quemDecidiu = "sessao"
                // Req 15.12: ferramentas nativas são apenas observadas pela Guarda (nunca interceptadas).
                if let guardaDeLicoes {
                    var argsTexto: [String: String] = [:]
                    if case .objeto(let entrada) = toolCall["rawInput"] {
                        for (k, v) in entrada {
                            if let s = v.comoTexto { argsTexto[k] = s }
                        }
                    }
                    _ = await ContextoDaTrilha.$rastro.withValue(rastroPermissao) {
                        await guardaDeLicoes.avaliar(
                            escopoSessao: sessao.escopoDeGuarda,
                            canal: sessao.conversa == nil ? .tarefa : .sessaoDeAssunto,
                            turno: sessao.turnoAtual,
                            repositorio: sessao.repositorio,
                            ferramenta: ferramentaBruta,
                            argumentos: argsTexto,
                            nativa: true
                        )
                    }
                }
                permitido = await ContextoDaTrilha.$rastro.withValue(rastroPermissao) {
                    await sessao.autorizar(acao)
                }
            }
        }
        let duracao = max(0, Date().timeIntervalSince(inicio))
        let opcoes = parametros["options"].comoLista
        let tipo = permitido ? "allow_once" : "reject_once"
        let opcao = opcoes.first(where: { $0["kind"].comoTexto == tipo })?["optionId"]
        let respostaTexto = opcao != nil ? tipo : "cancelled"

        if let anotador = ajustes.anotador {
            let passo = Self.passoDePermissao(
                ferramenta: ferramentaBruta,
                acao: acao,
                quemDecidiu: quemDecidiu,
                resposta: respostaTexto,
                opcoes: opcao == nil ? opcoes.compactMap { $0["kind"].comoTexto } : nil,
                duracao: duracao,
                rastro: rastroPermissao
            )
            anotador.anotar(passo)
        }

        guard let opcao else {
            return ["outcome": ["outcome": "cancelled"]]
        }
        return ["outcome": ["outcome": "selected", "optionId": opcao]]
    }

    static func passoDePermissao(
        ferramenta: String, acao: Acao, quemDecidiu: String, resposta: String, opcoes: [String]?,
        duracao: Double, rastro: Rastro
    ) -> PassoDaTrilha {
        var campos: [String: String] = [
            "ferramenta": ferramenta,
            "acao": acao.descricao,
            "quem": quemDecidiu,
            "resposta": resposta,
        ]
        if let opcoes {
            campos["opcoes"] = opcoes.joined(separator: ", ")
        }
        return PassoDaTrilha(
            tipo: .permissao,
            rastro: rastro,
            descricao: "Permissão (\(ferramenta)): \(resposta) por \(quemDecidiu)",
            campos: campos,
            duracao: duracao,
            falhou: resposta == "cancelled"
        )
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
