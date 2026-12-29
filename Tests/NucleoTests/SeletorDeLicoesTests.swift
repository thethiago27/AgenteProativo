import Foundation
import Testing
@testable import Dominio

@Test func seletorDeLicoesRespeitaEscopoOrdemEOrcamento() {
    verificarPropriedade("8. Seletor de lições") { g in
        let repo = Repositorio("exemplo/app")!
        let licoes = g.licoes(projeto: repo)
        let assunto = g.assuntoDeTarefa()
        let orcamento = g.inteiro(em: 0...400)

        // OpenAI sempre vazio.
        #expect(SeletorDeLicoes.escolher(licoes, assunto: assunto, orcamento: orcamento, destino: .openai).isEmpty)

        let escolhidas = SeletorDeLicoes.escolher(licoes, assunto: assunto, orcamento: orcamento, destino: .anthropic)
        let porID = Dictionary(uniqueKeysWithValues: licoes.enumerated().map { ($1.identidade, ($0, $1)) })

        // Só lições aceitas entram no resultado.
        for item in escolhidas {
            let licao = porID[item.identidade]!.1
            #expect(licao.aceita)
        }

        // Contextuais só entram com >= 2 termos em comum com o assunto.
        let termosAssunto = Set(Termos.de(assunto, maximo: .max))
        let esperadas = licoes.filter { l in
            guard l.aceita else { return false }
            if l.aplicacao == .contextual {
                return Termos.de(l.texto, maximo: .max).filter { termosAssunto.contains($0) }.count >= 2
            }
            return true
        }
        #expect(escolhidas.count == esperadas.count)

        // Ordem: permanente < contextual < naoClassificada, e ordem do documento dentro de cada grupo.
        func prioridade(_ app: Aplicacao) -> Int {
            switch app {
            case .permanente: 0
            case .contextual: 1
            case .naoClassificada: 2
            }
        }
        var anterior: (Int, Int)?
        var jaCortou = false
        var somaIncluida = 0
        for item in escolhidas {
            let (indice, licao) = porID[item.identidade]!
            let chave = (prioridade(licao.aplicacao), indice)
            if let ant = anterior {
                #expect(ant < chave)
            }
            anterior = chave
            if item.incluida {
                #expect(!jaCortou)
                somaIncluida += item.texto.count
            } else {
                jaCortou = true
                #expect(item.motivo == "cortada pelo orçamento")
            }
        }
        #expect(somaIncluida <= orcamento)

        // Repositório fora dos marcados devolve vazio.
        let outroRepo = Repositorio("outro/repo")!
        #expect(SeletorDeLicoes.escolher(licoes, para: repo, marcados: [outroRepo], assunto: assunto, orcamento: orcamento, destino: .anthropic).isEmpty)
    }
}
