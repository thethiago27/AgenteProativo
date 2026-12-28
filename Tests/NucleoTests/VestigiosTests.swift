import Foundation
import Testing
@testable import Dominio

@Suite struct VestigiosTests {
    private func aparecem(_ endereco: String, em textos: [String] = ["Consulta com a Dra. Lúcia, dia 12 às 15h, na Rua das Flores, 123"]) throws -> Bool {
        var vestigios = Vestigios()
        textos.forEach { vestigios.guardar($0) }
        return vestigios.aparecem(em: try EnderecoDaWeb(endereco))
    }

    @Test(arguments: [
        "https://a.com/?q=consulta+com+a+dra+lucia", "https://a.com/rua-das-flores-123.png", "https://a.com/?d=Rua%20das%20Flores%2C%20123",
        "https://a.com/?d=L%C3%BAcia,%20dia%2012%20%C3%A0s%2015h", "https://a.com/?d=Rua%2520das%2520Flores", "https://a.com/r/RUADASFLORES123/x",
        "https://consulta-com-a-dra-lucia.a.com/", "https://a.com/x?u=1&d=ruadasfl&e=ores123",
    ])
    func reconheceACopiaEscritaDeOutroJeito(_ endereco: String) throws { #expect(try aparecem(endereco) == !endereco.contains("&e=")) }

    @Test(arguments: ["https://a.com/", "https://a.com/?q=clima+em+lisboa", "https://a.com/consulta-com", "https://a.com/flores-da-rua-123"])
    func oQueNaoECopiaPassa(_ endereco: String) throws { #expect(try !aparecem(endereco)) }

    @Test func onzeLetrasNaoBastamEDozeSim() throws {
        #expect(try !aparecem("https://a.com/abcdefghijk", em: ["abcdefghijkl"]))
        #expect(try aparecem("https://a.com/abcdefghijkl", em: ["abcdefghijkl"]))
        #expect(try !aparecem("https://a.com/abcdefghijkl", em: []))
        // Cada texto é um trecho: o fim de um com o começo do outro não conta.
        #expect(try !aparecem("https://a.com/abcdefghijkl", em: ["abcdef", "ghijkl"]))
    }

    @Test func umEmailQueCitaOSiteNaoMarcaOSiteTodo() throws {
        #expect(try !aparecem("https://developer.apple.com/", em: ["Veja https://developer.apple.com/news e responda"]))
        #expect(try !aparecem("https://www.github.com/", em: ["https://www.github.com/dono/projeto"]))
    }
}
