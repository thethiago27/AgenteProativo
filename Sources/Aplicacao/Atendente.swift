import Dominio
import Foundation
import Synchronization

/// Onde as conversas ficam guardadas.
public protocol ArquivoDeChats: Sendable {
    /// `ilegiveis` são os arquivos que não deu para abrir. Ficam onde estão.
    func listar() throws -> (chats: [Chat], ilegiveis: [String])
    func salvar(_ chat: Chat) throws
    func apagar(_ id: Chat.ID) throws
}

/// Cuida das conversas com o Claude: o que ele pode consultar, o que fica guardado e o que vira tarefa.
///
/// Uma resposta por vez. As travas estão aqui, em código: nada que o Claude leia ou escreva consegue passar por elas.
public actor Atendente {
    public enum Atividade: Hashable, Sendable {
        case pensando, escrevendo, procurando, lendoPessoal, vendoAgente, propondo, agendando, pendencias
        /// Consultando a memória do app, para raciocinar sobre ela, e mostrando o que uma ação faria.
        case investigando, simulando
        /// O que ele está fazendo no Mac, pronto para mostrar: "Lendo ~/Downloads".
        case noMac(String)
        /// Na internet, com o site que está abrindo. Nulo quando pesquisa.
        case naWeb(String?)
        /// Há um cartão esperando a sua aprovação.
        case esperandoVoce
    }

    /// O que a janela mostra.
    public struct Retrato: Hashable, Sendable {
        /// A mais recente primeiro.
        public var chats: [Chat] = []
        /// A conversa que está recebendo uma resposta.
        public var respondendo: Chat.ID?
        public var atividade = Atividade.pensando
        public var erro: String?

        public init() {}
    }

    public struct Recusa: Error, Hashable, CustomStringConvertible {
        public let description: String
        init(_ motivo: String) { description = motivo }
    }

    /// O que uma sessão aberta já recebeu.
    private struct Sessao {
        let id: String
        var fontes: [Int: Fonte]
        /// Já completou uma resposta, então conhece a conversa até aqui.
        var situada = false
        /// Quantas respostas completas esta sessão já terminou.
        var respostas = 0
        /// Contexto da sessão logo depois da primeira resposta.
        var inicial: Int?
        /// Para a Estimativa.
        var caracteres = 0
        /// O que você decidiu nos cartões desde a última mensagem. O Claude não vê a janela.
        var recados: [String] = []
        /// O que ele leu de pessoal nesta sessão. Só na memória.
        var vestigios = Vestigios()
        /// As pendências numeradas (`P1`…) mostradas por `ver_pendencias` nesta sessão.
        var pendenciasNumeradas: [String: Pendencia.ID] = [:]
        /// Os códigos do Índice de assuntos que esta Sessão recebeu.
        var indice: [String: Chat.ID] = [:]
    }

    /// O que só existia na memória de uma sessão trocada, guardado até a próxima sessão abrir neste Assunto.
    private struct HerancaDeSessao {
        var recados: [String] = []
        var vestigios = Vestigios()
        var pendenciasNumeradas: [String: Pendencia.ID] = [:]
    }

    private let motor: any MotorDeConversa
    private let consultas: Consultas
    private let arquivo: any ArquivoDeChats
    private let repositorios: [Repositorio]
    private let pasta: URL
    private let criarTarefa: @Sendable (Evento) async throws -> Void
    /// A memória inteira vai em cada sessão nova: uma correção vale a partir da conversa seguinte.
    private let caderno: Caderno?
    /// A personalidade (SOUL.md), lida do disco ao abrir cada sessão nova.
    private let personalidade: Personalidade?
    /// Sem ele, as ferramentas `ver_pendencias` e `mudar_pendencia` ficam de fora.
    private let livro: Livro?
    /// Sem ele, a memória só muda pela janela e pelo consolidador.
    private let aprendiz: (any Aprendiz)?
    /// Sem ele, o chat não alcança arquivos nem Terminal.
    private let mac: AcessoAoMac?
    /// Só vale com o `mac`, que tem o porteiro. Sem ele, o chat não alcança a internet.
    private let navegador: Navegador?
    /// Só vale com o `mac`. Sem ele, o Chrome do assistente fica desligado.
    private let piloto: Piloto?
    /// Também só vale com o `mac`.
    private let agendador: Agendador?
    /// Também só vale com `mac` e `agendador`.
    private let acompanhador: Acompanhador?
    /// Também só vale com o `mac`: quem decide cada mudança na agenda é o porteiro.
    private let agenda: AgendaDoAssistente?
    /// Planos com etapas verificáveis (Req 19).
    private let condutor: Condutor?
    /// Delegação somente leitura para especialistas (Req 25).
    private let delegador: Delegador?
    /// Perfis de especialista configurados (Req 25.1).
    private let especialistas: Especialistas?
    /// As Ferramentas de raciocínio. Nenhuma depende do `mac`: sem cada um, a sua fica de fora.
    private let investigador: Investigador?
    private let hipoteses: CadernoDeHipoteses?
    private let simulador: Simulador?
    /// Sem ele, o Espaço fica fora das conversas.
    private let zelador: Zelador?
    /// Chamado ao descartar uma sugestão de rotina ligada a um Padrão (Req 22.5).
    private let aoDescartarPadrao: (@Sendable (String) async -> Void)?
    private let prazo: Duration
    private let conversa: AjustesDaConversa
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    /// Avisado quando o processo do Claude é solto no descanso (10 min parado ou janela fechada).
    private let aoDescansar: (@Sendable () async -> Void)?
    private let anotador: (any Anotador)?

    private var retrato = Retrato()
    private var sessoes: [Chat.ID: Sessao] = [:]
    private var herancas: [Chat.ID: HerancaDeSessao] = [:]
    /// As Leituras entregues ao Claude em cada conversa, só na memória, até 30.000 caracteres por conversa.
    private var leiturasPorConversa: [Chat.ID: BufferDeLeituras] = [:]
    /// Cresce a cada resposta. Uma ferramenta atrasada de uma resposta já interrompida não mexe na seguinte.
    private var vez = 0
    /// O aprendizado roda depois da resposta, sem segurar a conversa. Um de cada vez.
    private var aprendendo: Task<Void, Never>?

    /// O retrato a cada mudança.
    public nonisolated let mudancas: AsyncStream<Retrato>
    private let avisar: AsyncStream<Retrato>.Continuation

    /// `pasta` é uma pasta vazia: o Claude não a usa, mas o motor pede uma.
    public init(
        motor: any MotorDeConversa, consultas: Consultas, arquivo: any ArquivoDeChats, repositorios: [Repositorio], pasta: URL,
        criarTarefa: @escaping @Sendable (Evento) async throws -> Void,
        caderno: Caderno? = nil, personalidade: Personalidade? = nil, livro: Livro? = nil, aprendiz: (any Aprendiz)? = nil, mac: AcessoAoMac? = nil,
        navegador: Navegador? = nil, piloto: Piloto? = nil, agendador: Agendador? = nil, acompanhador: Acompanhador? = nil, agenda: AgendaDoAssistente? = nil,
        condutor: Condutor? = nil, delegador: Delegador? = nil, especialistas: Especialistas? = nil,
        investigador: Investigador? = nil, hipoteses: CadernoDeHipoteses? = nil, simulador: Simulador? = nil, zelador: Zelador? = nil,
        aoDescartarPadrao: (@Sendable (String) async -> Void)? = nil,
        prazo: Duration = .seconds(300),
        conversa: AjustesDaConversa = .padrao,
        leituras: [Chat.ID: BufferDeLeituras] = [:], agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        aoDescansar: (@Sendable () async -> Void)? = nil,
        anotador: (any Anotador)? = nil
    ) {
        self.mac = mac
        self.navegador = mac == nil ? nil : navegador
        self.piloto = mac == nil ? nil : piloto
        self.agendador = mac == nil ? nil : agendador
        self.acompanhador = (mac == nil || agendador == nil) ? nil : acompanhador
        self.agenda = mac == nil ? nil : agenda
        self.condutor = condutor
        self.delegador = delegador
        self.especialistas = especialistas
        self.investigador = investigador
        self.hipoteses = hipoteses
        self.simulador = simulador
        self.zelador = zelador
        self.aoDescartarPadrao = aoDescartarPadrao
        self.motor = motor
        self.consultas = consultas
        self.arquivo = arquivo
        self.repositorios = repositorios
        self.pasta = pasta
        self.criarTarefa = criarTarefa
        self.caderno = caderno
        self.personalidade = personalidade
        self.livro = livro
        self.aprendiz = aprendiz
        self.prazo = prazo
        self.conversa = conversa
        leiturasPorConversa = leituras
        self.agora = agora
        self.fuso = fuso
        self.aoDescansar = aoDescansar
        self.anotador = anotador
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        do {
            let (chats, ilegiveis) = try arquivo.listar()
            retrato.chats = chats.sorted { $0.atualizado > $1.atualizado }
            if !ilegiveis.isEmpty { retrato.erro = "Não consegui abrir \(ilegiveis.count) conversas guardadas: \(ilegiveis.joined(separator: ", "))" }
        } catch {
            retrato.erro = "Não consegui abrir as conversas guardadas: \(error)"
        }
        avisar.yield(retrato)
    }

    // MARK: Para a janela

    /// Volta quando a resposta termina. Cancelar a tarefa interrompe a resposta e guarda o que já chegou.
    /// Um `id` novo começa uma conversa.
    public func enviar(_ texto: String, em id: Chat.ID) async {
        let texto = Segredos.ocultar(texto).trimmingCharacters(in: .whitespacesAndNewlines)
        guard retrato.respondendo == nil, !texto.isEmpty else { return }
        vez += 1
        retrato.respondendo = id
        retrato.atividade = .pensando
        retrato.erro = nil
        if posicao(id) == nil { retrato.chats.append(Chat(id: id, criado: agora())) }
        let anteriores = retrato.chats[posicao(id)!].mensagens
        let resposta = Mensagem(autor: .claude, texto: "", quando: agora())
        mudar(id) { $0.mensagens += [Mensagem(autor: .voce, texto: texto, quando: resposta.quando), resposta] }
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        guardar(id)

        let turno = UUID()
        let rastroConversa = Rastro(origem: .conversa, conversa: id, turno: turno)
        let tituloChat = posicao(id).map { retrato.chats[$0].titulo } ?? ""
        anotador?.anotar(
            .mensagem,
            "Mensagem da pessoa (\(texto.count) caracteres)",
            campos: [
                "caracteres": "\(texto.count)",
                "titulo": tituloChat,
            ],
            rastro: rastroConversa,
            conteudo: { ["texto": texto] }
        )

        var aviso: String?
        await ContextoDaTrilha.$rastro.withValue(rastroConversa) {
            do {
                try await responder(texto, em: id, depoisDe: anteriores)
            } catch is CancellationError {
                aviso = "Interrompida."
            } catch is PrazoEsgotado {
                aviso = "Parei: a resposta demorou demais."
            } catch ErroDoMotor.limiteDoPlano(let ate) {
                aviso = "O limite do seu plano acabou." + (ate.map { " Ele renova \($0.formatted(date: .abbreviated, time: .shortened))." } ?? "")
            } catch {
                aviso = "\(error)"
            }
        }
        // Uma ferramenta que ainda esteja rodando não muda mais nada aqui.
        vez += 1
        mudarResposta(id) {
            $0.texto = $0.texto.trimmingCharacters(in: .whitespacesAndNewlines)
            $0.aviso = aviso
        }
        if sessoes[id] != nil { citar(id) }
        retrato.respondendo = nil
        guardar(id)
        if aviso == nil { aprenderDepois(em: id, resposta: resposta.id) }
    }

    /// Volta a memória ao que era antes da anotação, a menos que você já tenha mexido no tópico.
    public func desfazer(_ anotacao: Perfil.Anotacao.ID, em id: Chat.ID) async {
        guard let caderno, let feita = posicao(id).flatMap({ retrato.chats[$0].mensagens.compactMap(\.anotacoes).joined().first { $0.id == anotacao } }),
              !feita.desfeita
        else { return }
        do {
            let voltou = try await caderno.desfazer(feita)
            mudar(id) { chat in
                for mensagem in chat.mensagens.indices {
                    guard let lugar = chat.mensagens[mensagem].anotacoes?.firstIndex(where: { $0.id == anotacao }) else { continue }
                    chat.mensagens[mensagem].anotacoes?[lugar].desfeita = true
                }
            }
            if voltou { sessoes[id]?.recados.append("A pessoa desfez a anotação \"\(feita.texto)\" na memória.") }
            anotarAcao("desfazerAnotacao", alvo: anotacao.uuidString, em: id)
            retrato.erro = voltou ? nil : "Você mudou esse tópico depois, então ele ficou como está. Corrija em Ajustes › Memória."
        } catch {
            retrato.erro = "Não consegui desfazer: \(error)"
        }
        guardar(id)
    }

    /// Tira o Não visto das mensagens pedidas e grava o Assunto (Req 1.13).
    public func marcarVistos(_ mensagens: Set<Mensagem.ID>, em id: Chat.ID) {
        guard let posicao = posicao(id), retrato.chats[posicao].marcarVistos(mensagens) else { return }
        guardar(id)
    }

    public func apagar(_ id: Chat.ID) async {
        guard retrato.respondendo != id else { return }
        do {
            try arquivo.apagar(id)
            retrato.chats.removeAll { $0.id == id }
        } catch {
            retrato.erro = "Não consegui apagar a conversa: \(error)"
        }
        leiturasPorConversa[id] = nil
        herancas[id] = nil
        avisar.yield(retrato)
        await navegador?.esquecer(id)
        await piloto?.esquecer(id)
        await agenda?.esquecer(id)
        if let sessao = sessoes.removeValue(forKey: id) { await motor.fechar(sessao.id) }
        // Req 13.9: sem o Assunto no Rastro e sem nada dele.
        anotador?.anotar(
            .acao,
            "Assunto apagado",
            campos: ["acao": "apagarAssunto"],
            rastro: Rastro(origem: .conversa)
        )
    }

    private func anotarAcao(_ acao: String, alvo: String, em id: Chat.ID) {
        anotador?.anotar(
            .acao,
            "Ação: \(acao)",
            campos: ["acao": acao, "alvo": alvo],
            rastro: Rastro(origem: .conversa, conversa: id)
        )
    }

    /// Traz a janela do Chrome do assistente para a frente, na aba desta conversa.
    public func trazerChromeParaFrente(em id: Chat.ID) async {
        await piloto?.trazerParaFrente(id)
    }

    /// Cria a tarefa com o texto que você leu, e talvez mudou, no cartão.
    public func confirmar(_ proposta: Proposta.ID, em id: Chat.ID, titulo: String, instrucoes: String) async {
        guard let atual = achar(proposta, em: id), atual.situacao == .aguardando else { return }
        guard var final = Proposta(id: proposta, repositorio: atual.repositorio, titulo: titulo, instrucoes: instrucoes) else {
            return falhar("Preencha o título, com até \(Proposta.maximoDoTitulo) letras, e as instruções, com até \(Proposta.maximoDasInstrucoes).")
        }
        guard repositorios.contains(final.repositorio) else {
            return falhar("O agente não cuida mais de \(final.repositorio).")
        }
        // Marcada antes de esperar: um segundo clique encontra a proposta já criada.
        final.situacao = .criada
        trocar(proposta, em: id, por: final)
        do {
            try await criarTarefa(final.evento)
            sessoes[id]?.recados.append("A pessoa criou a tarefa \"\(final.titulo)\" em \(final.repositorio).")
            anotarAcao("confirmarTarefa", alvo: proposta.uuidString, em: id)
            retrato.erro = nil
        } catch {
            trocar(proposta, em: id, por: atual)
            retrato.erro = "Não consegui criar a tarefa: \(error)"
        }
        guardar(id)
    }

    public func descartar(_ proposta: Proposta.ID, em id: Chat.ID) {
        guard var atual = achar(proposta, em: id), atual.situacao == .aguardando else { return }
        atual.situacao = .descartada
        trocar(proposta, em: id, por: atual)
        sessoes[id]?.recados.append("A pessoa descartou a tarefa \"\(atual.titulo)\".")
        anotarAcao("descartarTarefa", alvo: proposta.uuidString, em: id)
        guardar(id)
    }

    /// Cria a rotina do cartão.
    public func confirmarRotina(_ rotina: Rotina.ID, em id: Chat.ID) async {
        guard let agendador, let cartao = cartao(rotina, em: id), cartao.situacao == .aguardando else { return }
        // Marcada antes de esperar: um segundo clique encontra a rotina já criada.
        marcar(rotina, em: id, .criada)
        do {
            if cartao.rotina.tipo == .acompanhamento,
               let alvo = cartao.alvo, let criterio = cartao.criterio, let acompanhador {
                // Req 1.10–1.11: confirmação de acompanhamento faz nova verificação antes de existir.
                let previa = try await agendador.criarAcompanhamento(
                    cartao.rotina, alvo: alvo, criterio: criterio,
                    pedeAnalise: cartao.pedeAnalise == true, no: acompanhador
                )
                atualizarCartao(rotina, em: id) { c in
                    c.bloqueios = previa.bloqueios.map { $0.chave.valor }
                    c.pendentes = previa.pendentes
                }
            } else {
                try await agendador.criar(cartao.rotina)
            }
            sessoes[id]?.recados.append("A pessoa criou \(cartao.rotina.tipo.comArtigo) \"\(cartao.rotina.titulo)\".")
            anotarAcao("confirmarRotina", alvo: rotina.uuidString, em: id)
            retrato.erro = nil
        } catch {
            marcar(rotina, em: id, .aguardando)
            retrato.erro = "Não consegui criar \(cartao.rotina.tipo.comArtigo): \(error)"
        }
        guardar(id)
    }

    public func descartarRotina(_ rotina: Rotina.ID, em id: Chat.ID) async {
        guard let cartao = cartao(rotina, em: id), cartao.situacao == .aguardando else { return }
        marcar(rotina, em: id, .descartada)
        if let padraoChave = cartao.padraoChave, !padraoChave.isEmpty {
            await aoDescartarPadrao?(padraoChave)
        }
        sessoes[id]?.recados.append("A pessoa descartou \(cartao.rotina.tipo.comArtigo) \"\(cartao.rotina.titulo)\".")
        anotarAcao("descartarRotina", alvo: rotina.uuidString, em: id)
        guardar(id)
    }

    /// Edita título, texto, horário e data de fim de um Cartão de rotina aguardando confirmação, validando tudo antes de aceitar (Req 22.3, 22.4).
    @discardableResult
    public func editarCartaoDeRotina(
        _ rotinaId: Rotina.ID, em id: Chat.ID,
        titulo: String, objetivo: String, cron: String, fim: Date?
    ) async -> String? {
        guard let agendador, let cartao = cartao(rotinaId, em: id), cartao.situacao == .aguardando else {
            return "Cartão não encontrado ou já encerrado."
        }
        let tituloLimpo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let objetivoLimpo = objetivo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tituloLimpo.isEmpty, tituloLimpo.count <= Rotina.maximoDoTitulo else {
            let motivo = "O título precisa ter entre 1 e \(Rotina.maximoDoTitulo) caracteres."
            falhar(motivo)
            return motivo
        }
        guard !objetivoLimpo.isEmpty, objetivoLimpo.count <= Rotina.maximoDoObjetivo else {
            let motivo = "O texto precisa ter entre 1 e \(Rotina.maximoDoObjetivo) caracteres."
            falhar(motivo)
            return motivo
        }
        let expressao: ExpressaoCron
        do {
            expressao = try ExpressaoCron(cron.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            let motivo = "Horário inválido: \(error)"
            falhar(motivo)
            return motivo
        }
        var editada = cartao.rotina
        do {
            try editada.editar(titulo: tituloLimpo, objetivo: objetivoLimpo, cron: expressao, fim: fim, em: agora())
            try editada.conferir(agendador.limites, em: agora(), fuso: fuso())
        } catch {
            let motivo = "\(error)"
            falhar(motivo)
            return motivo
        }
        atualizarCartao(rotinaId, em: id) { c in
            c.rotina = editada
        }
        anotarAcao("editarCartaoDeRotina", alvo: rotinaId.uuidString, em: id)
        retrato.erro = nil
        guardar(id)
        return nil
    }

    /// Confirma um Cartão de plano e inicia as Etapas prontas (idempotente — Req 19.3, 19.10).
    public func confirmarPlano(_ planoId: UUID, em id: Chat.ID) async {
        guard let condutor, let cartao = cartaoDePlano(planoId, em: id), cartao.situacao == .aguardando else { return }
        marcarPlano(planoId, em: id, .criado)
        do {
            let criado = try await condutor.criar(cartao.plano, repositoriosMarcados: Set(repositorios))
            atualizarCartaoDePlano(planoId, em: id) { $0.plano = criado }
            sessoes[id]?.recados.append("A pessoa confirmou o plano \"\(criado.objetivo)\".")
            anotarAcao("confirmarPlano", alvo: planoId.uuidString, em: id)
            retrato.erro = nil
        } catch {
            marcarPlano(planoId, em: id, .aguardando)
            retrato.erro = "Não consegui iniciar o plano: \(error)"
        }
        guardar(id)
    }

    public func descartarPlano(_ planoId: UUID, em id: Chat.ID) {
        guard let cartao = cartaoDePlano(planoId, em: id), cartao.situacao == .aguardando else { return }
        marcarPlano(planoId, em: id, .descartado)
        sessoes[id]?.recados.append("A pessoa descartou o plano \"\(cartao.plano.objetivo)\".")
        anotarAcao("descartarPlano", alvo: planoId.uuidString, em: id)
        guardar(id)
    }

    /// Confirma um Cartão de delegação: recalcula Permissões efetivas e, se mudaram, pede nova confirmação sem começar (Req 25.5, 25.6).
    public func confirmarDelegacao(_ cartaoId: UUID, em id: Chat.ID) async {
        guard let delegador, let cartao = cartaoDeDelegacao(cartaoId, em: id), cartao.situacao == .aguardando else { return }
        marcarDelegacao(cartaoId, em: id, .iniciada)
        let pedido = PedidoDeDelegacao(
            especialista: cartao.especialista,
            pergunta: cartao.pergunta,
            ferramentas: Set(cartao.ferramentas),
            projetos: cartao.exigeProjeto ? (cartao.projetos + cartao.projetosExcluidos) : []
        )
        let confirmadas = PermissoesEfetivas(
            ferramentas: Set(cartao.ferramentas),
            projetos: Set(cartao.projetos),
            exigeProjeto: cartao.exigeProjeto
        )
        let autorizacaoAtual = await autorizacaoDeDelegacao()
        do {
            let resultado = try await delegador.executar(
                pedido, permissoesConfirmadas: confirmadas, autorizacaoAtual: autorizacaoAtual,
                perguntaPessoal: posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
            )
            atualizarCartaoDeDelegacao(cartaoId, em: id) { c in
                c.situacao = .concluida
                c.motivoDeReconfirmacao = nil
                c.relatorioAssuntoId = resultado.assuntoId
            }
            sessoes[id]?.recados.append("A pessoa confirmou e concluiu a delegação para \(cartao.especialista).")
            anotarAcao("confirmarDelegacao", alvo: cartaoId.uuidString, em: id)
            retrato.erro = nil
        } catch ErroDeDelegacao.escopoMudou(let novaPrevia) {
            atualizarCartaoDeDelegacao(cartaoId, em: id) { c in
                c.situacao = .aguardando
                c.ferramentas = novaPrevia.permissoes.ferramentas.sorted { $0.rawValue < $1.rawValue }
                c.projetos = novaPrevia.permissoes.projetos.sorted { $0.description < $1.description }
                c.projetosExcluidos = novaPrevia.projetosExcluidos
                c.motivoDeReconfirmacao = "As permissões efetivas mudaram desde o cartão anterior. Confirme o novo escopo para continuar."
            }
            retrato.erro = "O escopo da delegação mudou. Revise e confirme novamente."
        } catch {
            marcarDelegacao(cartaoId, em: id, .aguardando)
            retrato.erro = "Não consegui executar a delegação: \(error)"
        }
        guardar(id)
    }

    public func descartarDelegacao(_ cartaoId: UUID, em id: Chat.ID) {
        guard let cartao = cartaoDeDelegacao(cartaoId, em: id), cartao.situacao == .aguardando else { return }
        marcarDelegacao(cartaoId, em: id, .descartada)
        sessoes[id]?.recados.append("A pessoa descartou a delegação para \(cartao.especialista).")
        anotarAcao("descartarDelegacao", alvo: cartaoId.uuidString, em: id)
        guardar(id)
    }

    /// Entrega o Relatório de um Especialista num Assunto próprio "Especialista: <nome>" (Req 25.11).
    @discardableResult
    public func avisarRelatorioDeEspecialista(
        nome: String, texto: String, relatorio: Relatorio, leuPessoal: Bool = false
    ) throws -> (assuntoId: Chat.ID, mensagemId: Mensagem.ID) {
        var chat = Chat(criado: agora())
        chat.nome = "Especialista: \(nome)"
        if leuPessoal { chat.marcarPessoal() }
        var mensagem = Mensagem(autor: .claude, texto: "**Especialista: \(nome)**\n\n\(texto)", quando: agora())
        mensagem.naoVista = true
        mensagem.relatorio = relatorio
        chat.mensagens.append(mensagem)
        try arquivo.salvar(chat)

        retrato.chats.append(chat)
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        avisar.yield(retrato)
        return (chat.id, mensagem.id)
    }

    /// Salva a resolução escolhida pela pessoa para uma Divergência na mensagem do Relatório (Req 25.13).
    public func resolverDivergencia(
        _ afirmacaoId: UUID, escolha: String, naMensagem mensagemId: Mensagem.ID, em id: Chat.ID
    ) {
        let limpa = escolha.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpa.isEmpty else { return }
        mudar(id) { chat in
            guard let idx = chat.mensagens.firstIndex(where: { $0.id == mensagemId }) else { return }
            var mapa = chat.mensagens[idx].resolucoesDeDivergencia ?? [:]
            mapa[afirmacaoId] = limpa
            chat.mensagens[idx].resolucoesDeDivergencia = mapa
        }
        anotarAcao("resolverDivergencia", alvo: afirmacaoId.uuidString, em: id)
        guardar(id)
    }

    /// Aviso de andamento/bloqueio/conclusão de um Plano, reusando o Assunto do Plano quando informado.
    @discardableResult
    public func avisarPlano(titulo: String, mensagem texto: String, assuntoExistente: Chat.ID?) throws -> Chat.ID {
        if let existenteId = assuntoExistente, let idx = posicao(existenteId) {
            var chat = retrato.chats[idx]
            var msg = Mensagem(autor: .claude, texto: "**\(titulo)**\n\n\(texto)", quando: agora())
            msg.naoVista = true
            chat.mensagens.append(msg)
            try arquivo.salvar(chat)
            retrato.chats[idx] = chat
            retrato.chats.sort { $0.atualizado > $1.atualizado }
            avisar.yield(retrato)
            return chat.id
        }
        var chat = Chat(criado: agora())
        chat.nome = titulo
        var msg = Mensagem(autor: .claude, texto: "**\(titulo)**\n\n\(texto)", quando: agora())
        msg.naoVista = true
        chat.mensagens.append(msg)
        try arquivo.salvar(chat)
        retrato.chats.append(chat)
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        avisar.yield(retrato)
        return chat.id
    }

    /// Apaga a rotina que esta conversa criou.
    public func desfazerRotina(_ rotina: Rotina.ID, em id: Chat.ID) async {
        guard let agendador, let cartao = cartao(rotina, em: id), cartao.situacao == .criada else { return }
        do {
            if cartao.rotina.tipo == .acompanhamento, let acompanhador {
                try await agendador.apagarAcompanhamento(rotina, no: acompanhador)
            } else {
                try await agendador.apagar(rotina)
            }
            marcar(rotina, em: id, .desfeita)
            sessoes[id]?.recados.append("A pessoa desfez \(cartao.rotina.tipo.comArtigo) \"\(cartao.rotina.titulo)\".")
            anotarAcao("desfazerRotina", alvo: rotina.uuidString, em: id)
            retrato.erro = nil
        } catch {
            retrato.erro = "Não consegui desfazer: \(error)"
        }
        guardar(id)
    }

    /// Volta a Pendência ao estado de antes da mudança feita na conversa, se ela ainda está igual.
    public func desfazerPendencia(_ mudancaId: MudancaNaPendencia.ID, em id: Chat.ID) async {
        guard let livro,
              let mudanca = posicao(id).flatMap({ retrato.chats[$0].mensagens.compactMap(\.pendencias).joined().first { $0.id == mudancaId } }),
              !mudanca.desfeita
        else { return }
        do {
            let voltou = try await livro.desfazer(mudanca)
            mudar(id) { chat in
                for m in chat.mensagens.indices {
                    guard let lugar = chat.mensagens[m].pendencias?.firstIndex(where: { $0.id == mudancaId }) else { continue }
                    chat.mensagens[m].pendencias?[lugar].desfeita = true
                }
            }
            if voltou { sessoes[id]?.recados.append("A pessoa desfez a mudança na pendência \"\(mudanca.depois.titulo)\".") }
            anotarAcao("desfazerPendencia", alvo: mudancaId.uuidString, em: id)
            retrato.erro = voltou ? nil : "Você mudou essa pendência depois, então ela ficou como está. Corrija em Ajustes › Pendências."
        } catch {
            retrato.erro = "Não consegui desfazer: \(error)"
        }
        guardar(id)
    }

    /// Uma rotina tem o que contar: cada aviso começa um Assunto novo, mesmo que a rotina já tenha outro. Devolve qual é.
    /// Lança quando não dá para gravar, e aí nada aparece.
    @discardableResult
    public func avisar(_ aviso: Aviso, de rotina: Rotina) throws -> Chat.ID {
        var chat = Chat(criado: agora(), rotina: rotina.id)
        chat.nome = "Rotina: \(rotina.titulo)"
        return try publicar(aviso, em: chat)
    }

    /// Entrega idempotente de um Acompanhamento: grava `entrega.id` junto à mensagem e devolve o Assunto existente se já gravado (Req 6.4, 6.5, 6.11).
    @discardableResult
    public func avisar(entrega: Entrega, de rotina: Rotina) throws -> Chat.ID {
        if let existente = retrato.chats.first(where: { chat in
            chat.mensagens.contains { $0.entregaId == entrega.id }
        }) {
            return existente.id
        }
        // Reconfere também no disco para o caso de reabertura/reconciliação.
        if let (emDisco, _) = try? arquivo.listar(),
           let existente = emDisco.first(where: { chat in chat.mensagens.contains { $0.entregaId == entrega.id } }) {
            if posicao(existente.id) == nil {
                retrato.chats.append(existente)
                retrato.chats.sort { $0.atualizado > $1.atualizado }
                avisar.yield(retrato)
            }
            return existente.id
        }
        var chat = Chat(criado: agora(), rotina: rotina.id)
        chat.nome = "Rotina: \(rotina.titulo)"
        if entrega.pessoal { chat.marcarPessoal() }
        var mensagem = Mensagem(autor: .claude, texto: "**\(rotina.titulo)**\n\n\(entrega.textoParaDespacho)", quando: agora())
        mensagem.naoVista = true
        mensagem.entregaId = entrega.id
        chat.mensagens.append(mensagem)
        try arquivo.salvar(chat)

        retrato.chats.append(chat)
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        avisar.yield(retrato)
        return chat.id
    }

    /// A iniciativa preparou algo: cada vez é um Assunto novo, em que você pode responder. Lança como `avisar`.
    @discardableResult
    public func chamar(_ aviso: Aviso) throws -> Chat.ID {
        var chat = Chat(criado: agora())
        chat.nome = aviso.titulo
        return try publicar(aviso, em: chat)
    }

    /// Conversar sobre um Item do Feed: um Assunto novo, que já começa com ele. Lança como `avisar`.
    ///
    /// A sessão só abre na primeira mensagem da pessoa, e recebe este texto marcado como dado.
    @discardableResult
    public func conversarSobreItem(_ item: ItemDoFeed) throws -> Chat.ID {
        var chat = Chat(criado: agora())
        chat.nome = item.titulo
        var mensagem = Mensagem(
            autor: .claude, texto: "**\(item.titulo)**\n\n\(item.resumo)\n\nPor que: \(item.porque)\n\n\(item.link)", quando: agora()
        )
        mensagem.doFeed = true
        chat.mensagens.append(mensagem)
        try arquivo.salvar(chat)
        retrato.chats.append(chat)
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        avisar.yield(retrato)
        return chat.id
    }

    private func publicar(_ aviso: Aviso, em chat: Chat) throws -> Chat.ID {
        var chat = chat
        if aviso.leuPessoal { chat.marcarPessoal() }
        if aviso.leuSuspeito { chat.marcarSuspeito() }
        let (texto, fontes) = chat.renumerar(aviso.mensagem, aviso.fontes)
        var mensagem = Mensagem(autor: .claude, texto: "**\(aviso.titulo)**\n\n\(texto)", quando: agora())
        mensagem.fontes = fontes
        if !aviso.rotinas.isEmpty { mensagem.rotinas = aviso.rotinas }
        mensagem.naoVista = true
        chat.mensagens.append(mensagem)
        try arquivo.salvar(chat)

        retrato.chats.append(chat)
        retrato.chats.sort { $0.atualizado > $1.atualizado }
        avisar.yield(retrato)
        return chat.id
    }

    /// Solta o processo do Claude e dispara o descanso (como a consolidação da memória). A próxima mensagem abre outro e reconta a conversa.
    public func descansar() async {
        guard retrato.respondendo == nil else { return }
        await encerrar()
        await aoDescansar?()
    }

    public func encerrar() async {
        sessoes = [:]
        herancas = [:]
        await motor.encerrar()
    }

    // MARK: Para o Consolidador e o Lapidador

    public func conversas() -> [Chat] { retrato.chats }

    public func leituras(de id: Chat.ID) -> [Leitura] { leiturasPorConversa[id]?.itens ?? [] }

    /// Para o atendente que entra no lugar deste, com ajustes novos: elas só existem na memória.
    public var leiturasGuardadas: [Chat.ID: BufferDeLeituras] { leiturasPorConversa }

    /// Descarta só as Leituras que uma Passada boa consumiu. O que chegou durante ela fica.
    public func descartarLeituras(_ usadas: [Chat.ID: [Leitura]]) {
        for (id, lista) in usadas {
            leiturasPorConversa[id]?.descartar(lista)
            if leiturasPorConversa[id]?.estaVazio == true { leiturasPorConversa[id] = nil }
        }
    }

    /// Chamado quando a pessoa apaga a memória inteira.
    public func descartarTodasAsLeituras() { leiturasPorConversa = [:] }

    private func registrarLeitura(fonte: String, texto: String, em id: Chat.ID) {
        guard !texto.isEmpty else { return }
        leiturasPorConversa[id, default: BufferDeLeituras()].adicionar(Leitura(fonte: fonte, texto: texto, quando: agora()))
    }

    // MARK: Resposta

    private func responder(_ texto: String, em id: Chat.ID, depoisDe anteriores: [Mensagem]) async throws {
        do {
            try await dizer(texto, em: id, depoisDe: anteriores)
        } catch is SessaoPerdida {
            // O processo caiu entre uma mensagem e outra. Nada desta foi enviado ainda.
            anotador?.decidir(.reabertura, "Sessão perdida; abrindo nova sessão", resultado: "reabrir", motivo: "Sessão perdida")
            sessoes[id] = nil
            try await dizer(texto, em: id, depoisDe: anteriores)
        }
    }

    private func dizer(_ texto: String, em id: Chat.ID, depoisDe anteriores: [Mensagem]) async throws {
        if let atual = sessoes[id], atual.respostas > 0 {
            let contextoAtual = await motor.contexto(atual.id)?.usados ?? OrcamentoDaSessao.estimar(caracteres: atual.caracteres)
            if sessoes[id]?.inicial == nil {
                sessoes[id]?.inicial = contextoAtual
            } else if let atual = sessoes[id], let inicial = atual.inicial,
                      conversa.orcamento.trocar(respostas: atual.respostas, atual: contextoAtual, inicial: inicial) {
                anotador?.decidir(
                    .teto,
                    "Trocando sessão pelo teto (\(contextoAtual)/\(conversa.tetoDaSessao))",
                    resultado: "trocar",
                    campos: [
                        "usado": "\(contextoAtual)",
                        "inicial": "\(inicial)",
                        "teto": "\(conversa.tetoDaSessao)",
                        "respostas": "\(atual.respostas)",
                    ]
                )
                var heranca = herancas[id] ?? HerancaDeSessao()
                heranca.recados += atual.recados
                heranca.vestigios.guardar(atual.vestigios)
                for (codigo, pendenciaID) in atual.pendenciasNumeradas { heranca.pendenciasNumeradas[codigo] = pendenciaID }
                herancas[id] = heranca
                sessoes[id] = nil
                Task { [motor] in await motor.fechar(atual.id) }
            }
        }

        var antes = ""
        if sessoes[id] == nil {
            let caps = await capacidadesAtuais()
            let ferramentas = Balcao(chat: id, atendente: self, capacidades: caps)
            let perfil = await caderno?.texto(para: .assistente)
            let alma = await personalidade?.texto()
            let loginsNavegador: [Login]? = if let piloto, piloto.disponivel { await piloto.logins() } else { nil }
            let instrucoes = if let mac {
                Instrucoes.doAssistente(
                    repositorios: repositorios, perfil: perfil, alma: alma, casa: mac.casa, pesquisa: navegador?.pesquisa,
                    rotinas: agendador != nil, navegador: loginsNavegador, agenda: agenda != nil,
                    comPlanejar: caps.contains(.planejar), comDelegar: caps.contains(.delegar),
                    comRaciocinio: caps.contains(.investigar), comHipoteses: caps.contains(.hipoteses),
                    comSimular: caps.contains(.simular), comEspaco: caps.contains(.espaco)
                )
            } else {
                Instrucoes.doChat(
                    repositorios: repositorios, perfil: perfil, alma: alma,
                    comPlanejar: caps.contains(.planejar), comDelegar: caps.contains(.delegar),
                    comRaciocinio: caps.contains(.investigar), comHipoteses: caps.contains(.hipoteses),
                    comSimular: caps.contains(.simular), comEspaco: caps.contains(.espaco)
                )
            }
            let alcance = mac.map { mac in
                Alcance(nativas: mac.nativas, sandbox: mac.sandbox) { [weak self] acao in await self?.autorizarNoMac(acao, em: id) ?? false }
            }
            let nova = try await motor.abrir(instrucoes: instrucoes, pasta: pasta, ferramentas: ferramentas, alcance: alcance)
            let conhecidas = anteriores.flatMap(\.fontes).map { ($0.numero, $0) }
            var vestigiosSessao = await vestigios(em: id, depoisDe: anteriores)
            let heranca = herancas.removeValue(forKey: id)
            if let heranca { vestigiosSessao.guardar(heranca.vestigios) }
            let indice = Instrucoes.indice(retrato.chats, fora: id, fuso: fuso())
            let recadosHerdados = heranca?.recados ?? []
            sessoes[id] = Sessao(
                id: nova,
                fontes: Dictionary(conhecidas, uniquingKeysWith: { $1 }),
                caracteres: instrucoes.count,
                recados: recadosHerdados,
                vestigios: vestigiosSessao,
                pendenciasNumeradas: heranca?.pendenciasNumeradas ?? [:],
                indice: indice.codigos
            )
            let retomadaTexto = Instrucoes.retomar(anteriores, maximo: conversa.limiteDaRetomada)
            antes = retomadaTexto + indice.texto
            anotador?.decidir(
                .contexto,
                "Contexto da sessão (\(caps.count) capacidades)",
                resultado: "aberta",
                campos: [
                    "capacidades": caps.map { "\($0)" }.sorted().joined(separator: ", "),
                    "instrucoes": "\(instrucoes.count)",
                    "retomada": "\(retomadaTexto.count)",
                    "indice": indice.codigos.keys.sorted().joined(separator: ", "),
                    "recados": "\(recadosHerdados.count)",
                ]
            )
        }
        guard let sessao = sessoes[id] else { throw CancellationError() }
        if !sessao.recados.isEmpty { antes += "(\(sessao.recados.joined(separator: " ")))\n\n" }
        // Uma conversa pode durar dias.
        let mensagem = "\(antes)(Hoje é \(Instrucoes.dia(agora())), \(Instrucoes.hora(agora())).)\n\n\(texto)"
        sessoes[id]?.caracteres += mensagem.count

        let (novidades, produtor) = AsyncStream<Novidade>.makeStream()
        let leitura = Task { for await novidade in novidades { self.receber(novidade, em: id) } }
        do {
            // Parar enquanto a sessão abre não pode gastar uma resposta.
            try Task.checkCancellation()
            try await comPrazo(prazo) { [motor] in
                try await motor.dizer(mensagem, em: sessao.id) { produtor.yield($0) }
            }
            sessoes[id]?.recados.removeFirst(sessao.recados.count)
            sessoes[id]?.situada = true
            sessoes[id]?.respostas += 1
            produtor.finish()
            await leitura.value
        } catch {
            produtor.finish()
            await leitura.value
            // Interrompida, a sessão ainda sabe o que foi dito. Em qualquer outro caso não dá para ter certeza:
            // a próxima mensagem abre uma nova, que recebe a conversa como ela aparece na janela.
            if !(error is CancellationError && sessao.situada) {
                citar(id)
                sessoes[id] = nil
                Task { [motor] in await motor.fechar(sessao.id) }
            }
            throw error
        }
    }

    private func capacidadesAtuais() async -> Set<CapacidadeDoChat> {
        var capacidades: Set<CapacidadeDoChat> = [.pessoal, .agente, .tarefas, .assuntos]
        if condutor != nil { capacidades.insert(.planejar) }
        if delegador != nil, let especialistas, (try? await especialistas.listar().isEmpty) == false {
            capacidades.insert(.delegar)
        }
        if livro != nil { capacidades.formUnion([.pendencias, .mudarPendencias]) }
        if investigador != nil { capacidades.insert(.investigar) }
        if hipoteses != nil { capacidades.insert(.hipoteses) }
        if simulador != nil { capacidades.insert(.simular) }
        if zelador != nil { capacidades.insert(.espaco) }
        guard mac != nil else { return capacidades }
        capacidades.insert(.mac)
        if let navegador { capacidades.formUnion(navegador.pesquisa ? [.paginas, .pesquisa] : [.paginas]) }
        if piloto?.disponivel == true { capacidades.insert(.navegador) }
        if agendador != nil { capacidades.insert(.rotinas) }
        if agendador != nil && acompanhador != nil { capacidades.insert(.acompanhar) }
        if agenda != nil { capacidades.insert(.agenda) }
        return capacidades
    }

    private func autorizacaoDeDelegacao() async -> PermissoesEfetivas {
        let caps = await capacidadesAtuais()
        var ferrs: Set<FerramentaDeLeitura> = [.memoria]
        if caps.contains(.pessoal) { ferrs.insert(.pessoal) }
        if caps.contains(.agente) { ferrs.insert(.agente) }
        if caps.contains(.pesquisa) { ferrs.insert(.pesquisa) }
        if caps.contains(.paginas) { ferrs.insert(.paginas) }
        if caps.contains(.pendencias) { ferrs.insert(.pendencias) }
        if caps.contains(.investigar) { ferrs.insert(.investigar) }
        return PermissoesEfetivas(ferramentas: ferrs, projetos: Set(repositorios))
    }

    private func receber(_ novidade: Novidade, em id: Chat.ID) {
        switch novidade {
        case .texto(let pedaco):
            sessoes[id]?.caracteres += pedaco.count
            retrato.atividade = .escrevendo
            mudarResposta(id) { $0.texto += pedaco }
        case .ferramenta(let nome, let titulo):
            retrato.atividade = switch nome {
            case "buscar_memoria", "delegar": .procurando
            case "buscar_pessoal": .lendoPessoal
            case "ver_agente": .vendoAgente
            case "propor_tarefa", "planejar": .propondo
            case "criar_rotina", "acompanhar": .agendando
            case "ver_pendencias", "mudar_pendencia": .pendencias
            case "consultar_decisoes", "registrar_hipotese", "validar_hipotese", "detectar_contradicoes", "mapear_relacoes",
                 "estimar_esforco", "avaliar_resultado", "retomar_trabalho", "identificar_bloqueios": .investigando
            case "simular_acao": .simulando
            case "ver_espaco", "criar_no_espaco", "mudar_no_espaco", "tirar_do_espaco", "mudar_ambiente": .noMac("No Espaço")
            case "ver_agenda": .lendoPessoal
            case "criar_evento", "mudar_evento", "apagar_evento": .noMac("Mexendo na agenda")
            case "mover_para_lixeira": .noMac("Movendo para a Lixeira")
            case "pesquisar": .naWeb(nil)
            // O aviso pode chegar depois de `abrirPagina` ou das ferramentas do navegador, que já mostraram o site ou esperam você.
            case "abrir_pagina", "navegar", "ver_pagina", "agir_na_pagina", "usar_login", "pedir_controle": retrato.atividade
            default: Self.noMac(nome, titulo: titulo, casa: mac?.casa).map(Atividade.noMac) ?? .pensando
            }
            // O que vier depois da ferramenta é outro parágrafo.
            mudarResposta(id) { if !$0.texto.isEmpty, !$0.texto.hasSuffix("\n\n") { $0.texto += "\n\n" } }
        }
        avisar.yield(retrato)
    }

    /// Guarda junto da resposta só as fontes que ela cita, inclusive as que vieram em mensagens anteriores.
    private func citar(_ id: Chat.ID) {
        let fontes = sessoes[id]?.fontes ?? [:]
        mudarResposta(id) { resposta in
            resposta.fontes = Citacoes.em(resposta.texto).sorted().compactMap { fontes[$0] }
        }
    }

    // MARK: No Mac

    /// Uma permissão pedida fora de uma resposta em andamento é de uma resposta que já acabou: é não.
    private func autorizarNoMac(_ acao: Acao, em id: Chat.ID) async -> Bool {
        await autorizarNoMac([acao], resumo: acao.descricao, em: id)[0]
    }

    private func autorizarNoMac(_ acoes: [Acao], resumo: String, em id: Chat.ID) async -> [Bool] {
        await autorizarNoMacComCartao(acoes, resumo: resumo, em: id).liberadas
    }

    private func autorizarNoMacComCartao(_ acoes: [Acao], resumo: String, em id: Chat.ID) async -> (liberadas: [Bool], porCartao: Bool) {
        guard let mac, retrato.respondendo == id, let chat = posicao(id).map({ retrato.chats[$0] }) else {
            return (acoes.map { _ in false }, false)
        }
        let perguntou = Mutex(false)
        var ctx = contexto(chat, acoes)
        let aoPerguntarAnterior = ctx.aoPerguntar
        ctx.aoPerguntar = {
            perguntou.withLock { $0 = true }
            await aoPerguntarAnterior()
        }
        // O revisor vê só o que você escreveu: nem as respostas do Claude nem o que as ferramentas trouxeram.
        let liberadas = await mac.porteiro.autorizar(acoes, resumo: resumo, pasta: pasta, contexto: ctx)
        return (liberadas, perguntou.withLock { $0 })
    }

    private func contexto(_ chat: Chat, _ acoes: [Acao] = []) -> Porteiro.Contexto {
        let id = chat.id
        return Porteiro.Contexto(
            conversa: id, titulo: chat.titulo, leuPessoal: chat.leuPessoal,
            vestigios: sessoes[id]?.vestigios ?? Vestigios(), desconfianca: nil, intencao: suas(em: id)
        ) { [weak self] in
            await self?.esperarVoce(em: id)
        }
    }

    private func juiz(em id: Chat.ID) -> Juiz {
        let minhas = suas(em: id)
        let ultimoPorCartao = Mutex(false)
        return Juiz(
            suas: minhas,
            autorizar: { [weak self] acoes, resumo in
                guard let self else { return acoes.map { _ in false } }
                let (liberadas, porCartao) = await self.autorizarNoMacComCartao(acoes, resumo: resumo, em: id)
                ultimoPorCartao.withLock { $0 = porCartao }
                return liberadas
            },
            aprovadoEmCartao: { ultimoPorCartao.withLock { $0 } }
        )
    }

    /// O que a sessão nova já recebe de pessoal: a memória, menos o trabalho, os e-mails dos Logins e as respostas de antes.
    private func vestigios(em id: Chat.ID, depoisDe anteriores: [Mensagem]) async -> Vestigios {
        var vestigios = Vestigios()
        if let memoria = try? await caderno?.atual() { vestigios.guardar(memoria) }
        if let piloto, piloto.disponivel {
            for login in await piloto.logins() { vestigios.guardar(login.email) }
        }
        if posicao(id).map({ retrato.chats[$0].leuPessoal }) == true {
            for resposta in anteriores where resposta.autor == .claude { vestigios.guardar(resposta.texto) }
        }
        return vestigios
    }

    private func esperarVoce(em id: Chat.ID) { mostrar(.esperandoVoce, em: id) }

    private func mostrar(_ atividade: Atividade, em id: Chat.ID) {
        guard retrato.respondendo == id else { return }
        retrato.atividade = atividade
        avisar.yield(retrato)
    }

    /// As suas mensagens, as mais novas primeiro.
    private func suas(em id: Chat.ID) -> [String] {
        posicao(id).map { retrato.chats[$0].mensagens.filter { $0.autor == .voce }.reversed().map(\.texto) } ?? []
    }

    // MARK: Na internet

    private func pesquisar(_ consulta: String, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let navegador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let texto = try receberDaWeb(try await navegador.pesquisar(consulta, em: id), em: id, vez: vez, ferramenta: "pesquisar")
        registrarLeitura(fonte: "busca na internet (\(consulta))", texto: texto, em: id)
        return texto
    }

    private func receberDaWeb(_ chegada: Navegador.Chegada, em id: Chat.ID, vez: Int, ferramenta: String = "web") throws -> String {
        try conferir(vez, id)
        if chegada.suspeita {
            let eraSuspeito = posicao(id).map { retrato.chats[$0].suspeito } ?? false
            try trancar(id, senao: "Não consegui gravar a conversa, então não entreguei o que veio da internet.") { $0.marcarSuspeito() }
            if !eraSuspeito {
                anotador?.decidir(.marca, "Assunto marcado como suspeito", resultado: "suspeito", campos: ["marca": "suspeito", "ferramenta": ferramenta])
            }
        }
        return chegada.texto
    }

    private func abrirPagina(_ texto: String, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let navegador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let endereco = try EnderecoDaWeb(texto)
        mostrar(.naWeb(endereco.host), em: id)
        let pagina = try await navegador.abrir(endereco, em: id, suas: suas(em: id)) { [weak self] acao in
            await self?.autorizarNoMac(acao, em: id) ?? false
        } aoLiberar: { [weak self] in
            await self?.mostrar(.naWeb(endereco.host), em: id)
        }
        let entregue = try receberDaWeb(pagina, em: id, vez: vez, ferramenta: "abrir_pagina")
        registrarLeitura(fonte: "página \(endereco.host)", texto: entregue, em: id)
        return entregue
    }

    // MARK: Chrome do assistente

    private func navegar(_ texto: String, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let piloto, piloto.disponivel else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let siteInicial = (try? EnderecoDaWeb(texto)).map { Site.normalizado($0.host) }
        mostrar(.naWeb(siteInicial), em: id)
        let resposta = try await piloto.navegar(texto, em: id, juiz: juiz(em: id))
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id) ?? siteInicial), em: id)
        return resposta
    }

    private func verPagina(parte: Int, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let piloto, piloto.disponivel else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let siteAntes = await piloto.siteAtual(em: id)
        mostrar(.naWeb(siteAntes), em: id)
        let chegada = try await piloto.verPagina(parte: parte, em: id)
        let entregue = try receberDaWeb(chegada, em: id, vez: vez)
        let site = await piloto.siteAtual(em: id) ?? siteAntes
        mostrar(.naWeb(site), em: id)
        registrarLeitura(fonte: "navegador (\(site ?? "página"))", texto: entregue, em: id)
        return entregue
    }

    private func agirNaPagina(_ acoes: [AcaoNaPagina], em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let piloto, piloto.disponivel else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id)), em: id)
        let resposta = try await piloto.agir(acoes, em: id, juiz: juiz(em: id))
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id)), em: id)
        return resposta
    }

    private func usarLogin(_ nome: String?, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let piloto, piloto.disponivel else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id)), em: id)
        let resposta = try await piloto.usarLogin(nome, em: id, juiz: juiz(em: id))
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id)), em: id)
        return resposta
    }

    private func pedirControle(_ motivo: String, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let mac, let piloto, piloto.disponivel else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }) else { throw CancellationError() }
        let ctx = contexto(chat)
        let resposta = try await piloto.pedirControle(motivo, em: id) { site, motivoCurto in
            await mac.porteiro.passarControle(site: site, motivo: motivoCurto, contexto: ctx)
        }
        try conferir(vez, id)
        mostrar(.naWeb(await piloto.siteAtual(em: id)), em: id)
        return resposta
    }

    // MARK: Rotinas

    /// Se você pediu, ela já nasce valendo, com Desfazer. Senão (ou se a sessão leu conteúdo suspeito de fora), vira um cartão.
    private func criarRotina(_ pedido: PedidoDeRotina, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let mac, let agendador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }), let resposta = chat.mensagens.last?.id else { throw CancellationError() }
        let suas = suas(em: id).first ?? ""
        // Antes do revisor: um horário errado o Claude corrige sozinho.
        let pedida = try await agendador.montar(pedido, suas: suas, origem: .pedido, leuPessoal: chat.leuPessoal)
        let motivo = try await mac.porteiro.duvida(sobre: pedida, contexto: contexto(chat))
        try conferir(vez, id)
        let deFora = chat.leuPessoal || chat.suspeito
        let quando = await agendador.descrever(pedida)
        if let motivo {
            let ideia = try await agendador.montar(pedido, suas: suas, origem: .sugestao, leuPessoal: chat.leuPessoal)
            try conferir(vez, id)
            mostrar(CartaoDeRotina(
                rotina: ideia, motivo: motivo, situacao: .aguardando,
                deConteudoDeFora: deFora ? true : nil
            ), na: resposta, de: id)
            return """
                Ainda não foi criado. Apareceu um cartão, e só a pessoa pode confirmar. Motivo: \(motivo). O horário seria: \(quando). \
                Diga em uma frase o que você propôs.
                """
        }
        try await agendador.criar(pedida)
        // Se a resposta parou neste instante, a rotina existe: o Desfazer tem que aparecer do mesmo jeito.
        mostrar(CartaoDeRotina(rotina: pedida, motivo: nil, situacao: .criada), na: resposta, de: id)
        return "\(pedida.tipo.criado): \(quando). A pessoa vê \"Criei\", com Desfazer. Confirme em uma frase, com o dia e a hora."
    }

    private func acompanhar(_ pedido: PedidoDeAcompanhamento, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let mac, let agendador, let acompanhador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }), let resposta = chat.mensagens.last?.id else { throw CancellationError() }

        let caps = await capacidadesAtuais()
        let tipo = pedido.tipo.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let alvoBruto = pedido.alvo.trimmingCharacters(in: .whitespacesAndNewlines)

        let alvo: AlvoDeAcompanhamento
        let criterio: Criterio
        let tituloPadrao: String
        var ehPessoal = false
        let fimLimite = pedido.fim

        switch tipo {
        case "pr":
            guard let parsed = AlvoDeAcompanhamento(pr: alvoBruto),
                  case let .pr(repo, numero) = parsed
            else {
                throw Recusa("Informe o PR como `dono/repo#número` ou `https://github.com/dono/repo/pull/número`.")
            }
            // Req 1.3: recusa repositório fora dos marcados sem consultar o GitHub.
            guard repositorios.contains(repo) else {
                throw Recusa("O repositório \(repo) não está entre os Repositórios marcados em Ajustes › Conexões.")
            }
            alvo = parsed
            criterio = .prontoParaRevisao
            tituloPadrao = "PR \(repo)#\(numero)"

        case "release":
            let limpo = alvoBruto
                .replacingOccurrences(of: "https://github.com/", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let repo = Repositorio(limpo) else {
                throw Recusa("Informe o repositório como `dono/repo` para acompanhar releases.")
            }
            alvo = .release(repo)
            criterio = .release
            tituloPadrao = "Release \(repo)"

        case "rss":
            guard (try? EnderecoDaWeb(alvoBruto)) != nil else {
                throw Recusa("Informe um endereço público válido para o feed RSS/Atom.")
            }
            alvo = .rss(url: alvoBruto)
            criterio = .rss
            tituloPadrao = "Feed \(URL(string: alvoBruto)?.host ?? alvoBruto)"

        case "pagina":
            guard (try? EnderecoDaWeb(alvoBruto)) != nil else {
                throw Recusa("Informe um endereço público válido para a página.")
            }
            guard let trecho = pedido.trecho?.trimmingCharacters(in: .whitespacesAndNewlines), !trecho.isEmpty else {
                throw Recusa("Informe o `trecho` (título da seção da página) que deseja acompanhar.")
            }
            alvo = .pagina(url: alvoBruto, titulo: trecho)
            criterio = .pagina(titulo: trecho)
            tituloPadrao = "Trecho \"\(trecho)\""

        case "preco":
            guard (try? EnderecoDaWeb(alvoBruto)) != nil else {
                throw Recusa("Informe um endereço público válido para acompanhar o preço.")
            }
            guard let produto = pedido.produto?.trimmingCharacters(in: .whitespacesAndNewlines), !produto.isEmpty else {
                throw Recusa("Informe o `produto` para acompanhar o preço.")
            }
            guard let moeda = pedido.moeda?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !moeda.isEmpty else {
                throw Recusa("Informe a `moeda` (ex.: BRL, USD, EUR) para acompanhar o preço.")
            }
            guard let limite = pedido.limiteEmCentavos, limite > 0 else {
                throw Recusa("Informe `limite_centavos` maior que zero.")
            }
            let variante = pedido.variante?.trimmingCharacters(in: .whitespacesAndNewlines)
            alvo = .preco(
                url: alvoBruto, produto: produto,
                variante: variante?.isEmpty == true ? nil : variante,
                moeda: moeda, limiteEmCentavos: limite
            )
            criterio = .preco(limiteEmCentavos: limite)
            tituloPadrao = "Preço de \(produto)"

        case "email":
            // Req 17.22: só em Sessões que podem ler e-mail e agenda.
            guard caps.contains(.pessoal) else {
                throw Recusa("Acompanhamentos de e-mail só são aceitos nas sessões com acesso pessoal.")
            }
            guard let conta = pedido.conta?.trimmingCharacters(in: .whitespacesAndNewlines), !conta.isEmpty else {
                throw Recusa("Informe a `conta` de e-mail.")
            }
            guard !alvoBruto.isEmpty else {
                throw Recusa("Informe o identificador da conversa de e-mail em `alvo`.")
            }
            guard let participante = pedido.participante?.trimmingCharacters(in: .whitespacesAndNewlines), !participante.isEmpty else {
                throw Recusa("Informe o `participante` esperado na resposta de e-mail.")
            }
            alvo = .email(conta: conta, conversa: alvoBruto, participante: participante)
            criterio = .email(participante: participante, desde: agora())
            tituloPadrao = "Resposta de \(participante)"
            ehPessoal = true

        case "reuniao":
            // Req 17.22: só em Sessões que podem ler e-mail e agenda.
            guard caps.contains(.pessoal) else {
                throw Recusa("Acompanhamentos de reunião só são aceitos nas sessões com acesso pessoal.")
            }
            guard let cal = pedido.calendario?.trimmingCharacters(in: .whitespacesAndNewlines), !cal.isEmpty else {
                throw Recusa("Informe o `calendario` da reunião.")
            }
            guard !alvoBruto.isEmpty else {
                throw Recusa("Informe o identificador do evento em `alvo`.")
            }
            guard let ocorrencia = pedido.ocorrencia else {
                throw Recusa("Informe a data e hora da `ocorrencia` da reunião em ISO-8601.")
            }
            alvo = .reuniao(calendario: cal, evento: alvoBruto, ocorrencia: ocorrencia)
            criterio = .reuniao
            tituloPadrao = "Reunião \(alvoBruto)"
            ehPessoal = true

        default:
            throw Recusa("Tipo de acompanhamento desconhecido: `\(tipo)`. Use `pr`, `release`, `rss`, `pagina`, `preco`, `email` ou `reuniao`.")
        }

        // Req 1.4–1.7: verificação inicial antes de existir.
        let previa: PreviaDeCriacao
        do {
            previa = try await acompanhador.inspecionar(alvo: alvo, criterio: criterio)
        } catch let erro as ErroDoAcompanhador {
            throw Recusa(erro.description)
        } catch {
            throw Recusa("Não consegui ler \(alvo.descricao): \(error)")
        }
        try conferir(vez, id)

        if let desfecho = previa.desfecho {
            return "Não criei o acompanhamento: \(Acompanhamento.descricaoDesfecho(desfecho))"
        }

        let titulo = (pedido.titulo?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? tituloPadrao
        let cron = (pedido.cron?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "0,30 * * * *"
        let suas = suas(em: id).first ?? ""
        let pedidoRotina = PedidoDeRotina(
            tipo: .acompanhamento, titulo: titulo, objetivo: alvo.descricao,
            cron: cron, umaVez: false, fim: fimLimite,
            // Req 17.19: encerra quando a ocorrência começa.
            acabaEm: previa.leitura.inicioDaReuniao
        )
        let pedida = try await agendador.montar(pedidoRotina, suas: suas, origem: .pedido, leuPessoal: chat.leuPessoal || ehPessoal)
        // Req 17.23: para `email` e `reuniao`, envia ao Revisor apenas tipo e horário (`leuPessoal: true` => `comTexto: false`).
        var ctx = contexto(chat)
        if ehPessoal {
            ctx = Porteiro.Contexto(
                conversa: ctx.conversa, titulo: ctx.titulo, leuPessoal: true,
                vestigios: ctx.vestigios, desconfianca: ctx.desconfianca, intencao: ctx.intencao,
                aoPerguntar: ctx.aoPerguntar
            )
        }
        let motivo = try await mac.porteiro.duvida(sobre: pedida, contexto: ctx)
        try conferir(vez, id)

        let deFora = chat.leuPessoal || chat.suspeito
        let quando = await agendador.descrever(pedida)
        let bloqueiosTexto = previa.bloqueios.map { $0.chave.valor }
        let resumoEstado = [
            bloqueiosTexto.isEmpty ? nil : "Bloqueios atuais: \(bloqueiosTexto.count)",
            previa.pendentes.isEmpty ? nil : "Pendentes: \(previa.pendentes.joined(separator: ", "))",
        ].compactMap(\.self).joined(separator: ". ")

        if let motivo {
            let ideia = try await agendador.montar(pedidoRotina, suas: suas, origem: .sugestao, leuPessoal: chat.leuPessoal || ehPessoal)
            try conferir(vez, id)
            mostrar(CartaoDeRotina(
                rotina: ideia, motivo: motivo, situacao: .aguardando,
                alvo: alvo, criterio: criterio, pedeAnalise: pedido.pedeAnalise,
                bloqueios: bloqueiosTexto, pendentes: previa.pendentes,
                deConteudoDeFora: deFora ? true : nil
            ), na: resposta, de: id)
            return """
                Ainda não foi criado. Apareceu um cartão para a pessoa confirmar. Motivo: \(motivo). Horário: \(quando). \
                \(resumoEstado.isEmpty ? "" : resumoEstado + ". ")Explique em uma frase o que você propôs.
                """
        }

        let criadaPrevia = try await agendador.criarAcompanhamento(
            pedida, alvo: alvo, criterio: criterio, pedeAnalise: pedido.pedeAnalise, no: acompanhador
        )
        mostrar(CartaoDeRotina(
            rotina: pedida, motivo: nil, situacao: .criada,
            alvo: alvo, criterio: criterio, pedeAnalise: pedido.pedeAnalise,
            bloqueios: criadaPrevia.bloqueios.map { $0.chave.valor }, pendentes: criadaPrevia.pendentes
        ), na: resposta, de: id)
        return "Acompanhamento criado: \(alvo.descricao), \(quando). \(resumoEstado.isEmpty ? "" : resumoEstado + ". ")Confirme em uma frase."
    }

    private func planejar(_ pedido: PedidoDePlano, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard condutor != nil else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }), let resposta = chat.mensagens.last?.id else { throw CancellationError() }

        // Mapeia os códigos simbólicos de cada etapa para UUIDs estáveis.
        var idPorCodigo: [String: UUID] = [:]
        var etapasDados: [(id: UUID, pedido: PedidoDeEtapa, repo: Repositorio)] = []
        for item in pedido.etapas {
            let codigo = item.codigo.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !codigo.isEmpty else { throw Recusa("Cada etapa precisa de um código identificador.") }
            guard idPorCodigo[codigo] == nil else { throw Recusa("Código de etapa repetido: \(codigo).") }
            guard let repo = Repositorio(item.repositorio.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw Recusa("Repositório inválido na etapa \(codigo): \(item.repositorio).")
            }
            let etapaId = UUID()
            idPorCodigo[codigo] = etapaId
            etapasDados.append((etapaId, item, repo))
        }

        var etapas: [Etapa] = []
        for (etapaId, item, repo) in etapasDados {
            var deps: [UUID] = []
            for depCodigo in item.dependeDe {
                let limpo = depCodigo.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let depId = idPorCodigo[limpo] else {
                    throw Recusa("A etapa \(item.codigo) depende de uma etapa desconhecida: \(limpo).")
                }
                deps.append(depId)
            }
            etapas.append(Etapa(
                id: etapaId,
                repositorio: repo,
                resultadoEsperado: item.resultadoEsperado.trimmingCharacters(in: .whitespacesAndNewlines),
                criterios: item.criterios,
                dependeDe: deps,
                orcamentoDeTentativas: item.orcamentoDeTentativas
            ))
        }

        let plano = Plano(
            id: UUID(), versao: 1,
            objetivo: pedido.objetivo.trimmingCharacters(in: .whitespacesAndNewlines),
            etapas: etapas, criadoEm: agora()
        )
        do {
            try Condutor.validar(plano, repositoriosMarcados: Set(repositorios))
        } catch {
            throw Recusa("\(error)")
        }

        // Req 19.2: mostra o Cartão de plano sem começar nada.
        mostrarPlano(CartaoDePlano(plano: plano, situacao: .aguardando), na: resposta, de: id)
        return "Mostrei o cartão do plano \"\(plano.objetivo)\" com \(plano.etapas.count) etapa(s). Nada começou: só a pessoa pode confirmar."
    }

    private func delegar(_ pedido: PedidoDeDelegacao, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let delegador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }), let resposta = chat.mensagens.last?.id else { throw CancellationError() }

        let autorizacao = await autorizacaoDeDelegacao()
        let previa: PreviaDeDelegacao
        do {
            previa = try await delegador.preparar(pedido, autorizacaoDaPessoa: autorizacao)
        } catch let erro as ErroDeDelegacao {
            throw Recusa(erro.description)
        }
        try conferir(vez, id)

        // Req 25.3: mostra Cartão de delegação com permissões efetivas, excluídos e custo de 2 sessões, sem começar nada.
        let cartao = CartaoDeDelegacao(
            especialista: previa.perfil.nome,
            pergunta: pedido.pergunta.trimmingCharacters(in: .whitespacesAndNewlines),
            ferramentas: previa.permissoes.ferramentas.sorted { $0.rawValue < $1.rawValue },
            projetos: previa.permissoes.projetos.sorted { $0.description < $1.description },
            projetosExcluidos: previa.projetosExcluidos,
            custoEmSessoes: previa.custoEmSessoes,
            exigeProjeto: !pedido.projetos.isEmpty
        )
        mostrarDelegacao(cartao, na: resposta, de: id)
        let excluidosMsg = previa.projetosExcluidos.isEmpty ? "" : " Projetos fora do escopo: \(previa.projetosExcluidos.map(\.description).joined(separator: ", "))."
        return "Mostrei o cartão de delegação para \"\(previa.perfil.nome)\" (custo: \(previa.custoEmSessoes) sessões do Claude).\(excluidosMsg) Nada começou: só a pessoa pode confirmar."
    }

    private func mostrarPlano(_ cartao: CartaoDePlano, na resposta: Mensagem.ID, de id: Chat.ID) {
        mudar(id) { chat in
            guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
            chat.mensagens[lugar].planos = (chat.mensagens[lugar].planos ?? []) + [cartao]
        }
        guardar(id)
    }

    private func cartaoDePlano(_ planoId: UUID, em id: Chat.ID) -> CartaoDePlano? {
        posicao(id).flatMap { retrato.chats[$0].mensagens.compactMap(\.planos).joined().first { $0.id == planoId } }
    }

    private func marcarPlano(_ planoId: UUID, em id: Chat.ID, _ situacao: CartaoDePlano.Situacao) {
        atualizarCartaoDePlano(planoId, em: id) { $0.situacao = situacao }
    }

    private func atualizarCartaoDePlano(_ planoId: UUID, em id: Chat.ID, _ mudanca: (inout CartaoDePlano) -> Void) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                guard let lugar = chat.mensagens[mensagem].planos?.firstIndex(where: { $0.id == planoId }) else { continue }
                mudanca(&chat.mensagens[mensagem].planos![lugar])
            }
        }
        avisar.yield(retrato)
    }

    private func mostrarDelegacao(_ cartao: CartaoDeDelegacao, na resposta: Mensagem.ID, de id: Chat.ID) {
        mudar(id) { chat in
            guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
            chat.mensagens[lugar].delegacoes = (chat.mensagens[lugar].delegacoes ?? []) + [cartao]
        }
        guardar(id)
    }

    private func cartaoDeDelegacao(_ cartaoId: UUID, em id: Chat.ID) -> CartaoDeDelegacao? {
        posicao(id).flatMap { retrato.chats[$0].mensagens.compactMap(\.delegacoes).joined().first { $0.id == cartaoId } }
    }

    private func marcarDelegacao(_ cartaoId: UUID, em id: Chat.ID, _ situacao: CartaoDeDelegacao.Situacao) {
        atualizarCartaoDeDelegacao(cartaoId, em: id) { $0.situacao = situacao }
    }

    private func atualizarCartaoDeDelegacao(_ cartaoId: UUID, em id: Chat.ID, _ mudanca: (inout CartaoDeDelegacao) -> Void) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                guard let lugar = chat.mensagens[mensagem].delegacoes?.firstIndex(where: { $0.id == cartaoId }) else { continue }
                mudanca(&chat.mensagens[mensagem].delegacoes![lugar])
            }
        }
        avisar.yield(retrato)
    }

    private func atualizarCartao(_ rotina: Rotina.ID, em id: Chat.ID, _ mudanca: (inout CartaoDeRotina) -> Void) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                guard let lugar = chat.mensagens[mensagem].rotinas?.firstIndex(where: { $0.id == rotina }) else { continue }
                mudanca(&chat.mensagens[mensagem].rotinas![lugar])
            }
        }
        avisar.yield(retrato)
    }

    private func mostrar(_ cartao: CartaoDeRotina, na resposta: Mensagem.ID, de id: Chat.ID) {
        mudar(id) { chat in
            guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
            chat.mensagens[lugar].rotinas = (chat.mensagens[lugar].rotinas ?? []) + [cartao]
        }
        guardar(id)
    }

    private func cartao(_ rotina: Rotina.ID, em id: Chat.ID) -> CartaoDeRotina? {
        posicao(id).flatMap { retrato.chats[$0].mensagens.compactMap(\.rotinas).joined().first { $0.id == rotina } }
    }

    private func marcar(_ rotina: Rotina.ID, em id: Chat.ID, _ situacao: CartaoDeRotina.Situacao) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                guard let lugar = chat.mensagens[mensagem].rotinas?.firstIndex(where: { $0.id == rotina }) else { continue }
                chat.mensagens[mensagem].rotinas?[lugar].situacao = situacao
            }
        }
        avisar.yield(retrato)
    }

    // MARK: Para a nota e o cartão de hipótese

    public func desfazerHipotese(_ nota: NotaDeHipotese.ID, em id: Chat.ID) async {
        guard let hipoteses,
              let anotada = posicao(id).flatMap({ retrato.chats[$0].mensagens.compactMap(\.hipoteses).joined().first { $0.id == nota } }),
              !anotada.desfeita
        else { return }
        do {
            let voltou = try await hipoteses.desfazer(anotada.hipotese)
            mudar(id) { chat in
                for mensagem in chat.mensagens.indices {
                    guard let lugar = chat.mensagens[mensagem].hipoteses?.firstIndex(where: { $0.id == nota }) else { continue }
                    chat.mensagens[mensagem].hipoteses?[lugar].desfeita = voltou
                    chat.mensagens[mensagem].hipoteses?[lugar].naoDeuParaDesfazer = voltou ? nil : true
                }
            }
            if voltou { sessoes[id]?.recados.append("A pessoa desfez a hipótese \(anotada.hipotese.codigo).") }
            anotarAcao("desfazerHipotese", alvo: nota.uuidString, em: id)
            retrato.erro = nil
        } catch {
            retrato.erro = "Não consegui desfazer: \(error)"
        }
        guardar(id)
    }

    public func confirmarHipotese(_ cartao: CartaoDeHipotese.ID, em id: Chat.ID) async {
        await concluirHipotese(cartao, como: .confirmada, em: id)
    }

    public func refutarHipotese(_ cartao: CartaoDeHipotese.ID, em id: Chat.ID) async {
        await concluirHipotese(cartao, como: .refutada, em: id)
    }

    /// Fecha o cartão sem mudar a Hipótese.
    public func manterHipoteseAberta(_ cartao: CartaoDeHipotese.ID, em id: Chat.ID) async {
        guard let hipoteses, let aberto = cartaoDeHipotese(cartao, em: id), aberto.situacao == .aguardando else { return }
        do {
            let atual = try await hipoteses.ler().itens.first { $0.id == aberto.hipotese }?.situacao
            if atual == .aberta {
                marcarCartaoDeHipotese(cartao, em: id, .mantida)
            } else {
                marcarCartaoDeHipotese(cartao, em: id, .jaConcluida, encontrada: atual)
            }
            anotarAcao("manterHipoteseAberta", alvo: cartao.uuidString, em: id)
            retrato.erro = nil
        } catch {
            retrato.erro = "Não consegui ler as hipóteses: \(error)"
        }
        guardar(id)
    }

    private func concluirHipotese(_ cartao: CartaoDeHipotese.ID, como: Hipotese.Situacao, em id: Chat.ID) async {
        guard let hipoteses, let aberto = cartaoDeHipotese(cartao, em: id), aberto.situacao == .aguardando else { return }
        do {
            _ = try await hipoteses.concluir(aberto.hipotese, como: como, evidencias: aberto.evidencias)
            marcarCartaoDeHipotese(cartao, em: id, como == .confirmada ? .confirmada : .refutada)
            sessoes[id]?.recados.append("A pessoa \(como == .confirmada ? "confirmou" : "refutou") a hipótese H\(aberto.numero).")
            anotarAcao(como == .confirmada ? "confirmarHipotese" : "refutarHipotese", alvo: cartao.uuidString, em: id)
            retrato.erro = nil
        } catch is RecusaDaHipotese {
            // Ela já não está aberta: o cartão mostra como está, sem mudar nada.
            let atual = (try? await hipoteses.ler())?.itens.first { $0.id == aberto.hipotese }?.situacao
            marcarCartaoDeHipotese(cartao, em: id, .jaConcluida, encontrada: atual)
        } catch {
            retrato.erro = "Não consegui mudar a hipótese: \(error)"
        }
        guardar(id)
    }

    private func cartaoDeHipotese(_ cartao: CartaoDeHipotese.ID, em id: Chat.ID) -> CartaoDeHipotese? {
        posicao(id).flatMap { retrato.chats[$0].mensagens.compactMap(\.cartoesDeHipotese).joined().first { $0.id == cartao } }
    }

    private func marcarCartaoDeHipotese(
        _ cartao: CartaoDeHipotese.ID, em id: Chat.ID, _ situacao: CartaoDeHipotese.Situacao, encontrada: Hipotese.Situacao? = nil
    ) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                guard let lugar = chat.mensagens[mensagem].cartoesDeHipotese?.firstIndex(where: { $0.id == cartao }) else { continue }
                chat.mensagens[mensagem].cartoesDeHipotese?[lugar].situacao = situacao
                chat.mensagens[mensagem].cartoesDeHipotese?[lugar].situacaoEncontrada = encontrada
            }
        }
    }

    private func moverParaLixeira(_ caminhos: [String], em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let mac else { throw FerramentaIndisponivel() }
        let completos = caminhos.map { $0 == "~" || $0.hasPrefix("~/") ? mac.casa + $0.dropFirst() : $0 }
        let resumo = completos.count == 1 ? "Mover \(completos[0]) para a Lixeira"
            : "Mover \(completos.count) itens para a Lixeira: " + completos.prefix(5).joined(separator: ", ") + (completos.count > 5 ? "…" : "")
        let liberados = await autorizarNoMac(completos.map { .lixeira(caminho: $0) }, resumo: resumo, em: id)
        try conferir(vez, id)
        var (movidos, recusados, falhas) = ([String](), [String](), [String]())
        for (caminho, liberado) in zip(completos, liberados) {
            guard liberado else { recusados.append(caminho); continue }
            do {
                try mac.lixeira.mover(URL(fileURLWithPath: caminho))
                movidos.append(caminho)
            } catch {
                falhas.append("\(caminho): \(error.localizedDescription)")
            }
        }
        return [
            movidos.isEmpty ? nil : "Foram para a Lixeira: \(movidos.joined(separator: ", ")).",
            recusados.isEmpty ? nil : "Não foram, porque a pessoa recusou ou o app não deixa: \(recusados.joined(separator: ", ")).",
            falhas.isEmpty ? nil : "Falharam: \(falhas.joined(separator: "; ")).",
        ].compactMap(\.self).joined(separator: "\n")
    }

    /// O que mostrar enquanto ele usa uma ferramenta do Claude Code, com `~` no lugar da pasta pessoal.
    static func noMac(_ nome: String, titulo: String?, casa: String?) -> String? {
        guard let titulo, !titulo.isEmpty else { return nil }
        func curto(_ texto: String) -> String {
            let semCasa = casa.map { texto.replacingOccurrences(of: $0, with: "~") } ?? texto
            let linha = semCasa.split(whereSeparator: \.isNewline).first.map(String.init) ?? semCasa
            return linha.count > 80 ? linha.prefix(79) + "…" : linha
        }
        func depois(_ prefixo: String) -> String { curto(titulo.hasPrefix(prefixo) ? String(titulo.dropFirst(prefixo.count)) : titulo) }
        return switch nome {
        case "Read": "Lendo \(depois("Read "))"
        case "Write": "Gravando \(depois("Write "))"
        case "Edit": "Editando \(depois("Edit "))"
        case "Bash": titulo == "Terminal" ? "No Terminal" : "No Terminal: \(curto(titulo))"
        default: nil
        }
    }

    // MARK: Aprender

    /// Quantas falas suas vão junto, para o aprendiz entender a nova.
    private static let falasDeContexto = 2

    /// Só as suas falas chegam ao aprendiz: o que o Claude escreveu ou leu fica de fora.
    private func aprenderDepois(em id: Chat.ID, resposta: Mensagem.ID) {
        guard aprendiz != nil, caderno != nil, let posicao = posicao(id) else { return }
        let falas = retrato.chats[posicao].mensagens.filter { $0.autor == .voce }.suffix(Self.falasDeContexto + 1).map(\.texto)
        let anterior = aprendendo
        aprendendo = Task {
            await anterior?.value
            await self.aprender(falas, em: id, resposta: resposta)
        }
    }

    private func aprender(_ falas: [String], em id: Chat.ID, resposta: Mensagem.ID) async {
        guard let aprendiz, let caderno, !falas.isEmpty else { return }
        do {
            let fatos = try await aprendiz.aprender(de: falas, pergunta: nil, memoria: try await caderno.atual())
            let anotacoes = try await caderno.anotar(fatos, origem: .conversa(id: id))
            guard !anotacoes.isEmpty, posicao(id) != nil else { return }
            mudar(id) { chat in
                guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
                chat.mensagens[lugar].anotacoes = (chat.mensagens[lugar].anotacoes ?? []) + anotacoes
            }
            // A memória do prompt é a do começo da sessão.
            for anotacao in anotacoes where !ModeloInicial.ehSecaoDeTrabalho(anotacao.secao) { sessoes[id]?.vestigios.guardar(anotacao.texto) }
            sessoes[id]?.recados.append("Anotei na memória: " + anotacoes.map { "\"\($0.texto)\"" }.joined(separator: ", ") + ".")
            guardar(id)
        } catch {
            // Aprender é um extra: uma falha não muda a conversa.
        }
    }

    /// Espera o aprendizado em andamento: quem entra no lugar deste lê a conversa do disco, já com a anotação.
    public func aprendido() async { await aprendendo?.value }

    // MARK: Ferramentas do Claude

    /// Leva as ferramentas de uma conversa ao motor. O Claude não escolhe em qual conversa está.
    private struct Balcao: FerramentasDoChat {
        let chat: Chat.ID
        let atendente: Atendente
        let capacidades: Set<CapacidadeDoChat>

        func moverParaLixeira(_ caminhos: [String]) async throws -> String {
            try await atendente.moverParaLixeira(caminhos, em: chat)
        }
        func pesquisar(_ consulta: String) async throws -> String { try await atendente.pesquisar(consulta, em: chat) }
        func abrirPagina(_ endereco: String) async throws -> String { try await atendente.abrirPagina(endereco, em: chat) }
        func navegar(_ endereco: String) async throws -> String { try await atendente.navegar(endereco, em: chat) }
        func verPagina(parte: Int) async throws -> String { try await atendente.verPagina(parte: parte, em: chat) }
        func agirNaPagina(_ acoes: [AcaoNaPagina]) async throws -> String { try await atendente.agirNaPagina(acoes, em: chat) }
        func usarLogin(_ nome: String?) async throws -> String { try await atendente.usarLogin(nome, em: chat) }
        func pedirControle(_ motivo: String) async throws -> String { try await atendente.pedirControle(motivo, em: chat) }
        func criarRotina(_ pedido: PedidoDeRotina) async throws -> String { try await atendente.criarRotina(pedido, em: chat) }
        func acompanhar(_ pedido: PedidoDeAcompanhamento) async throws -> String { try await atendente.acompanhar(pedido, em: chat) }
        func planejar(_ pedido: PedidoDePlano) async throws -> String { try await atendente.planejar(pedido, em: chat) }
        func delegar(_ pedido: PedidoDeDelegacao) async throws -> String { try await atendente.delegar(pedido, em: chat) }

        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
            try await atendente.buscarMemoria(pergunta, projeto: projeto, limite: limite, em: chat)
        }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String {
            try await atendente.buscarPessoal(pergunta, periodo: periodo, limite: limite, em: chat)
        }
        func verAgente() async throws -> String { await atendente.consultas.agente() }
        func verPendencias(pessoais: Bool) async throws -> String {
            try await atendente.verPendencias(pessoais: pessoais, em: chat)
        }
        func mudarPendencia(_ pedido: PedidoDePendencia) async throws -> String {
            try await atendente.mudarPendencia(pedido, em: chat)
        }
        func usarAgenda(_ pedido: PedidoNaAgenda) async throws -> String { try await atendente.usarAgenda(pedido, em: chat) }
        func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String {
            try await atendente.propor(repositorio, titulo, instrucoes, em: chat)
        }
        func verAssunto(_ codigo: String) async throws -> String {
            try await atendente.verAssunto(codigo, em: chat)
        }
        func entregou(_ caracteres: Int) async {
            await atendente.entregou(caracteres, em: chat)
        }
        func investigar(_ pedido: PedidoDeInvestigacao) async throws -> String {
            try await atendente.investigar(pedido, em: chat)
        }
        func registrarHipotese(_ pedido: PedidoDeHipotese) async throws -> String {
            try await atendente.registrarHipotese(pedido, em: chat)
        }
        func simular(_ pedido: PedidoDeSimulacao) async throws -> String {
            try await atendente.simular(pedido, em: chat)
        }
        func usarEspaco(_ pedido: PedidoNoEspaco) async throws -> String { try await atendente.usarEspaco(pedido, em: chat) }
    }

    // MARK: Espaço

    /// Não passa pelo porteiro: o Mundo é do Assistente, fica neste Mac, e o que sai dele ainda pode voltar.
    private func usarEspaco(_ pedido: PedidoNoEspaco, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let zelador else { throw FerramentaIndisponivel() }
        if case .terminar = pedido { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        return try await zelador.atender(pedido)
    }

    // MARK: Raciocínio

    /// O pessoal que a resposta traz marca e grava o Assunto antes de o Claude ver qualquer coisa.
    private func investigar(_ pedido: PedidoDeInvestigacao, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let investigador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let resposta = posicao(id).flatMap { retrato.chats[$0].mensagens.last?.id }
        var assuntos: [AssuntoLigavel] = []
        if case .retomada(let descricao?, _, _, _) = pedido { assuntos = assuntosLigaveis(a: descricao, em: id) }
        let resultado = try await investigador.responder(pedido, alcance: .doAssunto(pessoais: pedido.pessoais), assuntos: assuntos)
        try conferir(vez, id)
        if resultado.temPessoal {
            let eraPessoal = posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
            try trancar(id, senao: "Não consegui gravar a conversa, então não li os registros pessoais.") { $0.marcarPessoal() }
            if !eraPessoal {
                anotador?.decidir(.marca, "Assunto marcado como pessoal", resultado: "pessoal", campos: ["marca": "pessoal", "ferramenta": "investigar"])
            }
            for texto in resultado.pessoais { sessoes[id]?.vestigios.guardar(texto) }
        }

        var fontes: [Fonte] = []
        if !resultado.achados.isEmpty {
            mudar(id) { fontes = $0.numerar(resultado.achados) }
            for fonte in fontes { sessoes[id]?.fontes[fonte.numero] = fonte }
        }
        var texto = resultado.texto(aPartirDe: fontes.first?.numero ?? 1)
        for achado in resultado.achados {
            registrarLeitura(
                fonte: "\(Self.nomeDaLeitura(achado.trecho.tipo)) (\(achado.trecho.titulo))",
                texto: "\(achado.trecho.titulo)\n\(achado.trecho.texto)", em: id
            )
        }

        // Validar de novo a mesma Hipótese troca o cartão dela.
        if let cartao = resultado.cartao, let resposta {
            mudar(id) { chat in
                guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
                var cartoes = chat.mensagens[lugar].cartoesDeHipotese ?? []
                if let antigo = cartoes.firstIndex(where: { $0.hipotese == cartao.hipotese }) {
                    cartoes[antigo] = cartao
                } else {
                    cartoes.append(cartao)
                }
                chat.mensagens[lugar].cartoesDeHipotese = cartoes
            }
            guardar(id)
            texto += "\nSó a pessoa confirma ou refuta, no cartão."
        } else if case .validar = pedido {
            texto += "\nSó a pessoa confirma ou refuta uma hipótese: não a dê como confirmada nem refutada."
        }
        avisar.yield(retrato)
        return texto
    }

    private static func nomeDaLeitura(_ tipo: TipoDeTrecho) -> String {
        switch tipo {
        case .email: "e-mail"
        case .evento: "agenda"
        case .episodioPessoal: "diário"
        default: "memória"
        }
    }

    /// Os Assuntos sem marca do Índice desta Sessão cujo título se liga à descrição. Só o código e o título.
    private func assuntosLigaveis(a descricao: String, em id: Chat.ID) -> [AssuntoLigavel] {
        let termos = Ligacao.termos(descricao)
        return (sessoes[id]?.indice ?? [:])
            .sorted { (Int($0.key.dropFirst()) ?? 0) < (Int($1.key.dropFirst()) ?? 0) }
            .compactMap { codigo, alvo in
                guard let chat = posicao(alvo).map({ retrato.chats[$0] }), !chat.marcado,
                      Ligacao.ligado(Ligacao.termos(chat.titulo), a: termos)
                else { return nil }
                return AssuntoLigavel(codigo: codigo, titulo: chat.titulo)
            }
    }

    private func registrarHipotese(_ pedido: PedidoDeHipotese, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let hipoteses else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }), let resposta = chat.mensagens.last?.id else { throw CancellationError() }
        let resultado = try await hipoteses.registrar(
            pedido, pessoal: chat.leuPessoal,
            procedencia: Procedencia(origem: .conversa([id]), registrado: agora(), confianca: chat.marcado ? .baixa : .media)
        )
        switch resultado {
        case .existente(let antiga):
            return "Já existe: \(antiga.codigo) (aberta)."
        case .nova(let nova):
            // Se a resposta parou neste instante, a hipótese existe: a nota com Desfazer tem que aparecer do mesmo jeito.
            mudar(id) { chat in
                guard let lugar = chat.mensagens.firstIndex(where: { $0.id == resposta }) else { return }
                chat.mensagens[lugar].hipoteses = (chat.mensagens[lugar].hipoteses ?? []) + [NotaDeHipotese(hipotese: nova)]
            }
            guardar(id)
            return "Anotei a hipótese \(nova.codigo). A pessoa vê a nota com Desfazer."
        }
    }

    /// Só lê: o Simulador não recebe nada que mude alguma coisa.
    private func simular(_ pedido: PedidoDeSimulacao, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let simulador else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let capacidades = await capacidadesAtuais()
        guard let chat = posicao(id).map({ retrato.chats[$0] }) else { throw CancellationError() }
        let texto = try await simulador.simular(pedido, em: ContextoDaSimulacao(
            conversa: id, porteiro: contexto(chat), pasta: pasta, capacidades: capacidades,
            pendencias: sessoes[id]?.pendenciasNumeradas ?? [:], suas: suas(em: id).first ?? "", leuPessoal: chat.leuPessoal
        ))
        try conferir(vez, id)
        return texto
    }

    private func entregou(_ caracteres: Int, em id: Chat.ID) {
        guard caracteres > 0 else { return }
        sessoes[id]?.caracteres += caracteres
    }

    private func verAssunto(_ codigo: String, em id: Chat.ID) throws -> String {
        let vez = vez
        try conferir(vez, id)
        let limpo = codigo.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let indice = sessoes[id]?.indice ?? [:]
        let validos = indice
            .filter { _, alvoID in posicao(alvoID) != nil }
            .keys
            .sorted { (Int($0.dropFirst()) ?? 0) < (Int($1.dropFirst()) ?? 0) }
        guard let alvoID = indice[limpo], let alvoPos = posicao(alvoID) else {
            let disponiveis = validos.isEmpty ? "Não há outros assuntos disponíveis." : "Os que valem: \(validos.joined(separator: ", "))."
            throw Recusa("Não achei o assunto \(limpo.isEmpty ? codigo : limpo). \(disponiveis)")
        }
        let alvo = retrato.chats[alvoPos]
        if alvo.leuPessoal || alvo.suspeito {
            let eraPessoal = posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
            let eraSuspeito = posicao(id).map { retrato.chats[$0].suspeito } ?? false
            try trancar(id, senao: "Não consegui gravar a conversa, então não li o outro assunto.") { chat in
                if alvo.leuPessoal { chat.marcarPessoal() }
                if alvo.suspeito { chat.marcarSuspeito() }
            }
            if alvo.leuPessoal && !eraPessoal {
                anotador?.decidir(.marca, "Assunto marcado como pessoal", resultado: "pessoal", campos: ["marca": "pessoal", "ferramenta": "ler_assunto"])
            }
            if alvo.suspeito && !eraSuspeito {
                anotador?.decidir(.marca, "Assunto marcado como suspeito", resultado: "suspeito", campos: ["marca": "suspeito", "ferramenta": "ler_assunto"])
            }
        }
        if alvo.leuPessoal {
            for mensagem in alvo.mensagens where mensagem.autor == .claude {
                sessoes[id]?.vestigios.guardar(mensagem.texto)
            }
        }
        return Instrucoes.assunto(alvo, codigo: limpo, maximo: conversa.limiteDaRetomada)
    }

    private func verPendencias(pessoais: Bool, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let livro else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let colecao = try await livro.ler()
        try conferir(vez, id)

        let lista = colecao.itens.filter { $0.situacao == .aberta && (!$0.pessoal || pessoais) }
        guard !lista.isEmpty else { return "Nenhuma pendência aberta." }

        if pessoais, lista.contains(where: \.pessoal) {
            let eraPessoal = posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
            try trancar(id, senao: "Não consegui gravar a conversa, então não li as pendências pessoais.") { $0.marcarPessoal() }
            if !eraPessoal {
                anotador?.decidir(.marca, "Assunto marcado como pessoal", resultado: "pessoal", campos: ["marca": "pessoal", "ferramenta": "ver_pendencias"])
            }
            for item in lista where item.pessoal {
                sessoes[id]?.vestigios.guardar(item.titulo)
                sessoes[id]?.vestigios.guardar(item.detalhe)
            }
        }

        var mapa: [String: Pendencia.ID] = [:]
        var linhas: [String] = []
        let instante = agora()
        let fusoAtual = fuso()
        for (indice, item) in lista.enumerated() {
            let codigo = "P\(indice + 1)"
            mapa[codigo] = item.id
            linhas.append("[\(codigo)] \(Materiais.apresentar(item, em: colecao, agora: instante, fuso: fusoAtual))")
        }
        sessoes[id]?.pendenciasNumeradas = mapa
        return linhas.joined(separator: "\n")
    }

    private func mudarPendencia(_ pedido: PedidoDePendencia, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let livro else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        guard let chat = posicao(id).map({ retrato.chats[$0] }) else { throw CancellationError() }

        let instante = agora()
        let mudanca: MudancaNaPendencia
        let descricao: String

        switch pedido.acao {
        case .abrir:
            guard let tipo = pedido.tipo, let titulo = pedido.titulo, !titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Recusa("Para abrir uma pendência, informe `tipo` e `titulo`.")
            }
            // Ter lido e-mail ou um texto suspeito não segura a pendência: você pediu na conversa. A confiança mais baixa
            // só diz à memória de onde ela veio.
            let desconfiada = chat.leuPessoal || chat.leuSuspeito == true
            let nova = Pendencia(
                tipo: tipo,
                titulo: titulo,
                detalhe: pedido.detalhe ?? "",
                pessoas: pedido.pessoas,
                projeto: pedido.projeto,
                prazo: pedido.prazo,
                desde: instante,
                situacao: .aberta,
                pessoal: chat.leuPessoal,
                procedencia: Procedencia(origem: .conversa([id]), registrado: instante, confianca: desconfiada ? .baixa : .media)
            )
            guard let aberta = try await livro.abrir(nova) else {
                throw Recusa("Não consegui abrir a pendência: o título ficou vazio ou já existe uma igual.")
            }
            mudanca = MudancaNaPendencia(antes: nil, depois: aberta)
            descricao = "Pendência anotada: \(aberta.titulo)."

        case .concluir, .adiar, .descartar:
            guard let bruto = pedido.id?.trimmingCharacters(in: .whitespacesAndNewlines), !bruto.isEmpty else {
                throw Recusa("Informe o código (`P1`…) ou o id da pendência.")
            }
            let alvo = sessoes[id]?.pendenciasNumeradas[bruto.uppercased()] ?? UUID(uuidString: bruto)
            guard let alvo else { throw Recusa("Não encontrei a pendência \"\(bruto)\". Use `ver_pendencias` primeiro.") }

            let acao: AcaoNaPendencia
            switch pedido.acao {
            case .concluir:
                acao = .concluir(motivo: pedido.motivo)
                descricao = "Pendência marcada como feita."
            case .adiar:
                guard let ate = pedido.ate else { throw Recusa("Informe a data `ate` para adiar a pendência.") }
                acao = .adiar(ate: ate)
                descricao = "Pendência adiada."
            case .descartar:
                acao = .descartar(motivo: pedido.motivo)
                descricao = "Pendência descartada."
            case .abrir:
                throw Recusa("Ação inválida.")
            }
            mudanca = try await livro.aplicar(acao, em: alvo)
        }

        try conferir(vez, id)
        mudarResposta(id) { $0.pendencias = ($0.pendencias ?? []) + [mudanca] }
        guardar(id)
        return "\(descricao) A pessoa vê o que mudou com Desfazer."
    }

    private func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?, em id: Chat.ID) async throws -> String {
        let vez = vez
        let achados = try await consultas.memoria(pergunta, projeto: projeto, limite: limite)
        let entregue = try entregar(achados, em: id, vez: vez)
        for achado in achados {
            registrarLeitura(fonte: "memória (\(achado.trecho.titulo))", texto: "\(achado.trecho.titulo)\n\(achado.trecho.texto)", em: id)
        }
        return entregue
    }

    private func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?, em id: Chat.ID) async throws -> String {
        let vez = vez
        let achados = try await consultas.pessoal(pergunta, periodo: periodo, limite: limite)
        guard !achados.isEmpty else { return Consultas.nadaPessoal }
        try conferir(vez, id)
        let eraPessoal = posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
        try trancar(id, senao: "Não consegui gravar a conversa, então não li os e-mails nem a agenda.") { $0.marcarPessoal() }
        if !eraPessoal {
            anotador?.decidir(.marca, "Assunto marcado como pessoal", resultado: "pessoal", campos: ["marca": "pessoal", "ferramenta": "buscar_pessoal"])
        }
        for achado in achados {
            sessoes[id]?.vestigios.guardar(achado.trecho.titulo)
            sessoes[id]?.vestigios.guardar(achado.trecho.texto)
        }
        let entregue = try entregar(achados, em: id, vez: vez)
        for achado in achados {
            let tipo = achado.trecho.tipo == .email ? "e-mail" : "agenda"
            registrarLeitura(fonte: "\(tipo) (\(achado.trecho.titulo))", texto: "\(achado.trecho.titulo)\n\(achado.trecho.texto)", em: id)
        }
        return entregue
    }

    // MARK: Agenda

    /// Ler a agenda marca a conversa como pessoal, igual a `buscar_pessoal`. Cada mudança passa pelo porteiro.
    private func usarAgenda(_ pedido: PedidoNaAgenda, em id: Chat.ID) async throws -> String {
        let vez = vez
        guard let agenda else { throw FerramentaIndisponivel() }
        try conferir(vez, id)
        let autorizar: @Sendable (Acao) async -> Bool = { [weak self] acao in await self?.autorizarNoMac(acao, em: id) ?? false }
        let resposta: String
        switch pedido {
        case .ver(let periodo):
            let (texto, eventos) = try await agenda.ver(periodo, em: id)
            try conferir(vez, id)
            guard !eventos.isEmpty else { return texto }
            let eraPessoal = posicao(id).map { retrato.chats[$0].leuPessoal } ?? false
            try trancar(id, senao: "Não consegui gravar a conversa, então não li a agenda.") { $0.marcarPessoal() }
            if !eraPessoal {
                anotador?.decidir(.marca, "Assunto marcado como pessoal", resultado: "pessoal", campos: ["marca": "pessoal", "ferramenta": "usar_agenda"])
            }
            for evento in eventos {
                for parte in [evento.compromisso.titulo, evento.compromisso.local, evento.compromisso.notas] { sessoes[id]?.vestigios.guardar(parte) }
            }
            registrarLeitura(fonte: "agenda", texto: texto, em: id)
            return texto
        case .criar(let dados):
            resposta = try await agenda.criar(dados, em: id, autorizar: autorizar)
        case .mudar(let codigo, let dados, let daquiEmDiante):
            resposta = try await agenda.mudar(codigo, para: dados, daquiEmDiante: daquiEmDiante, em: id, autorizar: autorizar)
        case .apagar(let codigo, let daquiEmDiante):
            resposta = try await agenda.apagar(codigo, daquiEmDiante: daquiEmDiante, em: id, autorizar: autorizar)
        }
        // A mudança já aconteceu: uma resposta interrompida não a desfaz, mas também não entrega nada a uma resposta nova.
        try conferir(vez, id)
        return resposta
    }

    /// Marca a conversa (leu e-mail, agenda ou um texto suspeito) e grava antes de o Claude ver qualquer coisa: se não der
    /// para gravar, ele não recebe. A marca não tranca nada: só guia a memória.
    private func trancar(_ id: Chat.ID, senao motivo: String, _ marcar: (inout Chat) -> Void) throws {
        guard var trancado = posicao(id).map({ retrato.chats[$0] }) else { throw CancellationError() }
        marcar(&trancado)
        do { try arquivo.salvar(trancado) } catch { throw Recusa(motivo) }
        mudar(id, marcar)
        avisar.yield(retrato)
    }

    private func entregar(_ achados: [Achado], em id: Chat.ID, vez: Int) throws -> String {
        guard !achados.isEmpty else { return Consultas.nadaNaMemoria }
        try conferir(vez, id)
        var fontes: [Fonte] = []
        mudar(id) { fontes = $0.numerar(achados) }
        for fonte in fontes { sessoes[id]?.fontes[fonte.numero] = fonte }
        avisar.yield(retrato)
        return Consultas.apresentar(achados, aPartirDe: fontes[0].numero)
    }

    private func propor(_ repositorio: String, _ titulo: String, _ instrucoes: String, em id: Chat.ID) throws -> String {
        // Vale também depois de ler e-mail ou agenda: o cartão só cria a tarefa quando você confirma.
        try conferir(vez, id)
        guard let alvo = repositorios.first(where: { $0.description.lowercased() == repositorio.lowercased() }) else {
            throw Recusa("O agente só trabalha em: \(repositorios.map(\.description).joined(separator: ", ")).")
        }
        guard let proposta = Proposta(repositorio: alvo, titulo: titulo, instrucoes: instrucoes) else {
            throw Recusa("Faltou o título, com até \(Proposta.maximoDoTitulo) letras, ou as instruções, com até \(Proposta.maximoDasInstrucoes).")
        }
        mudarResposta(id) { $0.propostas.append(proposta) }
        guardar(id)
        return "O cartão apareceu para a pessoa. Nada foi criado: só ela pode confirmar. Diga em uma frase o que você propôs."
    }

    /// A resposta que chamou a ferramenta ainda é a que está em andamento?
    private func conferir(_ vez: Int, _ id: Chat.ID) throws {
        guard vez == self.vez, retrato.respondendo == id, posicao(id) != nil else { throw CancellationError() }
    }

    // MARK: Estado

    private func posicao(_ id: Chat.ID) -> Int? { retrato.chats.firstIndex { $0.id == id } }

    private func mudar(_ id: Chat.ID, _ mudanca: (inout Chat) -> Void) {
        if let posicao = posicao(id) { mudanca(&retrato.chats[posicao]) }
    }

    /// A última mensagem, enquanto ela é escrita.
    private func mudarResposta(_ id: Chat.ID, _ mudanca: (inout Mensagem) -> Void) {
        mudar(id) { chat in
            if let ultima = chat.mensagens.indices.last, chat.mensagens[ultima].autor == .claude { mudanca(&chat.mensagens[ultima]) }
        }
    }

    private func achar(_ proposta: Proposta.ID, em id: Chat.ID) -> Proposta? {
        posicao(id).flatMap { retrato.chats[$0].mensagens.flatMap(\.propostas).first { $0.id == proposta } }
    }

    private func trocar(_ proposta: Proposta.ID, em id: Chat.ID, por nova: Proposta) {
        mudar(id) { chat in
            for mensagem in chat.mensagens.indices {
                if let lugar = chat.mensagens[mensagem].propostas.firstIndex(where: { $0.id == proposta }) {
                    chat.mensagens[mensagem].propostas[lugar] = nova
                }
            }
        }
        avisar.yield(retrato)
    }

    private func falhar(_ erro: String) {
        retrato.erro = erro
        avisar.yield(retrato)
    }

    private func guardar(_ id: Chat.ID) {
        if let posicao = posicao(id) {
            do { try arquivo.salvar(retrato.chats[posicao]) } catch { retrato.erro = "Não consegui guardar a conversa: \(error)" }
        }
        avisar.yield(retrato)
    }
}
