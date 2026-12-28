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

/// Decide cada ação do assistente no Mac. Primeiro a política em código, que nenhum texto consegue mudar. Depois o que
/// você já aprovou, o revisor e, por fim, você.
public actor Porteiro {
    /// De onde veio o pedido.
    public struct Contexto: Sendable {
        /// A conversa em que ele aparece. Nula na iniciativa e nas rotinas, que só preparam: nenhuma mudança passa, e uma página
        /// só abre se o revisor achar segura.
        public var conversa: Chat.ID?
        public var titulo: String
        /// A conversa leu e-mail ou agenda: o que ela pede pode ter vindo de um terceiro.
        public var leuPessoal: Bool
        /// Por que perguntar tudo o que muda algo, sem molde nem revisor. Vai para o cartão. Nula no caso comum.
        public var desconfianca: String?
        /// Só as suas mensagens, as mais novas primeiro. É tudo o que o revisor sabe do que você quer.
        public var intencao: [String]
        /// Chamado antes de perguntar, para a conversa mostrar que espera você.
        public var aoPerguntar: @Sendable () async -> Void

        public init(
            conversa: Chat.ID?, titulo: String = "", leuPessoal: Bool, desconfianca: String? = nil, intencao: [String] = [],
            aoPerguntar: @escaping @Sendable () async -> Void = {}
        ) {
            self.conversa = conversa
            self.titulo = titulo
            self.leuPessoal = leuPessoal
            self.desconfianca = desconfianca
            self.intencao = intencao
            self.aoPerguntar = aoPerguntar
        }
    }

    /// Depois de você aprovar um comando com endereço, o sandbox ainda pergunta pelo domínio. Por este tempo, a sua
    /// aprovação vale para ele também, na mesma conversa.
    static let validadeDoEndereco: TimeInterval = 120

    private let politica: PoliticaDoAssistente
    private let aprovador: (any Aprovador)?
    private let memoria: (any MemoriaDeAprovacoes)?
    private let revisor: (any Revisor)?
    private let agora: @Sendable () -> Date
    private var enderecos: [Chat.ID: [String: Date]] = [:]
    private var aprovadas: [Aprovacao] = []

    /// As aprovações a cada mudança, para a aba Permissões.
    public nonisolated let mudancas: AsyncStream<[Aprovacao]>
    private let avisar: AsyncStream<[Aprovacao]>.Continuation

    /// Sem `revisor`, toda mudança de molde novo pergunta a você.
    public init(
        politica: PoliticaDoAssistente, aprovador: (any Aprovador)? = nil, memoria: (any MemoriaDeAprovacoes)? = nil,
        revisor: (any Revisor)? = nil, agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.politica = politica
        self.aprovador = aprovador
        self.memoria = memoria
        self.revisor = revisor
        self.agora = agora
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

    public func esquecerTudo() throws { try gravar([]) }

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
        var pendentes: [(posicao: Int, motivo: String, sempre: Bool, molde: Molde?)] = []
        for (posicao, acao) in acoes.enumerated() {
            switch politica.avaliar(acao, pasta: pasta) {
            case .livre: liberadas[posicao] = true
            case .negar: break
            case .revisar(let motivo):
                if let desconfianca = contexto.desconfianca {
                    // Sem molde, a sua resposta também não libera nem esquece nada para as outras conversas.
                    pendentes.append((posicao, "\(motivo). \(desconfianca)", true, nil))
                } else {
                    pendentes.append((posicao, motivo, false, Molde.de(acao, politica: politica, pasta: pasta)))
                }
            case .perguntar(let motivo): pendentes.append((posicao, motivo, true, nil))
            }
        }
        if contexto.conversa == nil {
            pendentes.removeAll { pendente in
                if case .pagina = acoes[pendente.posicao] { return false }
                return true
            }
        } else if aprovador == nil {
            return liberadas
        }
        guard !pendentes.isEmpty else { return liberadas }
        // Já aprovado uma vez: passa sem perguntar, e sem revisor.
        pendentes.removeAll { pendente in
            guard let molde = pendente.molde, aprovadas.contains(where: { $0.molde == molde }) else { return false }
            liberadas[pendente.posicao] = true
            usar(molde)
            return true
        }
        pendentes.removeAll { pendente in
            guard let conversa = contexto.conversa, case .rede(let host) = acoes[pendente.posicao], let ate = enderecos[conversa]?[host.lowercased()], ate > agora() else { return false }
            liberadas[pendente.posicao] = true
            return true
        }

        // As mudanças comuns que sobraram vão ao revisor, numa revisão só. O que ele julga seguro passa sem virar molde:
        // quem libera de vez é você.
        let comuns = pendentes.indices.filter { !pendentes[$0].sempre }
        if !comuns.isEmpty, let revisor {
            let resultado: Revisao.Resultado
            do {
                let revisao = Revisao(
                    comuns.map { acoes[pendentes[$0].posicao] }, politica: politica, pasta: pasta, intencao: contexto.intencao,
                    leuPessoal: contexto.leuPessoal
                )
                resultado = try await revisor.avaliar(revisao)
            } catch is CancellationError {
                return liberadas
            } catch {
                resultado = .perguntar("O revisor não conseguiu avaliar: \(error)")
            }
            switch resultado {
            case .seguro:
                for indice in comuns { liberadas[pendentes[indice].posicao] = true }
                pendentes.removeAll { !$0.sempre }
            case .perguntar(let motivo):
                for indice in comuns { pendentes[indice].motivo = motivo }
            }
        }
        guard !pendentes.isEmpty, let conversa = contexto.conversa, let aprovador else { return liberadas }

        await contexto.aoPerguntar()
        // O que pergunta sempre vai na frente: é o que você mais precisa ler.
        let motivo = (pendentes.first { $0.sempre } ?? pendentes[0]).motivo
        let resposta = await aprovador.pedir(Pedido(conversa: conversa, tarefa: contexto.titulo, acao: resumo, motivo: motivo))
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

    /// Por que perguntar tudo o que muda algo numa sessão, com o que ela já leu. Nulo no caso comum.
    static func desconfianca(de acoes: [Acao], vestigios: Vestigios, leuSuspeito: Bool) -> String? {
        let leva = acoes.contains { acao in
            guard case .pagina(let texto, _) = acao, let endereco = try? EnderecoDaWeb(texto) else { return false }
            return vestigios.aparecem(em: endereco)
        }
        if leva { return "O endereço leva um trecho dos seus e-mails, da agenda ou do perfil" }
        return leuSuspeito ? "Esta conversa leu um texto que parecia dar ordens ao Claude" : nil
    }

    /// Você pediu esta rotina na conversa? Nulo quando pediu. Senão, o motivo para perguntar antes de criar.
    public func duvida(sobre rotina: Rotina, contexto: Contexto) async throws -> String? {
        if let desconfianca = contexto.desconfianca { return desconfianca }
        // O texto dela pode citar o e-mail, que não vai ao revisor. E a ideia pode ter vindo de quem escreveu.
        if contexto.leuPessoal { return "Esta conversa leu e-mail ou agenda" }
        guard let revisor else { return "Não há revisor para conferir se você pediu" }
        do {
            return switch try await revisor.avaliar(Revisao(rotina, intencao: contexto.intencao)) {
            case .seguro: nil
            case .perguntar(let motivo): motivo
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return "O revisor não conseguiu avaliar: \(error)"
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
