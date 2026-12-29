import Dominio
import Foundation

public protocol LeitorDeCapas: LeitorDePaginas {
    /// Só os bytes, com as mesmas travas de uma página. Quem decide se são mesmo uma imagem é o `ArquivoDeCapas`.
    func baixarImagem(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> Data
}

/// O que já se sabe da capa de um Item.
public enum CapaDoFeed: Hashable, Sendable {
    case arquivo(URL)
    /// A página não indica uma imagem que sirva. Não adianta procurar de novo.
    case nenhuma
}

/// Onde as capas ficam (`conhecimento/capas-do-feed`).
public protocol ArquivoDeCapas: Sendable {
    func ler() -> [ItemDoFeed.ID: CapaDoFeed]
    /// Nulo, ou algo que não serve de capa, fica guardado como `nenhuma`.
    func guardar(_ imagem: Data?, de id: ItemDoFeed.ID) throws -> CapaDoFeed
    func apagar(_ id: ItemDoFeed.ID)
}

/// As imagens das matérias do Feed.
///
/// O Claude não participa: o app lê o Link de cada Item, que a `TriagemDoFeed` já conferiu, e baixa a capa que a página indica.
/// Ela é baixada uma vez, quando o Item chega. A tela só lê do disco, e o site não fica sabendo quando você abre o Feed.
public actor Capas {
    /// Um Item mais antigo que isto e sem capa continua sem.
    public static let diasParaBuscar = 30

    private let leitor: any LeitorDeCapas
    private let arquivo: any ArquivoDeCapas
    private let agora: @Sendable () -> Date
    private var sabidas: [ItemDoFeed.ID: CapaDoFeed]?
    /// Os Itens que o Feed tem agora.
    private var atuais: Set<ItemDoFeed.ID> = []
    /// Cada um só é procurado uma vez até o app fechar. O que falhou por causa da rede tenta de novo na próxima abertura.
    private var tentados: Set<ItemDoFeed.ID> = []
    private var fila: [ItemDoFeed] = []
    private var busca: Task<Void, Never>?

    public nonisolated let mudancas: AsyncStream<[ItemDoFeed.ID: URL]>
    private let avisar: AsyncStream<[ItemDoFeed.ID: URL]>.Continuation

    public init(leitor: any LeitorDeCapas, arquivo: any ArquivoDeCapas, agora: @escaping @Sendable () -> Date = { .now }) {
        self.leitor = leitor
        self.arquivo = arquivo
        self.agora = agora
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Volta logo: as capas que faltam vêm depois, uma de cada vez. Com o Feed desligado, só mostra as que já tem.
    public func acompanhar(_ feed: Feed) {
        atuais = Set(feed.itens.map(\.id))
        let antes = sabidas
        var novas = antes ?? arquivo.ler()
        for id in novas.keys where !atuais.contains(id) {
            arquivo.apagar(id)
            novas[id] = nil
        }
        sabidas = novas
        if novas != antes { publicar() }

        guard feed.ligado else {
            // Ligado de novo, elas voltam para a fila.
            tentados.subtract(fila.map(\.id))
            return fila = []
        }
        let limite = agora().addingTimeInterval(-Double(Self.diasParaBuscar) * 86_400)
        fila += feed.visiveis().filter { $0.chegou >= limite && novas[$0.id] == nil && tentados.insert($0.id).inserted }
        guard busca == nil, !fila.isEmpty else { return }
        busca = Task { await esvaziar() }
    }

    /// Espera a fila acabar.
    func terminar() async { await busca?.value }

    private func esvaziar() async {
        while !fila.isEmpty { await procurar(fila.removeFirst()) }
        busca = nil
    }

    private func procurar(_ item: ItemDoFeed) async {
        let conferir: @Sendable (URL) throws -> URL = { try EnderecoDaWeb($0.absoluteString).url }
        do {
            let pagina = try await leitor.ler(EnderecoDaWeb(item.link).url, conferir: conferir).pagina
            // A página escolhe este endereço: ele passa pelas mesmas travas de um link.
            let capa = pagina.imagem.flatMap { try? conferir($0) }
            var imagem: Data?
            if let capa { imagem = try await leitor.baixarImagem(capa, conferir: conferir) }
            // O Item pode ter saído do Feed durante a espera.
            guard atuais.contains(item.id) else { return }
            sabidas?[item.id] = try arquivo.guardar(imagem, de: item.id)
            publicar()
        } catch {
            // Sem capa, o cartão fica só com o texto.
        }
    }

    private func publicar() {
        avisar.yield((sabidas ?? [:]).compactMapValues { if case .arquivo(let url) = $0 { url } else { nil } })
    }
}
