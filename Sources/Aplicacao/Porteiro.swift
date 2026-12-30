import Dominio
import Foundation

/// O que o assistente alcança no Mac numa conversa.
public struct AcessoAoMac: Sendable {
    public let porteiro: Porteiro
    /// Do Claude Code. As da internet ficam de fora: quem abre páginas é o app.
    public let nativas: [String]
    public let sandbox: SandboxDaSessao
    /// A pasta pessoal, para mostrar caminhos com `~`.
    public let casa: String
    public let lixeira: any Lixeira

    public init(porteiro: Porteiro, nativas: [String], sandbox: SandboxDaSessao, casa: String, lixeira: any Lixeira) {
        self.porteiro = porteiro
        self.nativas = nativas
        self.sandbox = sandbox
        self.casa = casa
        self.lixeira = lixeira
    }
}

/// O que `autorizar` faria com uma ação, para a Simulação.
public enum Previsao: Hashable, Sendable {
    case livre(motivo: String?)
    case peloMolde(Aprovacao)
    case enderecoLiberado(host: String)
    /// O Revisor decide na hora; se ele não liberar, cartão, e aprovar cria `moldeNovo`.
    case revisor(motivo: String, moldeNovo: Molde?)
    /// Sem Revisor configurado, ou `perguntarUmaVez`: cartão, e aprovar cria `moldeNovo`.
    case cartao(motivo: String, moldeNovo: Molde?)
    /// `perguntar`, ou qualquer mudança com desconfiança: aprovar não libera as próximas.
    case cartaoSempre(motivo: String)
    case recusada(motivo: String)
}

/// Decide cada ação do assistente no Mac. Primeiro a política em código, que nenhum texto consegue mudar. Depois o que
/// você já aprovou, o revisor e, por fim, você.
public actor Porteiro {
    /// De onde veio o pedido.
    public struct Contexto: Sendable {
        /// A conversa em que ele aparece. Nula na iniciativa e nas rotinas, que só preparam: nenhuma mudança passa, e uma página
        /// só abre se o revisor achar segura.
        public var conversa: Chat.ID?
        public var titulo: String
        /// A conversa leu e-mail ou agenda. Sozinho, não tranca nada: vai ao revisor como sinal, e o que ele recebe perde
        /// o texto que poderia ter vindo do e-mail.
        public var leuPessoal: Bool
        /// Os trechos pessoais vistos na conversa, para reconhecer cópias em endereços ou campos.
        public var vestigios: Vestigios
        /// Por que perguntar tudo o que muda algo, sem molde nem revisor. Vai para o cartão. Nula no caso comum.
        public var desconfianca: String?
        /// Só as suas mensagens, as mais novas primeiro. É tudo o que o revisor sabe do que você quer.
        public var intencao: [String]
        /// Chamado antes de perguntar, para a conversa mostrar que espera você.
        public var aoPerguntar: @Sendable () async -> Void

        public init(
            conversa: Chat.ID?, titulo: String = "", leuPessoal: Bool, vestigios: Vestigios = Vestigios(),
            desconfianca: String? = nil, intencao: [String] = [],
            aoPerguntar: @escaping @Sendable () async -> Void = {}
        ) {
            self.conversa = conversa
            self.titulo = titulo
            self.leuPessoal = leuPessoal
            self.vestigios = vestigios
            self.desconfianca = desconfianca
            self.intencao = intencao
            self.aoPerguntar = aoPerguntar
        }
    }

    /// Depois de você aprovar um comando com endereço, o sandbox ainda pergunta pelo domínio. Por este tempo, a sua
    /// aprovação vale para ele também, na mesma conversa.
    static let validadeDoEndereco: TimeInterval = 120
    /// Tempo que o cartão de controle espera antes de devolver o erro ao assistente.
    public static let prazoDoControle: Duration = .seconds(600)

    private let politica: PoliticaDoAssistente
    private let aprovador: (any Aprovador)?
    private let memoria: (any MemoriaDeAprovacoes)?
    private let revisor: (any Revisor)?
    private let agora: @Sendable () -> Date
    private let anotador: (any Anotador)?
    private var enderecos: [Chat.ID: [String: Date]] = [:]
    private var aprovadas: [Aprovacao] = []

    /// As aprovações a cada mudança, para a aba Permissões.
    public nonisolated let mudancas: AsyncStream<[Aprovacao]>
    private let avisar: AsyncStream<[Aprovacao]>.Continuation

    /// Sem `revisor`, toda mudança de molde novo pergunta a você.
    public init(
        politica: PoliticaDoAssistente, aprovador: (any Aprovador)? = nil, memoria: (any MemoriaDeAprovacoes)? = nil,
        revisor: (any Revisor)? = nil, agora: @escaping @Sendable () -> Date = { .now },
        anotador: (any Anotador)? = nil
    ) {
        self.politica = politica
        self.aprovador = aprovador
        self.memoria = memoria
        self.revisor = revisor
        self.agora = agora
        self.anotador = anotador
        // Um arquivo estragado vale como nenhuma aprovação: no pior caso, ele pergunta de novo.
        aprovadas = (try? memoria?.carregar()) ?? []
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        avisar.yield(aprovadas)
    }

    // MARK: Para a aba Permissões

    public var aprovacoes: [Aprovacao] { aprovadas }

    public func esquecer(_ molde: Molde) throws {
        try gravar(aprovadas.filter { $0.molde != molde })
    }

    /// Esquece o molde de um login quando ele é apagado em Ajustes › Logins.
    public func esquecer(login: Login) throws {
        try esquecer(Molde(operacao: "entrar em \(Site.normalizado(login.site)) como \(login.email)", pastas: []))
    }

    public func esquecerTudo() throws { try gravar([]) }

    /// Passa o Chrome à pessoa e espera Devolver (`aprovado`), Desistir (`recusado`) ou o prazo (`semResposta`).
    public func passarControle(site: String, motivo: String, contexto: Contexto, prazo: Duration = prazoDoControle) async -> Resposta {
        let siteNormalizado = Site.normalizado(site)
        guard let conversa = contexto.conversa, let aprovador else {
            anotador?.decidir(
                .chrome,
                "Controle do Chrome recusado: \(siteNormalizado)",
                resultado: "recusado",
                motivo: motivo,
                campos: ["site": siteNormalizado, "resposta": "recusado"]
            )
            return .recusado
        }
        await contexto.aoPerguntar()
        let pedido = Pedido(
            conversa: conversa,
            tarefa: contexto.titulo,
            acao: "Usar o Chrome em \(siteNormalizado)",
            motivo: motivo,
            tipo: .controle(site: siteNormalizado),
            prazo: prazo
        )
        let resposta = await aprovador.pedir(pedido)
        let respostaTexto: String = switch resposta {
        case .aprovado: "aprovado"
        case .recusado: "recusado"
        case .semResposta: "semResposta"
        }
        anotador?.decidir(
            .chrome,
            "Controle do Chrome em \(siteNormalizado): \(respostaTexto)",
            resultado: respostaTexto,
            motivo: motivo,
            campos: ["site": siteNormalizado, "resposta": respostaTexto]
        )
        return resposta
    }

    private func gravar(_ novas: [Aprovacao]) throws {
        try memoria?.salvar(novas)
        aprovadas = novas
        avisar.yield(novas)
    }

    /// `pasta` é a da sessão. Sem resposta, é não.
    public func autorizar(_ acao: Acao, pasta: URL, contexto: Contexto) async -> Bool {
        await autorizar([acao], resumo: acao.descricao, pasta: pasta, contexto: contexto)[0]
    }

    /// Várias de uma vez, com uma pergunta só: mover vinte arquivos para a Lixeira não pode virar vinte cartões.
    /// Devolve, na ordem, o que pode.
    public func autorizar(_ acoes: [Acao], resumo: String, pasta: URL, contexto: Contexto) async -> [Bool] {
        var liberadas = [Bool](repeating: false, count: acoes.count)
        var caminhos = [CaminhoDaDecisao](repeating: CaminhoDaDecisao(), count: acoes.count)
        var grupoPedido: UUID?
        var posicoesNoPedido: Set<Int> = []
        defer {
            if let anotador {
                for (posicao, acao) in acoes.enumerated() {
                    let resultado = liberadas[posicao] ? "liberada" : "recusada"
                    var campos: [String: String] = [
                        "acao": acao.descricao,
                        "caminho": caminhos[posicao].texto,
                    ]
                    if let grupo = grupoPedido, posicoesNoPedido.contains(posicao) {
                        campos["grupo"] = grupo.uuidString
                    }
                    anotador.decidir(
                        .porteiro,
                        "Porteiro: \(acao.descricao) → \(resultado)",
                        resultado: resultado,
                        campos: campos
                    )
                }
            }
        }

        var pendentes: [(posicao: Int, motivo: String, sempre: Bool, molde: Molde?)] = []
        for (posicao, acao) in acoes.enumerated() {
            let desconfianca = contexto.desconfianca ?? Self.desconfianca(de: acao, vestigios: contexto.vestigios)
            switch politica.avaliar(acao, pasta: pasta) {
            case .livre:
                caminhos[posicao].passar(.politica(veredito: "livre", motivo: nil))
                liberadas[posicao] = true
            case .livreSemDesconfianca(let motivo):
                caminhos[posicao].passar(.politica(veredito: "livreSemDesconfianca", motivo: motivo))
                if let desconfianca {
                    caminhos[posicao].passar(.desconfianca(desconfianca))
                    pendentes.append((posicao, "\(motivo). \(desconfianca)", true, nil))
                } else {
                    liberadas[posicao] = true
                }
            case .negar(let motivo):
                caminhos[posicao].passar(.politica(veredito: "negar", motivo: motivo))
            case .revisar(let motivo):
                caminhos[posicao].passar(.politica(veredito: "revisar", motivo: motivo))
                if let desconfianca {
                    caminhos[posicao].passar(.desconfianca(desconfianca))
                    // Sem molde, a sua resposta também não libera nem esquece nada para as outras conversas.
                    pendentes.append((posicao, "\(motivo). \(desconfianca)", true, nil))
                } else {
                    pendentes.append((posicao, motivo, false, Molde.de(acao, politica: politica, pasta: pasta)))
                }
            case .perguntarUmaVez(let motivo):
                caminhos[posicao].passar(.politica(veredito: "perguntarUmaVez", motivo: motivo))
                if let desconfianca {
                    caminhos[posicao].passar(.desconfianca(desconfianca))
                    pendentes.append((posicao, "\(motivo). \(desconfianca)", true, nil))
                } else {
                    pendentes.append((posicao, motivo, true, Molde.de(acao, politica: politica, pasta: pasta)))
                }
            case .perguntar(let motivo):
                caminhos[posicao].passar(.politica(veredito: "perguntar", motivo: motivo))
                pendentes.append((posicao, motivo, true, nil))
            }
        }
        if contexto.conversa == nil {
            pendentes.removeAll { pendente in
                if case .pagina = acoes[pendente.posicao] { return false }
                caminhos[pendente.posicao].passar(.semConversa)
                return true
            }
        } else if aprovador == nil {
            for pendente in pendentes { caminhos[pendente.posicao].passar(.semAprovador) }
            return liberadas
        }
        guard !pendentes.isEmpty else { return liberadas }
        // Já aprovado uma vez: passa sem perguntar, e sem revisor.
        pendentes.removeAll { pendente in
            guard let molde = pendente.molde else { return false }
            if aprovadas.contains(where: { $0.molde == molde }) {
                caminhos[pendente.posicao].passar(.molde(aprovado: true))
                liberadas[pendente.posicao] = true
                usar(molde)
                return true
            }
            caminhos[pendente.posicao].passar(.molde(aprovado: false))
            return false
        }
        pendentes.removeAll { pendente in
            guard let conversa = contexto.conversa, case .rede(let host) = acoes[pendente.posicao] else { return false }
            if let ate = enderecos[conversa]?[host.lowercased()], ate > agora() {
                caminhos[pendente.posicao].passar(.endereco(liberado: true))
                liberadas[pendente.posicao] = true
                return true
            }
            caminhos[pendente.posicao].passar(.endereco(liberado: false))
            return false
        }

        // As mudanças comuns que sobraram vão ao revisor, agrupadas por tipo de revisão. O que ele julga seguro passa
        // sem virar molde: quem libera de vez é você.
        let comuns = pendentes.indices.filter { !pendentes[$0].sempre }
        if !comuns.isEmpty, let revisor {
            var tipos: [Revisao.Tipo] = []
            var porTipo: [Revisao.Tipo: [Int]] = [:]
            for indice in comuns {
                let tipo = Revisao.Tipo.de(acoes[pendentes[indice].posicao])
                if porTipo[tipo] == nil { tipos.append(tipo) }
                porTipo[tipo, default: []].append(indice)
            }
            var seguras: Set<Int> = []
            for tipo in tipos {
                let grupo = porTipo[tipo] ?? []
                let resultado: Revisao.Resultado
                var falhouRevisor: String?
                do {
                    let revisao = Revisao(
                        grupo.map { acoes[pendentes[$0].posicao] }, politica: politica, pasta: pasta, intencao: contexto.intencao,
                        leuPessoal: contexto.leuPessoal
                    )
                    resultado = try await revisor.avaliar(revisao)
                } catch is CancellationError {
                    for pendente in pendentes where !liberadas[pendente.posicao] {
                        caminhos[pendente.posicao].passar(.cancelado)
                    }
                    return liberadas
                } catch {
                    falhouRevisor = "\(error)"
                    resultado = .perguntar("O revisor não conseguiu avaliar: \(error)")
                }
                if let erro = falhouRevisor {
                    for indice in grupo {
                        caminhos[pendentes[indice].posicao].passar(.revisorFalhou(erro))
                        pendentes[indice].motivo = "O revisor não conseguiu avaliar: \(erro)"
                    }
                } else {
                    switch resultado {
                    case .seguro:
                        for indice in grupo {
                            caminhos[pendentes[indice].posicao].passar(.revisor(seguro: true, motivo: nil))
                            liberadas[pendentes[indice].posicao] = true
                            seguras.insert(indice)
                        }
                    case .perguntar(let motivo):
                        for indice in grupo {
                            caminhos[pendentes[indice].posicao].passar(.revisor(seguro: false, motivo: motivo))
                            pendentes[indice].motivo = motivo
                        }
                    }
                }
            }
            if !seguras.isEmpty {
                pendentes = pendentes.enumerated().filter { !seguras.contains($0.offset) }.map(\.element)
            }
        }
        guard !pendentes.isEmpty else { return liberadas }
        guard let conversa = contexto.conversa else {
            for pendente in pendentes { caminhos[pendente.posicao].passar(.semConversa) }
            return liberadas
        }
        guard let aprovador else {
            for pendente in pendentes { caminhos[pendente.posicao].passar(.semAprovador) }
            return liberadas
        }

        if pendentes.count > 1 {
            grupoPedido = UUID()
            posicoesNoPedido = Set(pendentes.map(\.posicao))
        }

        await contexto.aoPerguntar()
        if Task.isCancelled {
            for pendente in pendentes { caminhos[pendente.posicao].passar(.cancelado) }
            return liberadas
        }
        // O que pergunta sempre vai na frente: é o que você mais precisa ler.
        let motivo = (pendentes.first { $0.sempre } ?? pendentes[0]).motivo
        let resposta = await aprovador.pedir(Pedido(conversa: conversa, tarefa: contexto.titulo, acao: resumo, motivo: motivo))
        let respostaTexto: String = switch resposta {
        case .aprovado: "aprovado"
        case .recusado: "recusado"
        case .semResposta: "semResposta"
        }
        for pendente in pendentes {
            caminhos[pendente.posicao].passar(.pedido(resposta: respostaTexto))
        }
        let moldes = pendentes.compactMap(\.molde)
        switch resposta {
        case .aprovado: lembrar(moldes)
        // Recusar algo parecido com o que estava liberado esquece a liberação.
        case .recusado: try? gravar(aprovadas.filter { !moldes.contains($0.molde) })
        case .semResposta: break
        }
        guard resposta == .aprovado else { return liberadas }
        for pendente in pendentes {
            liberadas[pendente.posicao] = true
            if case .comando(let texto) = acoes[pendente.posicao] {
                for host in Self.hosts(em: texto) { enderecos[conversa, default: [:]][host] = agora().addingTimeInterval(Self.validadeDoEndereco) }
            }
        }
        return liberadas
    }

    /// A parte de `autorizar` que roda em código, na mesma ordem: sem chamar o Revisor nem o aprovador, sem gravar e sem
    /// contar usos.
    public func prever(_ acao: Acao, pasta: URL, contexto: Contexto) -> Previsao {
        let desconfianca = contexto.desconfianca ?? Self.desconfianca(de: acao, vestigios: contexto.vestigios)
        let motivo: String
        /// O Revisor não vê, e o que pergunta sempre.
        var semRevisor = false
        var nuncaLibera = false
        var molde: Molde?
        switch politica.avaliar(acao, pasta: pasta) {
        case .livre:
            return .livre(motivo: nil)
        case .livreSemDesconfianca(let razao):
            guard let desconfianca else { return .livre(motivo: razao) }
            (motivo, semRevisor, nuncaLibera) = ("\(razao). \(desconfianca)", true, true)
        case .negar(let razao):
            return .recusada(motivo: razao)
        case .revisar(let razao):
            if let desconfianca {
                (motivo, semRevisor, nuncaLibera) = ("\(razao). \(desconfianca)", true, true)
            } else {
                motivo = razao
                molde = Molde.de(acao, politica: politica, pasta: pasta)
            }
        case .perguntarUmaVez(let razao):
            if let desconfianca {
                (motivo, semRevisor, nuncaLibera) = ("\(razao). \(desconfianca)", true, true)
            } else {
                (motivo, semRevisor) = (razao, true)
                molde = Molde.de(acao, politica: politica, pasta: pasta)
            }
        case .perguntar(let razao):
            (motivo, semRevisor, nuncaLibera) = (razao, true, true)
        }

        if contexto.conversa == nil {
            guard case .pagina = acao else { return .recusada(motivo: "Numa sessão que roda sozinha, nada muda") }
        } else if aprovador == nil {
            return .recusada(motivo: motivo)
        }
        if let molde, let aprovacao = aprovadas.first(where: { $0.molde == molde }) { return .peloMolde(aprovacao) }
        if let conversa = contexto.conversa, case .rede(let host) = acao, let ate = enderecos[conversa]?[host.lowercased()], ate > agora() {
            return .enderecoLiberado(host: host)
        }
        if !semRevisor, revisor != nil { return .revisor(motivo: motivo, moldeNovo: molde) }
        guard contexto.conversa != nil, aprovador != nil else { return .recusada(motivo: motivo) }
        return nuncaLibera ? .cartaoSempre(motivo: motivo) : .cartao(motivo: motivo, moldeNovo: molde)
    }

    /// Por que perguntar uma ação sem molde nem revisor: ela leva para fora um trecho pessoal que a conversa leu. Nulo no
    /// caso comum. Ter lido e-mail, agenda ou um texto suspeito da internet não tranca nada: quem confere é o revisor, com
    /// as suas mensagens.
    public static func desconfianca(de acao: Acao, vestigios: Vestigios) -> String? {
        switch acao {
        case .pagina(let texto, _), .navegar(let texto, _, _):
            if let endereco = try? EnderecoDaWeb(texto), vestigios.aparecem(em: endereco) {
                return "O endereço leva um trecho dos seus e-mails, da agenda ou do perfil"
            }
        case .preencher(_, _, let texto):
            if vestigios.aparecem(emTexto: texto) {
                return "O texto leva um trecho dos seus e-mails, da agenda ou do perfil"
            }
        default: break
        }
        return nil
    }

    /// O mesmo, para várias de uma vez: vale o primeiro motivo.
    static func desconfianca(de acoes: [Acao], vestigios: Vestigios) -> String? {
        acoes.lazy.compactMap { desconfianca(de: $0, vestigios: vestigios) }.first
    }

    /// Você pediu esta rotina na conversa? Nulo quando pediu. Senão, o motivo para perguntar antes de criar.
    public func duvida(sobre rotina: Rotina, contexto: Contexto) async throws -> String? {
        if let desconfianca = contexto.desconfianca {
            anotador?.decidir(.rotinaPedida, "Rotina com desconfiança: \(rotina.titulo)", resultado: "perguntar", motivo: desconfianca)
            return desconfianca
        }
        guard let revisor else {
            let motivo = "Não há revisor para conferir se você pediu"
            anotador?.decidir(.rotinaPedida, "Rotina sem revisor: \(rotina.titulo)", resultado: "perguntar", motivo: motivo)
            return motivo
        }
        do {
            // Depois de ler e-mail ou agenda, o texto da rotina pode ter vindo de lá: o revisor vê só o tipo e o horário.
            let avaliacao = try await revisor.avaliar(Revisao(rotina, intencao: contexto.intencao, comTexto: !contexto.leuPessoal))
            switch avaliacao {
            case .seguro:
                anotador?.decidir(.rotinaPedida, "Rotina pedida pela pessoa: \(rotina.titulo)", resultado: "seguro")
                return nil
            case .perguntar(let motivo):
                anotador?.decidir(.rotinaPedida, "Rotina precisa confirmar: \(rotina.titulo)", resultado: "perguntar", motivo: motivo)
                return motivo
            }
        } catch is CancellationError {
            anotador?.decidir(.rotinaPedida, "Conferência de rotina cancelada: \(rotina.titulo)", resultado: "cancelado")
            throw CancellationError()
        } catch {
            let motivo = "O revisor não conseguiu avaliar: \(error)"
            anotador?.decidir(.rotinaPedida, "Revisor falhou na rotina: \(rotina.titulo)", resultado: "falha", motivo: motivo, falhou: true)
            return motivo
        }
    }

    private func lembrar(_ moldes: [Molde]) {
        let novos = Set(moldes).subtracting(aprovadas.map(\.molde))
        guard !novos.isEmpty else { return }
        try? gravar(aprovadas + novos.sorted { $0.texto < $1.texto }.map { Aprovacao(molde: $0, desde: agora()) })
    }

    private func usar(_ molde: Molde) {
        guard let posicao = aprovadas.firstIndex(where: { $0.molde == molde }) else { return }
        var novas = aprovadas
        novas[posicao].usos += 1
        novas[posicao].ultimoUso = agora()
        try? gravar(novas)
    }

    /// Os domínios dos endereços que aparecem no comando, como você os viu ao aprovar.
    static func hosts(em texto: String) -> [String] {
        texto.matches(of: /https?:\/\/([A-Za-z0-9.-]+)/).map { String($0.1).lowercased() }
    }
}
