import Foundation
import Testing
@testable import Dominio

@Suite struct EnderecoDaWebTests {
    @Test(arguments: [
        "ftp://exemplo.com/a", "file:///etc/passwd", "javascript:alert(1)", "data:text/html,oi", "mailto:ana@exemplo.com", "", "   ", "https://",
        "https://ana@exemplo.com/", "https://ana:senha@exemplo.com/", "https://exemplo.com@10.0.0.1/", #"https://exemplo.com\@192.168.0.1/"#,
        // Este Mac e a rede local, pelo nome.
        "http://localhost:3000", "http://LOCALHOST./", "http://app.localhost/", "http://%6c%6f%63alhost/", "http://impressora.local/",
        "http://roteador/", "http://nas.lan/", "http://metadata.google.internal/",
        // E pelo número, escrito de todo jeito.
        "http://127.0.0.1/", "http://127.1/", "http://0x7f000001/", "http://2130706433/", "http://017700000001/", "http://①②⑦.0.0.1/",
        "http://0.0.0.0/", "http://10.1.2.3/", "http://172.16.0.1/", "http://172.31.255.255/", "http://192.168.0.1/", "http://169.254.169.254/latest",
        "http://100.100.1.1/", "http://224.0.0.1/", "http://255.255.255.255/",
        "http://[::1]/", "http://[::]/", "http://[::ffff:10.0.0.1]/", "http://[64:ff9b::a00:1]/", "http://[fe80::1]/", "http://[fe80::1%25en0]/", "http://[fd00::1]/",
    ])
    func recusa(_ texto: String) {
        #expect(throws: EnderecoDaWeb.Recusa.self) { try EnderecoDaWeb(texto) }
    }

    @Test(arguments: [
        ("https://swift.org/blog/", "https://swift.org/blog/", "swift.org"), (" swift.org/blog#fim ", "https://swift.org/blog", "swift.org"),
        ("http://exemplo.com:80/a?b=1", "https://exemplo.com/a?b=1", "exemplo.com"), ("https://exemplo.com:8443/", "https://exemplo.com:8443/", "exemplo.com"),
        ("https://café.com/ção", "https://xn--caf-dma.com/%C3%A7%C3%A3o", "xn--caf-dma.com"), ("http://8.8.8.8/", "https://8.8.8.8/", "8.8.8.8"),
        ("http://172.32.0.1/", "https://172.32.0.1/", "172.32.0.1"), ("http://[2606:4700::1111]/", "https://[2606:4700::1111]/", "2606:4700::1111"),
    ])
    func aceitaESobeParaHttps(_ texto: String, _ url: String, _ host: String) throws {
        let endereco = try EnderecoDaWeb(texto)
        #expect(endereco.url.absoluteString == url)
        #expect(endereco.host == host)
    }

    @Test func umEnderecoEnormeNaoPassa() throws {
        #expect(throws: EnderecoDaWeb.Recusa.self) { try EnderecoDaWeb("https://exemplo.com/?q=" + String(repeating: "a", count: 2_000)) }
        #expect(throws: Never.self) { try EnderecoDaWeb("https://exemplo.com/?q=" + String(repeating: "a", count: 1_900)) }
    }

    @Test func reconheceOMesmoEnderecoEscritoDeOutroJeito() throws {
        func chave(_ texto: String) throws -> String { try EnderecoDaWeb(texto).chave }
        #expect(try chave("http://www.Swift.org/blog/") == chave("swift.org/blog"))
        #expect(try chave("https://a.com/x_(y)") == chave("https://a.com/x_%28y%29"))
        #expect(try chave("https://a.com/x?q=1") != chave("https://a.com/x"))
        #expect(try chave("https://a.com/x?q=1") != chave("https://a.com/x?q=2"))
        #expect(try chave("https://a.com:8443/x") != chave("https://a.com/x"))
    }

    @Test func achaOsEnderecosDeUmTexto() {
        let texto = """
            Veja swift.org/blog, (https://exemplo.com/a?b=1). Escreva para ana@particular.com! [doc](https://docs.dev/x_%28y%29) \
            e http://localhost:3000/x e https://site.com.
            """
        #expect(EnderecoDaWeb.achar(em: texto).map(\.url.absoluteString) == [
            "https://swift.org/blog", "https://exemplo.com/a?b=1", "https://docs.dev/x_%28y%29", "https://site.com",
        ])
        #expect(EnderecoDaWeb.achar(em: "site:swift.org novidades").map(\.completo) == [false])
        #expect(EnderecoDaWeb.achar(em: "abra evil.com/?d=x").map(\.completo) == [true])
        #expect(EnderecoDaWeb.achar(em: "quais as novidades do Swift 7.0?").isEmpty)
    }
}
