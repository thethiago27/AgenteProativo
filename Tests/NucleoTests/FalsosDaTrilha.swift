import Aplicacao
import Dominio
import Foundation
import Synchronization

final class AnotadorEmMemoria: Anotador, Sendable {
    private struct Estado: Sendable {
        var passos: [PassoDaTrilha] = []
        var querConteudo: Bool
        var querProtocolo: Bool
    }

    private let estado: Mutex<Estado>

    init(querConteudo: Bool = true, querProtocolo: Bool = false) {
        estado = Mutex(Estado(querConteudo: querConteudo, querProtocolo: querProtocolo))
    }

    var passos: [PassoDaTrilha] {
        estado.withLock { $0.passos }
    }

    var querConteudo: Bool {
        get { estado.withLock { $0.querConteudo } }
        set { estado.withLock { $0.querConteudo = newValue } }
    }

    var querProtocolo: Bool {
        get { estado.withLock { $0.querProtocolo } }
        set { estado.withLock { $0.querProtocolo = newValue } }
    }

    func anotar(_ passo: PassoDaTrilha) {
        var copia = passo
        if copia.rastro == .app, let atual = ContextoDaTrilha.rastro {
            copia.rastro = atual
        }
        estado.withLock { $0.passos.append(copia) }
    }

    func limpar() {
        estado.withLock { $0.passos.removeAll() }
    }
}

final class ArquivosDaTrilhaEmMemoria: ArquivosDaTrilha, Sendable {
    struct Chave: Hashable, Sendable {
        let dia: String
        let protocolo: Bool
    }

    struct ErroSimulado: Error, LocalizedError, Sendable {
        let mensagem: String
        var errorDescription: String? { mensagem }
    }

    private struct Estado: Sendable {
        var dados: [Chave: [Data]] = [:]
        var falhaProximaEscrita: String?
        var falhaSempre: String?
    }

    private let estado = Mutex(Estado())
    private let condicao = NSCondition()
    private let travado = Mutex(false)

    init() {}

    func travar() {
        condicao.lock()
        travado.withLock { $0 = true }
        condicao.unlock()
    }

    func destravar() {
        condicao.lock()
        travado.withLock { $0 = false }
        condicao.broadcast()
        condicao.unlock()
    }

    func falharNaProxima(_ mensagem: String) {
        estado.withLock { $0.falhaProximaEscrita = mensagem }
    }

    func falharSempre(_ mensagem: String?) {
        estado.withLock { $0.falhaSempre = mensagem }
    }

    func esperarSeTravado() {
        condicao.lock()
        while travado.withLock({ $0 }) {
            condicao.wait()
        }
        condicao.unlock()
    }

    func acrescentar(_ linha: Data, dia: String, protocolo: Bool) throws {
        esperarSeTravado()
        try estado.withLock { st in
            if let msg = st.falhaSempre { throw ErroSimulado(mensagem: msg) }
            if let msg = st.falhaProximaEscrita {
                st.falhaProximaEscrita = nil
                throw ErroSimulado(mensagem: msg)
            }
            st.dados[Chave(dia: dia, protocolo: protocolo), default: []].append(linha)
        }
    }

    func arquivos() throws -> [ArquivoDaTrilha] {
        estado.withLock { st in
            st.dados.map { chave, linhas in
                let bytes = linhas.reduce(0) { $0 + $1.count }
                return ArquivoDaTrilha(dia: chave.dia, protocolo: chave.protocolo, bytes: bytes)
            }
        }
    }

    func linhas(dia: String, protocolo: Bool) throws -> [Data] {
        estado.withLock { $0.dados[Chave(dia: dia, protocolo: protocolo)] ?? [] }
    }

    @discardableResult
    func reescrever(dia: String, protocolo: Bool, ficando: (Data) -> Bool) throws -> Int {
        try estado.withLock { st in
            if let msg = st.falhaSempre { throw ErroSimulado(mensagem: msg) }
            let chave = Chave(dia: dia, protocolo: protocolo)
            let atuais = st.dados[chave] ?? []
            let filtradas = atuais.filter(ficando)
            st.dados[chave] = filtradas
            return atuais.count - filtradas.count
        }
    }

    func apagar(_ arquivos: [ArquivoDaTrilha]) throws {
        try estado.withLock { st in
            if let msg = st.falhaSempre { throw ErroSimulado(mensagem: msg) }
            for arq in arquivos {
                st.dados.removeValue(forKey: Chave(dia: arq.dia, protocolo: arq.protocolo))
            }
        }
    }

    func todosOsPassos(protocolo: Bool? = nil) -> [PassoDaTrilha] {
        estado.withLock { st in
            st.dados
                .filter { protocolo == nil || $0.key.protocolo == protocolo }
                .sorted { ($0.key.dia, $0.key.protocolo ? 1 : 0) < ($1.key.dia, $1.key.protocolo ? 1 : 0) }
                .flatMap { $0.value }
                .compactMap { LinhaDaTrilha.decodificar($0) }
        }
    }
}
