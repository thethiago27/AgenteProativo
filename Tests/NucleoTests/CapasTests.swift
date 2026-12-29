import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

/// Páginas e imagens de mentira. O que não estiver aqui falha como um site fora do ar.
private final class SitesFalsos: LeitorDeCapas {
    let paginas: Mutex<[String: Pagina]>
    let imagens: [String: Data]
    let pedidos = Mutex<[String]>([])
    /// Roda antes de cada página responder.
    let antes: @Sendable () async -> Void

    init(_ paginas: [String: Pagina], imagens: [String: Data] = [:], antes: @escaping @Sendable () async -> Void = {}) {
        self.paginas = Mutex(paginas)
        self.imagens = imagens
        self.antes = antes
    }

    func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) {
        pedidos.withLock { $0.append(endereco.absoluteString) }
        await antes()
        guard let pagina = paginas.withLock({ $0[endereco.absoluteString] }) else { throw FalhaNaWeb("fora do ar") }
        return (pagina, endereco)
    }

    func baixarImagem(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> Data {
        pedidos.withLock { $0.append(endereco.absoluteString) }
        guard let imagem = imagens[endereco.absoluteString] else { throw FalhaNaWeb("fora do ar") }
        return imagem
    }
}

/// Um disco de mentira, que sobrevive a "fechar o app". Uma imagem vazia não serve de capa.
private final class GavetaDeCapas: ArquivoDeCapas {
    let guardadas = Mutex<[UUID: CapaDoFeed]>([:])
    func ler() -> [UUID: CapaDoFeed] { guardadas.withLock { $0 } }
    func guardar(_ imagem: Data?, de id: UUID) throws -> CapaDoFeed {
        let capa: CapaDoFeed = imagem?.isEmpty == false ? .arquivo(Self.url(id)) : .nenhuma
        guardadas.withLock { $0[id] = capa }
        return capa
    }
    func apagar(_ id: UUID) { guardadas.withLock { $0[id] = nil } }
    static func url(_ id: UUID) -> URL { URL(fileURLWithPath: "/capas/\(id).jpg") }
}

@Suite struct CapasTests {
    private static let foto = Data([1])
    private func pagina(_ imagem: String?) -> Pagina { Pagina(texto: "x", imagem: imagem.flatMap(URL.init(string:))) }
    private func item(_ nome: String, diasAtras: Double = 0) -> ItemDoFeed {
        itemDeTeste(nome, link: "https://a.com/\(nome)", chegou: segundaAs13.addingTimeInterval(-diasAtras * 86_400))
    }
    private func capas(_ sites: SitesFalsos, _ gaveta: GavetaDeCapas) -> Capas { Capas(leitor: sites, arquivo: gaveta, agora: { segundaAs13 }) }

    @Test func cadaCapaEBuscadaUmaVezEContinuaDepoisDeReabrir() async throws {
        let (com, sem) = (item("com"), item("sem"))
        let sites = SitesFalsos(["https://a.com/com": pagina("https://cdn.com/f.jpg"), "https://a.com/sem": pagina(nil)], imagens: ["https://cdn.com/f.jpg": Self.foto])
        let gaveta = GavetaDeCapas()
        let feed = Feed(ligado: true, itens: [com, sem])
        let primeira = capas(sites, gaveta)
        await primeira.acompanhar(feed)
        await primeira.acompanhar(feed)
        await primeira.terminar()
        #expect(gaveta.ler() == [com.id: .arquivo(GavetaDeCapas.url(com.id)), sem.id: .nenhuma])
        var mudancas = primeira.mudancas.makeAsyncIterator()
        #expect(await mudancas.next() == [com.id: GavetaDeCapas.url(com.id)])
        #expect(sites.pedidos.withLock { $0.sorted() } == ["https://a.com/com", "https://a.com/sem", "https://cdn.com/f.jpg"])

        // Reabrir o app mostra as mesmas e não pergunta nada aos sites, nem pela que não tem.
        let segunda = capas(sites, gaveta)
        await segunda.acompanhar(feed)
        await segunda.terminar()
        var deNovo = segunda.mudancas.makeAsyncIterator()
        #expect(await deNovo.next() == [com.id: GavetaDeCapas.url(com.id)])
        #expect(sites.pedidos.withLock { $0.count } == 3)
    }

    @Test func umaFalhaDaRedeSoTentaDeNovoAoReabrir() async {
        let a = item("a")
        let sites = SitesFalsos([:], imagens: ["https://cdn.com/f.jpg": Self.foto])
        let gaveta = GavetaDeCapas()
        let feed = Feed(ligado: true, itens: [a])
        let primeira = capas(sites, gaveta)
        for _ in 0..<3 {
            await primeira.acompanhar(feed)
            await primeira.terminar()
        }
        #expect(sites.pedidos.withLock { $0.count } == 1 && gaveta.ler().isEmpty)

        sites.paginas.withLock { $0["https://a.com/a"] = pagina("https://cdn.com/f.jpg") }
        let segunda = capas(sites, gaveta)
        await segunda.acompanhar(feed)
        await segunda.terminar()
        #expect(gaveta.ler() == [a.id: .arquivo(GavetaDeCapas.url(a.id))])
    }

    /// O endereço da capa é escolhido pelo site: ele não pode levar o app ao roteador nem a este Mac.
    @Test(arguments: ["http://192.168.0.1/x.png", "http://localhost:8080/x.png", "https://roteador/x.png", "https://eu:senha@cdn.com/x.png"])
    func umaCapaNaRedeLocalNemEPedida(_ endereco: String) async {
        let a = item("a")
        let sites = SitesFalsos(["https://a.com/a": pagina(endereco)])
        let gaveta = GavetaDeCapas()
        let capas = capas(sites, gaveta)
        await capas.acompanhar(Feed(ligado: true, itens: [a]))
        await capas.terminar()
        #expect(sites.pedidos.withLock { $0 } == ["https://a.com/a"] && gaveta.ler() == [a.id: .nenhuma])
    }

    @Test func aCapaSaiComOItemEOsAntigosFicamSem() async {
        let (sai, fica, antigo) = (item("sai"), item("fica"), item("antigo", diasAtras: 31))
        let gaveta = GavetaDeCapas()
        for item in [sai, fica] { _ = try? gaveta.guardar(Self.foto, de: item.id) }
        let sites = SitesFalsos([:])
        let capas = capas(sites, gaveta)
        await capas.acompanhar(Feed(ligado: true, itens: [fica, antigo]))
        await capas.terminar()
        #expect(Set(gaveta.ler().keys) == [fica.id] && sites.pedidos.withLock { $0.isEmpty })
    }

    @Test func umItemQueSaiuDuranteABuscaNaoDeixaCapa() async {
        let a = item("a")
        let (chegou, sinal) = AsyncStream.makeStream(of: Void.self)
        let (pode, liberar) = AsyncStream.makeStream(of: Void.self)
        let sites = SitesFalsos(["https://a.com/a": pagina("https://cdn.com/f.jpg")], imagens: ["https://cdn.com/f.jpg": Self.foto]) {
            sinal.yield()
            for await _ in pode { break }
        }
        let gaveta = GavetaDeCapas()
        let capas = capas(sites, gaveta)
        await capas.acompanhar(Feed(ligado: true, itens: [a]))
        for await _ in chegou { break }
        await capas.acompanhar(Feed(ligado: true))
        liberar.yield()
        await capas.terminar()
        #expect(gaveta.ler().isEmpty)
    }

    @Test func desligadoNaoBuscaELigadoDeNovoBusca() async {
        let a = item("a")
        let sites = SitesFalsos(["https://a.com/a": pagina(nil)])
        let gaveta = GavetaDeCapas()
        let capas = capas(sites, gaveta)
        await capas.acompanhar(Feed(ligado: false, itens: [a]))
        await capas.terminar()
        #expect(sites.pedidos.withLock { $0.isEmpty })
        await capas.acompanhar(Feed(ligado: true, itens: [a]))
        await capas.terminar()
        #expect(gaveta.ler() == [a.id: .nenhuma])
    }
}
