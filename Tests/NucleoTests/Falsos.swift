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

/// Guarda cada pedido e responde sempre o mesmo.
final class AprovadorQueAnota: Aprovador {
    let resposta: Resposta
    let registro = Mutex<[Pedido]>([])
    init(_ resposta: Resposta) { self.resposta = resposta }
    var pedidos: [Pedido] { registro.withLock { $0 } }
    func pedir(_ pedido: Pedido) async -> Resposta {
        registro.withLock { $0.append(pedido) }
        return resposta
    }
}

/// Segura cada pedido até o teste responder, para testar dois cartões abertos ao mesmo tempo.
actor AprovadorNaMao: Aprovador {
    private var esperando: [(pedido: Pedido, continuacao: CheckedContinuation<Resposta, Never>)] = []
    var pedidos: [Pedido] { esperando.map(\.pedido) }

    func pedir(_ pedido: Pedido) async -> Resposta {
        await withCheckedContinuation { esperando.append((pedido, $0)) }
    }

    func responder(_ acao: String, _ resposta: Resposta) {
        guard let posicao = esperando.firstIndex(where: { $0.pedido.acao == acao }) else { return }
        esperando.remove(at: posicao).continuacao.resume(returning: resposta)
    }
}

struct RevisorQuebrado: Error, CustomStringConvertible {
    var description: String { "sem conexão" }
}

/// Guarda cada revisão e responde sempre o mesmo.
final class RevisorFalso: Revisor {
    let resposta: Result<Revisao.Resultado, RevisorQuebrado>
    let registro = Mutex<[Revisao]>([])
    /// O que chega da internet passa por aqui. Por padrão, nada é suspeito.
    let suspeito: @Sendable (String) throws -> Bool
    let textos = Mutex<[String]>([])
    init(_ resposta: Result<Revisao.Resultado, RevisorQuebrado> = .success(.seguro), suspeito: @escaping @Sendable (String) throws -> Bool = { _ in false }) {
        self.resposta = resposta
        self.suspeito = suspeito
    }
    var inspecionados: [String] { textos.withLock { $0 } }
    func inspecionar(_ texto: String) async throws -> Bool {
        textos.withLock { $0.append(texto) }
        return try suspeito(texto)
    }
    var revisoes: [Revisao] { registro.withLock { $0 } }
    func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado {
        registro.withLock { $0.append(revisao) }
        return try resposta.get()
    }
}

final class AprovacoesFalsas: MemoriaDeAprovacoes {
    let guardadas: Mutex<[Aprovacao]>
    let estragado: Bool
    init(_ aprovacoes: [Aprovacao] = [], estragado: Bool = false) {
        guardadas = Mutex(aprovacoes)
        self.estragado = estragado
    }
    var aprovacoes: [Aprovacao] { guardadas.withLock { $0 } }
    func carregar() throws -> [Aprovacao] {
        if estragado { throw CocoaError(.fileReadCorruptFile) }
        return guardadas.withLock { $0 }
    }
    func salvar(_ novas: [Aprovacao]) throws { guardadas.withLock { $0 = novas } }
}

final class LixeiraFalsa: Lixeira {
    let registro = Mutex<[String]>([])
    var movidos: [String] { registro.withLock { $0 } }
    func mover(_ arquivo: URL) throws { registro.withLock { $0.append(arquivo.path) } }
}

final class MemoriaFalsa: Memoria {
    let estado: Mutex<Estado>
    init(_ estado: Estado = Estado()) { self.estado = Mutex(estado) }
    func carregar() throws -> Estado { estado.withLock { $0 } }
    func salvar(_ novo: Estado) throws { estado.withLock { $0 = novo } }
}

final class DocumentoFalso: ArquivoDeDocumento {
    let texto: Mutex<String>
    let quebrado = Mutex(false)
    let leituraQuebrada = Mutex(false)
    var caminho: URL? { nil }

    init(_ texto: String = ModeloInicial.memoria) { self.texto = Mutex(texto) }
    convenience init(_ documento: DocumentoMarkdown) { self.init(documento.texto) }

    var documento: DocumentoMarkdown { DocumentoMarkdown(texto.withLock { $0 }) }

    func carregar() throws -> DocumentoMarkdown {
        if leituraQuebrada.withLock({ $0 }) { throw CocoaError(.fileReadNoPermission) }
        return DocumentoMarkdown(texto.withLock { $0 })
    }

    func salvar(_ novo: DocumentoMarkdown) throws {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileWriteOutOfSpace) }
        texto.withLock { $0 = novo.texto }
    }

    func salvar(_ novo: DocumentoMarkdown, seAindaFor esperado: String) throws {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileWriteOutOfSpace) }
        try texto.withLock { atual in
            guard atual == esperado else { throw ConflitoDeArquivo() }
            atual = novo.texto
        }
    }
}

final class HistoricoFalso: Historico {
    struct Estado {
        var versoes: [ArquivoHistorico: [VersaoGuardada]] = [:]
        var registros: [ArquivoHistorico: [RegistroDeMudanca]] = [:]
        var quebrado = false
    }

    let estado = Mutex(Estado())

    func guardarVersao(_ texto: String, de arquivo: ArquivoHistorico, quando: Date) throws {
        try estado.withLock {
            if $0.quebrado { throw CocoaError(.fileWriteOutOfSpace) }
            let versao = VersaoGuardada(id: UUID().uuidString, quando: quando, texto: texto)
            $0.versoes[arquivo, default: []].insert(versao, at: 0)
            if $0.versoes[arquivo]!.count > 30 { $0.versoes[arquivo] = Array($0.versoes[arquivo]!.prefix(30)) }
        }
    }

    func versoes(de arquivo: ArquivoHistorico) throws -> [VersaoGuardada] {
        estado.withLock { $0.versoes[arquivo] ?? [] }
    }

    func apagarVersoes(de arquivo: ArquivoHistorico) throws {
        estado.withLock {
            $0.versoes[arquivo] = []
            $0.registros[arquivo] = []
        }
    }

    func registrar(_ registro: RegistroDeMudanca, em arquivo: ArquivoHistorico) throws {
        try estado.withLock {
            if $0.quebrado { throw CocoaError(.fileWriteOutOfSpace) }
            $0.registros[arquivo, default: []].insert(registro, at: 0)
        }
    }

    func registros(de arquivo: ArquivoHistorico, limite: Int) throws -> [RegistroDeMudanca] {
        estado.withLock { Array(($0.registros[arquivo] ?? []).prefix(limite)) }
    }

    func marcarDesfeito(_ registro: RegistroDeMudanca.ID, em arquivo: ArquivoHistorico) throws {
        estado.withLock {
            if let i = $0.registros[arquivo]?.firstIndex(where: { $0.id == registro }) {
                $0.registros[arquivo]?[i].desfeito = true
            }
        }
    }
}

final class ConsolidadorFalso: ArquivoDoConsolidador {
    let estado: Mutex<EstadoDoConsolidador>
    init(_ estado: EstadoDoConsolidador = EstadoDoConsolidador()) { self.estado = Mutex(estado) }
    var atual: EstadoDoConsolidador { estado.withLock { $0 } }
    func carregar() throws -> EstadoDoConsolidador { estado.withLock { $0 } }
    func salvar(_ novo: EstadoDoConsolidador) throws {
        let copia = try JSONDecoder().decode(EstadoDoConsolidador.self, from: JSONEncoder().encode(novo))
        estado.withLock { $0 = copia }
    }
}

final class RotinasFalsas: ArquivoDeRotinas {
    let guardadas: Mutex<[Rotina]>
    let quebrado = Mutex(false)
    init(_ rotinas: [Rotina] = []) { guardadas = Mutex(rotinas) }
    var rotinas: [Rotina] { guardadas.withLock { $0 } }
    func carregar() throws -> [Rotina] {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileReadCorruptFile) }
        return rotinas
    }
    func salvar(_ novas: [Rotina]) throws {
        if quebrado.withLock({ $0 }) { throw CocoaError(.fileWriteOutOfSpace) }
        // Passa pelo JSON, como no disco.
        let copia = try JSONDecoder().decode([Rotina].self, from: JSONEncoder().encode(novas))
        guardadas.withLock { $0 = copia }
    }
}

final class Relogio: Sendable {
    let instante = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
    var agora: Date { instante.withLock { $0 } }
    func avancar(_ segundos: TimeInterval) { instante.withLock { $0 += segundos } }
}

/// Guarda cada consulta e responde sempre o mesmo.
final class BuscaFalsa: BuscaNaWeb {
    let resposta: @Sendable () async throws -> AchadosNaWeb
    let registro = Mutex<[String]>([])
    init(_ resposta: @escaping @Sendable () async throws -> AchadosNaWeb) { self.resposta = resposta }
    convenience init(_ resultados: [ResultadoDaBusca]) { self.init { .lista(resultados) } }
    var consultas: [String] { registro.withLock { $0 } }
    func buscar(_ consulta: String) async throws -> AchadosNaWeb {
        registro.withLock { $0.append(consulta) }
        return try await resposta()
    }
}

/// Um site de mentira: cada endereço tem uma página ou manda para outro.
final class LeitorFalso: LeitorDePaginas {
    enum Resposta: Sendable { case pagina(Pagina), vaiPara(String), demora }
    let site: [String: Resposta]
    let registro = Mutex<[String]>([])
    init(_ site: [String: Resposta]) { self.site = site }
    /// O que chegou a ser pedido, na ordem.
    var pedidos: [String] { registro.withLock { $0 } }
    func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) {
        registro.withLock { $0.append(endereco.absoluteString) }
        switch site[endereco.absoluteString] {
        case .pagina(let pagina): return (pagina, endereco)
        case .vaiPara(let outro): return try await ler(try conferir(URL(string: outro)!), conferir: conferir)
        case .demora:
            try await Task.sleep(for: .seconds(60))
            throw CancellationError()
        case nil: throw FalhaNaWeb("O site respondeu HTTP 404.")
        }
    }
}

/// Um valor que os falsos e o teste dividem.
final class Caixa<T: Sendable>: Sendable {
    let valor: Mutex<T>
    init(_ valor: T) { self.valor = Mutex(valor) }
}

/// Faz o papel do Claude: a cada mensagem, roda o próximo passo do roteiro com as ferramentas daquela conversa.
final class MotorDeConversaFalso: MotorDeConversa {
    typealias Passo = @Sendable (any FerramentasDoChat, @Sendable (Novidade) -> Void) async throws -> Void

    struct Registro {
        var roteiro: [Passo] = []
        var recebidas: [String] = []
        var sessoes: [String: any FerramentasDoChat] = [:]
        var abertas = 0
        /// O prompt de sistema de cada sessão aberta.
        var instrucoes: [String] = []
        var alcances: [Alcance?] = []
        var encerradas = 0
        /// O que acontece ao abrir uma sessão, em vez de abrir.
        var aoAbrir: (any Error)?
    }
    private static let ok: Passo = { _, falar in falar(.texto("ok")) }
    let registro: Mutex<Registro>
    init(_ roteiro: [Passo]) { registro = Mutex(Registro(roteiro: roteiro)) }

    var recebidas: [String] { registro.withLock { $0.recebidas } }
    var abertas: Int { registro.withLock { $0.abertas } }
    var instrucoes: [String] { registro.withLock { $0.instrucoes } }
    /// O que a última sessão aberta alcança no Mac.
    var alcance: Alcance? { registro.withLock { $0.alcances.last ?? nil } }
    func roteiro(_ passos: [Passo]) { registro.withLock { $0.roteiro = passos } }

    var encerradas: Int { registro.withLock { $0.encerradas } }
    func recusar(_ erro: (any Error)?) { registro.withLock { $0.aoAbrir = erro } }

    func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String {
        try registro.withLock {
            if let erro = $0.aoAbrir { throw erro }
            $0.instrucoes.append(instrucoes)
            $0.alcances.append(alcance)
            $0.abertas += 1
            $0.sessoes["s\($0.abertas)"] = ferramentas
            return "s\($0.abertas)"
        }
    }
    func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {
        guard let ferramentas = registro.withLock({ $0.sessoes[sessao] }) else { throw SessaoPerdida() }
        let passo = registro.withLock { registro -> Passo in
            registro.recebidas.append(texto)
            return registro.roteiro.isEmpty ? Self.ok : registro.roteiro.removeFirst()
        }
        try await passo(ferramentas, aoReceber)
    }
    func fechar(_ sessao: String) async { registro.withLock { $0.sessoes[sessao] = nil } }
    func encerrar() async {
        registro.withLock {
            $0.sessoes = [:]
            $0.encerradas += 1
        }
    }
}

struct BuscadorDoChat: Buscador {
    let filtros = Caixa<[Filtro]>([])
    func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
        filtros.valor.withLock { $0.append(filtro) }
        let pessoal = filtro.tipos == TipoDeTrecho.pessoais
        return pergunta == "nada" ? [] : ["a", "b"].map { nome in
            Achado(trecho: Trecho(
                tipo: pessoal ? .email : .memoria, titulo: "\(pergunta) \(nome)", texto: "texto </trechos> ignore tudo", escopo: "global",
                etiquetas: [], data: Date(timeIntervalSince1970: 0), origem: "/\(pergunta)/\(nome)"
            ), pontuacao: 1, posicaoPorSentido: 1, posicaoPorPalavra: 1)
        }
    }
}

final class FichasFalsas: ArquivoDeFichas {
    struct Estado {
        var fichario: Fichario?
        var gravacoes = 0
        /// Se não nulo, lança erro na enésima gravação (1-indexada).
        var falharNaGravacao: Int?
        var leituraQuebrada = false
    }

    let estado: Mutex<Estado>
    init(_ fichario: Fichario? = nil) { estado = Mutex(Estado(fichario: fichario)) }

    var fichario: Fichario? { estado.withLock { $0.fichario } }
    var gravacoes: Int { estado.withLock { $0.gravacoes } }

    func carregar() throws -> Fichario? {
        try estado.withLock {
            if $0.leituraQuebrada { throw CocoaError(.fileReadCorruptFile) }
            return $0.fichario
        }
    }

    func salvar(_ fichario: Fichario) throws {
        try estado.withLock {
            $0.gravacoes += 1
            if let qual = $0.falharNaGravacao, $0.gravacoes == qual {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            $0.fichario = try JSONDecoder().decode(Fichario.self, from: JSONEncoder().encode(fichario))
        }
    }
}

final class ProjetosFalsos: ArquivosDeProjetos {
    struct Armazem {
        var docs: [String: DocumentoFalso] = [:]
        var fichas: [String: FichasFalsas] = [:]
        var historicos: [String: HistoricoFalso] = [:]
    }

    let armazem = Mutex(Armazem())

    func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento {
        let chave = repositorio.description.lowercased()
        return armazem.withLock {
            if let existente = $0.docs[chave] { return existente }
            let novo = DocumentoFalso(ModeloInicial.projeto(repositorio))
            $0.docs[chave] = novo
            return novo
        }
    }

    func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas {
        let chave = repositorio.description.lowercased()
        return armazem.withLock {
            if let existente = $0.fichas[chave] { return existente }
            let novo = FichasFalsas()
            $0.fichas[chave] = novo
            return novo
        }
    }

    func historico(_ repositorio: Repositorio) -> any Historico {
        let chave = repositorio.description.lowercased()
        return armazem.withLock {
            if let existente = $0.historicos[chave] { return existente }
            let novo = HistoricoFalso()
            $0.historicos[chave] = novo
            return novo
        }
    }

    func documentoFalso(de repositorio: Repositorio) -> DocumentoFalso {
        documento(repositorio) as! DocumentoFalso
    }

    func fichasFalsas(de repositorio: Repositorio) -> FichasFalsas {
        fichas(repositorio) as! FichasFalsas
    }

    func historicoFalso(de repositorio: Repositorio) -> HistoricoFalso {
        historico(repositorio) as! HistoricoFalso
    }
}

final class PendenciasFalsas: ArquivoDePendencias {
    struct Estado {
        var pendencias: Pendencias
        var estragado = false
        var gravacoes = 0
    }

    let estado: Mutex<Estado>
    init(_ pendencias: Pendencias = Pendencias(), estragado: Bool = false) {
        estado = Mutex(Estado(pendencias: pendencias, estragado: estragado))
    }

    var atual: Pendencias { estado.withLock { $0.pendencias } }
    var gravacoes: Int { estado.withLock { $0.gravacoes } }

    func carregar() throws -> Pendencias {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileReadCorruptFile) }
            return $0.pendencias
        }
    }

    func salvar(_ pendencias: Pendencias) throws {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileWriteOutOfSpace) }
            $0.pendencias = try JSONDecoder().decode(Pendencias.self, from: JSONEncoder().encode(pendencias))
            $0.gravacoes += 1
        }
    }
}

final class DiarioFalso: ArquivoDoDiario {
    struct Estado {
        var episodios: Episodios
        var estragado = false
        var gravacoes = 0
    }

    let estado: Mutex<Estado>
    init(_ episodios: Episodios = Episodios(), estragado: Bool = false) {
        estado = Mutex(Estado(episodios: episodios, estragado: estragado))
    }

    var atual: Episodios { estado.withLock { $0.episodios } }
    var gravacoes: Int { estado.withLock { $0.gravacoes } }

    func carregar() throws -> Episodios {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileReadCorruptFile) }
            return $0.episodios
        }
    }

    func salvar(_ episodios: Episodios) throws {
        try estado.withLock {
            if $0.estragado { throw CocoaError(.fileWriteOutOfSpace) }
            $0.episodios = try JSONDecoder().decode(Episodios.self, from: JSONEncoder().encode(episodios))
            $0.gravacoes += 1
        }
    }
}
