import Dominio
import Foundation

public struct Limites: Codable, Hashable, Sendable {
    public var tarefasPorDia = 6
    public var minutosPorTarefa = 20
    public var tentativasPorAssunto = 2

    public init() {}
}

/// O ciclo do agente: captar, triar, enfileirar, executar, publicar.
///
/// O estado é salvo a cada transição. Se o app cair no meio de uma tarefa, ela volta para a
/// fila no próximo início, e a contagem de tentativas impede repetição infinita.
public actor Agente {
    private let fonte: any FonteDeEventos
    private let triador: any Triador
    private let motor: any MotorDeAgente
    private let oficina: any Oficina
    private let aprovador: any Aprovador
    private let memoria: any Memoria
    private let buscador: (any Buscador)?
    private let subagentes: Subagentes?
    /// Só a parte de trabalho do perfil: o PR pode ser público.
    private let perfil: @Sendable () async -> String?
    /// Só a Memória de projeto do repositório da tarefa.
    private let projeto: @Sendable (Repositorio) async -> String?
    /// Seleção estruturada de Lições por escopo, assunto e orçamento (Req 13, 16).
    private let selecionarLicoes: (@Sendable (Repositorio, String) async -> [LicaoEscolhida])?
    private let registroDeExposicoes: RegistroDeExposicoes?
    private let politica: PoliticaDeAutonomia
    private let limites: Limites
    private let agora: @Sendable () -> Date
    private let aoMudar: @Sendable (Estado) -> Void
    private let aoTerminar: @Sendable (Registro, [String]) async -> Void
    private let aoDesfazer: @Sendable (Registro) async -> Void

    public private(set) var estado: Estado
    private var rodando = false
    /// Outro agente vai tomar o lugar deste.
    private var desligado = false
    /// Ações recusadas pela pessoa durante a tarefa em andamento.
    private var recusasDaTarefa: [String] = []
    /// As Lições que a tarefa em andamento recebeu. Ficam aqui para contar também quando ela falha.
    private var licoesDaTarefa: [IdentidadeDaLicao] = []
    /// Quando a tarefa em andamento começou, para o Registro dela.
    private var comecoDaTarefa: Date?
    /// Tarefas em andamento de um plano parado: terminam, mas não voltam para a fila.
    private var retirados: Set<Evento.ID> = []

    public init(
        fonte: any FonteDeEventos, triador: any Triador, motor: any MotorDeAgente, oficina: any Oficina,
        aprovador: any Aprovador, memoria: any Memoria, politica: PoliticaDeAutonomia = .init(),
        limites: Limites = .init(), buscador: (any Buscador)? = nil, subagentes: Subagentes? = nil,
        perfil: @escaping @Sendable () async -> String? = { nil },
        projeto: @escaping @Sendable (Repositorio) async -> String? = { _ in nil },
        selecionarLicoes: (@Sendable (Repositorio, String) async -> [LicaoEscolhida])? = nil,
        registroDeExposicoes: RegistroDeExposicoes? = nil,
        agora: @escaping @Sendable () -> Date = { Date() },
        aoMudar: @escaping @Sendable (Estado) -> Void = { _ in },
        aoTerminar: @escaping @Sendable (Registro, [String]) async -> Void = { _, _ in },
        aoDesfazer: @escaping @Sendable (Registro) async -> Void = { _ in }
    ) throws {
        self.fonte = fonte
        self.triador = triador
        self.motor = motor
        self.oficina = oficina
        self.aprovador = aprovador
        self.memoria = memoria
        self.buscador = buscador
        self.subagentes = subagentes
        self.perfil = perfil
        self.projeto = projeto
        self.selecionarLicoes = selecionarLicoes
        self.registroDeExposicoes = registroDeExposicoes
        self.politica = politica
        self.limites = limites
        self.agora = agora
        self.aoMudar = aoMudar
        self.aoTerminar = aoTerminar
        self.aoDesfazer = aoDesfazer

        var inicial = try memoria.carregar()
        if let interrompida = inicial.emAndamento {
            inicial.fila.insert(interrompida, at: 0)
            inicial.emAndamento = nil
        }
        inicial.equipe = nil
        estado = inicial
    }

    // MARK: Ciclo

    /// Uma passada completa. Chamadas sobrepostas são ignoradas.
    public func ciclo() async throws {
        guard !rodando, !desligado, estado.pausa == nil else { return }
        rodando = true
        defer { rodando = false }

        estado.podar(agora: agora())
        // Uma falha ao buscar novidades não pode travar o que já está na fila.
        var falhaNaFonte: (any Error)?
        do { try await captar() } catch { falhaNaFonte = error }
        while let evento = proximo() { try await trabalhar(em: evento) }
        try persistir()
        if let falhaNaFonte { throw falhaNaFonte }
    }

    private func captar() async throws {
        for evento in try await fonte.buscar() where estado.vistos[evento.id] == nil {
            let triagem = await decidir(evento)
            estado.vistos[evento.id] = agora()
            switch triagem.decisao {
            case .ignorar: registrar(evento, .ignorado, triagem.motivo)
            case .avisar: registrar(evento, .avisado, triagem.motivo)
            case .agir: estado.fila.append(evento)
            }
            try persistir()
        }
    }

    /// As travas vêm antes do modelo: nenhum texto de evento consegue passar por elas.
    private func decidir(_ evento: Evento) async -> Triagem {
        if !evento.autorConfiavel {
            return Triagem(motivo: "Veio de alguém de fora. Texto de terceiros não dispara ação.", decisao: .avisar)
        }
        if estado.fila.contains(where: { $0.assunto == evento.assunto }) || estado.emAndamento?.assunto == evento.assunto {
            return Triagem(motivo: "Já está na fila.", decisao: .ignorar)
        }
        if (estado.tentativas[evento.assunto]?.quantas ?? 0) >= limites.tentativasPorAssunto {
            return Triagem(motivo: "Já tentei \(limites.tentativasPorAssunto) vezes nesta semana. Preciso de você.", decisao: .avisar)
        }
        do {
            return try await triador.triar(evento)
        } catch {
            return Triagem(motivo: "A triagem falhou: \(error)", decisao: .avisar)
        }
    }

    private func proximo() -> Evento? {
        guard !desligado, estado.pausa == nil, !estado.fila.isEmpty else { return nil }
        if let adiadoAte = estado.adiadoAte {
            guard agora() >= adiadoAte else { return nil }
            estado.adiadoAte = nil
        }
        estado.podar(agora: agora())
        guard estado.inicios.count < limites.tarefasPorDia else { return nil }
        return estado.fila.removeFirst()
    }

    private func trabalhar(em evento: Evento) async throws {
        let quantas = (estado.tentativas[evento.assunto]?.quantas ?? 0) + 1
        guard quantas <= limites.tentativasPorAssunto else {
            registrar(evento, .falhou, "Interrompida \(limites.tentativasPorAssunto) vezes. Desisti.")
            return try persistir()
        }
        estado.emAndamento = evento
        recusasDaTarefa = []
        licoesDaTarefa = []
        estado.tentativas[evento.assunto] = Tentativas(quantas: quantas, ultima: agora())
        let comeco = agora()
        estado.inicios.append(comeco)
        comecoDaTarefa = comeco
        try persistir()

        let historicoAntes = estado.historico.first?.id
        let turnoDaTarefa = UUID()
        do {
            try await executar(evento, turno: turnoDaTarefa)
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            devolver(evento)
            estado.adiadoAte = ate ?? agora().addingTimeInterval(3_600)
        } catch ErroDoMotor.precisaDeVoce(let motivo) {
            devolver(evento)
            estado.pausa = motivo
        } catch ErroDoMotor.falhou(let motivo) {
            registrar(evento, .falhou, motivo)
        } catch is PrazoEsgotado {
            registrar(evento, .falhou, "Passou de \(limites.minutosPorTarefa) minutos.")
        } catch {
            registrar(evento, .falhou, "\(error)")
        }
        let recusas = recusasDaTarefa
        recusasDaTarefa = []
        let licoesUsadas = licoesDaTarefa
        licoesDaTarefa = []
        retirados.remove(evento.id)
        let registroNovo = estado.historico.first.flatMap { $0.id != historicoAntes ? $0 : nil }
        estado.emAndamento = nil
        estado.equipe = nil
        try persistir()
        if let registroNovo {
            if !licoesUsadas.isEmpty {
                try? await registroDeExposicoes?.registrarResultado(
                    identidades: licoesUsadas, projeto: evento.repositorio,
                    turno: turnoDaTarefa, registro: registroNovo.id, situacao: registroNovo.situacao
                )
            }
            await aoTerminar(registroNovo, recusas)
        }
    }

    private func executar(_ evento: Evento, turno: UUID) async throws {
        let bancada = try await oficina.preparar(evento)
        var identidadesIncluidas: [IdentidadeDaLicao] = []
        var textosIncluidos: [String] = []
        do {
            let textoProjeto: String?
            if let selecionarLicoes {
                let assunto = "\(evento.titulo)\n\(evento.detalhe.prefix(800))"
                let escolhidas = await selecionarLicoes(evento.repositorio, assunto)
                let incluidas = escolhidas.filter(\.incluida)
                identidadesIncluidas = incluidas.map(\.identidade)
                licoesDaTarefa = identidadesIncluidas
                textosIncluidos = incluidas.map(\.texto)
                if incluidas.isEmpty {
                    textoProjeto = nil
                } else {
                    textoProjeto = incluidas.map { "- \($0.texto)" }.joined(separator: "\n")
                    for item in incluidas {
                        try? await registroDeExposicoes?.registrarInclusao(
                            identidade: item.identidade, projeto: evento.repositorio,
                            canal: .tarefa, turno: turno, motivo: item.motivo
                        )
                    }
                }
            } else {
                textoProjeto = await projeto(evento.repositorio)
            }

            let instrucoes = Instrucoes.montar(
                para: evento, lembrancas: await lembrar(evento), perfil: await perfil(),
                projeto: textoProjeto, comEquipe: subagentes != nil
            )
            let resumo = try await comEquipe(evento, pasta: bancada.pasta, licoesIncluidas: textosIncluidos) { equipe in
                let tarefa = Tarefa(instrucoes: instrucoes, pasta: bancada.pasta, equipe: equipe, repositorio: evento.repositorio)
                let saida = try await comPrazo(.seconds(self.limites.minutosPorTarefa * 60)) { [motor = self.motor] in
                    try await motor.executar(tarefa) { acao in
                        if case .edicao = acao { await equipe?.esperarEditor() }
                        return await self.autorizar(acao, evento: evento, pasta: bancada.pasta)
                    }
                }
                for id in identidadesIncluidas {
                    try? await self.registroDeExposicoes?.registrarEnvioConfirmado(
                        identidade: id, projeto: evento.repositorio, canal: .tarefa,
                        turno: turno, motivo: "pedido enviado ao adaptador"
                    )
                }
                return saida
            }
            try await concluir(evento, bancada: bancada, resumo: resumo)
        } catch {
            await oficina.descartar(bancada)
            throw error
        }
        await oficina.descartar(bancada)
    }

    /// Dá uma equipe à tarefa e garante que ninguém continue mexendo na pasta depois dela.
    private func comEquipe(
        _ evento: Evento, pasta: URL, licoesIncluidas: [String] = [],
        _ operacao: (Equipe?) async throws -> String
    ) async throws -> String {
        guard let subagentes else { return try await operacao(nil) }
        let equipe = Equipe(subagentes, pasta: pasta, repositorio: evento.repositorio, licoesIncluidas: licoesIncluidas) { acao, quem in
            await self.autorizar(acao, evento: evento, pasta: pasta, quem: quem)
        }
        let espelho = Task { for await retratos in equipe.mudancas { self.mostrar(retratos) } }
        let resultado: Result<String, any Error>
        do { resultado = .success(try await operacao(equipe)) } catch { resultado = .failure(error) }
        let pendencia = await equipe.encerrar()
        await espelho.value
        let resumo = try resultado.get()
        if let pendencia { throw ErroDoMotor.falhou(pendencia) }
        return resumo
    }

    private func mostrar(_ retratos: [Subagente]) {
        estado.equipe = retratos.isEmpty ? nil : retratos
        aoMudar(estado)
    }

    /// Só o que é deste repositório: o que se sabe de outro projeto não pode parar num PR daqui.
    /// Uma falha na memória não impede a tarefa.
    private func lembrar(_ evento: Evento) async -> [Trecho] {
        guard let buscador else { return [] }
        let consulta = "\(evento.titulo)\n\(evento.detalhe.prefix(800))"
        let filtro = Filtro(escopos: [evento.repositorio.description.lowercased()])
        return (try? await buscador.buscar(consulta, filtro: filtro, limite: 5))?.map(\.trecho) ?? []
    }

    private func concluir(_ evento: Evento, bancada: Bancada, resumo: String) async throws {
        let arquivos = try await oficina.arquivosAlterados(em: bancada)
        guard !arquivos.isEmpty else { return registrar(evento, .semMudanca, resumo) }

        let veredito = politica.avaliarPublicacao(arquivos)
        guard await resolver(veredito, evento: evento, acao: "Publicar \(arquivos.joined(separator: ", "))", assinatura: nil) else {
            return registrar(evento, .falhou, "Não publiquei a mudança. \(resumo)")
        }
        let pullRequest = try await oficina.publicar(bancada, evento: evento, resumo: resumo)
        registrar(evento, .publicado, resumo, pullRequest)
    }

    // MARK: Autonomia

    private func autorizar(_ acao: Acao, evento: Evento, pasta: URL, quem: Subagente? = nil) async -> Bool {
        let assinatura = "\(evento.repositorio)|\(acao.assinatura)"
        let veredito = politica.avaliar(acao, pasta: pasta, aprovacoes: estado.confianca[assinatura] ?? 0)
        return await resolver(veredito, evento: evento, acao: acao.descricao, assinatura: assinatura, quem: quem)
    }

    private func resolver(
        _ veredito: Veredito, evento: Evento, acao: String, assinatura: String?, quem: Subagente? = nil
    ) async -> Bool {
        switch veredito {
        case .permitir: return true
        case .negar: return false
        case .perguntar(let motivo):
            let pedido = Pedido(repositorio: evento.repositorio, tarefa: evento.titulo, acao: acao, motivo: motivo, quem: quem?.rotulo)
            let resposta = await aprovador.pedir(pedido)
            if resposta == .recusado { recusasDaTarefa.append(acao) }
            if let assinatura {
                switch resposta {
                case .aprovado: estado.confianca[assinatura, default: 0] += 1
                case .recusado: estado.confianca[assinatura] = nil
                case .semResposta: break
                }
            }
            return resposta == .aprovado
        }
    }

    // MARK: Controles

    /// Põe na fila o que você confirmou, sem triagem. Daí em diante vale tudo que vale para qualquer tarefa.
    public func pedir(_ evento: Evento) throws {
        let conhecidos = estado.fila.map(\.id) + estado.historico.map(\.evento.id) + [estado.emAndamento?.id].compactMap(\.self)
        retirados.remove(evento.id)
        guard !conhecidos.contains(evento.id) else { return }
        estado.fila.append(evento)
        try persistir()
    }

    /// Tira da fila as tarefas de um plano cancelado ou pausado. A que já está em andamento termina.
    public func retirar(_ ids: Set<Evento.ID>) throws {
        if let atual = estado.emAndamento?.id, ids.contains(atual) { retirados.insert(atual) }
        guard estado.fila.contains(where: { ids.contains($0.id) }) else { return }
        estado.fila.removeAll { ids.contains($0.id) }
        try persistir()
    }

    /// Para trocar este agente por outro, com ajustes novos: termina a tarefa em andamento e não começa mais nenhuma. Falso
    /// enquanto ela não acaba. A fila fica no disco, para o próximo.
    public func desligar() -> Bool {
        desligado = true
        return !rodando
    }

    public func pausar() throws {
        estado.pausa = "Pausado por você"
        try persistir()
    }

    public func retomar() throws {
        estado.pausa = nil
        estado.adiadoAte = nil
        try persistir()
    }

    /// Fecha o PR e apaga o branch que o agente criou.
    public func desfazer(_ id: Registro.ID) async throws {
        guard let registro = estado.historico.first(where: { $0.id == id }), registro.situacao == .publicado,
              let pullRequest = registro.pullRequest
        else { return }
        try await oficina.desfazer(pullRequest, em: registro.evento.repositorio)
        var desfeitoRegistro: Registro?
        if let posicao = estado.historico.firstIndex(where: { $0.id == id }) {
            estado.historico[posicao].situacao = .desfeito
            desfeitoRegistro = estado.historico[posicao]
        }
        try persistir()
        if let desfeitoRegistro { await aoDesfazer(desfeitoRegistro) }
    }

    // MARK: Estado

    /// Recoloca no início da fila sem gastar tentativa nem vaga do dia.
    private func devolver(_ evento: Evento) {
        if !retirados.contains(evento.id) { estado.fila.insert(evento, at: 0) }
        estado.tentativas[evento.assunto]?.quantas -= 1
        _ = estado.inicios.popLast()
    }

    private func registrar(_ evento: Evento, _ situacao: Situacao, _ detalhe: String, _ pullRequest: PullRequest? = nil) {
        let daTarefa = estado.emAndamento?.id == evento.id
        let registro = Registro(
            quando: agora(), evento: evento, situacao: situacao, detalhe: detalhe, pullRequest: pullRequest,
            subagentes: daTarefa ? estado.equipe : nil, iniciado: daTarefa ? comecoDaTarefa : nil
        )
        estado.historico.insert(registro, at: 0)
    }

    private func persistir() throws {
        try memoria.salvar(estado)
        aoMudar(estado)
    }
}
