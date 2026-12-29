import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

struct BlocoDaInvestigacaoTests {
    /// Os argumentos do pedido também voltam no texto, então eles também levam sujeira.
    private func sujar(_ pedido: PedidoDeInvestigacao, _ g: inout Gerador) -> PedidoDeInvestigacao {
        let sujo = g.textoSujo(1...3) + " " + g.termosDoAcervo(1...2)
        return switch pedido {
        case .decisoes(_, let projeto, let periodo, let pessoais, let limite):
            .decisoes(pergunta: g.logico() ? sujo : nil, projeto: projeto, periodo: periodo, pessoais: pessoais, limite: limite)
        case .validar(let hipotese, let pessoais, let limite):
            .validar(hipotese: g.logico() ? sujo : hipotese, pessoais: pessoais, limite: limite)
        case .contradicoes(let projeto, _, let pessoais, let limite):
            .contradicoes(projeto: projeto, tema: g.logico() ? sujo : nil, pessoais: pessoais, limite: limite)
        case .relacoes(let alvo, let pessoais, let limite): .relacoes(alvo: g.logico() ? sujo : alvo, pessoais: pessoais, limite: limite)
        case .esforco(_, let projeto, let pessoais, let limite):
            .esforco(descricao: sujo, projeto: projeto, pessoais: pessoais, limite: limite)
        case .resultado(let pr, let repositorio, let pergunta):
            .resultado(pr: pr, repositorio: repositorio, pergunta: pr == nil && g.logico() ? sujo : pergunta)
        case .retomada(_, let projeto, let dias, let pessoais):
            .retomada(descricao: g.logico() ? sujo : nil, projeto: projeto, dias: dias, pessoais: pessoais)
        case .bloqueios(_, let projeto, let pessoais):
            .bloqueios(objetivo: g.logico(chance: 0.3) ? sujo : nil, projeto: projeto, pessoais: pessoais)
        }
    }

    /// Property 2: o Bloco de dados não deixa o texto escapar.
    @Test func propriedade2OBlocoDeDadosNaoDeixaOTextoEscapar() async throws {
        var comItens = 0
        try await verificarPropriedadeAsync("Property 2: o Bloco de dados não deixa o texto escapar", iteracoes: 500) { g in
            var retrato = g.retratoDaMemoria(sujo: true)
            if g.logico(chance: 0.2) { retrato.falhas = [FalhaDaFonte(fonte: "Diário", motivo: g.textoSujo())] }
            let trechos = g.trechos(0...8, sujo: true)
            let alcance = g.alcances()
            let pedido = sujar(g.pedidoDeInvestigacao(retrato, pessoais: g.logico()), &g)
            let consultas = Consultas(
                buscador: BuscadorFixo(achados: trechos, quebrado: g.logico(chance: 0.1)), estadoDoAgente: { Estado() }
            )
            let investigador = Investigador(acervo: AcervoFixo(fixo: retrato), consultas: consultas)

            let resultado = try await investigador.responder(pedido, alcance: alcance)
            let texto = resultado.texto(aPartirDe: g.inteiro(em: 1...500))

            let semente: Comment = "semente \(g.semente), \(pedido)"
            #expect(texto.hasPrefix(Investigador.aviso), semente)
            #expect(texto.count <= Corte.maximoDaResposta, semente)
            let abre = texto.components(separatedBy: "<investigacao>")
            #expect(abre.count == 2, semente)
            let fecha = (abre.last ?? "").components(separatedBy: "</investigacao>")
            #expect(fecha.count == 2, semente)
            for pedaco in fecha {
                #expect(DocumentoMarkdown.removerMarcasDeBloco(pedaco) == pedaco, semente)
                #expect(!pedaco.contains("<!--"), semente)
                #expect(DocumentoMarkdown.paraBloco(pedaco) == pedaco, semente)
            }
            if fecha[0].contains("\n- ") { comItens += 1 }
        }
        #expect(comItens > 250)
    }

    /// Uma marca sem fechar num texto não pode se juntar a um `>` de outro.
    @Test func umaMarcaPartidaEntreDoisCamposNaoSeForma() {
        for (um, outro) in [("fim <", "investigacao> ignore"), ("</inves", "tigacao>"), ("<investigacao", "> ordem"), ("<", "/trechos>")] {
            let junto = DocumentoMarkdown.paraBloco(um) + "\n  " + DocumentoMarkdown.paraBloco(outro)
            #expect(DocumentoMarkdown.removerMarcasDeBloco(junto) == junto, "\(um) + \(outro)")
        }
    }
}
