import Foundation
import Testing
@testable import Dominio

struct HipoteseTextoTests {
    /// Nada do que não pode ficar guardado: marca de bloco, comentário HTML, link completo ou segredo conhecido.
    private func limpo(_ texto: String) -> Bool {
        DocumentoMarkdown.removerMarcasDeBloco(texto) == texto
            && !texto.contains("<!--")
            && Links.soSite(texto) == texto
            && !texto.contains("/caminho/")
            && Segredos.ocultar(texto) == texto
            && texto.range(of: "(ghp_|sk-|AKIA|AIza)[A-Za-z0-9]{16,}", options: .regularExpression) == nil
            && !texto.contains(where: \.isNewline)
    }

    /// Property 6: o texto de uma Hipótese sai limpo.
    @Test func propriedade6OTextoDeUmaHipoteseSaiLimpo() {
        var recusas = 0
        verificarPropriedade("Property 6: o texto de uma Hipótese sai limpo") { g in
            let texto = switch g.inteiro(em: 0...9) {
            case 0: g.escolher(["", "   ", "<!-- só comentário -->", "<investigacao></investigacao>", "\n\n"])
            case 1: g.textoSujo(40...90)
            default: g.textoSujo(1...8)
            }
            let comoConfirmar = g.textoSujo(1...60)
            let pessoas = (0..<g.inteiro(em: 0...12)).map { _ in
                g.logico(chance: 0.2) ? g.textoSujo(1...2) : g.escolher(Gerador.pessoasDoAcervo)
            }
            let projeto: String? = g.escolher([nil, "thiago/agente", "  thiago/site  ", "nada", "a/b/c", g.textoSujo(1...2)])
            let semente: Comment = "semente \(g.semente)"

            var hipoteses = Hipoteses()
            let textoLimpo = Pendencia.limparTexto(texto, maximo: 300, umaLinha: true)
            do {
                let resultado = try hipoteses.registrar(
                    texto: texto, comoConfirmar: comoConfirmar, projeto: projeto, pessoas: pessoas, pessoal: false,
                    procedencia: g.procedenciaDoAcervo(), em: Gerador.instanteDoAcervo
                )
                guard case .nova(let nova) = resultado else {
                    Issue.record("um Caderno vazio não tem repetida: \(semente)")
                    return
                }
                #expect(!textoLimpo.isEmpty, semente)
                #expect(!nova.texto.isEmpty && nova.texto.count <= 300 && limpo(nova.texto), semente)
                #expect(nova.comoConfirmar.count <= 300 && limpo(nova.comoConfirmar), semente)
                #expect(nova.pessoas.count <= 6 && nova.pessoas.allSatisfy { !$0.isEmpty && limpo($0) }, semente)
                let chaves = nova.pessoas.map {
                    $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
                }
                #expect(Set(chaves).count == chaves.count, semente)
                #expect(nova.projeto.map { Repositorio($0) != nil } ?? true, semente)
            } catch {
                recusas += 1
                #expect(textoLimpo.isEmpty, semente)
                #expect(hipoteses.itens.isEmpty && hipoteses.proximoNumero == 1, semente)
            }
        }
        #expect(recusas > 0)
    }
}
