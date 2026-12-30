import Dominio
import Foundation
import Synchronization

public protocol Anotador: Sendable {
    /// Volta na hora e nunca lança.
    func anotar(_ passo: PassoDaTrilha)
    /// Verdadeiro só quando o Conteúdo vai ser gravado.
    var querConteudo: Bool { get }
    /// Verdadeiro só com `trilha.protocolo` e o Nível Completa.
    var querProtocolo: Bool { get }
}

public enum ContextoDaTrilha {
    @TaskLocal public static var rastro: Rastro?

    /// O Rastro do trabalho atual, ou um novo com a Origem dada.
    public static func atual(ou origem: OrigemNaTrilha = .app) -> Rastro {
        rastro ?? Rastro(origem: origem)
    }
}

extension Anotador {
    /// Monta o Passo com o Rastro do trabalho atual. `conteudo` só roda quando `querConteudo`.
    public func anotar(
        _ tipo: TipoDePasso,
        _ descricao: String,
        campos: [String: String] = [:],
        duracao: Double? = nil,
        falhou: Bool = false,
        rastro: Rastro? = nil,
        conteudo: () -> [String: String] = { [:] }
    ) {
        let rastroFinal = rastro ?? ContextoDaTrilha.atual()
        let textoConteudo = querConteudo ? conteudo() : [:]
        anotar(PassoDaTrilha(
            tipo: tipo,
            rastro: rastroFinal,
            descricao: descricao,
            campos: campos,
            duracao: duracao,
            falhou: falhou,
            conteudo: textoConteudo
        ))
    }

    public func decidir(
        _ ponto: PontoDeDecisao,
        _ descricao: String,
        resultado: String,
        motivo: String? = nil,
        campos: [String: String] = [:],
        falhou: Bool = false,
        conteudo: () -> [String: String] = { [:] }
    ) {
        var todos = campos
        todos["ponto"] = ponto.rawValue
        todos["resultado"] = resultado
        if let motivo, !motivo.isEmpty {
            todos["motivo"] = motivo
        }
        anotar(.decisao, descricao, campos: todos, falhou: falhou, conteudo: conteudo)
    }
}

public struct AjustesDaTrilha: Hashable, Sendable {
    public var nivel: NivelDaTrilha
    public var dias: Int
    public var maximoEmBytes: Int
    public var protocolo: Bool

    public init(
        nivel: NivelDaTrilha = .resumo,
        dias: Int = RetencaoDaTrilha.diasPadrao,
        maximoEmBytes: Int = RetencaoDaTrilha.maximoEmMBPadrao * RetencaoDaTrilha.bytesPorMB,
        protocolo: Bool = false
    ) {
        self.nivel = nivel
        self.dias = dias
        self.maximoEmBytes = maximoEmBytes
        self.protocolo = protocolo
    }
}

public struct SituacaoDaTrilha: Hashable, Sendable {
    public var falha: String?
    public var perdidos: Int

    public init(falha: String? = nil, perdidos: Int = 0) {
        self.falha = falha
        self.perdidos = perdidos
    }
}

public protocol ArquivosDaTrilha: Sendable {
    func acrescentar(_ linha: Data, dia: String, protocolo: Bool) throws
    func arquivos() throws -> [ArquivoDaTrilha]
    func linhas(dia: String, protocolo: Bool) throws -> [Data]
    /// Reescreve de uma vez, ou não mexe. Devolve quantas linhas saíram.
    @discardableResult
    func reescrever(dia: String, protocolo: Bool, ficando: (Data) -> Bool) throws -> Int
    func apagar(_ arquivos: [ArquivoDaTrilha]) throws
}

public final class Trilha: Anotador, Sendable {
    private struct Estado: Sendable {
        var ajustes: AjustesDaTrilha
        var diaCheio: String?
        var assuntosApagados: Set<UUID> = []
        var corte = 0
        var falha: String?
        var perdidosTotal = 0
        var perdidosPendentes = 0
        var encerrada = false
        var assinantes: [UUID: AsyncStream<PassoDaTrilha>.Continuation] = [:]
    }

    private final class Espera: Sendable {
        private struct EstadoEspera: Sendable {
            var concluida = false
            var continuacao: CheckedContinuation<Void, Never>?
        }
        private let estado = Mutex(EstadoEspera())

        func aguardar() async {
            await withCheckedContinuation { cont in
                let deveResumir = estado.withLock { st -> Bool in
                    if st.concluida { return true }
                    st.continuacao = cont
                    return false
                }
                if deveResumir { cont.resume() }
            }
        }

        func concluir() {
            let cont = estado.withLock { st -> CheckedContinuation<Void, Never>? in
                st.concluida = true
                let c = st.continuacao
                st.continuacao = nil
                return c
            }
            cont?.resume()
        }
    }

    private enum Pedido: Sendable {
        case passo(PassoDaTrilha, perdidosAntes: Int, ordemPerdas: Int)
        case apagarConversa(UUID, CheckedContinuation<Void, any Error>)
        case apagarTudo(corte: Int, ordemApagada: Int, CheckedContinuation<Void, any Error>)
        case encerrar(Espera)
    }

    private final class Cofre: Sendable {
        let estado: Mutex<Estado>
        let ordem = Atomic<Int>(0)
        let naFila = Atomic<Int>(0)

        init(ajustes: AjustesDaTrilha) {
            estado = Mutex(Estado(ajustes: ajustes))
        }
    }

    private let cofre: Cofre
    private let limiteDaFila: Int
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let envio: AsyncStream<Pedido>.Continuation
    private let tarefa: Task<Void, Never>

    public init(
        arquivos: any ArquivosDaTrilha,
        ajustes: AjustesDaTrilha = .init(),
        agora: @escaping @Sendable () -> Date = { Date() },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        limiteDaFila: Int = 10_000
    ) {
        let cofre = Cofre(ajustes: ajustes)
        self.cofre = cofre
        self.limiteDaFila = max(1, limiteDaFila)
        self.agora = agora
        self.fuso = fuso

        let (stream, continuacao) = AsyncStream<Pedido>.makeStream()
        self.envio = continuacao

        let gravador = Gravador(
            arquivos: arquivos,
            cofre: cofre,
            agora: agora,
            fuso: fuso
        )
        self.tarefa = Task.detached(priority: .utility) {
            await gravador.limparAoAbrir()
            for await pedido in stream {
                switch pedido {
                case .passo(let passo, let perdidosAntes, let ordemPerdas):
                    await gravador.gravar(passo, perdidosAntes: perdidosAntes, ordemPerdas: ordemPerdas)
                    cofre.naFila.wrappingSubtract(1, ordering: .relaxed)
                case .apagarConversa(let conversa, let cont):
                    do {
                        try await gravador.apagarConversa(conversa)
                        cont.resume()
                    } catch {
                        cont.resume(throwing: error)
                    }
                case .apagarTudo(let corte, let ordemApagada, let cont):
                    do {
                        try await gravador.apagarTudo(corte: corte, ordemApagada: ordemApagada)
                        cont.resume()
                    } catch {
                        cont.resume(throwing: error)
                    }
                case .encerrar(let espera):
                    espera.concluir()
                }
            }
        }
    }

    deinit {
        envio.finish()
        tarefa.cancel()
    }

    public var querConteudo: Bool {
        let hoje = LinhaDaTrilha.dia(de: agora(), fuso: fuso())
        return cofre.estado.withLock { st in
            st.ajustes.nivel == .completa && st.diaCheio != hoje
        }
    }

    public var querProtocolo: Bool {
        cofre.estado.withLock { st in
            st.ajustes.protocolo && st.ajustes.nivel == .completa
        }
    }

    public var situacao: SituacaoDaTrilha {
        cofre.estado.withLock { st in
            SituacaoDaTrilha(falha: st.falha, perdidos: st.perdidosTotal)
        }
    }

    public func mudar(_ ajustes: AjustesDaTrilha) {
        cofre.estado.withLock { st in
            st.ajustes = ajustes
        }
    }

    public func anotar(_ passo: PassoDaTrilha) {
        var copia = passo
        if copia.rastro == .app, let atual = ContextoDaTrilha.rastro {
            copia.rastro = atual
        }

        let hoje = LinhaDaTrilha.dia(de: copia.quando, fuso: fuso())
        let envio = self.envio
        let limite = self.limiteDaFila
        let cofre = self.cofre

        cofre.estado.withLock { st in
            guard !st.encerrada else { return }
            guard st.ajustes.nivel != .desligada else { return }
            if copia.tipo == .protocolo {
                guard st.ajustes.protocolo && st.ajustes.nivel == .completa else { return }
            }
            if let conversa = copia.rastro.conversa, st.assuntosApagados.contains(conversa) {
                return
            }
            if st.ajustes.nivel != .completa || st.diaCheio == hoje {
                copia = LimpezaDaTrilha.semConteudo(copia)
            }

            let esperando = cofre.naFila.load(ordering: .relaxed)
            if esperando >= limite {
                st.perdidosTotal += 1
                st.perdidosPendentes += 1
                return
            }

            let perdidosAntes = st.perdidosPendentes
            var ordemPerdas = 0
            if perdidosAntes > 0 {
                st.perdidosPendentes = 0
                ordemPerdas = cofre.ordem.wrappingAdd(1, ordering: .relaxed).newValue
            }
            copia.ordem = cofre.ordem.wrappingAdd(1, ordering: .relaxed).newValue
            cofre.naFila.wrappingAdd(1, ordering: .relaxed)
            envio.yield(.passo(copia, perdidosAntes: perdidosAntes, ordemPerdas: ordemPerdas))
        }
    }

    /// Os Passos depois de gravados, já limpos, para a Janela da Trilha. Um fluxo por quem pede.
    public func novidades() -> AsyncStream<PassoDaTrilha> {
        let id = UUID()
        let (stream, continuacao) = AsyncStream<PassoDaTrilha>.makeStream()
        let cofre = self.cofre
        cofre.estado.withLock { st in
            st.assinantes[id] = continuacao
        }
        continuacao.onTermination = { _ in
            cofre.estado.withLock { st in
                _ = st.assinantes.removeValue(forKey: id)
            }
        }
        return stream
    }

    public func apagar(conversa: UUID) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, any Error>) in
            cofre.estado.withLock { st in
                st.assuntosApagados.insert(conversa)
                envio.yield(.apagarConversa(conversa, cont))
            }
        }
    }

    public func apagarTudo() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, any Error>) in
            cofre.estado.withLock { st in
                let corte = cofre.ordem.load(ordering: .relaxed)
                st.corte = corte
                st.perdidosPendentes = 0
                st.diaCheio = nil
                let ordemApagada = cofre.ordem.wrappingAdd(1, ordering: .relaxed).newValue
                envio.yield(.apagarTudo(corte: corte, ordemApagada: ordemApagada, cont))
            }
        }
    }

    /// Espera a fila esvaziar até o prazo.
    public func encerrar(prazo: Duration) async {
        let espera = Espera()
        envio.yield(.encerrar(espera))
        let temporizador = Task {
            try? await Task.sleep(for: prazo)
            espera.concluir()
        }
        await espera.aguardar()
        temporizador.cancel()
    }

    // MARK: Gravador

    private actor Gravador {
        private static let intervaloDeLimpezaEmBytes = 10 * RetencaoDaTrilha.bytesPorMB

        private let arquivos: any ArquivosDaTrilha
        private let cofre: Cofre
        private let agora: @Sendable () -> Date
        private let fuso: @Sendable () -> TimeZone

        private var ultimoDia: String?
        private var bytesDesdeLimpeza = 0
        private var bytesDeHoje = 0
        private var sessoesPorConversa: [UUID: Set<String>] = [:]

        init(
            arquivos: any ArquivosDaTrilha,
            cofre: Cofre,
            agora: @escaping @Sendable () -> Date,
            fuso: @escaping @Sendable () -> TimeZone
        ) {
            self.arquivos = arquivos
            self.cofre = cofre
            self.agora = agora
            self.fuso = fuso
        }

        func limparAoAbrir() {
            let hoje = LinhaDaTrilha.dia(de: agora(), fuso: fuso())
            let ajustes = cofre.estado.withLock { $0.ajustes }
            ultimoDia = hoje
            aplicarRetencao(hoje: hoje, ajustes: ajustes)
        }

        func gravar(_ passo: PassoDaTrilha, perdidosAntes: Int, ordemPerdas: Int) {
            let snapshot = cofre.estado.withLock { st in
                (corte: st.corte, apagados: st.assuntosApagados, diaCheio: st.diaCheio, ajustes: st.ajustes)
            }

            if passo.ordem <= snapshot.corte { return }

            if let conversa = passo.rastro.conversa {
                if let sessao = passo.rastro.sessao {
                    sessoesPorConversa[conversa, default: []].insert(sessao)
                }
                if snapshot.apagados.contains(conversa) { return }
            }

            let diaDoPasso = LinhaDaTrilha.dia(de: passo.quando, fuso: fuso())
            if ultimoDia != diaDoPasso {
                ultimoDia = diaDoPasso
                bytesDesdeLimpeza = 0
                bytesDeHoje = 0
                aplicarRetencao(hoje: diaDoPasso, ajustes: snapshot.ajustes)
            }

            if perdidosAntes > 0 {
                let passoPerdas = PassoDaTrilha(
                    quando: passo.quando,
                    ordem: ordemPerdas,
                    tipo: .perdas,
                    rastro: .app,
                    descricao: "Trilha deixou \(perdidosAntes) passo(s) de fora por fila cheia",
                    campos: ["perdidos": "\(perdidosAntes)"],
                    falhou: true
                )
                escreverLinha(passoPerdas, dia: diaDoPasso, ajustes: snapshot.ajustes)
            }

            var limpo = LimpezaDaTrilha.preparar(passo)
            let cheio = cofre.estado.withLock { $0.diaCheio }
            if cheio == diaDoPasso {
                limpo = LimpezaDaTrilha.semConteudo(limpo)
            }
            escreverLinha(limpo, dia: diaDoPasso, ajustes: snapshot.ajustes)
        }

        func apagarConversa(_ conversa: UUID) throws {
            do {
                let lista = try arquivos.arquivos()
                var sessoes = sessoesPorConversa[conversa] ?? []

                for arq in lista where !arq.protocolo {
                    let linhas = try arquivos.linhas(dia: arq.dia, protocolo: false)
                    for linha in linhas where LinhaDaTrilha.temAssunto(conversa, em: linha) {
                        if let sessao = LinhaDaTrilha.decodificar(linha)?.rastro.sessao {
                            sessoes.insert(sessao)
                        }
                    }
                }

                for arq in lista where !arq.protocolo {
                    try arquivos.reescrever(dia: arq.dia, protocolo: false) { linha in
                        !LinhaDaTrilha.temAssunto(conversa, em: linha)
                    }
                }

                if !sessoes.isEmpty {
                    for arq in lista where arq.protocolo {
                        try arquivos.reescrever(dia: arq.dia, protocolo: true) { linha in
                            guard let passo = LinhaDaTrilha.decodificar(linha), let s = passo.rastro.sessao else {
                                return true
                            }
                            return !sessoes.contains(s)
                        }
                    }
                }

                sessoesPorConversa.removeValue(forKey: conversa)
            } catch {
                cofre.estado.withLock { $0.falha = error.localizedDescription }
                throw error
            }
        }

        func apagarTudo(corte: Int, ordemApagada: Int) throws {
            do {
                let todos = try arquivos.arquivos()
                if !todos.isEmpty {
                    try arquivos.apagar(todos)
                }
                bytesDesdeLimpeza = 0
                bytesDeHoje = 0
                sessoesPorConversa.removeAll()
                cofre.estado.withLock { st in
                    st.diaCheio = nil
                }

                let instante = agora()
                let hoje = LinhaDaTrilha.dia(de: instante, fuso: fuso())
                ultimoDia = hoje
                let passoApagada = PassoDaTrilha(
                    quando: instante,
                    ordem: ordemApagada,
                    tipo: .apagada,
                    rastro: .app,
                    descricao: "Trilha apagada"
                )
                let limpo = LimpezaDaTrilha.preparar(passoApagada)
                let dados = LinhaDaTrilha.codificar(limpo)
                try arquivos.acrescentar(dados, dia: hoje, protocolo: false)
                bytesDeHoje = dados.count
                bytesDesdeLimpeza = dados.count
                notificarAssinantes(limpo)
            } catch {
                cofre.estado.withLock { $0.falha = error.localizedDescription }
                throw error
            }
        }

        private func escreverLinha(_ passo: PassoDaTrilha, dia: String, ajustes: AjustesDaTrilha) {
            let dados = LinhaDaTrilha.codificar(passo)
            let eProtocolo = passo.tipo == .protocolo
            do {
                try arquivos.acrescentar(dados, dia: dia, protocolo: eProtocolo)
                bytesDesdeLimpeza += dados.count
                bytesDeHoje += dados.count
                if !eProtocolo {
                    notificarAssinantes(passo)
                }
                if bytesDesdeLimpeza >= Self.intervaloDeLimpezaEmBytes {
                    bytesDesdeLimpeza = 0
                    aplicarRetencao(hoje: dia, ajustes: ajustes)
                } else if bytesDeHoje > ajustes.maximoEmBytes {
                    verificarDiaCheio(hoje: dia, ajustes: ajustes)
                }
            } catch {
                cofre.estado.withLock { $0.falha = error.localizedDescription }
            }
        }

        private func aplicarRetencao(hoje: String, ajustes: AjustesDaTrilha) {
            do {
                let todos = try arquivos.arquivos()
                let paraApagar = RetencaoDaTrilha.paraApagar(
                    todos, hoje: hoje, dias: ajustes.dias, maximo: ajustes.maximoEmBytes
                )
                if !paraApagar.isEmpty {
                    try arquivos.apagar(paraApagar)
                }
                let conjuntoApagado = Set(paraApagar)
                let somaHoje = todos
                    .filter { $0.dia == hoje && !conjuntoApagado.contains($0) }
                    .reduce(0) { $0 + $1.bytes }
                bytesDeHoje = somaHoje
                if somaHoje > ajustes.maximoEmBytes {
                    marcarDiaCheioSeNecessario(hoje: hoje, ajustes: ajustes)
                }
            } catch {
                cofre.estado.withLock { $0.falha = error.localizedDescription }
            }
        }

        private func verificarDiaCheio(hoje: String, ajustes: AjustesDaTrilha) {
            let jaCheio = cofre.estado.withLock { $0.diaCheio == hoje }
            guard !jaCheio else { return }
            do {
                let todos = try arquivos.arquivos()
                let somaHoje = todos.filter { $0.dia == hoje }.reduce(0) { $0 + $1.bytes }
                bytesDeHoje = somaHoje
                if somaHoje > ajustes.maximoEmBytes {
                    marcarDiaCheioSeNecessario(hoje: hoje, ajustes: ajustes)
                }
            } catch {
                cofre.estado.withLock { $0.falha = error.localizedDescription }
            }
        }

        private func marcarDiaCheioSeNecessario(hoje: String, ajustes: AjustesDaTrilha) {
            let marcouAgora = cofre.estado.withLock { st -> Bool in
                if st.diaCheio == hoje { return false }
                st.diaCheio = hoje
                return true
            }
            guard marcouAgora else { return }
            let passoCheia = PassoDaTrilha(
                quando: agora(),
                ordem: 0,
                tipo: .cheia,
                rastro: .app,
                descricao: "Trilha passou do limite do dia; resto de hoje sem conteúdo",
                campos: ["limiteEmBytes": "\(ajustes.maximoEmBytes)", "bytesDeHoje": "\(bytesDeHoje)"]
            )
            let dados = LinhaDaTrilha.codificar(LimpezaDaTrilha.preparar(passoCheia))
            if (try? arquivos.acrescentar(dados, dia: hoje, protocolo: false)) != nil {
                notificarAssinantes(passoCheia)
            }
        }

        private func notificarAssinantes(_ passo: PassoDaTrilha) {
            let lista = cofre.estado.withLock { Array($0.assinantes.values) }
            for cont in lista {
                cont.yield(passo)
            }
        }
    }
}
