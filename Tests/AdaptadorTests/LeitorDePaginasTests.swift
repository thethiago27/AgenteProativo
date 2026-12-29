import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite("LeitorDePaginasTests")
struct LeitorDePaginasTests {
    @Test func extraiTrechoAteProximoTituloDeMesmoNivelEAusenteRetornaNulo() {
        let md = """
        # Guia
        Introdução
        ## Instalação
        Instale o Xcode.
        ### Requisitos
        macOS 26.
        ## Uso
        Rode o app.
        """
        let trecho = LeitorDePaginasWeb.extrairTrecho(de: md, titulo: "Instalacao")
        #expect(trecho?.count == 3) // "Instale o Xcode.", "### Requisitos", "macOS 26."
        #expect(LeitorDePaginasWeb.extrairTrecho(de: md, titulo: "Inexistente") == nil)
    }

    @Test func extraiPrecoEmCentavosNaMoedaEVariante() {
        let texto = "Mac Mini M4 16GB em promoção por R$ 4.990,00 à vista."
        #expect(LeitorDePaginasWeb.extrairPreco(de: texto, produto: "Mac Mini M4", variante: "16GB", moeda: "BRL") == 499_000)
        #expect(LeitorDePaginasWeb.extrairPreco(de: texto, produto: "Mac Mini M4", variante: "32GB", moeda: "BRL") == nil)
        #expect(LeitorDePaginasWeb.extrairPreco(de: texto, produto: "Mac Mini M4", variante: "16GB", moeda: "USD") == nil)
    }

    @Test func extraiFeedRSSAtomEDetectaLinkAlternate() {
        let rss = """
        <rss version="2.0"><channel>
          <item><guid>id-1</guid><link>https://exemplo.org/1</link></item>
          <item><link>https://exemplo.org/2</link></item>
        </channel></rss>
        """
        #expect(LeitorDePaginasWeb.extrairFeed(de: rss) == ["id-1", "https://exemplo.org/2"])

        let atom = """
        <feed xmlns="http://www.w3.org/2005/Atom">
          <entry><id>tag:exemplo,2026:1</id><link href="https://exemplo.org/a1"/></entry>
          <entry><link href="https://exemplo.org/a2"/></entry>
        </feed>
        """
        #expect(LeitorDePaginasWeb.extrairFeed(de: atom) == ["tag:exemplo,2026:1", "https://exemplo.org/a2"])

        let html = """
        <html><head>
          <link rel="alternate" type="application/rss+xml" href="/feed.xml" />
        </head><body></body></html>
        """
        #expect(LeitorDePaginasWeb.detectarFeed(em: html, base: URL(string: "https://exemplo.org/blog/")!) == URL(string: "https://exemplo.org/feed.xml"))
    }

    @Test func travaDeEnderecoLocalRecusaSemRede() async {
        let leitor = LeitorDePaginasWeb()
        await #expect(throws: ErroDeFonteDeAcompanhamento.self) {
            _ = try await leitor.lerPagina(url: "http://127.0.0.1:8080/segredo", titulo: "Teste")
        }
    }

    private func preco(_ texto: String, _ produto: String = "Mac Mini M4", variante: String? = nil, moeda: String = "BRL") -> Int? {
        LeitorDePaginasWeb.extrairPreco(de: texto, produto: produto, variante: variante, moeda: moeda)
    }

    @Test func leMilharEDecimalDeCadaMoeda() {
        for (texto, moeda, centavos) in [
            ("US$ 1,299.00", "USD", 129_900), ("$1,299", "USD", 129_900), ("$ 12,345,678.90", "USD", 1_234_567_890), ("USD 999.99", "USD", 99_999),
            ("R$ 1.299,00", "BRL", 129_900), ("R$ 1.299", "BRL", 129_900), ("R$ 4990", "BRL", 499_000), ("R$ 1.234.567,89", "BRL", 123_456_789),
            ("€ 1.299,50", "EUR", 129_950), ("€ 1,299.50", "EUR", 129_950), ("€ 49.90", "EUR", 4_990), ("GBP 1,299.00", "GBP", 129_900),
        ] {
            #expect(preco("Mac Mini M4 por \(texto).", moeda: moeda) == centavos, "\(texto)")
        }
        // Um número absurdo não pode derrubar o app.
        #expect(preco("Mac Mini M4 R$ " + String(repeating: "9", count: 40)) == nil)
    }

    @Test func oPrecoEODoProdutoENaoOPrimeiroDaPagina() {
        let loja = """
        Frete grátis acima de R$ 199,00
        Oferta do dia: Teclado R$ 89,90
        # Mac Mini M4
        De R$ 5.999,00 por R$ 4.990,00 à vista ou 10x de R$ 549,90
        ## Quem viu, também viu
        Mac Studio R$ 19.999,00
        """
        #expect(preco(loja) == 499_000)
        #expect(preco("Mac Mini M4: 12x de R$ 449,90 ou R$ 4.990,00 no Pix") == 499_000)
        #expect(preco("Mac Mini M4. Preço de R$ 4.990,00") == 499_000)

        let variantes = "# Mac Mini M4\n16GB: R$ 4.990,00\n32GB: R$ 6.990,00"
        #expect(preco(variantes, variante: "32GB") == 699_000)
        #expect(preco(variantes, variante: "16GB") == 499_000)

        // Só há preço antes do produto, ou longe dele: melhor dizer que não achou.
        #expect(preco("Teclado R$ 89,90\n# Mac Mini M4\nEsgotado") == nil)
        #expect(preco("# Mac Mini M4\nEsgotado\n" + String(repeating: "Descrição longa. ", count: 100) + "\nCapa R$ 49,90") == nil)
    }
}
