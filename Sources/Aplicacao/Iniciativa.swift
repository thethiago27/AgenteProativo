import Dominio
import Foundation

/// Onde a iniciativa guarda o que lembra.
public protocol ArquivoDaIniciativa: Sendable {
    /// Desligada e vazia quando ainda não há nada.
    func carregar() throws -> MemoriaDaIniciativa
    func salvar(_ memoria: MemoriaDaIniciativa) throws
}

/// De tempos em tempos, olha o que mudou, roda os Momentos ligados e decide se chama a pessoa.
///
/// Quem a acorda é o app, no mesmo ciclo dos alertas e das pesquisas: assim as duas nunca usam o Claude ao mesmo tempo.
public actor Iniciativa {
    public struct Retrato: Hashable, Sendable {
        public var memoria = MemoriaDaIniciativa()
        public var pensando = false
        public var preferencias: Preferencias = Preferencias.calcular([], desde: nil, agora: Date(timeIntervalSince1970: 0))
        public init() {}
    }

    /// O que o revisor sabe do que você quer. É fixo por Momento: ninguém escreveu nada, e o que ele leu não pode ir junto.
    static let intencao = "Olhe o que mudou no meu dia e prepare algo que me ajude, como uma pesquisa sobre um compromisso ou sobre o meu trabalho."
    /// Quanto esperar pelo plano quando ninguém diz quando ele renova.
    static let esperaPeloPlano: TimeInterval = 3_600
    /// Quantas tentativas por ocorrência antes de desistir e gastar o horário.
    static let tentativasPorOcorrencia = 2
    /// Quanto tempo uma série de reuniões fica silenciada depois de duas recusas seguidas.
    static let diasDeSilencioDeSerie: TimeInterval = 30 * 86_400

    static let momentosComHorario: [Momento] = [.manha, .fimDoDia, .semana]

    public static func intencao(de momento: Momento) -> String {
        switch momento {
        case .livre: Self.intencao
        case .manha: "Monte o resumo da manhã com a agenda do dia, as pendências, os PRs esperando revisão e as entregas do agente."
        case .reuniao: "Prepare a reunião que vai começar, reunindo decisões anteriores, e-mails relacionados e pendências."
        case .fimDoDia: "Monte o fechamento do dia com entregas, decisões e pendências para amanhã."
        case .semana: "Monte a revisão da semana com objetivos, horas em compromissos, pendências e padrões repetidos."
        }
    }

    private static func assuntoFixo(de momento: Momento) -> Assunto? {
        switch momento {
        case .livre: nil
        case .manha, .fimDoDia: .agenda
        case .reuniao: .reuniao
        case .semana: .objetivo
        }
    }

    private let arquivo: any ArquivoDaIniciativa
    private let ajustes: AjustesDaIniciativa
    private let ajustesDosMomentos: AjustesDosMomentos
    private let seguimentoEmDias: Int
    private let fontes: FontesDoPanorama
    private let preparador: Preparador
    /// Sem ele, ela não propõe rotinas.
    private let agendador: Agendador?
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let anotador: (any Anotador)?

    /// Nula até a primeira leitura que der certo.
    private var memoria: MemoriaDaIniciativa?
    private var pensando = false
    /// Só na memória: ao reabrir o app, não custa conferir o plano de novo.
    private var adiadaAte: Date?

    public nonisolated let mudancas: AsyncStream<Retrato>
    private let avisar: AsyncStream<Retrato>.Continuation

    public init(
        arquivo: any ArquivoDaIniciativa,
        ajustes: AjustesDaIniciativa,
        ajustesDosMomentos: AjustesDosMomentos = AjustesDosMomentos(),
        seguimentoEmDias: Int = 3,
        fontes: FontesDoPanorama,
        preparador: Preparador,
        agendador: Agendador? = nil,
        agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        anotador: (any Anotador)? = nil
    ) {
        self.arquivo = arquivo
        self.ajustes = ajustes
        self.ajustesDosMomentos = ajustesDosMomentos
        self.seguimentoEmDias = max(1, seguimentoEmDias)
        self.fontes = fontes
        self.preparador = preparador
        self.agendador = agendador
        self.agora = agora
        self.fuso = fuso
        self.anotador = anotador
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Um arquivo estragado é um erro, e não uma memória vazia: gravar por cima apagaria o que você dispensou.
    @discardableResult
    public func ler() throws -> MemoriaDaIniciativa {
        if let memoria { return memoria }
        let lida = try arquivo.carregar()
        memoria = lida
        publicar()
        return lida
    }

    private func publicar() {
        let atual = memoria ?? MemoriaDaIniciativa()
        var retrato = Retrato()
        retrato.memoria = atual
        retrato.pensando = pensando
        retrato.preferencias = Preferencias.calcular(atual.chamadas, desde: atual.aprendizadoDesde, agora: agora(), fuso: fuso())
        avisar.yield(retrato)
    }

    // MARK: Para você

    public func ligar(_ sim: Bool) throws {
        try gravar { memoria in
            memoria.ligada = sim
            memoria.falha = nil
            // Ligada agora, ela já olha.
            if sim { memoria.ultima = nil }
        }
        adiadaAte = nil
    }

    public func ligar(_ momento: Momento, _ sim: Bool) throws {
        if momento == .livre { return try ligar(sim) }
        let instante = agora()
        try gravar { memoria in
            var estado = memoria.momentos[momento] ?? EstadoDoMomento()
            estado.ligado = sim
            if sim {
                estado.ligadoEm = instante
                estado.tentativas = 0
                estado.falha = nil
                estado.motivo = nil
            }
            memoria.momentos[momento] = estado
        }
        adiadaAte = nil
    }

    /// "Agora não": na Chamada livre a mesma sugestão não volta; em preparações de reunião, 2 seguidas silenciam a série por 30 dias.
    public func dispensar(_ conversa: Chat.ID) throws {
        let instante = agora()
        try gravar { memoria in
            guard memoria.dispensar(conversa) else { return }
            Self.verificarSilencioDeSerie(apos: conversa, em: &memoria, agora: instante)
        }
        anotador?.anotar(
            .acao,
            "Iniciativa: Agora não",
            campos: ["reacao": "agoraNao"],
            rastro: Rastro(origem: .conversa, conversa: conversa)
        )
    }

    public func abriu(_ conversa: Chat.ID) throws {
        let instante = agora()
        try gravar { _ = $0.abriu(conversa, em: instante) }
    }

    public func respondeu(_ conversa: Chat.ID) throws {
        let instante = agora()
        try gravar { _ = $0.respondeu(conversa, em: instante) }
    }

    public func avaliar(_ conversa: Chat.ID, util: Bool) throws {
        let instante = agora()
        try gravar { memoria in
            guard memoria.avaliar(conversa, util: util) else { return }
            if !util { Self.verificarSilencioDeSerie(apos: conversa, em: &memoria, agora: instante) }
        }
        let reacao = util ? "util" : "naoAjudou"
        anotador?.anotar(
            .acao,
            "Iniciativa: \(util ? "Útil" : "Não ajudou")",
            campos: ["reacao": reacao],
            rastro: Rastro(origem: .conversa, conversa: conversa)
        )
    }

    public func esquecerAprendizado() throws {
        let instante = agora()
        try gravar { $0.aprendizadoDesde = instante }
    }

    /// Registra a recusa de um Padrão quando a pessoa descarta a Sugestão de rotina dele (Req 22.5).
    public func recusarPadrao(_ chave: String) throws {
        let limpa = chave.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpa.isEmpty else { return }
        try gravar { $0.padroesSugeridos.insert(limpa) }
    }

    public func preferencias() -> Preferencias {
        let atual = memoria ?? MemoriaDaIniciativa()
        return Preferencias.calcular(atual.chamadas, desde: atual.aprendizadoDesde, agora: agora(), fuso: fuso())
    }

    /// Se a pessoa respondeu Agora não ou Não ajudou a duas preparações seguidas do mesmo título, silencia a série por 30 dias.
    private static func verificarSilencioDeSerie(apos conversa: Chat.ID, em memoria: inout MemoriaDaIniciativa, agora: Date) {
        guard let chamada = memoria.chamadas.first(where: { $0.conversa == conversa }), chamada.momento == .reuniao else { return }
        let serie = Preparacoes.serie(chamada.titulo)
        let daSerie = memoria.chamadas
            .filter { $0.momento == .reuniao && Preparacoes.serie($0.titulo) == serie }
            .sorted { $0.quando > $1.quando }
        guard daSerie.count >= 2 else { return }
        let duasRecusas = daSerie.prefix(2).allSatisfy { item in
            item.dispensada || item.avaliacao == false
        }
        if duasRecusas {
            memoria.seriesSilenciadas[serie] = agora.addingTimeInterval(Self.diasDeSilencioDeSerie)
        }
    }

    private func gravar(_ mudanca: (inout MemoriaDaIniciativa) -> Void) throws {
        var nova = try ler()
        mudanca(&nova)
        try arquivo.salvar(nova)
        memoria = nova
        publicar()
    }

    /// Vale na memória mesmo sem conseguir gravar: senão, com o disco cheio, ela pensaria de novo a cada minuto.
    private func anotar(_ mudanca: (inout MemoriaDaIniciativa) -> Void) {
        guard var nova = memoria else { return }
        mudanca(&nova)
        do { try arquivo.salvar(nova) } catch { nova.falha = "Não consegui gravar iniciativa.json: \(error)" }
        memoria = nova
        publicar()
    }

    // MARK: Passada

    /// Roda no máximo uma sessão nesta ordem: Momento com horário mais antigo devido, preparação de reunião, Chamada livre.
    /// Devolve quando quer passar de novo (próximo Momento, próxima preparação ou fim do adiamento do plano).
    @discardableResult
    public func passar(entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)) async -> Date? {
        let instante = agora()
        let fusoAtual = fuso()
        guard let antes = try? ler() else { return nil }

        var resumoPassada: [String: String] = [:]
        for m in Self.momentosComHorario {
            resumoPassada[m.rawValue] = antes.momentos[m]?.ligado == true ? "fora do horário" : "desligado"
        }
        resumoPassada[Momento.reuniao.rawValue] = antes.momentos[.reuniao]?.ligado == true ? "sem reunião" : "desligado"
        resumoPassada[Momento.livre.rawValue] = antes.ligada ? "não rodou" : "desligada"

        // 1. Momentos com horário (manhã, fim do dia, semana): o mais antigo devido roda primeiro.
        if let devido = proximoMomentoComHorario(em: antes, agora: instante, fuso: fusoAtual) {
            if adiadaAte.map({ $0 <= instante }) != false {
                adiadaAte = nil
                resumoPassada[devido.momento.rawValue] = "rodou"
                anotador?.decidir(
                    .iniciativa,
                    "Iniciativa: rodar \(devido.momento.rawValue)",
                    resultado: devido.momento.rawValue,
                    campos: resumoPassada
                )
                await executarMomento(devido.momento, ocorrencia: devido.horario, entregar: entregar)
            } else {
                resumoPassada[devido.momento.rawValue] = "adiada pelo plano"
                anotador?.decidir(.iniciativa, "Iniciativa: adiada pelo plano", resultado: "adiada", campos: resumoPassada)
            }
            return await proximaPassada(em: memoria ?? antes, agora: agora(), fuso: fusoAtual)
        }

        // 2. Preparação de reuniões.
        if (memoria ?? antes).momentos[.reuniao]?.ligado == true, adiadaAte.map({ $0 <= instante }) != false {
            adiadaAte = nil
            let janelaBusca = DateInterval(start: instante, duration: ajustesDosMomentos.antecedencia + 86_400)
            if let compromissos = try? await fontes.agenda(janelaBusca),
               let reuniao = Preparacoes.proxima(
                   compromissos, agora: instante, janela: ajustes, ajustes: ajustesDosMomentos,
                   preparadas: (memoria ?? antes).preparadas, silenciadas: (memoria ?? antes).seriesSilenciadas, fuso: fusoAtual
               ) {
                resumoPassada[Momento.reuniao.rawValue] = "rodou"
                anotador?.decidir(.iniciativa, "Iniciativa: preparar reunião \(reuniao.titulo)", resultado: Momento.reuniao.rawValue, campos: resumoPassada)
                await executarPreparacao(reuniao, entregar: entregar)
                return await proximaPassada(em: memoria ?? antes, agora: agora(), fuso: fusoAtual)
            }
        } else if (memoria ?? antes).momentos[.reuniao]?.ligado == true {
            resumoPassada[Momento.reuniao.rawValue] = "adiada pelo plano"
        }

        // 3. Chamada livre.
        let motivoLivre = motivoParaNaoRodarLivre(em: memoria ?? antes, agora: instante, fuso: fusoAtual)
        if let motivoLivre {
            resumoPassada[Momento.livre.rawValue] = motivoLivre
            anotador?.decidir(.iniciativa, "Iniciativa: nada rodou", resultado: "nada", campos: resumoPassada)
        } else {
            resumoPassada[Momento.livre.rawValue] = "rodou"
            anotador?.decidir(.iniciativa, "Iniciativa: chamada livre", resultado: Momento.livre.rawValue, campos: resumoPassada)
            await executarChamadaLivre(em: memoria ?? antes, agora: instante, fuso: fusoAtual, entregar: entregar)
        }
        return await proximaPassada(em: memoria ?? antes, agora: agora(), fuso: fusoAtual)
    }

    private func motivoParaNaoRodarLivre(em antes: MemoriaDaIniciativa, agora: Date, fuso: TimeZone) -> String? {
        guard antes.ligada else { return "desligada" }
        guard ajustes.dentro(agora, fuso: fuso) else { return "fora da janela" }
        guard adiadaAte.map({ $0 <= agora }) != false else { return "adiada pelo plano" }
        let prefs = Preferencias.calcular(antes.chamadas, desde: antes.aprendizadoDesde, agora: agora, fuso: fuso)
        let limite = prefs.limiteDoDia(base: ajustes.chamadasPorDia)
        guard antes.chamadas(noDiaDe: agora, fuso: fuso) < limite else { return "limite diário" }
        if prefs.evita(FaixaDoDia.de(agora, fuso: fuso)) { return "faixa evitada" }
        if let ultima = antes.ultima, (0..<ajustes.intervalo).contains(agora.timeIntervalSince(ultima)) { return "no intervalo" }
        return nil
    }

    // MARK: Momentos com horário

    private func cron(de momento: Momento) -> ExpressaoCron? {
        switch momento {
        case .manha: ajustesDosMomentos.manha
        case .fimDoDia: ajustesDosMomentos.fimDoDia
        case .semana: ajustesDosMomentos.semana
        case .reuniao, .livre: nil
        }
    }

    private func proximoMomentoComHorario(em memoria: MemoriaDaIniciativa, agora: Date, fuso: TimeZone) -> (momento: Momento, horario: Date)? {
        var devidos: [(momento: Momento, horario: Date)] = []
        for momento in Self.momentosComHorario {
            guard let estado = memoria.momentos[momento], estado.ligado, let cron = cron(de: momento) else { continue }
            let desde = max(estado.ligadoEm ?? .distantPast, estado.ultimaOcorrencia ?? .distantPast)
            guard let ocorrencia = AgendaDosMomentos.devida(
                cron, desde: desde, agora: agora, tolerancia: ajustesDosMomentos.tolerancia(momento), fuso: fuso
            ) else { continue }
            switch ocorrencia {
            case .perdida(let horario):
                anotar { mem in
                    var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                    st.ultimaOcorrencia = horario
                    st.tentativas = 0
                    st.motivo = "Passou da tolerância."
                    mem.momentos[momento] = st
                }
            case .rodar(let horario):
                devidos.append((momento, horario))
            }
        }
        return devidos.min { $0.horario < $1.horario }
    }

    private func executarMomento(
        _ momento: Momento, ocorrencia: Date,
        entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)
    ) async {
        let instante = agora()
        let fusoAtual = fuso()
        guard let antes = memoria else { return }
        let material = await montarMaterial(momento, antes: antes, agora: instante, fuso: fusoAtual)
        guard !Task.isCancelled else { return }

        if material.vazio {
            anotar { mem in
                var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                st.ultimaOcorrencia = ocorrencia
                st.tentativas = 0
                st.motivo = material.motivoSeVazio ?? "Nada para avisar."
                st.falha = nil
                mem.momentos[momento] = st
            }
            return
        }

        let inicio = agora()
        pensando = true
        publicar()
        let prefs = Preferencias.calcular(antes.chamadas, desde: antes.aprendizadoDesde, agora: instante, fuso: fusoAtual)
        let resultado: Result<Desfecho, any Error>
        let rastro = Rastro(origem: .iniciativa, quem: momento.rawValue)
        do {
            resultado = .success(try await ContextoDaTrilha.$rastro.withValue(rastro) {
                try await rodarSessaoMomento(material, preferencias: prefs, agora: instante, fuso: fusoAtual)
            })
        } catch {
            resultado = .failure(error)
        }
        pensando = false
        let duracao = max(0, agora().timeIntervalSince(inicio))
        switch resultado {
        case .success(.aviso):
            anotador?.anotar(.trabalhoFim, "Momento \(momento.rawValue): chamou a pessoa", campos: ["momento": momento.rawValue, "desfecho": "chamou"], duracao: duracao, rastro: rastro)
        case .success(.nada(let motivo)):
            anotador?.anotar(.trabalhoFim, "Momento \(momento.rawValue): nada novo", campos: ["momento": momento.rawValue, "desfecho": "nadaNovo", "motivo": motivo], duracao: duracao, rastro: rastro)
        case .failure(let erro):
            anotador?.anotar(.trabalhoFim, "Momento \(momento.rawValue): falhou", campos: ["momento": momento.rawValue, "desfecho": "falhou", "motivo": "\(erro)"], duracao: duracao, falhou: true, rastro: rastro)
        }

        do {
            switch try resultado.get() {
            case .nada(let motivo):
                anotar { mem in
                    var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                    st.ultimaOcorrencia = ocorrencia
                    st.tentativas = 0
                    st.motivo = motivo
                    st.falha = nil
                    mem.momentos[momento] = st
                    if !material.padroesIncluidos.isEmpty { mem.padroesSugeridos.formUnion(material.padroesIncluidos) }
                }
            case .aviso(let aviso):
                guard memoria?.momentos[momento]?.ligado == true else { return publicar() }
                let (conversa, notificou) = try await entregar(aviso)
                let quando = agora()
                anotar { mem in
                    var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                    st.ultimaOcorrencia = ocorrencia
                    st.tentativas = 0
                    st.motivo = nil
                    st.falha = notificou ? nil : "O resumo está na conversa, mas as notificações do app estão desligadas nos Ajustes do Sistema."
                    mem.momentos[momento] = st
                    mem.chamou(Chamada(
                        conversa: conversa, titulo: aviso.titulo, resumo: aviso.resumo, quando: quando,
                        momento: momento, assunto: aviso.assunto ?? Self.assuntoFixo(de: momento)
                    ))
                    if !material.padroesIncluidos.isEmpty { mem.padroesSugeridos.formUnion(material.padroesIncluidos) }
                }
                if momento == .fimDoDia {
                    let episodio = Episodio(
                        tipo: .dia, quando: quando, titulo: aviso.titulo, resumo: Citacoes.tirar(de: aviso.mensagem),
                        pessoal: aviso.leuPessoal,
                        procedencia: Procedencia(origem: .momento(.fimDoDia), registrado: quando, confianca: .media),
                        conversas: [conversa]
                    )
                    await fontes.guardarEpisodio(episodio)
                }
            }
        } catch is CancellationError {
            publicar()
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            let agora = agora()
            let volta = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
            adiadaAte = volta
            anotar { mem in
                var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                st.falha = "O plano está no teto. Volto \(Rotina.quando(volta, agora: agora, fuso: fusoAtual))."
                mem.momentos[momento] = st
            }
        } catch is PesquisaSemCota {
            anotar { mem in
                var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                st.ultimaOcorrencia = ocorrencia
                st.tentativas = 0
                st.motivo = "A cota da pesquisa acabou."
                st.falha = nil
                mem.momentos[momento] = st
            }
        } catch {
            anotar { mem in
                var st = mem.momentos[momento] ?? EstadoDoMomento(ligado: true)
                st.tentativas += 1
                st.falha = "\(error)"
                if st.tentativas >= Self.tentativasPorOcorrencia {
                    st.ultimaOcorrencia = ocorrencia
                    st.tentativas = 0
                }
                mem.momentos[momento] = st
            }
        }
    }

    private func executarPreparacao(
        _ reuniao: Compromisso,
        entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)
    ) async {
        let instante = agora()
        let fusoAtual = fuso()
        guard let antes = memoria else { return }
        let marca = Preparacoes.marca(reuniao)

        var falhas: [String] = []
        let episodios: Episodios
        do { episodios = try await fontes.episodios() } catch { episodios = Episodios(); falhas.append("diário indisponível") }
        let pendencias: Pendencias
        if let lerPendencias = fontes.pendencias {
            do { pendencias = try await lerPendencias() } catch { pendencias = Pendencias(); falhas.append("pendências indisponíveis") }
        } else {
            pendencias = Pendencias()
        }
        let conhecidos = await fontes.projetosConhecidos()
        let material = Materiais.reuniao(
            reuniao, episodios: episodios, pendencias: pendencias, projetosConhecidos: conhecidos,
            avisosDeFalha: falhas, agora: instante, fuso: fusoAtual
        )

        let inicio = agora()
        pensando = true
        publicar()
        let prefs = Preferencias.calcular(antes.chamadas, desde: antes.aprendizadoDesde, agora: instante, fuso: fusoAtual)
        let resultado: Result<Desfecho, any Error>
        let rastro = Rastro(origem: .iniciativa, quem: Momento.reuniao.rawValue)
        do {
            resultado = .success(try await ContextoDaTrilha.$rastro.withValue(rastro) {
                try await rodarSessaoMomento(material, preferencias: prefs, agora: instante, fuso: fusoAtual)
            })
        } catch {
            resultado = .failure(error)
        }
        pensando = false
        let duracao = max(0, agora().timeIntervalSince(inicio))
        switch resultado {
        case .success(.aviso):
            anotador?.anotar(.trabalhoFim, "Preparação de reunião: chamou a pessoa", campos: ["momento": Momento.reuniao.rawValue, "desfecho": "chamou", "titulo": reuniao.titulo], duracao: duracao, rastro: rastro)
        case .success(.nada(let motivo)):
            anotador?.anotar(.trabalhoFim, "Preparação de reunião: nada novo", campos: ["momento": Momento.reuniao.rawValue, "desfecho": "nadaNovo", "motivo": motivo, "titulo": reuniao.titulo], duracao: duracao, rastro: rastro)
        case .failure(let erro):
            anotador?.anotar(.trabalhoFim, "Preparação de reunião: falhou", campos: ["momento": Momento.reuniao.rawValue, "desfecho": "falhou", "motivo": "\(erro)", "titulo": reuniao.titulo], duracao: duracao, falhou: true, rastro: rastro)
        }

        do {
            switch try resultado.get() {
            case .nada(let motivo):
                anotar { mem in
                    mem.preparadas[marca] = instante
                    var st = mem.momentos[.reuniao] ?? EstadoDoMomento(ligado: true)
                    st.motivo = motivo
                    st.falha = nil
                    mem.momentos[.reuniao] = st
                }
            case .aviso(let aviso):
                guard memoria?.momentos[.reuniao]?.ligado == true else { return publicar() }
                let (conversa, notificou) = try await entregar(aviso)
                let quando = agora()
                anotar { mem in
                    mem.preparadas[marca] = quando
                    var st = mem.momentos[.reuniao] ?? EstadoDoMomento(ligado: true)
                    st.motivo = nil
                    st.falha = notificou ? nil : "A preparação está na conversa, mas as notificações estão desligadas."
                    mem.momentos[.reuniao] = st
                    // Guarda o título da reunião na Chamada para o silêncio da série por título funcionar.
                    mem.chamou(Chamada(
                        conversa: conversa, titulo: reuniao.titulo, resumo: aviso.resumo, quando: quando,
                        momento: .reuniao, assunto: .reuniao
                    ))
                }
            }
        } catch is CancellationError {
            publicar()
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            let agora = agora()
            let volta = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
            adiadaAte = volta
            anotar { mem in
                var st = mem.momentos[.reuniao] ?? EstadoDoMomento(ligado: true)
                st.falha = "O plano está no teto. Volto \(Rotina.quando(volta, agora: agora, fuso: fusoAtual))."
                mem.momentos[.reuniao] = st
            }
        } catch {
            anotar { mem in
                mem.preparadas[marca] = instante
                var st = mem.momentos[.reuniao] ?? EstadoDoMomento(ligado: true)
                st.falha = "\(error)"
                mem.momentos[.reuniao] = st
            }
        }
    }

    private func montarMaterial(_ momento: Momento, antes: MemoriaDaIniciativa, agora: Date, fuso: TimeZone) async -> Material {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = fuso
        let inicioHoje = cal.startOfDay(for: agora)
        let fimHoje = cal.date(byAdding: .day, value: 1, to: inicioHoje) ?? inicioHoje.addingTimeInterval(86_400)
        var falhas: [String] = []

        func ler<T>(_ nome: String, padrao: T, _ operacao: () async throws -> T) async -> (T, String?) {
            do { return (try await operacao(), nil) } catch { return (padrao, "\(nome) indisponível") }
        }
        func guardar<T>(_ res: (T, String?)) -> T {
            if let f = res.1 { falhas.append(f) }
            return res.0
        }

        func lerPendencias() async -> (Pendencias, String?) {
            guard let ler = fontes.pendencias else { return (Pendencias(), nil) }
            do { return (try await ler(), nil) } catch { return (Pendencias(), "pendências indisponíveis") }
        }

        switch momento {
        case .manha:
            let compromissos = guardar(await ler("agenda", padrao: []) { try await fontes.agenda(DateInterval(start: inicioHoje, end: fimHoje)) })
            let pendencias = guardar(await lerPendencias())
            let registros = guardar(await ler("agente", padrao: []) { try await fontes.estado().historico })
            let desde = antes.momentos[.manha]?.ultimaOcorrencia
            return Materiais.manha(
                compromissos: compromissos, pendencias: pendencias, registros: registros,
                desde: desde, avisosDeFalha: falhas, agora: agora, fuso: fuso
            )
        case .fimDoDia:
            let compromissos = guardar(await ler("agenda", padrao: []) { try await fontes.agenda(DateInterval(start: inicioHoje, end: fimHoje)) })
            let pendencias = guardar(await lerPendencias())
            let registros = guardar(await ler("agente", padrao: []) { try await fontes.estado().historico })
            let episodios = guardar(await ler("diário", padrao: Episodios()) { try await fontes.episodios() }).itens
            return Materiais.fimDoDia(
                compromissos: compromissos, registros: registros, pendencias: pendencias,
                episodios: episodios, avisosDeFalha: falhas, agora: agora, fuso: fuso
            )
        case .semana:
            let semana = DateInterval(start: agora.addingTimeInterval(-7 * 86_400), end: agora)
            let objetivos = guardar(await ler("objetivos", padrao: []) { try await fontes.objetivos() })
            let pendencias = guardar(await lerPendencias())
            let episodios = guardar(await ler("diário", padrao: Episodios()) { try await fontes.episodios() }).itens
            let registros = guardar(await ler("agente", padrao: []) { try await fontes.estado().historico })
            let compromissos = guardar(await ler("agenda", padrao: []) { try await fontes.agenda(semana) })
            let pedidos = guardar(await ler("conversas", padrao: []) { try await fontes.pedidos() })
            let rotinas = guardar(await ler("rotinas", padrao: []) { try await fontes.rotinas() })
            let itensRevisar = guardar(await ler("revisão", padrao: 0) { try await fontes.itensParaRevisar() })
            return Materiais.semana(
                objetivos: objetivos, pendencias: pendencias, episodios: episodios, registros: registros,
                compromissos: compromissos, pedidos: pedidos, rotinas: rotinas, jaSugeridos: antes.padroesSugeridos,
                itensParaRevisar: itensRevisar, avisosDeFalha: falhas, agora: agora, fuso: fuso
            )
        case .reuniao, .livre:
            return Material(momento: momento, texto: "", vazio: true)
        }
    }

    private func rodarSessaoMomento(_ material: Material, preferencias: Preferencias, agora: Date, fuso: TimeZone) async throws -> Desfecho {
        let momento = material.momento
        var ajustes = Preparo.Ajustes(titulo: Self.titulo(de: momento), intencao: [Self.intencao(de: momento)])
        ajustes.momento = momento
        ajustes.assuntoFixo = Self.assuntoFixo(de: momento)
        ajustes.temQueAvisar = (momento == .manha || momento == .fimDoDia) && !material.vazio
        ajustes.leuPessoal = material.pessoal
        ajustes.lerPendencias = fontes.pendencias
        ajustes.padroes = material.padroes
        ajustes.agora = self.agora
        ajustes.fuso = self.fuso
        material.guardar(em: &ajustes.vestigios)
        if let agendador {
            ajustes.montar = { try await agendador.montar($0, suas: "Confirmei no app uma rotina que o assistente sugeriu.", origem: .sugestao, leuPessoal: $1) }
        }
        let pedido = Instrucoes.pedido(material, em: agora, fuso: fuso)
        let textoPrefs = preferencias.paraOPrompt
        return try await preparador.rodar(ajustes, pedido) { [rotinas = agendador != nil] in
            Instrucoes.daMomento(momento, perfil: $0, alma: $1, pesquisa: $2, rotinas: rotinas, preferencias: textoPrefs)
        }
    }

    private static func titulo(de momento: Momento) -> String {
        switch momento {
        case .livre: "Iniciativa"
        case .manha: "Resumo da manhã"
        case .reuniao: "Preparação de reunião"
        case .fimDoDia: "Fechamento do dia"
        case .semana: "Revisão da semana"
        }
    }

    // MARK: Chamada livre

    private func executarChamadaLivre(
        em antes: MemoriaDaIniciativa, agora: Date, fuso: TimeZone,
        entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)
    ) async {
        let prefs = Preferencias.calcular(antes.chamadas, desde: antes.aprendizadoDesde, agora: agora, fuso: fuso)
        let limite = prefs.limiteDoDia(base: ajustes.chamadasPorDia)
        guard antes.ligada, ajustes.dentro(agora, fuso: fuso), adiadaAte.map({ $0 <= agora }) != false,
              antes.chamadas(noDiaDe: agora, fuso: fuso) < limite
        else { return }
        if prefs.evita(FaixaDoDia.de(agora, fuso: fuso)) { return }
        if let ultima = antes.ultima, (0..<ajustes.intervalo).contains(agora.timeIntervalSince(ultima)) { return }
        adiadaAte = nil

        let panorama = await Panorama.olhar(
            fontes, conhecidas: antes.conhecidas, ultima: antes.ultima, agora: agora,
            seguimentoEmDias: seguimentoEmDias, fuso: fuso
        )
        guard !Task.isCancelled else { return }
        guard panorama.temNovidade else {
            return anotar { memoria in
                memoria.ultima = agora
                memoria.conhecidas = panorama.marcas
                memoria.motivo = "Nada mudou desde a vez anterior."
                memoria.falha = nil
            }
        }
        let inicio = self.agora()
        pensando = true
        // Antes de abrir o Claude: se o app cair no meio, ele não recomeça assim que voltar.
        anotar { $0.ultima = agora }
        let resultado: Result<Desfecho, any Error>
        let rastro = Rastro(origem: .iniciativa, quem: Momento.livre.rawValue)
        do {
            resultado = .success(try await ContextoDaTrilha.$rastro.withValue(rastro) {
                try await prepararLivre(panorama, antes, prefs, agora)
            })
        } catch {
            resultado = .failure(error)
        }
        pensando = false
        let duracao = max(0, self.agora().timeIntervalSince(inicio))
        switch resultado {
        case .success(.aviso):
            anotador?.anotar(.trabalhoFim, "Chamada livre: chamou a pessoa", campos: ["momento": Momento.livre.rawValue, "desfecho": "chamou"], duracao: duracao, rastro: rastro)
        case .success(.nada(let motivo)):
            anotador?.anotar(.trabalhoFim, "Chamada livre: nada novo", campos: ["momento": Momento.livre.rawValue, "desfecho": "nadaNovo", "motivo": motivo], duracao: duracao, rastro: rastro)
        case .failure(let erro):
            anotador?.anotar(.trabalhoFim, "Chamada livre: falhou", campos: ["momento": Momento.livre.rawValue, "desfecho": "falhou", "motivo": "\(erro)"], duracao: duracao, falhou: true, rastro: rastro)
        }
        await concluirLivre(resultado, panorama, antes, entregar)
    }

    private func prepararLivre(
        _ panorama: Panorama, _ antes: MemoriaDaIniciativa, _ prefs: Preferencias, _ agora: Date
    ) async throws -> Desfecho {
        var ajustes = Preparo.Ajustes(titulo: "Iniciativa", intencao: [Self.intencao])
        ajustes.momento = .livre
        ajustes.jaAvisados = antes.chamadas.map(\.resumo)
        // Só os títulos das Chamadas livres: Momentos têm títulos próprios e aprendem pelas Preferencias.
        ajustes.dispensados = antes.chamadas.filter { $0.livre && $0.dispensada }.map(\.titulo)
        ajustes.silenciados = Set(Assunto.allCases.filter { prefs.silenciado($0) != nil })
        ajustes.leuPessoal = panorama.pessoal
        ajustes.trechos = panorama.trechos
        ajustes.lerPendencias = fontes.pendencias
        ajustes.agora = self.agora
        ajustes.fuso = self.fuso
        panorama.guardar(em: &ajustes.vestigios)
        if let agendador {
            // Fixo pelo mesmo motivo da intenção: é o que o revisor vai ler quando ela rodar.
            ajustes.montar = { try await agendador.montar($0, suas: "Confirmei no app uma rotina que o assistente sugeriu.", origem: .sugestao, leuPessoal: $1) }
        }
        let pedido = Instrucoes.pedido(panorama, chamadas: antes.chamadas, em: agora, fuso: fuso())
        let textoPrefs = prefs.paraOPrompt
        return try await preparador.rodar(ajustes, pedido) { [rotinas = agendador != nil, tela = panorama.tela != nil] in
            Instrucoes.daIniciativa(perfil: $0, alma: $1, pesquisa: $2, rotinas: rotinas, preferencias: textoPrefs, tela: tela)
        }
    }

    private func concluirLivre(
        _ resultado: Result<Desfecho, any Error>, _ panorama: Panorama, _ antes: MemoriaDaIniciativa,
        _ entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)
    ) async {
        do {
            switch try resultado.get() {
            case .nada(let motivo): quieta(motivo, panorama)
            case .aviso(let aviso):
                // Desligada no meio, ela não chama mais.
                guard memoria?.ligada == true else { return publicar() }
                let (conversa, notificou) = try await entregar(aviso)
                anotar { memoria in
                    memoria.chamou(Chamada(
                        conversa: conversa, titulo: aviso.titulo, resumo: aviso.resumo, quando: agora(),
                        momento: .livre, assunto: aviso.assunto ?? .outro
                    ))
                    memoria.conhecidas = panorama.marcas
                    memoria.motivo = nil
                    memoria.falha = notificou ? nil : "A sugestão está na conversa, mas as notificações do app estão desligadas nos Ajustes do Sistema."
                }
            }
        } catch is CancellationError {
            // O app está fechando: ela olha de novo quando ele voltar.
            anotar { $0.ultima = antes.ultima }
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            let agora = agora()
            let volta = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
            adiadaAte = volta
            anotar { memoria in
                memoria.ultima = antes.ultima
                memoria.falha = "O plano está no teto. Volto \(Rotina.quando(volta, agora: agora, fuso: fuso()))."
            }
        } catch is PesquisaSemCota {
            quieta("A cota da pesquisa acabou.", panorama)
        } catch {
            // As novidades continuam novas: ela tenta de novo no próximo intervalo.
            anotar { $0.falha = "\(error)" }
        }
    }

    private func quieta(_ motivo: String, _ panorama: Panorama) {
        anotar { memoria in
            memoria.conhecidas = panorama.marcas
            memoria.motivo = motivo
            memoria.falha = nil
        }
    }

    // MARK: Próximo despertar

    private func proximaPassada(em memoria: MemoriaDaIniciativa, agora: Date, fuso: TimeZone) async -> Date? {
        var candidatas: [Date] = []
        if let adiadaAte, adiadaAte > agora { candidatas.append(adiadaAte) }
        for momento in Self.momentosComHorario {
            guard memoria.momentos[momento]?.ligado == true, let cron = cron(de: momento) else { continue }
            if let proxima = cron.proxima(depoisDe: agora, fuso: fuso) { candidatas.append(proxima) }
        }
        if memoria.momentos[.reuniao]?.ligado == true {
            let ate = agora.addingTimeInterval(24 * 3_600)
            if let compromissos = try? await fontes.agenda(DateInterval(start: agora, end: ate)) {
                for c in compromissos where !c.diaInteiro && !c.participantes.isEmpty && c.inicio > agora {
                    guard ajustes.dentro(c.inicio, fuso: fuso), memoria.preparadas[Preparacoes.marca(c)] == nil else { continue }
                    let despertar = c.inicio.addingTimeInterval(-ajustesDosMomentos.antecedencia)
                    if despertar > agora { candidatas.append(despertar) }
                }
            }
        }
        if memoria.ligada {
            let proximaLivre = (memoria.ultima ?? agora).addingTimeInterval(ajustes.intervalo)
            if proximaLivre > agora { candidatas.append(proximaLivre) }
        }
        return candidatas.min()
    }
}
