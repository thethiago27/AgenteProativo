import Foundation
import Testing
@testable import Dominio

@Suite struct ProcedenciaTests {
    private static let agora = Date(timeIntervalSince1970: 1_800_000_000)

    /// Task 1.2 — Property 22: reconciliar dá uma Procedência a cada Tópico, sem mexer no texto (Req 14.2, 14.7).
    @Test func reconciliarDaProcedenciaACadaTopicoSemMexerNoTexto() {
        verificarPropriedade("Property 22: reconciliar dá uma Procedência a cada Tópico") { g in
            let antes = g.documentoMarkdown(maxTopicosPorSecao: 5, comSecoesVazias: false)
            let ficharioAntes = g.fichario(coerenteCom: antes, agora: Self.agora.addingTimeInterval(-3_600))
            let edicao = g.edicaoDeFora(em: antes)
            let textoEditado = edicao.depois.texto

            let reconciliado = ficharioAntes.reconciliado(com: edicao.depois, agora: Self.agora)
            // O texto do documento não muda.
            #expect(edicao.depois.texto == textoEditado, "semente \(g.semente)")

            let topicos = edicao.depois.todosOsTopicos.filter { !$0.texto.isEmpty }
            var chavesVistas: Set<String> = []
            let topicosUnicos = topicos.filter { chavesVistas.insert($0.secao + "\n" + $0.texto).inserted }
            #expect(reconciliado.fichas.count == topicosUnicos.count, "semente \(g.semente)")

            let porTextoAntes = Dictionary(grouping: ficharioAntes.fichas, by: \.texto)
            for (ficha, topico) in zip(reconciliado.fichas, topicosUnicos) {
                #expect(ficha.secao == topico.secao && ficha.texto == topico.texto, "semente \(g.semente)")
                if let anterior = ficharioAntes.ficha(da: topico.secao, topico.texto) {
                    #expect(ficha.procedencia == anterior.procedencia, "semente \(g.semente): perdeu procedência de \(topico.texto)")
                } else if let movida = porTextoAntes[topico.texto]?.first {
                    #expect(ficha.procedencia == movida.procedencia, "semente \(g.semente): perdeu procedência ao mover \(topico.texto)")
                } else {
                    #expect(ficha.procedencia.origem == .voce && ficha.procedencia.confianca == .alta, "semente \(g.semente): novo tópico sem você/alta")
                }
            }
            // Idempotência: reconciliar de novo não muda nada.
            #expect(reconciliado.reconciliado(com: edicao.depois, agora: Self.agora.addingTimeInterval(60)) == reconciliado, "semente \(g.semente)")
        }
    }

    /// Task 1.3 — Property 23: uma interrupção não troca a origem (Req 14.8).
    @Test func umaInterrupcaoNaoTrocaAOrigem() {
        verificarPropriedade("Property 23: interrupção não troca a origem") { g in
            let docAntes = g.documentoMarkdown(maxTopicosPorSecao: 4, comSecoesVazias: false)
            let ficharioAntes = g.fichario(coerenteCom: docAntes, agora: Self.agora.addingTimeInterval(-3_600), comSugestoes: false)
            let mudancas = g.mudancasValidas(para: docAntes, quantidade: 1...5)
            let (docDepois, resultados) = docAntes.comAplicadas(mudancas)
            let procedencia = g.procedenciaGerada(secao: "Fatos", agora: Self.agora, origem: .conversa([g.uuidDaSemente()]))
            let ficharioDepois = ficharioAntes.registrando(resultados, procedencia)
            let unido = ficharioAntes.unido(com: ficharioDepois)

            let esperadoAntes = ficharioAntes.reconciliado(com: docAntes, agora: Self.agora)
            let recuperadoAntes = unido.reconciliado(com: docAntes, agora: Self.agora)
            #expect(recuperadoAntes.fichas.map(\.procedencia) == esperadoAntes.fichas.map(\.procedencia), "semente \(g.semente): estado antigo")

            let esperadoDepois = ficharioDepois.reconciliado(com: docDepois, agora: Self.agora)
            let recuperadoDepois = unido.reconciliado(com: docDepois, agora: Self.agora)
            #expect(recuperadoDepois.fichas.map(\.procedencia) == esperadoDepois.fichas.map(\.procedencia), "semente \(g.semente): estado novo")
        }
    }

    /// Task 1.4 — Property 24: Leitura não sobrescreve o que é certo (Req 14.9).
    @Test func leituraNaoSobrescreveOQueECerto() {
        verificarPropriedade("Property 24: leitura não sobrescreve o que é certo") { g in
            let doc = g.documentoMarkdown(maxTopicosPorSecao: 5, comSecoesVazias: false)
            let fichario = g.fichario(coerenteCom: doc, agora: Self.agora.addingTimeInterval(-3_600), comSugestoes: false)
            let topicos = doc.todosOsTopicos.filter { !$0.texto.isEmpty }
            guard !topicos.isEmpty else { return }

            var propostas: [MudancaComProcedencia] = []
            var esperadasPorChave: [String: Int] = [:]
            for passo in 0..<g.inteiro(em: 1...8) {
                let alvo = g.escolher(topicos)
                let deOnde = "um e-mail de Ana"
                let proc = Procedencia(origem: .leitura(deOnde: deOnde), registrado: Self.agora, confianca: .baixa)
                let mudanca: DocumentoMarkdown.Mudanca = g.logico()
                    ? .trocar(secao: alvo.secao, alvo: alvo.texto, texto: "Leitura \(passo) \(g.frase()) Isso veio de \(deOnde), registrado em 28/12/2026.")
                    : .apagar(secao: alvo.secao, alvo: alvo.texto)
                propostas.append(MudancaComProcedencia(mudanca: mudanca, procedencia: proc))

                if fichario.ficha(da: alvo.secao, alvo.texto)?.procedencia.confianca == .alta {
                    let chave = alvo.secao + "\n" + alvo.texto
                    // Apagar repetido na mesma chave deduplica em `separar`.
                    if case .trocar = mudanca {
                        esperadasPorChave[chave, default: 0] += 1
                    } else if esperadasPorChave[chave] == nil || !propostas.dropLast().contains(where: {
                        if case .apagar(let s, let a) = $0.mudanca { return s == alvo.secao && a == alvo.texto }
                        return false
                    }) {
                        esperadasPorChave[chave, default: 0] += 1
                    }
                }
            }

            let (aplicar, sugeridas) = fichario.separar(propostas, em: doc)
            let (docDepois, _) = doc.comAplicadas(aplicar.map(\.mudanca))

            for topico in topicos where fichario.ficha(da: topico.secao, topico.texto)?.procedencia.confianca == .alta {
                let chave = topico.secao + "\n" + topico.texto
                // O Tópico de Confiança alta continua intacto no documento.
                #expect(docDepois.topicos(da: topico.secao).contains { $0.texto == topico.texto }, "semente \(g.semente): sobrescreveu alta \(topico.texto)")
                let esperada = min(FichaDeTopico.maximoDeSugestoes, esperadasPorChave[chave] ?? 0)
                let fichaSugerida = sugeridas.ficha(da: topico.secao, topico.texto)
                #expect((fichaSugerida?.sugestoes.count ?? 0) == esperada, "semente \(g.semente): sugestões em \(topico.texto)")
            }
        }
    }

    /// Task 1.5 — Property 25: a primeira Procedência respeita o que já está escrito (Req 14.10, 14.11).
    @Test func aPrimeiraProcedenciaRespeitaOQueJaEstaEscrito() throws {
        try verificarPropriedade("Property 25: primeira Procedência respeita o texto") { g in
            let gerado = g.documentoComFinaisDeProcedencia()
            let fichario = Fichario.migrar(gerado.documento, agora: Self.agora, fuso: saoPaulo)
            for topico in gerado.documento.todosOsTopicos where !topico.texto.isEmpty {
                let ficha = try #require(fichario.ficha(da: topico.secao, topico.texto), "semente \(g.semente)")
                if let final = gerado.finais[topico.texto] {
                    #expect(ficha.procedencia.origem == .leitura(deOnde: final.deOnde), "semente \(g.semente)")
                    #expect(ficha.procedencia.confianca == .baixa, "semente \(g.semente)")
                    #expect(ficha.procedencia.registrado == final.inicioDoDia(em: saoPaulo), "semente \(g.semente)")
                } else {
                    #expect(ficha.procedencia.origem == .semRegistro, "semente \(g.semente)")
                    #expect(ficha.procedencia.confianca == .media, "semente \(g.semente)")
                    #expect(ficha.procedencia.registrado == Self.agora, "semente \(g.semente)")
                }
            }
        }
    }

    /// Task 1.6 — Property 26: os Itens para revisar são exatamente os que pedem revisão (Req 15.4).
    @Test func osItensParaRevisarSaoExatamenteOsQuePedemRevisao() {
        verificarPropriedade("Property 26: itens para revisar") { g in
            let doc = g.documentoMarkdown(maxTopicosPorSecao: 5, comSecoesVazias: false)
            let fichario = g.fichario(coerenteCom: doc, agora: Self.agora)
            let hoje = Self.agora.addingTimeInterval(TimeInterval(g.inteiro(em: (-30 * 86_400)...(200 * 86_400))))
            let itens = fichario.itensParaRevisar(em: doc, hoje: hoje)

            // Sem duplicatas.
            #expect(Set(itens.map(\.id)).count == itens.count, "semente \(g.semente)")

            let esperados = fichario.fichas.filter { ficha in
                let vencido = ficha.procedencia.reverEm.map { $0 <= hoje } ?? false
                let baixa = ficha.procedencia.confianca == .baixa
                let temSugestao = !ficha.sugestoes.isEmpty
                return vencido || baixa || temSugestao
            }
            #expect(Set(itens.map(\.id)) == Set(esperados.map { $0.secao + "\n" + $0.texto }), "semente \(g.semente)")
        }
    }

    /// Task 1.7 — Testes de exemplo da Data de revisão (Req 14.6).
    @Test func politicaDeRevisaoPorConfiancaESecao() {
        let desde = Self.agora
        #expect(PoliticaDeRevisao.data(confianca: .baixa, secao: "Fatos", desde: desde) == desde.addingTimeInterval(30 * 86_400))
        #expect(PoliticaDeRevisao.data(confianca: .media, secao: "Fatos", desde: desde) == desde.addingTimeInterval(120 * 86_400))
        #expect(PoliticaDeRevisao.data(confianca: .alta, secao: "Fatos", desde: desde) == nil)
        #expect(PoliticaDeRevisao.data(confianca: .alta, secao: "Gostos", desde: desde) == nil)
        #expect(PoliticaDeRevisao.data(confianca: .alta, secao: "Trabalho", desde: desde) == nil)

        for secao in ["Compromissos", "Rotina", "Objetivos"] {
            #expect(PoliticaDeRevisao.data(confianca: .alta, secao: secao, desde: desde) == desde.addingTimeInterval(180 * 86_400))
        }
        for secao in ModeloInicial.secoesOperacionais {
            #expect(PoliticaDeRevisao.data(confianca: .baixa, secao: secao, desde: desde) == nil)
            #expect(PoliticaDeRevisao.data(confianca: .media, secao: secao, desde: desde) == nil)
            #expect(PoliticaDeRevisao.data(confianca: .alta, secao: secao, desde: desde) == nil)
        }
    }
}
