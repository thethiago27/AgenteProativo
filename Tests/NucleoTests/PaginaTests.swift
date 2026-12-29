import Foundation
import Testing
@testable import Dominio

@Suite struct PaginaTests {
    private func ler(_ html: String) -> Pagina { Pagina(html: html, endereco: URL(string: "https://exemplo.com/blog/post")!) }

    @Test func ficaOTextoComTitulosELinks() {
        let pagina = ler("""
            <!DOCTYPE html><html><head><title> Novidades &amp; mais
            aqui </title><style>p { color: red }</style><script>if (a < b) { alert("</p>") }</script></head>
            <body><!-- segredo <p>x</p> --><h1>Swift&nbsp;7</h1>
            <p>Um   texto
            com <b>negrito</b> e <a href="/docs?a=1&amp;b=2">um link</a>.</p>
            <h2><a href='outra'>Outra</a></h2>
            <ul><li>um</li><li>dois &eacute; &#233; &#xE9; &naoexiste;</li></ul>
            <noscript>Ligue o JavaScript</noscript><svg><title>desenho</title></svg></body></html>
            """)
        #expect(pagina.titulo == "Novidades & mais aqui")
        #expect(pagina.texto == """
            # Swift 7

            Um texto com **negrito** e [um link](https://exemplo.com/docs?a=1&b=2).

            ## [Outra](https://exemplo.com/blog/outra)

            - um
            - dois é é é &naoexiste;
            """.replacingOccurrences(of: "**", with: ""))
        #expect(!pagina.cortada)
    }

    @Test func oCodigoMantemOsEspacos() {
        #expect(ler("<p>Assim:</p><pre><code>func a() {\n    b()\n}</code></pre><p>Fim</p>").texto == "Assim:\n\n```\nfunc a() {\n    b()\n}\n```\n\nFim")
    }

    @Test func umLinkCabeNumaLinhaEOVazioSome() {
        let pagina = ler(#"<a href="/a"><h3>Título</h3><p>Resumo</p></a><a href="/b"><img src="x.png"></a><a href="javascript:x()">ação</a> <a href="/c_(d)">c</a>"#)
        #expect(pagina.texto == "[Título Resumo](https://exemplo.com/a) ação [c](https://exemplo.com/c_%28d%29)")
    }

    @Test(arguments: [
        (#"<head><meta property="og:image" content="https://cdn.com/a.jpg?w=1&amp;h=2"><title>T</title></head>"#, "https://cdn.com/a.jpg?w=1&h=2"),
        // Relativa, com o atributo trocado de ordem e em maiúsculas.
        (#"<META CONTENT='/capa.png' PROPERTY='OG:Image'/>"#, "https://exemplo.com/capa.png"),
        // A de rede social só vale sem a principal, e entre iguais vale a primeira.
        (#"<meta name="twitter:image" content="/t.png"><meta property="og:image" content="/a.png"><meta property="og:image" content="/b.png">"#, "https://exemplo.com/a.png"),
        (#"<meta name="twitter:image" content="/t.png">"#, "https://exemplo.com/t.png"),
        // Uma vazia não esconde a seguinte.
        (#"<meta property="og:image" content=" "><meta property="og:image" content="/b.png">"#, "https://exemplo.com/b.png"),
    ])
    func achaACapaQueAPaginaIndica(_ html: String, _ capa: String) { #expect(ler(html).imagem?.absoluteString == capa) }

    @Test(arguments: [
        "<p>x</p>", #"<meta property="og:image:width" content="1200">"#, #"<meta property="og:image">"#, #"<meta property="og:image" content="data:image/png;base64,AA==">"#,
        #"<meta property="og:image" content="file:///etc/passwd">"#, #"<!-- <meta property="og:image" content="/a.png"> -->"#,
        #"<script>'<meta property="og:image" content="/a.png">'</script>"#, #"<img src="/a.png">"#,
    ])
    func semCapaENula(_ html: String) { #expect(ler(html).imagem == nil) }

    @Test func tabelaViraLinhas() {
        #expect(ler("<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>").texto == "A | B |\n1 | 2 |")
    }

    @Test(arguments: [
        ("a < b e c > d", "a < b e c > d"), ("<p", ""), ("<p>x<", "x<"), ("<a href=\"x", ""), ("<!-- aberto <p>x", ""), ("<script>aberto", ""),
        ("<p =\"x\">y</p>", "y"), ("", ""), ("<a href=\"/x\">aberto", "[aberto](https://exemplo.com/x)"), ("</p></a></pre>x", "x"), ("&#0;&#xD800;", "\u{FFFD}\u{FFFD}"),
    ])
    func htmlQuebradoNaoQuebra(_ html: String, _ texto: String) { #expect(ler(html).texto == texto) }

    @Test func cortaNoMaximo() {
        let pagina = ler("<p>" + String(repeating: "palavra ", count: 10_000) + "</p>")
        #expect(pagina.texto.count == Pagina.maximo && pagina.cortada)
        #expect(!Pagina(texto: String(repeating: "a", count: Pagina.maximo)).cortada)
    }

    /// Uma página feita para travar o app: se a leitura crescesse ao quadrado, isto levaria minutos.
    @Test(arguments: ["<", "<a href=\"", "<p>x</p>", "<!--", "<script>", "&amp;", " ", "<a href=/x>", "<li>", "</title", "<a b=c "])
    func umaPaginaEnormeNaoDemora(_ pedaco: String) {
        let html = String(repeating: pedaco, count: 1_000_000 / pedaco.utf8.count)
        let demora = ContinuousClock().measure { _ = ler(html) }
        #expect(demora < .seconds(5))
    }
}
