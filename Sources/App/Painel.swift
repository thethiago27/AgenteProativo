#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import Infra
import Observation
import ServiceManagement
import Synchronization
import TriagemApple

/// Uma conta do Gmail como a aba Conexões a mostra.
struct ContaDoGmail: Identifiable, Hashable {
    let id: String
    var indexadas = 0
    /// Nulo antes da primeira lista.
    var total: Int?
    var erro: String?
}

/// Liga o agente à interface e mantém o ciclo rodando. Vive enquanto o app estiver aberto.
@MainActor @Observable
final class Painel {
    private(set) var estado = Estado()
    private(set) var pedidos: [Pedido] = []
    private(set) var erro: String?
    private(set) var conhecimento = "Memória: ainda não conferida"
    private(set) var abreNoLogin = SMAppService.mainApp.status == .enabled
    private(set) var calendario = AgendaDoMac.acesso()
    /// Quantos dias da agenda estão na memória. Nulo até a primeira conferência.
    private(set) var diasDeAgenda: Int?
    private(set) var erroDasFontes: String?
    private(set) var contas = ContasGmail.ligadas().map { ContaDoGmail(id: $0) }
    /// O navegador está aberto na tela do Google, ou uma conta está sendo apagada.
    private(set) var conectando = false
    private(set) var desconectando = false
    private(set) var erroDoGmail: String?
    let conversas = Conversas()
    let conexoes = Conexoes()
    var aba = AbaDosAjustes.geral
    /// O que o app faz antes de funcionar pela primeira vez, como instalar o conector do Claude.
    private(set) var preparo: String?
    /// Uma conexão mudou e espera o trabalho em andamento acabar.
    private(set) var religando = false
    let acervo = Acervo()
    /// O que o assistente sabe de você (MEMORIA.md), como está no disco.
    private(set) var documentoMemoria = DocumentoMarkdown(ModeloInicial.memoria)
    /// Falso até a primeira leitura: antes dela, uma memória vazia não quer dizer nada.
    private(set) var memoriaLida = false
    private(set) var erroDaMemoria: String?
    private(set) var falhaDoConsolidador: String?
    private(set) var registrosDaMemoria: [RegistroDeMudanca] = []
    /// A personalidade do assistente (SOUL.md), como está no disco.
    private(set) var documentoAlma = DocumentoMarkdown(ModeloInicial.alma)
    private(set) var almaLida = false
    private(set) var erroDaAlma: String?
    private(set) var registrosDaAlma: [RegistroDeMudanca] = []
    private(set) var versoesDaAlma: [VersaoGuardada] = []
    let caderno: Caderno
    let personalidade = Personalidade(arquivo: ConhecimentoLocal.alma, historico: ConhecimentoLocal.historico)
    /// O que o assistente faz no Mac sem perguntar, porque você já aprovou algo igual. Nulo com o assistente desligado.
    private(set) var porteiro: Porteiro?
    private(set) var liberadas: [Aprovacao] = []
    private(set) var erroDasPermissoes: String?
    private(set) var rotinas: [Rotina] = []
    private(set) var erroDasRotinas: String?
    private(set) var limitesDasRotinas = LimitesDasRotinas()
    /// A rotina que está usando o Claude agora.
    private(set) var rodando: Rotina.ID?
    private(set) var iniciativa = Iniciativa.Retrato()
    /// Nulos com o assistente desligado, ou com um horário errado no config.json.
    private(set) var ajustesDaIniciativa: AjustesDaIniciativa?
    private(set) var erroDaIniciativa: String?

    private var tarefasPorDia = Limites().tarefasPorDia
    private var agente: Agente?
    private var atendente: Atendente?
    private var aprovacoes: FilaDeAprovacoes?
    private var motor: MotorACP?
    private var motorDaPersonalidade: MotorACP?
    private var codex: MotorCodex?
    private var consolidador: Consolidador?
    private var lapidador: Lapidador?
    private var arquivoDoConsolidador: ConsolidadorEmArquivo?
    private var consolidando: Task<Void, Never>?
    /// Nulo com o assistente desligado.
    private var agendador: Agendador?
    private var iniciador: Iniciativa?
    /// Um para os lembretes e outro para o que usa o Claude: as rotinas e a iniciativa, uma de cada vez.
    private var ciclos: [Task<Void, Never>] = []
    /// O que acompanha o agente, o porteiro e as rotinas de agora. Ao religar, acaba e começa de novo com os seguintes.
    private var companhia: [Task<Void, Never>] = []
    private var religador: Task<Void, Never>?
    private var mudou = false
    /// A espera de cada ciclo até a próxima rotina. Mexer numa delas interrompe as duas, porque a próxima pode ter mudado.
    private var sonos: [Int: Task<Void, Never>] = [:]
    /// Nulo enquanto a configuração não carrega: sem saber o que excluir, nada é indexado.
    private var pastasExcluidas: [String]?
    private(set) var indexando = false
    /// A primeira passada desde que o app abriu já terminou.
    private var indexado = false
    /// Alguém pediu enquanto outra passada rodava.
    private var indexarDeNovo = false
    private var passada: Task<Passada, any Error>?
    private var login: Task<Void, Never>?
    private var atividade: (any NSObjectProtocol)?
    private let avisos = Avisos()

    var icone: String {
        if !pedidos.isEmpty { return "hand.raised.fill" }
        if estado.pausa != nil || erro != nil { return "exclamationmark.triangle" }
        return estado.emAndamento == nil ? "circle.dotted" : "gearshape.2.fill"
    }

    /// Por que a fila não anda agora. Nulo se ela pode andar.
    var espera: String? {
        if let pausa = estado.pausa { return "o agente está parado (\(pausa))" }
        if let ate = estado.adiadoAte, ate > .now { return "o plano renova \(ate.formatted(.relative(presentation: .named)))" }
        if estado.inicios.count >= tarefasPorDia { return "o limite de \(tarefasPorDia) tarefas por dia foi atingido" }
        return nil
    }

    init() {
        let descartarLeituras = Mutex<(@Sendable () async -> Void)?>(nil)
        let caderno = Caderno(
            arquivo: ConhecimentoLocal.memoria, historico: ConhecimentoLocal.historico,
            aoApagarTudo: {
                let acao = descartarLeituras.withLock { $0 }
                await acao?()
            }
        )
        self.caderno = caderno
        descartarLeituras.withLock {
            $0 = { [weak self] in
                let atendente = await MainActor.run { self?.atendente }
                await atendente?.descartarTodasAsLeituras()
            }
        }
        // Sem Dock, inclusive ao rodar pelo Xcode.
        NSApplication.shared.setActivationPolicy(.accessory)
        Task { [caderno] in for await novo in caderno.mudancas { self.receberMemoria(novo) } }
        Task { [personalidade] in for await novo in personalidade.mudancas { self.receberAlma(novo) } }
        // Fora do `ligar`: uma sequência só pode ser lida até o fim uma vez, e estas valem enquanto o app estiver aberto.
        Task { [avisos] in for await conversa in avisos.dispensas { self.dispensar(conversa) } }
        conexoes.aoMudar = { [weak self] in self?.religar() }
        lerMemoria()
        lerAlma()
        religar()
    }

    /// Verdadeiro só na primeira vez que o app abre a janela.
    func apresentarConexoes() -> Bool {
        let chave = "conexoesVistas:\(Configuracao.pasta.path)"
        guard !UserDefaults.standard.bool(forKey: chave) else { return false }
        UserDefaults.standard.set(true, forKey: chave)
        aba = .conexoes
        return true
    }

    // MARK: Memória e Personalidade

    /// Nulo quando o assistente aprende nas conversas. Senão, por que não.
    var aprendizadoDesligado: String? { AprendizApple.indisponivel }

    // MARK: Permissões

    func esquecer(_ aprovacao: Aprovacao) { mexerNasPermissoes { try await $0.esquecer(aprovacao.molde) } }
    func esquecerTudo() { mexerNasPermissoes { try await $0.esquecerTudo() } }

    private func mexerNasPermissoes(_ operacao: @escaping @Sendable (Porteiro) async throws -> Void) {
        guard let porteiro else { return }
        Task {
            do {
                try await operacao(porteiro)
                erroDasPermissoes = nil
            } catch {
                erroDasPermissoes = "\(error)"
            }
        }
    }

    // MARK: Rotinas

    var temRotinas: Bool { agendador != nil }

    func pausar(_ rotina: Rotina) { mexerNasRotinas { try await $0.pausar(rotina.id) } }
    func retomar(_ rotina: Rotina) { mexerNasRotinas { try await $0.retomar(rotina.id) } }
    func renovar(_ rotina: Rotina) { mexerNasRotinas { try await $0.renovar(rotina.id) } }
    func apagar(_ rotina: Rotina) { mexerNasRotinas { try await $0.apagar(rotina.id) } }

    /// Devolve o motivo quando não dá, para a janela de edição continuar aberta.
    func editar(_ rotina: Rotina, titulo: String, objetivo: String, cron: ExpressaoCron, fim: Date?) async -> String? {
        do {
            try await agendador?.editar(rotina.id, titulo: titulo, objetivo: objetivo, cron: cron, fim: fim)
            return nil
        } catch {
            return "\(error)"
        }
    }

    private func mexerNasRotinas(_ operacao: @escaping @Sendable (Agendador) async throws -> Void) {
        guard let agendador else { return }
        Task {
            do {
                try await operacao(agendador)
                erroDasRotinas = nil
            } catch {
                erroDasRotinas = "\(error)"
            }
        }
    }

    private func rodarRotinas(_ agendador: Agendador, _ executor: ExecutorDeRotina, _ atendente: Atendente) {
        companhia.append(Task {
            for await novas in agendador.mudancas {
                rotinas = novas
                acordar()
            }
        })
        ciclos = [
            Task {
                do { try await agendador.ler() } catch { erroDasRotinas = "Não consegui abrir rotinas.json, então nenhuma roda: \(error)" }
                await repetir(0) { await agendador.rodar() }
            },
            Task { [avisos] in
                await repetir(1) {
                    let quando = await agendador.trabalhar { rotina in
                        await self.mostrar(rodando: rotina.id)
                        let desfecho: Result<Desfecho, any Error>
                        do { desfecho = .success(try await executor.rodar(rotina)) } catch { desfecho = .failure(error) }
                        await self.mostrar(rodando: nil)
                        return try desfecho.get()
                    } entregar: { aviso, rotina in
                        let conversa = try await atendente.avisar(aviso, de: rotina)
                        return await avisos.avisar(titulo: aviso.titulo, mensagem: aviso.mensagem, conversa: conversa)
                    }
                    await self.tomarIniciativa(atendente)
                    return quando
                }
            },
        ]
    }

    private func mostrar(rodando id: Rotina.ID?) { rodando = id }

    private func acordar() { for sono in sonos.values { sono.cancel() } }

    private func repetir(_ ciclo: Int, _ rodar: @Sendable () async -> Date) async {
        while !Task.isCancelled {
            let quando = await rodar()
            // Senão, fechar o app no meio de uma rotina esperaria um sono que ninguém interrompe.
            guard !Task.isCancelled else { return }
            let sono = Task { _ = try? await Task.sleep(for: .seconds(max(0.5, quando.timeIntervalSinceNow))) }
            sonos[ciclo] = sono
            await sono.value
        }
    }

    // MARK: Iniciativa

    var temIniciativa: Bool { iniciador != nil }

    func ligarIniciativa(_ sim: Bool) {
        mexerNaIniciativa { try await $0.ligar(sim) }
    }

    func dispensar(_ conversa: Chat.ID) { mexerNaIniciativa { try await $0.dispensar(conversa) } }

    private func mexerNaIniciativa(_ operacao: @escaping @Sendable (Iniciativa) async throws -> Void) {
        guard let iniciador else { return }
        Task {
            do {
                try await operacao(iniciador)
                erroDaIniciativa = nil
                acordar()
            } catch {
                erroDaIniciativa = "\(error)"
            }
        }
    }

    /// Com a indexação rodando, fica para a próxima volta do ciclo, em até um minuto: esperar por ela aqui seguraria as rotinas.
    private func tomarIniciativa(_ atendente: Atendente) async {
        guard let iniciador, indexado, !indexando else { return }
        await iniciador.passar { [avisos] aviso in
            let conversa = try await atendente.chamar(aviso)
            return (conversa, await avisos.avisar(titulo: aviso.titulo, mensagem: aviso.mensagem, conversa: conversa, sugestao: true))
        }
    }

    private func prepararIniciativa(_ configuracao: Configuracao, _ preparador: Preparador, _ agendador: Agendador, _ agente: Agente) {
        do {
            guard let ajustes = try configuracao.ajustesDaIniciativa() else { return }
            let excluidas = pastasExcluidas ?? []
            let iniciador = Iniciativa(
                arquivo: configuracao.arquivoDaIniciativa, ajustes: ajustes,
                fontes: FontesDoPanorama(
                    agenda: { AgendaDoMac.acesso() == .liberado ? try await self.lerAgenda($0) : [] },
                    emails: { try await ConhecimentoLocal(pastasExcluidas: excluidas).indice.recentes(desde: $0, tipos: [.email], limite: 300) },
                    estado: { await agente.estado }, arquivos: { try ArquivosNovos().desde($0) }, rotinas: { try await agendador.ler() }
                ),
                preparador: preparador, agendador: agendador
            )
            ajustesDaIniciativa = ajustes
            self.iniciador = iniciador
            companhia.append(Task { for await novo in iniciador.mudancas { iniciativa = novo } })
            Task {
                do { try await iniciador.ler() } catch { erroDaIniciativa = "Não consegui abrir iniciativa.json, então ela fica parada: \(error)" }
            }
        } catch {
            erroDaIniciativa = "\(error)"
        }
    }

    var conversaInicial: ConversaInicial { ConversaInicial(caderno: caderno, aprendiz: AprendizApple()) }

    /// O que se repete nos últimos 90 dias da agenda. Nada sai do Mac.
    func sugerirPelaAgenda() async throws -> [Sugestao] {
        guard AgendaDoMac.acesso() == .liberado else { throw FonteIndisponivel("permita o calendário em Ajustes › Conexões para ver as sugestões") }
        let agora = Date()
        let periodo = DateInterval(start: agora.addingTimeInterval(-Double(SugestoesDaAgenda.dias) * 86_400), end: agora)
        return SugestoesDaAgenda.sugerir(try await lerAgenda(periodo))
    }

    /// O `memoria perfil` pelo app: envia notas e pedidos ao Claude e usa o seu plano, com o mesmo teto das tarefas.
    func sugerirPelasNotas() async throws -> [Sugestao] {
        let configuracao = try await Configuracao.preparar()
        let liberados = configuracao.conhecimento?.liberadosNoPerfil ?? []
        let excluidas = configuracao.conhecimento?.pastasExcluidas ?? []
        let texto = try await configuracao.comMotorAvulso { motor, pasta in
            let indice = try ConhecimentoLocal(pastasExcluidas: excluidas).indice
            return try await Destilador(indice: indice, permissoes: ConhecimentoLocal.permissoesDoPerfil(liberados)).propor(com: motor, em: pasta)
        }
        return Sugestao.doDestilador(texto)
    }

    /// O Calendário do Mac atende uma leitura por vez, e a indexação também lê: uma espera a outra.
    func lerAgenda(_ periodo: DateInterval) async throws -> [Compromisso] {
        while indexando { try await Task.sleep(for: .milliseconds(300)) }
        indexando = true
        defer {
            indexando = false
            if indexarDeNovo { Task { await indexar() } }
        }
        return try await Task.detached(priority: .userInitiated) { try AgendaDoMac.ler(periodo) }.value
    }

    /// O `memoria perfil aceitar` ou um editor externo podem ter mudado o arquivo com o app aberto.
    func lerMemoria() {
        Task { [caderno] in
            do {
                _ = try await caderno.ler()
                erroDaMemoria = nil
            } catch {
                erroDaMemoria = "\(error)"
            }
            await atualizarHistoricoDaMemoria()
        }
    }

    func lerAlma() {
        Task { [personalidade] in
            do {
                _ = try await personalidade.ler()
                erroDaAlma = nil
            } catch {
                erroDaAlma = "\(error)"
            }
            await atualizarHistoricoDaAlma()
        }
    }

    func salvarMemoria(_ texto: String, seAindaFor esperado: String?) async throws {
        do {
            _ = try await caderno.salvarTexto(texto, seAindaFor: esperado)
            erroDaMemoria = nil
            await atualizarHistoricoDaMemoria()
        } catch is ConflitoDeArquivo {
            throw ConflitoDeArquivo()
        } catch {
            erroDaMemoria = "\(error)"
            throw error
        }
    }

    func salvarAlma(_ texto: String, seAindaFor esperado: String?) async throws {
        do {
            _ = try await personalidade.salvarTexto(texto, seAindaFor: esperado)
            erroDaAlma = nil
            await atualizarHistoricoDaAlma()
        } catch is ConflitoDeArquivo {
            throw ConflitoDeArquivo()
        } catch {
            erroDaAlma = "\(error)"
            throw error
        }
    }

    func apagarMemoria() {
        Task { [caderno] in
            do {
                try await caderno.apagarTudo()
                erroDaMemoria = nil
            } catch {
                erroDaMemoria = "\(error)"
            }
            await atualizarHistoricoDaMemoria()
        }
    }

    func recriarMemoria() {
        Task { [caderno] in
            do {
                _ = try await caderno.salvarTexto(ModeloInicial.memoria, seAindaFor: nil)
                erroDaMemoria = nil
            } catch {
                erroDaMemoria = "\(error)"
            }
            await atualizarHistoricoDaMemoria()
        }
    }

    func recriarAlma() {
        Task { [personalidade] in
            do {
                _ = try await personalidade.salvarTexto(ModeloInicial.alma, seAindaFor: nil)
                erroDaAlma = nil
            } catch {
                erroDaAlma = "\(error)"
            }
            await atualizarHistoricoDaAlma()
        }
    }

    func desfazerRegistroDaMemoria(_ registro: RegistroDeMudanca) async -> DocumentoMarkdown.ResultadoDoDesfazer? {
        do {
            let resultado = try await caderno.desfazer(registro: registro)
            erroDaMemoria = nil
            await atualizarHistoricoDaMemoria()
            return resultado
        } catch {
            erroDaMemoria = "\(error)"
            return nil
        }
    }

    func desfazerRegistroDaAlma(_ registro: RegistroDeMudanca) async -> DocumentoMarkdown.ResultadoDoDesfazer? {
        do {
            let resultado = try await personalidade.desfazer(registro: registro)
            erroDaAlma = nil
            await atualizarHistoricoDaAlma()
            return resultado
        } catch {
            erroDaAlma = "\(error)"
            return nil
        }
    }

    func voltarAlmaPara(_ versao: VersaoGuardada) {
        Task { [personalidade] in
            do {
                try await personalidade.voltarA(versao: versao)
                erroDaAlma = nil
            } catch {
                erroDaAlma = "\(error)"
            }
            await atualizarHistoricoDaAlma()
        }
    }

    private func atualizarHistoricoDaMemoria() async {
        registrosDaMemoria = await caderno.registrosRecentes()
        falhaDoConsolidador = (try? arquivoDoConsolidador?.carregar())?.ultimaFalha
    }

    private func atualizarHistoricoDaAlma() async {
        registrosDaAlma = await personalidade.registrosRecentes()
        versoesDaAlma = await personalidade.versoesGuardadas()
    }

    private func receberMemoria(_ novo: DocumentoMarkdown) {
        // A parte de trabalho está no índice, para as buscas e as tarefas.
        if memoriaLida, novo.texto(para: .tarefa) != documentoMemoria.texto(para: .tarefa) { Task { await indexar() } }
        documentoMemoria = novo
        memoriaLida = true
        Task { await atualizarHistoricoDaMemoria() }
    }

    private func receberAlma(_ novo: DocumentoMarkdown) {
        documentoAlma = novo
        almaLida = true
        Task { await atualizarHistoricoDaAlma() }
    }

    /// Uma de cada vez e numa tarefa própria: mandar uma mensagem cancela o descanso, e uma Passada cortada no meio contaria como falha.
    private func consolidar() async {
        let anterior = consolidando
        let atual = Task {
            await anterior?.value
            await consolidarUmaVez()
        }
        consolidando = atual
        await atual.value
        if consolidando == atual { consolidando = nil }
    }

    private func consolidarUmaVez() async {
        guard let consolidador else { return }
        _ = await consolidador.rodar()
        await atualizarHistoricoDaMemoria()
        if let lapidador {
            let resultado = await lapidador.rodar()
            if case .aplicada(let resumo, _) = resultado {
                _ = await avisos.lembrar(titulo: "Personalidade atualizada", texto: resumo)
            }
            await atualizarHistoricoDaAlma()
        }
        await motorDaPersonalidade?.encerrar()
    }

    // MARK: Ações da interface

    func conferirMemoria() { Task { await indexar() } }
    func rodarAgora() {
        Task { await passar() }
        Task { await indexar() }
    }
    func responder(_ pedido: Pedido, _ resposta: Resposta) { Task { await aprovacoes?.responder(pedido.id, resposta) } }
    func alternarPausa() {
        if estado.pausa == nil { tentar { try await $0.pausar() } } else { tentar { try await $0.retomar() } }
    }
    func desfazer(_ registro: Registro) { tentar { try await $0.desfazer(registro.id) } }

    func abrirNoLogin(_ ligar: Bool) {
        do {
            if ligar { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            erro = "Abrir no login: \(error.localizedDescription)"
        }
        abreNoLogin = SMAppService.mainApp.status == .enabled
    }

    func conferirCalendario() {
        let atual = AgendaDoMac.acesso()
        guard atual != calendario else { return }
        calendario = atual
        Task { await indexar() }
    }

    func permitirCalendario() {
        Task {
            erroDasFontes = nil
            do { try await AgendaDoMac.pedir() } catch { erroDasFontes = "\(error)" }
            conferirCalendario()
        }
    }

    func conectarGmail(_ arquivo: Result<URL, any Error>) {
        entrarNoGmail { abrir in
            let arquivo = try arquivo.get()
            let liberado = arquivo.startAccessingSecurityScopedResource()
            defer { if liberado { arquivo.stopAccessingSecurityScopedResource() } }
            _ = try await ContasGmail.conectar(json: Data(contentsOf: arquivo), abrir: abrir)
        }
    }

    func reconectarGmail(_ conta: ContaDoGmail) { entrarNoGmail { try await ContasGmail.reconectar(conta.id, abrir: $0) } }

    func cancelarLogin() { login?.cancel() }

    private func entrarNoGmail(_ entrar: @escaping @Sendable (@escaping @Sendable (URL) async -> Void) async throws -> Void) {
        guard !conectando else { return }
        conectando = true
        erroDoGmail = nil
        login = Task {
            do {
                try await entrar { url in _ = await MainActor.run { NSWorkspace.shared.open(url) } }
            } catch is CancellationError {
            } catch {
                erroDoGmail = "\(error)"
            }
            conectando = false
            NSApplication.shared.virParaFrente()
            conferirContas(falhas: [])
            await indexar()
        }
    }

    func desconectarGmail(_ conta: ContaDoGmail) {
        guard !desconectando, let excluidas = pastasExcluidas else { return }
        desconectando = true
        erroDoGmail = nil
        Task {
            // Uma passada em andamento gravaria de novo o que está sendo apagado.
            passada?.cancel()
            _ = await passada?.result
            do {
                let revogado = try await Task.detached {
                    try await ContasGmail.desconectar(conta.id, indice: ConhecimentoLocal(pastasExcluidas: excluidas).indice)
                }.value
                if !revogado { erroDoGmail = "Os e-mails foram apagados deste Mac, mas o Google não confirmou a saída. Remova o acesso em myaccount.google.com/connections." }
            } catch {
                erroDoGmail = "Não deu para desconectar: \(error)"
            }
            desconectando = false
            conferirContas(falhas: [])
            await indexar()
        }
    }

    func sair() {
        Task {
            religador?.cancel()
            // Uma rotina interrompida aqui não conta: ela roda de novo quando o app voltar.
            for ciclo in ciclos { ciclo.cancel() }
            acordar()
            for ciclo in ciclos { await ciclo.value }
            await conversas.encerrar()
            await motor?.encerrar()
            await motorDaPersonalidade?.encerrar()
            await codex?.encerrar()
            NSApplication.shared.terminate(nil)
        }
    }

    // MARK: Ciclo

    /// Monta o agente e as conversas com os ajustes do disco: ao abrir o app e sempre que uma conexão muda.
    func religar() {
        mudou = true
        guard religador == nil else { return }
        religador = Task {
            while mudou, !Task.isCancelled {
                mudou = false
                if agente != nil {
                    // Vários cliques seguidos, como ao marcar repositórios, viram uma volta só.
                    try? await Task.sleep(for: .seconds(1))
                    if mudou { continue }
                    religando = true
                    await desligar()
                }
                if !Task.isCancelled { await ligar() }
                religando = false
            }
            religador = nil
        }
    }

    /// Espera o que está em andamento: mudar um ajuste não pode custar uma tarefa, uma resposta nem uma rotina.
    private func desligar() async {
        while let agente, await !agente.desligar(), !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
        while !Task.isCancelled {
            if rodando == nil, !iniciativa.pensando, consolidando == nil, await conversas.desligar() { break }
            try? await Task.sleep(for: .seconds(1))
        }
        // O app está fechando, e quem encerra é o `sair`.
        guard !Task.isCancelled else { return }
        let antigas = ciclos + companhia
        (ciclos, companhia) = ([], [])
        for tarefa in antigas { tarefa.cancel() }
        acordar()
        for tarefa in antigas { await tarefa.value }
        await motor?.encerrar()
        await codex?.encerrar()
        (agente, aprovacoes, motor, codex) = (nil, nil, nil, nil)
        // O atendente fica: o próximo herda dele as leituras.
        (consolidador, lapidador, motorDaPersonalidade) = (nil, nil, nil)
        (porteiro, agendador, iniciador, ajustesDaIniciativa) = (nil, nil, nil, nil)
        (liberadas, rotinas, pedidos) = ([], [], [])
        (erroDasPermissoes, erroDasRotinas, erroDaIniciativa) = (nil, nil, nil)
    }

    private func ligar() async {
        erro = nil
        conexoes.ler()
        do {
            // Ciclo próprio: uma tarefa demorada não atrasa a memória, e pausar o agente não a para.
            let ajustes = try Configuracao.carregar()
            let primeira = pastasExcluidas == nil
            pastasExcluidas = ajustes.conhecimento?.pastasExcluidas ?? []
            if primeira {
                Task {
                    while !Task.isCancelled {
                        await indexar()
                        try? await Task.sleep(for: .seconds(max(1, ajustes.intervaloEmMinutos) * 60))
                    }
                }
            }
            defer { preparo = nil }
            var configuracao = try await Configuracao.preparar { passo in Task { @MainActor in self.preparo = passo } }
            configuracao.acharCodex()
            conexoes.configuracao = configuracao
            let intervalo = Duration.seconds(max(1, configuracao.intervaloEmMinutos) * 60)
            tarefasPorDia = configuracao.limites.tarefasPorDia
            let motor = configuracao.motor
            let codex = configuracao.codex
            let aprovacoes = FilaDeAprovacoes { pedidos in Task { @MainActor in self.receber(pedidos) } }
            let agente = try Agente(
                fonte: configuracao.fonte, triador: TriadorComReserva(modelo: TriadorApple()), motor: motor,
                oficina: configuracao.oficina, aprovador: aprovacoes, memoria: configuracao.memoria,
                limites: configuracao.limites,
                buscador: BuscaSobDemanda(pastasExcluidas: configuracao.conhecimento?.pastasExcluidas ?? []),
                subagentes: configuracao.equipe(claude: motor, codex: codex),
                // Só o trabalho: o PR pode ser público.
                perfil: { [caderno] in await caderno.texto(para: .tarefa) },
                aoMudar: { estado in Task { @MainActor in self.receber(estado) } }
            )
            self.motor = motor
            self.codex = codex
            self.aprovacoes = aprovacoes
            self.agente = agente
            let excluidas = configuracao.conhecimento?.pastasExcluidas ?? []
            let mac = configuracao.acessoAoMac(aprovador: aprovacoes)
            if let porteiro = mac?.porteiro {
                self.porteiro = porteiro
                companhia.append(Task { for await novas in porteiro.mudancas { self.liberadas = novas } })
            }
            agendador = configuracao.agendador(notificar: { [avisos] in await avisos.lembrar(titulo: $0, texto: $1) })
            limitesDasRotinas = configuracao.limitesDasRotinas
            let consultas = Consultas(
                buscador: BuscaSobDemanda(pastasExcluidas: excluidas), escopo: { await ProjetosLocais(excluidas: excluidas).escopo(citado: $0) },
                estadoDoAgente: { await agente.estado }
            )
            let pasta = try Configuracao.pastaDoChat()
            // Sem o login, o Claude tentaria pesquisar e falharia toda vez.
            let daBusca = Conexoes.chatgptLigado ? codex : nil
            let anterior = self.atendente
            let atendente = Atendente(
                // Motor próprio: não disputa a conexão com uma tarefa do agente.
                motor: configuracao.motorDoChat, consultas: consultas, arquivo: configuracao.chats,
                repositorios: configuracao.repositorios, pasta: pasta,
                criarTarefa: { evento in
                    try await agente.pedir(evento)
                    Task { @MainActor in await self.passar() }
                },
                caderno: caderno, personalidade: personalidade, aprendiz: AprendizApple(), mac: mac,
                navegador: configuracao.navegador(codex: daBusca), agendador: agendador,
                // Uma aprovação espera até 5 minutos, e uma resposta pode pedir mais de uma.
                prazo: mac == nil ? .seconds(300) : .seconds(1_200), leituras: await anterior?.leiturasGuardadas ?? [:],
                aoDescansar: { [weak self] in await self?.consolidar() }
            )
            self.atendente = atendente
            conversas.ligar(atendente)

            let motorDaPersonalidade = configuracao.motorDaPersonalidade
            let arquivoDoConsolidador = configuracao.arquivoDoConsolidador
            self.motorDaPersonalidade = motorDaPersonalidade
            self.arquivoDoConsolidador = arquivoDoConsolidador
            consolidador = Consolidador(
                motor: motorDaPersonalidade, caderno: caderno, arquivo: arquivoDoConsolidador, pasta: pasta,
                conversas: { await atendente.conversas() },
                leituras: { await atendente.leituras(de: $0) },
                descartarLeituras: { await atendente.descartarLeituras($0) },
                habilitado: { [configuracao] in configuracao.atualizarMemoria }
            )
            lapidador = Lapidador(
                motor: motorDaPersonalidade, personalidade: personalidade, arquivo: arquivoDoConsolidador, pasta: pasta,
                conversas: { await atendente.conversas() },
                habilitado: { [configuracao] in configuracao.mudarAlma },
                intervaloEmHoras: { [configuracao] in configuracao.intervaloDaAlmaEmHoras }
            )
            // Ao religar, a conversa ainda pode estar no meio: quem consolida é o descanso.
            if anterior == nil { Task { await self.consolidar() } }

            if let agendador, let mac {
                let preparador = Preparador(
                    motor: configuracao.motorDoAssistente, consultas: consultas, navegador: configuracao.navegador(codex: daBusca, comTeto: true),
                    porteiro: mac.porteiro, caderno: caderno, personalidade: personalidade, pasta: pasta
                )
                prepararIniciativa(configuracao, preparador, agendador, agente)
                rodarRotinas(agendador, ExecutorDeRotina(preparador: preparador), atendente)
            }
            // Sem isto o macOS adormece apps sem janela (App Nap). O Mac continua podendo dormir.
            atividade = atividade ?? ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Agente em segundo plano")
            companhia.append(Task {
                estado = await agente.estado
                while !Task.isCancelled {
                    await passar()
                    try? await Task.sleep(for: intervalo)
                }
            })
            // Você pode ter entrado ou saído por fora. Se mudou, liga de novo com ou sem a pesquisa.
            Task { await conexoes.conferirChatGPT() }
        } catch {
            erro = "\(error)"
        }
    }

    /// Lido a cada uso: uma correção vale a partir da próxima tarefa ou conversa. Nulo sem nada para contar.
    nonisolated static func perfil(para destino: Perfil.Destino) -> String? {
        let texto = (try? ConhecimentoLocal.memoria.carregar())?.texto(para: destino) ?? ""
        return texto.isEmpty ? nil : texto
    }

    private func passar() async {
        do {
            try await agente?.ciclo()
            erro = nil
        } catch {
            erro = "\(error)"
        }
    }

    private func indexar() async {
        // Quem desconecta chama de novo no fim.
        guard let excluidas = pastasExcluidas, !desconectando else { return }
        guard !indexando else { return indexarDeNovo = true }
        indexando = true
        repeat {
            indexarDeNovo = false
            await indexarUmaVez(excluidas)
        } while indexarDeNovo && !desconectando
        indexando = false
        indexado = true
    }

    private func indexarUmaVez(_ excluidas: [String]) async {
        // Antes do primeiro sim, a agenda nem é listada. Depois de um não, ela é listada vazia e esquecida.
        let agenda: [any FonteDeConhecimento] = AgendaDoMac.acesso() == .naoPerguntado ? [] : [AgendaDoMac.fonte]
        do {
            // Fora da thread da interface e com prioridade baixa: a primeira vez demora.
            let passada = Task.detached(priority: .utility) {
                let local = try ConhecimentoLocal(pastasExcluidas: excluidas, fontesDoApp: agenda + ContasGmail.fontes())
                let balanco = try await local.indexador.indexar { parcial in
                    Task { @MainActor in self.avancar(parcial) }
                }
                let dias = try await local.indice.assinaturas(fonte: FonteDeCalendario.identificador).count
                var indexadas: [String: Int] = [:]
                for conta in ContasGmail.ligadas() {
                    indexadas[conta] = try await local.indice.assinaturas(fonte: ContasGmail.nomeDaFonte(conta)).count
                }
                return Passada(balanco: balanco, total: try await local.indice.total(), diasDeAgenda: dias, indexadas: indexadas)
            }
            self.passada = passada
            let resultado = try await passada.value
            diasDeAgenda = resultado.diasDeAgenda
            conferirContas(indexadas: resultado.indexadas, falhas: resultado.balanco.falhas)
            let hora = Date().formatted(date: .omitted, time: .shortened)
            let faltam = resultado.balanco.adiadas == 0 ? "" : ", faltam \(resultado.balanco.adiadas) conversas"
            let falhas = resultado.balanco.falhas.isEmpty ? "" : ", \(resultado.balanco.falhas.count) com falha"
            conhecimento = "Memória: \(resultado.total) trechos, conferida às \(hora)\(faltam)\(falhas)"
        } catch is CancellationError {
            conhecimento = "Memória: parada para desconectar a conta"
        } catch {
            conhecimento = "Memória: \(error)"
        }
    }

    private struct Passada: Sendable {
        let balanco: Indexador.Balanco
        let total: Int
        let diasDeAgenda: Int
        let indexadas: [String: Int]
    }

    /// Sem `indexadas`, mantém a contagem da última passada.
    private func conferirContas(indexadas: [String: Int] = [:], falhas: [String]) {
        let antes = Dictionary(uniqueKeysWithValues: contas.map { ($0.id, $0) })
        contas = ContasGmail.ligadas().map { conta in
            let inicio = ContasGmail.nomeDaFonte(conta) + ": "
            return ContaDoGmail(
                id: conta, indexadas: indexadas[conta] ?? antes[conta]?.indexadas ?? 0, total: ContasGmail.conversas(conta),
                erro: falhas.first { $0.hasPrefix(inicio) }.map { String($0.dropFirst(inicio.count)) }
            )
        }
    }

    private func avancar(_ balanco: Indexador.Balanco) {
        // Um aviso atrasado não pode cobrir o resultado final.
        if indexando { conhecimento = "Memória: indexando (\(balanco.atualizadas) arquivos)" }
    }

    private func tentar(_ operacao: @escaping @Sendable (Agente) async throws -> Void) {
        guard let agente else { return }
        Task {
            do { try await operacao(agente) } catch { erro = "\(error)" }
        }
    }

    private func receber(_ novo: Estado) {
        let conhecidos = Set(estado.historico.map(\.id))
        for registro in novo.historico where !conhecidos.contains(registro.id) { avisos.enviar(registro) }
        // Uma tarefa que acabou já entra na memória.
        if novo.historico.first?.id != estado.historico.first?.id { Task { await indexar() } }
        if let pausa = novo.pausa, pausa != estado.pausa { avisos.enviar(titulo: "Agente pausado", texto: pausa) }
        estado = novo
    }

    private func receber(_ novos: [Pedido]) {
        let conhecidos = Set(pedidos.map(\.id))
        for pedido in novos where !conhecidos.contains(pedido.id) {
            // O cartão de uma conversa aparece nela. Só avisa se você não está olhando para ela.
            if pedido.conversa != nil, conversaNaFrente { continue }
            avisos.enviar(titulo: "Posso fazer isto?", texto: pedido.acao)
        }
        pedidos = novos
    }

    private var conversaNaFrente: Bool {
        NSApplication.shared.isActive && NSApplication.shared.keyWindow?.identifier?.rawValue.hasPrefix(Janela.principal) == true
    }
}
#endif
