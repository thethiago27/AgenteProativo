import Dominio
import Foundation

public protocol ArquivoDeExposicoes: Sendable {
    func carregar() throws -> [Exposicao]
    func salvar(_ exposicoes: [Exposicao]) throws
}

/// Guarda quando cada Lição passou por cada Canal (correspondência, inclusão, envio confirmado, reensino, resultado — Req 16).
public actor RegistroDeExposicoes {
    public static let prazoPadraoEmDias = 90

    /// Canais onde o app não consegue observar completamente o uso de Lições (Req 14.4).
    public static let canaisSemCobertura: [String] = [
        "Ferramentas nativas do Claude Code e do Codex (apenas observação sem devolução de orientação)",
        "Sessões abertas fora do Agente Proativo (ex.: terminal direto)",
    ]

    private let arquivo: any ArquivoDeExposicoes
    public let prazoEmDias: Int
    private let agora: @Sendable () -> Date
    private var itens: [Exposicao]?

    public init(
        arquivo: any ArquivoDeExposicoes,
        prazoEmDias: Int = prazoPadraoEmDias,
        agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.arquivo = arquivo
        self.prazoEmDias = min(365, max(7, prazoEmDias))
        self.agora = agora
    }

    @discardableResult
    public func ler() throws -> [Exposicao] {
        if let itens { return itens }
        let lidos = try arquivo.carregar()
        let podados = podar(lidos, em: agora())
        itens = podados
        if podados.count != lidos.count { try? arquivo.salvar(podados) }
        return podados
    }

    public func registrar(_ exposicao: Exposicao) throws {
        try registrarVarias([exposicao])
    }

    public func registrarVarias(_ novas: [Exposicao]) throws {
        guard !novas.isEmpty else { return }
        let atuais = (try? ler()) ?? []
        let combinadas = Exposicao.unicas(podar(atuais + novas, em: agora()))
        guard combinadas != atuais else { return }
        try arquivo.salvar(combinadas)
        itens = combinadas
    }

    public func registrarCorrespondencia(
        identidade: IdentidadeDaLicao, projeto: Repositorio, canal: Canal, turno: UUID, modo: ModoDoGatilho, ferramenta: String
    ) throws {
        try registrar(Exposicao(
            identidade: identidade, projeto: projeto, sinal: .correspondencia, canal: canal,
            turno: turno, motivo: "gatilho (\(modo.rawValue)) em \(ferramenta)", data: agora(),
            registro: nil, situacao: nil
        ))
    }

    public func registrarInclusao(
        identidade: IdentidadeDaLicao, projeto: Repositorio, canal: Canal, turno: UUID, motivo: String
    ) throws {
        try registrar(Exposicao(
            identidade: identidade, projeto: projeto, sinal: .inclusao, canal: canal,
            turno: turno, motivo: motivo, data: agora(), registro: nil, situacao: nil
        ))
    }

    public func registrarEnvioConfirmado(
        identidade: IdentidadeDaLicao, projeto: Repositorio, canal: Canal, turno: UUID, motivo: String
    ) throws {
        try registrar(Exposicao(
            identidade: identidade, projeto: projeto, sinal: .envioConfirmado, canal: canal,
            turno: turno, motivo: motivo, data: agora(), registro: nil, situacao: nil
        ))
    }

    public func registrarReensino(
        identidade: IdentidadeDaLicao, projeto: Repositorio, motivo: String = "corrigida pela pessoa"
    ) throws {
        try registrar(Exposicao(
            identidade: identidade, projeto: projeto, sinal: .reensino, canal: .sessaoDeAssunto,
            turno: UUID(), motivo: motivo, data: agora(), registro: nil, situacao: nil
        ))
    }

    public func registrarResultado(
        identidades: [IdentidadeDaLicao], projeto: Repositorio, turno: UUID, registro: UUID, situacao: Situacao
    ) throws {
        let quando = agora()
        let novas = identidades.map { id in
            Exposicao(
                identidade: id, projeto: projeto, sinal: .resultado, canal: .tarefa,
                turno: turno, motivo: "relação a investigar (tarefa \(situacao.rawValue))",
                data: quando, registro: registro, situacao: situacao
            )
        }
        try registrarVarias(novas)
    }

    /// Apaga todas as Exposições das Lições removidas (Req 14.7).
    public func apagar(idsDaLicao ids: Set<UUID>) throws {
        guard !ids.isEmpty else { return }
        let atuais = try ler()
        let restantes = atuais.filter { !ids.contains($0.identidade.id) }
        guard restantes.count != atuais.count else { return }
        try arquivo.salvar(restantes)
        itens = restantes
    }

    public func apagar(idDaLicao id: UUID) throws {
        try apagar(idsDaLicao: [id])
    }

    /// Limpa exposições órfãs de um projeto cujos IDs não existem mais na Memória do projeto (Task 9.1).
    public func limparOrfas(idsExistentes: Set<UUID>, projeto: Repositorio) throws {
        let atuais = try ler()
        let restantes = atuais.filter { $0.projeto != projeto || idsExistentes.contains($0.identidade.id) }
        guard restantes.count != atuais.count else { return }
        try arquivo.salvar(restantes)
        itens = restantes
    }

    public func recentes(de idDaLicao: UUID, limite: Int = 20) -> [Exposicao] {
        let atuais = (try? ler()) ?? []
        return Array(atuais.filter { $0.identidade.id == idDaLicao }.sorted { $0.data > $1.data }.prefix(limite))
    }

    public func todas() -> [Exposicao] {
        (try? ler()) ?? []
    }

    private func podar(_ lista: [Exposicao], em referencia: Date) -> [Exposicao] {
        let limite = TimeInterval(prazoEmDias) * 86_400
        return lista.filter { referencia.timeIntervalSince($0.data) <= limite }
    }
}
