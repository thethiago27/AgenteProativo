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
    private let anotador: (any Anotador)?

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
        aoDesfazer: @escaping @Sendable (Registro) async -> Void = { _ in },
        anotador: (any Anotador)? = nil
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
        self.anotador = anotador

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
        var trabalhou = false
        while let evento = proximo() {
            trabalhou = true
            try await trabalhar(em: evento)
        }
        if !trabalhou, !estado.fila.isEmpty {
            var campos: [String: String] = ["esperando": "\(estado.fila.count)"]
            let motivo: String
            let resultado: String
            if let pausa = estado.pausa {
                resultado = "pausa"
                motivo = pausa
            } else if let adiadoAte = estado.adiadoAte, agora() < adiadoAte {
                resultado = "adiado"
                motivo = "adiado pelo plano"
                campos["ate"] = LinhaDaTrilha.formatarDataUTC(adiadoAte)
            } else if estado.inicios.count >= limites.tarefasPorDia {
                resultado = "limite"
                motivo = "limite de \(limites.tarefasPorDia) tarefas por dia"
            } else {
                resultado = "parado"
                motivo = desligado ? "agente desligado" : "fila parada"
            }
            anotador?.decidir(
                .fila,
                "Fila com \(estado.fila.count) esperando: \(motivo)",
                resultado: resultado,
                motivo: motivo,
                campos: campos
            )
        }
        try persistir()
        if let falhaNaFonte { throw falhaNaFonte }
    }

    private func captar() async throws {
        for evento in try await fonte.buscar() where estado.vistos[evento.id] == nil {
            let (triagem, trava) = await decidir(evento)
            anotador?.decidir(
                .triagem,
                "Triagem: \(triagem.decisao.rawValue) — \(evento.titulo)",
                resultado: triagem.decisao.rawValue,
                motivo: triagem.motivo,
                campos: [
                    "repositorio": evento.repositorio.description,
                    "tipoDoEvento": evento.tipo.rawValue,
                    "titulo": evento.titulo,
                    "assunto": evento.assunto,
                    "trava": trava,
                ]
            )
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
    private func decidir(_ evento: Evento) async -> (triagem: Triagem, trava: String) {
        if !evento.autorConfiavel {
            return (Triagem(motivo: "Veio de alguém de fora. Texto de terceiros não dispara ação.", decisao: .avisar), "autor de fora")
        }
        if estado.fila.contains(where: { $0.assunto == evento.assunto }) || estado.emAndamento?.assunto == evento.assunto {
            return (Triagem(motivo: "Já está na fila.", decisao: .ignorar), "já na fila")
        }
        if (estado.tentativas[evento.assunto]?.quantas ?? 0) >= limites.tentativasPorAssunto {
            return (Triagem(motivo: "Já tentei \(limites.tentativasPorAssunto) vezes nesta semana. Preciso de você.", decisao: .avisar), "tentativas esgotadas")
        }
        do {
            return (try await triador.triar(evento), "Triador")
        } catch {
            return (Triagem(motivo: "A triagem falhou: \(error)", decisao: .avisar), "falha do Triador")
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
        let rastroDaTarefa = Rastro(origem: .tarefa, tarefa: evento.id)
        var situacaoEspecial: (situacao: String, detalhe: String, falhou: Bool)?

        await ContextoDaTrilha.$rastro.withValue(rastroDaTarefa) {
            do {
                try await executar(evento, turno: turnoDaTarefa, tentativa: quantas)
            } catch ErroDoMotor.limiteDoPlano(let ate) {
                devolver(evento)
                estado.adiadoAte = ate ?? agora().addingTimeInterval(3_600)
                situacaoEspecial = ("adiado pelo plano", "Limite do plano atingido", false)
            } catch ErroDoMotor.precisaDeVoce(let motivo) {
                devolver(evento)
                estado.pausa = motivo
                situacaoEspecial = ("pausado", motivo, true)
            } catch ErroDoMotor.falhou(let motivo) {
                registrar(evento, .falhou, motivo)
            } catch is PrazoEsgotado {
                registrar(evento, .falhou, "Passou de \(limites.minutosPorTarefa) minutos.")
            } catch {
                registrar(evento, .falhou, "\(error)")
            }
        }
        let recusas = recusasDaTarefa
        recusasDaTarefa = []
        let licoesUsadas = licoesDaTarefa
        licoesDaTarefa = []
        let foiRetirado = retirados.remove(evento.id) != nil
        let registroNovo = estado.historico.first.flatMap { $0.id != historicoAntes ? $0 : nil }
        estado.emAndamento = nil
        estado.equipe = nil
        try persistir()

        let duracao = max(0, agora().timeIntervalSince(comeco))
        var camposFim: [String: String] = [
            "titulo": evento.titulo,
            "repositorio": evento.repositorio.description,
        ]
        let situacaoFim: String
        let detalheFim: String
        let falhouFim: Bool
        if let registroNovo {
            situacaoFim = foiRetirado ? "retirado" : registroNovo.situacao.rawValue
            detalheFim = registroNovo.detalhe
            falhouFim = registroNovo.situacao == .falhou
            if let pr = registroNovo.pullRequest {
                camposFim["pr"] = "#\(pr.numero)"
                camposFim["endereco"] = pr.url
            }
        } else if let esp = situacaoEspecial {
            situacaoFim = foiRetirado ? "retirado" : esp.situacao
            detalheFim = esp.detalhe
            falhouFim = esp.falhou
        } else {
            situacaoFim = foiRetirado ? "retirado" : "concluido"
            detalheFim = ""
            falhouFim = false
        }
        camposFim["situacao"] = situacaoFim
        if !detalheFim.isEmpty { camposFim["detalhe"] = detalheFim }
        anotador?.anotar(
            .trabalhoFim,
            "Tarefa \(situacaoFim): \(evento.titulo)",
            campos: camposFim,
            duracao: duracao,
            falhou: falhouFim,
            rastro: rastroDaTarefa
        )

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

    private func executar(_ evento: Evento, turno: UUID, tentativa: Int) async throws {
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

            let lembrancas = await lembrar(evento)
            anotador?.anotar(
                .trabalhoInicio,
                "Tarefa iniciada: \(evento.titulo)",
                campos: [
                    "titulo": evento.titulo,
                    "evento": evento.id,
                    "repositorio": evento.repositorio.description,
                    "tentativa": "\(tentativa)",
                    "limite": "\(limites.tentativasPorAssunto)",
                    "licoes": "\(identidadesIncluidas.count)",
                    "lembrancas": "\(lembrancas.count)",
                ]
            )

            let instrucoes = Instrucoes.montar(
                para: evento, lembrancas: lembrancas, perfil: await perfil(),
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
        let equipe = Equipe(subagentes, pasta: pasta, repositorio: evento.repositorio, licoesIncluidas: licoesIncluidas, anotador: anotador) { acao, quem in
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
        guard !arquivos.isEmpty else {
            anotador?.decidir(
                .publicacao,
                "Publicação: sem mudança (\(evento.titulo))",
                resultado: "semMudanca",
                campos: ["arquivos": ""]
            )
            return registrar(evento, .semMudanca, resumo)
        }

        let veredito = politica.avaliarPublicacao(arquivos)
        let vereditoTexto = Self.textoDoVeredito(veredito).nome
        let listaArquivos = arquivos.joined(separator: ", ")
        guard await resolver(veredito, evento: evento, acao: "Publicar \(listaArquivos)", assinatura: nil) else {
            anotador?.decidir(
                .publicacao,
                "Publicação recusada: \(listaArquivos)",
                resultado: "recusada",
                campos: ["arquivos": listaArquivos, "veredito": vereditoTexto]
            )
            return registrar(evento, .falhou, "Não publiquei a mudança. \(resumo)")
        }
        let pullRequest = try await oficina.publicar(bancada, evento: evento, resumo: resumo)
        anotador?.decidir(
            .publicacao,
            "PR #\(pullRequest.numero) publicado",
            resultado: "publicado",
            campos: [
                "arquivos": listaArquivos,
                "veredito": vereditoTexto,
                "pr": "#\(pullRequest.numero)",
                "endereco": pullRequest.url,
            ]
        )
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
        let aprovacoes = assinatura.map { estado.confianca[$0] ?? 0 } ?? 0
        let (nomeVeredito, motivoVeredito) = Self.textoDoVeredito(veredito)
        var campos: [String: String] = [
            "acao": acao,
            "veredito": nomeVeredito,
            "aprovacoes": "\(aprovacoes)",
        ]
        if let quem { campos["quem"] = quem.rotulo }

        let permitido: Bool
        switch veredito {
        case .permitir:
            permitido = true
        case .negar:
            permitido = false
        case .perguntar(let motivo):
            let pedido = Pedido(repositorio: evento.repositorio, tarefa: evento.titulo, acao: acao, motivo: motivo, quem: quem?.rotulo)
            let resposta = await aprovador.pedir(pedido)
            let respostaTexto: String
            switch resposta {
            case .aprovado: respostaTexto = "aprovado"
            case .recusado: respostaTexto = "recusado"
            case .semResposta: respostaTexto = "semResposta"
            }
            campos["resposta"] = respostaTexto
            if resposta == .recusado { recusasDaTarefa.append(acao) }
            if let assinatura {
                switch resposta {
                case .aprovado: estado.confianca[assinatura, default: 0] += 1
                case .recusado: estado.confianca[assinatura] = nil
                case .semResposta: break
                }
            }
            permitido = resposta == .aprovado
        }
        anotador?.decidir(
            .autonomia,
            "Autonomia (\(nomeVeredito)): \(acao) → \(permitido ? "permitida" : "negada")",
            resultado: permitido ? "permitida" : "negada",
            motivo: motivoVeredito,
            campos: campos
        )
        return permitido
    }

    private static func textoDoVeredito(_ veredito: Veredito) -> (nome: String, motivo: String?) {
        switch veredito {
        case .permitir: ("permitir", nil)
        case .negar(let m): ("negar", m)
        case .perguntar(let m): ("perguntar", m)
        }
    }

    // MARK: Controles

    /// Põe na fila o que você confirmou, sem triagem. Daí em diante vale tudo que vale para qualquer tarefa.
    public func pedir(_ evento: Evento) throws {
        let conhecidos = estado.fila.map(\.id) + estado.historico.map(\.evento.id) + [estado.emAndamento?.id].compactMap(\.self)
        retirados.remove(evento.id)
        guard !conhecidos.contains(evento.id) else {
            anotador?.decidir(.controle, "Pedido ignorado (já conhecido): \(evento.titulo)", resultado: "ignorado", campos: ["pedido": "pedir", "efeito": "já conhecido", "evento": evento.id])
            return
        }
        estado.fila.append(evento)
        try persistir()
        anotador?.decidir(.controle, "Tarefa enfileirada: \(evento.titulo)", resultado: "enfileirado", campos: ["pedido": "pedir", "efeito": "enfileirado", "evento": evento.id])
    }

    /// Tira da fila as tarefas de um plano cancelado ou pausado. A que já está em andamento termina.
    public func retirar(_ ids: Set<Evento.ID>) throws {
        var efeito: [String] = []
        if let atual = estado.emAndamento?.id, ids.contains(atual) {
            retirados.insert(atual)
            efeito.append("em andamento marcada")
        }
        let removidas = estado.fila.count { ids.contains($0.id) }
        if removidas > 0 {
            estado.fila.removeAll { ids.contains($0.id) }
            try persistir()
            efeito.append("\(removidas) removida(s) da fila")
        }
        let resumoEfeito = efeito.isEmpty ? "nenhuma encontrada" : efeito.joined(separator: ", ")
        anotador?.decidir(.controle, "Retirar tarefas: \(resumoEfeito)", resultado: resumoEfeito, campos: ["pedido": "retirar", "efeito": resumoEfeito])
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
        anotador?.decidir(.controle, "Agente pausado", resultado: "pausado", campos: ["pedido": "pausar", "efeito": "pausado"])
    }

    public func retomar() throws {
        estado.pausa = nil
        estado.adiadoAte = nil
        try persistir()
        anotador?.decidir(.controle, "Agente retomado", resultado: "retomado", campos: ["pedido": "retomar", "efeito": "retomado"])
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
        anotador?.decidir(.controle, "PR #\(pullRequest.numero) desfeito", resultado: "desfeito", campos: ["pedido": "desfazer", "efeito": "PR #\(pullRequest.numero) fechado"])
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
