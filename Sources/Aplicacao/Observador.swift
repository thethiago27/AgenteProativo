import Dominio
import Foundation

/// Quem olha a tela. A imagem nasce e morre do lado de lá: o que volta é só uma `LeituraDaTela`, já limpa.
public protocol OlhoDaTela: Sendable {
    /// Por que este Mac não consegue. Nulo quando consegue.
    var impedimento: String? { get }
    func temPermissao() -> Bool
    /// O macOS só pergunta na primeira vez. Depois, quem libera é a pessoa, nos Ajustes do Sistema.
    func pedirPermissao()
    /// A janela em uso, sem capturar nada.
    func frente() async -> JanelaDaFrente?
    /// Com `sempre`, chama o modelo mesmo que a janela esteja igual à última que ele viu.
    func olhar(_ janela: JanelaDaFrente, sempre: Bool) async throws -> VistoNaTela
}

public enum VistoNaTela: Hashable, Sendable {
    /// Nada mudou desde a última vez, e o modelo nem foi chamado.
    case igual
    case leitura(LeituraDaTela)
    /// O filtro da Apple não quis descrever a janela.
    case recusada
}

/// Onde o Observador guarda o diário (`conhecimento/tela.json`, 0600).
public protocol ArquivoDaTela: Sendable {
    /// Vazio e desligado quando não existe; lança quando está estragado.
    func carregar() throws -> DiarioDaTela
    func salvar(_ diario: DiarioDaTela) throws
}

/// A cada minuto, olha a janela da frente e anota o que a pessoa está fazendo. Nada daqui usa o Claude nem a internet.
///
/// Recusa gravar por cima de um arquivo estragado, como o `Mural`.
public actor Observador {
    public struct Retrato: Hashable, Sendable {
        public var diario = DiarioDaTela()
        public var resumo = ResumoDaTela()
        /// Por que ele não olhou da última vez. Nulo quando olhou.
        public var motivo: String?
        public var falha: String?
        public var semPermissao = false
        public var impedimento: String?
        public init() {}
    }

    /// O disco não precisa de cada minuto: se o app cair, perde-se no máximo isto.
    static let entreGravacoes: TimeInterval = 300
    /// Uma janela quase igual pode ter mudado no que importa. De tempos em tempos, ele lê de novo.
    static let entreLeituras: TimeInterval = 300

    private let olho: any OlhoDaTela
    private let arquivo: any ArquivoDaTela
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private var intervalo: TimeInterval = 60
    private var cache: DiarioDaTela?
    private var gravadoEm: Date?
    private var porGravar = false
    private var lidaEm: Date?
    private var olhando = false
    private var motivo: String?
    private var falha: String?

    public nonisolated let mudancas: AsyncStream<Retrato>
    private let avisar: AsyncStream<Retrato>.Continuation

    public init(
        olho: any OlhoDaTela, arquivo: any ArquivoDaTela, agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.olho = olho
        self.arquivo = arquivo
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    @discardableResult
    public func ler() throws -> DiarioDaTela {
        if let cache { return cache }
        let lido = try arquivo.carregar()
        cache = lido
        publicar()
        return lido
    }

    public func ajustar(intervaloEmMinutos: Int) { intervalo = TimeInterval(min(30, max(1, intervaloEmMinutos)) * 60) }

    private func publicar() {
        var retrato = Retrato()
        retrato.diario = cache ?? DiarioDaTela()
        retrato.resumo = .montar(retrato.diario, intervalo: intervalo, agora: agora(), fuso: fuso())
        retrato.motivo = motivo
        retrato.falha = falha
        retrato.impedimento = olho.impedimento
        retrato.semPermissao = retrato.diario.ligado && retrato.impedimento == nil && !olho.temPermissao()
        avisar.yield(retrato)
    }

    // MARK: Para a pessoa

    public func ligar(_ sim: Bool) throws {
        try mudar { $0.ligar(sim) }
        (motivo, falha) = (nil, nil)
        if sim, olho.impedimento == nil, !olho.temPermissao() { olho.pedirPermissao() }
        publicar()
    }

    /// Nulo volta a olhar já.
    public func pausar(ate: Date?) throws { try mudar { $0.pausar(ate: ate) } }

    /// O que já foi anotado desse app sai junto.
    public func naoOlhar(_ pacote: String, app: String) throws { try mudar { $0.fechar(pacote, app: app) } }

    public func voltarAOlhar(_ pacote: String) throws { try mudar { $0.abrir(pacote) } }

    public func esquecer(_ habito: Habito) throws { try mudar { $0.esquecer(habito) } }

    /// Tudo o que ele viu e aprendeu. Os apps fechados e o botão ficam como estão.
    public func apagarTudo() throws { try mudar { $0.apagarTudo() } }

    /// Para a Chamada livre. Nulo com ele desligado, em pausa ou sem nada para contar.
    public func resumo() throws -> ResumoDaTela? {
        let diario = try ler()
        let instante = agora()
        guard diario.ativo(em: instante) else { return nil }
        let resumo = ResumoDaTela.montar(diario, intervalo: intervalo, agora: instante, fuso: fuso())
        return resumo.vazio ? nil : resumo
    }

    private func mudar(_ mudanca: (inout DiarioDaTela) -> Void) throws {
        var novo = try ler()
        mudanca(&novo)
        try arquivo.salvar(novo)
        cache = novo
        (gravadoEm, porGravar) = (agora(), false)
        publicar()
    }

    // MARK: Olhar

    /// Uma olhada. Devolve quando quer a próxima.
    @discardableResult
    public func passar() async -> Date {
        let proxima = agora().addingTimeInterval(intervalo)
        guard !olhando, let antes = try? ler(), antes.ativo(em: agora()) else { return proxima }
        olhando = true
        defer { olhando = false }
        await olharAgora()
        publicar()
        return proxima
    }

    private func olharAgora() async {
        guard olho.impedimento == nil, olho.temPermissao() else { return }
        guard let janela = await olho.frente() else { return motivo = "Não há janela na frente." }
        // A pessoa pode ter mexido enquanto o sistema respondia: vale o diário de agora.
        guard let atual = cache, atual.ativo(em: agora()) else { return }
        if let porque = DiscricaoDaTela.motivo(para: janela, naoOlhar: Set(atual.naoOlhar.keys)) { return motivo = porque.texto }

        let antes = agora()
        let sempre = !atual.continuaria(janela, intervalo: intervalo, agora: antes)
            || lidaEm.map { antes.timeIntervalSince($0) >= Self.entreLeituras } != false
        let visto: VistoNaTela
        do { visto = try await olho.olhar(janela, sempre: sempre) } catch is CancellationError { return } catch { return falha = "\(error)" }
        let instante = agora()
        // Desligado, pausado ou com este app fechado durante a leitura, ela não conta.
        guard !Task.isCancelled, var novo = cache, novo.ativo(em: instante), !DiscricaoDaTela.fechado(janela.pacote, Set(novo.naoOlhar.keys)) else { return }
        (motivo, falha) = (nil, nil)
        if visto != .igual { lidaEm = instante }
        switch visto {
        case .igual:
            if !novo.continuar(janela, intervalo: intervalo, agora: instante) {
                novo.anotar(.soOApp(janela.app), em: janela, intervalo: intervalo, agora: instante)
            }
        case .leitura(let leitura): novo.anotar(leitura, em: janela, intervalo: intervalo, agora: instante)
        case .recusada: novo.anotar(.soOApp(janela.app), em: janela, intervalo: intervalo, agora: instante)
        }
        novo.podar(em: instante, fuso: fuso())
        cache = novo
        porGravar = true
        if gravadoEm.map({ instante.timeIntervalSince($0) >= Self.entreGravacoes }) != false { guardar() }
    }

    /// Grava o que falta. O app chama antes de fechar.
    public func guardar() {
        guard porGravar, let cache else { return }
        do {
            try arquivo.salvar(cache)
            (gravadoEm, porGravar) = (agora(), false)
        } catch { falha = "Não consegui gravar tela.json: \(error)" }
    }
}
