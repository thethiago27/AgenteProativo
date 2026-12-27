import Foundation
import Synchronization
@testable import Aplicacao
@testable import Dominio

let repositorio = Repositorio("dono/projeto")!

func evento(_ id: String, assunto: String? = nil, tipo: TipoDeEvento = .ciFalhou, confiavel: Bool = true) -> Evento {
    Evento(id: id, assunto: assunto ?? id, repositorio: repositorio, tipo: tipo, titulo: id, detalhe: "", url: "", autorConfiavel: confiavel)
}

final class FonteFalsa: FonteDeEventos {
    let eventos: Mutex<[Evento]>
    init(_ eventos: [Evento]) { self.eventos = Mutex(eventos) }
    func buscar() async throws -> [Evento] { eventos.withLock { $0 } }
}

struct TriadorFixo: Triador {
    var decisao = Decisao.agir
    func triar(_ evento: Evento) async throws -> Triagem { Triagem(motivo: "fixo", decisao: decisao) }
}

struct MotorFalso: MotorDeAgente {
    var acao: @Sendable (@escaping @Sendable (Acao) async -> Bool) async throws -> String = { _ in "feito" }
    var recebeu: @Sendable (Tarefa) -> Void = { _ in }
    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
        recebeu(tarefa)
        return try await acao(autorizar)
    }
}

final class OficinaFalsa: Oficina {
    struct Contagem { var publicados = 0, descartados = 0, desfeitos = 0 }
    let arquivos: [String]
    let contagem = Mutex(Contagem())
    init(arquivos: [String] = ["a.ts"]) { self.arquivos = arquivos }

    func preparar(_ evento: Evento) async throws -> Bancada {
        let raiz = FileManager.default.temporaryDirectory
        return Bancada(raiz: raiz, pasta: raiz, base: "main", branch: "agente/x")
    }
    func arquivosAlterados(em bancada: Bancada) async throws -> [String] { arquivos }
    func publicar(_ bancada: Bancada, evento: Evento, resumo: String) async throws -> PullRequest {
        contagem.withLock { $0.publicados += 1 }
        return PullRequest(numero: 1, url: "", branch: bancada.branch)
    }
    func descartar(_ bancada: Bancada) async { contagem.withLock { $0.descartados += 1 } }
    func desfazer(_ pullRequest: PullRequest, em repositorio: Repositorio) async throws { contagem.withLock { $0.desfeitos += 1 } }
}

struct AprovadorFixo: Aprovador {
    var resposta = Resposta.aprovado
    func pedir(_ pedido: Pedido) async -> Resposta { resposta }
}

final class MemoriaFalsa: Memoria {
    let estado: Mutex<Estado>
    init(_ estado: Estado = Estado()) { self.estado = Mutex(estado) }
    func carregar() throws -> Estado { estado.withLock { $0 } }
    func salvar(_ novo: Estado) throws { estado.withLock { $0 = novo } }
}

final class Relogio: Sendable {
    let instante = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var agora: Date { instante.withLock { $0 } }
    func avancar(_ segundos: TimeInterval) { instante.withLock { $0 += segundos } }
}
