import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct DocumentoMarkdownTests {
    /// Property 1: Ida e volta do Markdown e localidade da mudança (Req 2.7, 7.10).
    @Test func idaEVoltaELocalidadeDaMudanca() {
        verificarPropriedade("Property 1: ida e volta e localidade", iteracoes: 120) { g in
            let doc = g.documentoMarkdown(comComentarios: true, comContinuacao: true, comParagrafos: true)
            // Ida e volta exata, byte a byte.
            #expect(DocumentoMarkdown(doc.texto).texto == doc.texto, "semente \(g.semente)")

            let linhasAntes = doc.texto.components(separatedBy: "\n")
            let topicos = doc.todosOsTopicos
            guard !topicos.isEmpty else { return }

            // 1) Trocar um tópico mantém todas as linhas fora da faixa dele idênticas e na mesma ordem.
            let alvoTroca = g.escolher(topicos)
            var trocado = doc
            let novoTexto = "Alterado \(g.frase()) u\(g.inteiro(em: 1000...9999))"
            let resTroca = trocado.aplicar(.trocar(secao: alvoTroca.secao, alvo: alvoTroca.texto, texto: novoTexto))
            #expect(resTroca != nil, "semente \(g.semente)")
            let linhasDepoisTroca = trocado.texto.components(separatedBy: "\n")
            let prefixoAntes = Array(linhasAntes[..<alvoTroca.faixa.lowerBound])
            let sufixoAntes = Array(linhasAntes[alvoTroca.faixa.upperBound...])
            let prefixoDepois = Array(linhasDepoisTroca[..<alvoTroca.faixa.lowerBound])
            let sufixoDepois = Array(linhasDepoisTroca[(alvoTroca.faixa.lowerBound + 1)...])
            #expect(prefixoAntes == prefixoDepois && sufixoAntes == sufixoDepois, "semente \(g.semente)")

            // 2) Apagar um tópico mantém todas as outras linhas idênticas e na mesma ordem.
            let alvoApaga = g.escolher(topicos)
            var apagado = doc
            let resApaga = apagado.aplicar(.apagar(secao: alvoApaga.secao, alvo: alvoApaga.texto))
            #expect(resApaga != nil, "semente \(g.semente)")
            let linhasDepoisApaga = apagado.texto.components(separatedBy: "\n")
            var esperadoApaga = linhasAntes
            esperadoApaga.removeSubrange(alvoApaga.faixa)
            #expect(linhasDepoisApaga == esperadoApaga, "semente \(g.semente)")

            // 3) Acrescentar numa seção existente só insere uma linha nova sem alterar nenhuma existente.
            if let secao = doc.secoes().first {
                var acrescido = doc
                let inserido = "Novo \(g.frase()) ins\(g.inteiro(em: 1000...9999))"
                #expect(acrescido.aplicar(.acrescentar(secao: secao, texto: inserido)) != nil, "semente \(g.semente)")
                let linhasDepois = acrescido.texto.components(separatedBy: "\n")
                #expect(linhasDepois.count == linhasAntes.count + 1, "semente \(g.semente)")
                let semNova = linhasDepois.filter { $0 != "- \(inserido)" && $0 != "- \(inserido)\r" }
                #expect(semNova == linhasAntes, "semente \(g.semente)")
            }
        }
    }

    /// Property 7: Acrescentar duplicata é inerte (Req 6.7).
    @Test func acrescentarDuplicataEInerte() {
        verificarPropriedade("Property 7: duplicata inerte", iteracoes: 120) { g in
            let doc = g.documentoMarkdown(maxTopicosPorSecao: 4, comSecoesVazias: false)
            let topicos = doc.todosOsTopicos
            guard !topicos.isEmpty else { return }
            let alvo = g.escolher(topicos)
            // Varia caixa, acentos e pontuação final.
            let semAcento = alvo.texto.folding(options: .diacriticInsensitive, locale: Locale(identifier: "pt_BR"))
            let variante = (g.logico() ? semAcento.uppercased() : semAcento.lowercased()) + g.escolher(["", ".", "!", "?!", "   "])
            var copia = doc
            let resultado = copia.aplicar(.acrescentar(secao: alvo.secao, texto: variante))
            #expect(resultado == nil, "semente \(g.semente): variante=\(variante) alvo=\(alvo.texto)")
            #expect(copia.texto == doc.texto, "semente \(g.semente)")
        }
    }

    /// Property 13: Alvo ausente não muda nada (Req 7.18).
    @Test func alvoAusenteNaoMudaNada() {
        verificarPropriedade("Property 13: alvo ausente", iteracoes: 120) { g in
            let doc = g.documentoMarkdown()
            let secao = doc.secoes().first ?? "Fatos"
            let ausente = "Tópico inexistente \(UUID().uuidString)"
            var a = doc
            #expect(a.aplicar(.trocar(secao: secao, alvo: ausente, texto: "Outro texto")) == nil, "semente \(g.semente)")
            #expect(a.texto == doc.texto, "semente \(g.semente)")
            var b = doc
            #expect(b.aplicar(.apagar(secao: secao, alvo: ausente)) == nil, "semente \(g.semente)")
            #expect(b.texto == doc.texto, "semente \(g.semente)")
        }
    }

    /// Property 2: A migração preserva os itens por seção, com trabalho+destilado em "Trabalho, das suas notas" (Req 2.2, 2.3).
    @Test func migracaoPreservaOsItens() {
        verificarPropriedade("Property 2: migração preserva itens", iteracoes: 120) { g in
            let itens = g.itensDePerfil(quantidade: 0...25)
            let doc = DocumentoMarkdown.de(perfil: Perfil(itens: itens))

            var esperado: [String: [String]] = [:]
            for item in itens {
                let texto = DocumentoMarkdown.emUmaLinha(item.texto)
                guard !texto.isEmpty else { continue }
                let secao = item.categoria == .trabalho && item.origem == .destilado ? ModeloInicial.secaoNotas : item.categoria.titulo
                esperado[secao, default: []].append(texto)
            }

            for secao in ModeloInicial.secoesDaMemoria {
                let lidos = doc.topicos(da: secao).map(\.texto).sorted()
                let desejados = (esperado[secao] ?? []).sorted()
                #expect(lidos == desejados, "semente \(g.semente), seção \(secao)")
            }
        }
    }

    /// Uma memória colada pela pessoa chega a uns 30 mil caracteres, 7 mil deles de trabalho. Nada disso pode ser cortado.
    private static let memoriaGrande: DocumentoMarkdown = {
        var texto = ""
        for (secao, topicos) in zip(ModeloInicial.secoesDaMemoria, [50, 50, 10, 10, 12, 12, 40, 50, 35, 35]) {
            texto += "## \(secao)\n"
            for numero in 1...topicos { texto += "- \(secao) \(numero): " + String(repeating: "x", count: 80) + "\n" }
            texto += "\n"
        }
        return DocumentoMarkdown(texto)
    }()

    @Test func umaMemoriaGrandeChegaInteiraAConversaEATarefa() throws {
        let memoria = Self.memoriaGrande
        #expect(memoria.texto.count > 28_000)

        let conversa = Instrucoes.blocoDoPerfil(memoria.texto(para: .assistente))
        #expect(!conversa.contains(DocumentoMarkdown.avisoDeCorte))
        for topico in memoria.todosOsTopicos { #expect(conversa.contains("- " + topico.texto)) }

        let trabalho = memoria.todosOsTopicos.filter { ModeloInicial.ehSecaoDeTrabalho($0.secao) }
        let evento = Evento(
            id: "1", assunto: "a", repositorio: try #require(Repositorio("dono/repo")), tipo: .pedido, titulo: "t", detalhe: "d", url: "", autorConfiavel: true
        )
        let tarefa = Instrucoes.montar(para: evento, perfil: memoria.texto(para: .tarefa))
        #expect(trabalho.count == 70)
        for topico in trabalho { #expect(tarefa.contains("- " + topico.texto)) }
        #expect(!tarefa.contains("Compromissos 1:"))
    }

    /// Acima do teto, a tarefa recebe só tópicos inteiros, na ordem do arquivo.
    @Test func aParteDeTrabalhoECortadaPorTopicoInteiro() {
        let linhas = (1...400).map { "- Regra \($0): " + String(repeating: "y", count: 90) }
        let texto = DocumentoMarkdown("## Trabalho\n" + linhas.joined(separator: "\n")).texto(para: .tarefa)
        let recebidas = texto.components(separatedBy: "\n")
        #expect(texto.count <= DocumentoMarkdown.maximoParaTarefa && recebidas.count < linhas.count)
        #expect(recebidas == Array(linhas.prefix(recebidas.count)))
    }

    /// Property 3: A visão de trabalho só tem seções de trabalho e cabe no teto (Req 2.8, 4.5).
    @Test func visaoDeTrabalhoSoComSecoesDeTrabalhoENoTeto() {
        verificarPropriedade("Property 3: visão de trabalho", iteracoes: 120) { g in
            let doc = g.documentoMarkdown(
                secoes: ModeloInicial.secoesDaMemoria + ["Pessoal extra"],
                maxTopicosPorSecao: 12, comComentarios: true, comContinuacao: true, comMarcasDeBloco: true, comSegredos: true
            )
            let tarefa = doc.texto(para: .tarefa)
            #expect(tarefa.count <= DocumentoMarkdown.maximoParaTarefa, "semente \(g.semente)")

            let permitidos = Set(
                doc.todosOsTopicos
                    .filter { ModeloInicial.ehSecaoDeTrabalho($0.secao) }
                    .map { "- " + DocumentoMarkdown.emUmaLinha(DocumentoMarkdown.sanear($0.texto)) }
            )
            let proibidos = doc.todosOsTopicos
                .filter { !ModeloInicial.ehSecaoDeTrabalho($0.secao) }
                .map { DocumentoMarkdown.emUmaLinha(DocumentoMarkdown.sanear($0.texto)) }
                .filter { !$0.isEmpty }

            let linhas = tarefa.isEmpty ? [] : tarefa.components(separatedBy: "\n")
            for linha in linhas {
                #expect(permitidos.contains(linha), "semente \(g.semente): linha inesperada \(linha)")
            }
            for proibido in proibidos where !permitidos.contains("- " + proibido) {
                #expect(!tarefa.contains(proibido), "semente \(g.semente): vazou \(proibido)")
            }
        }
    }

    /// Property 4: O texto do prompt é limpo — sem `<!--`, sem marcas de bloco e sem seção vazia (Req 4.7, 4.9).
    @Test func textoDoPromptELimpo() throws {
        let marcasProibidas = ["<alma", "</alma", "<perfil", "</perfil", "<memoria", "</memoria", "<evento", "</evento", "<conversa", "</conversa", "<web", "</web", "<trechos", "</trechos"]
        try verificarPropriedade("Property 4: texto do prompt limpo", iteracoes: 120) { g in
            let mem = g.documentoMarkdown(comComentarios: true, comContinuacao: true, comMarcasDeBloco: true, comSegredos: true, comSecoesVazias: true, comParagrafos: false)
            let alma = g.documentoAlma(maxTopicosPorSecao: 4, comComentarios: true, comMarcasDeBloco: true)

            for (nome, bloco, tagExterna) in [
                ("perfil", Instrucoes.blocoDoPerfil(mem.texto), "perfil"),
                ("alma", Instrucoes.blocoDaAlma(alma.texto), "alma"),
            ] {
                guard !bloco.isEmpty else { continue }
                let abertura = "<\(tagExterna)>\n"
                let fecho = "\n</\(tagExterna)>"
                let inicio = try #require(bloco.range(of: abertura), "semente \(g.semente) \(nome)")
                let fim = try #require(bloco.range(of: fecho), "semente \(g.semente) \(nome)")
                let interior = String(bloco[inicio.upperBound..<fim.lowerBound])

                #expect(!interior.contains("<!--"), "semente \(g.semente) \(nome) tem <!--")
                let minusculo = interior.lowercased()
                for marca in marcasProibidas {
                    #expect(!minusculo.contains(marca), "semente \(g.semente) \(nome) tem marca \(marca)")
                }
                // Nenhum título `## ` sem conteúdo abaixo antes do próximo `## ` ou do fim.
                let linhas = interior.components(separatedBy: "\n")
                for i in linhas.indices where linhas[i].hasPrefix("## ") {
                    let restante = linhas[(i + 1)...].prefix { !$0.hasPrefix("## ") }
                    let temConteudo = restante.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty && $0 != DocumentoMarkdown.avisoDeCorte }
                    #expect(temConteudo, "semente \(g.semente) \(nome) seção vazia: \(linhas[i])")
                }
            }
        }
    }

    /// Property 5: Corte no teto em unidades inteiras, em prefixo, com aviso sse alguma unidade ficou de fora (Req 4.10, 4.11).
    @Test func corteNoTetoEmUnidadesInteirasEmPrefixoComAviso() {
        verificarPropriedade("Property 5: corte no teto", iteracoes: 120) { g in
            for porTopico in [true, false] {
                let doc = g.documentoMarkdown(
                    maxTopicosPorSecao: 6, comComentarios: true, comContinuacao: porTopico,
                    comMarcasDeBloco: false, comSegredos: false, comSecoesVazias: true, comParagrafos: false
                )
                let inteiro = doc.limpoParaPrompt()
                let teto = g.inteiro(em: 120...max(150, inteiro.count + 100))
                let resultado = doc.paraPrompt(maximo: teto, porTopico: porTopico)

                #expect(resultado.texto.count <= teto, "semente \(g.semente) porTopico=\(porTopico)")
                #expect(resultado.cortado == (inteiro.count > teto), "semente \(g.semente)")
                #expect(resultado.texto.contains(DocumentoMarkdown.avisoDeCorte) == resultado.cortado, "semente \(g.semente)")

                // Extrai unidades do documento completo e do resultado (sem o aviso e sem cabeçalhos).
                func unidades(de texto: String) -> [String] {
                    let semAviso = texto.replacingOccurrences(of: "\n\n" + DocumentoMarkdown.avisoDeCorte, with: "")
                        .replacingOccurrences(of: DocumentoMarkdown.avisoDeCorte, with: "")
                    if porTopico {
                        return DocumentoMarkdown(semAviso).todosOsTopicos.map(\.texto)
                    } else {
                        return semAviso.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.hasPrefix("## ") }
                    }
                }
                let todas = unidades(de: inteiro)
                let incluidas = unidades(de: resultado.texto)
                #expect(incluidas == Array(todas.prefix(incluidas.count)), "semente \(g.semente): não é prefixo inteiro")
                if resultado.cortado {
                    #expect(incluidas.count < todas.count, "semente \(g.semente): cortou mas incluiu todas")
                } else {
                    #expect(incluidas == todas, "semente \(g.semente): não cortou mas perdeu unidade")
                }
            }
        }
    }

    @Test func modeloInicialTemAsSecoesObrigatoriasEMemoriaNasceSemTopicos() {
        let alma = DocumentoMarkdown(ModeloInicial.alma)
        let memoria = DocumentoMarkdown(ModeloInicial.memoria)
        #expect(alma.secoes() == ModeloInicial.secoesDaAlma)
        #expect(memoria.secoes() == ModeloInicial.secoesDaMemoria)
        #expect(!memoria.temTopicos)
        #expect(memoria.todosOsTopicos.isEmpty)
        #expect(alma.topicos(da: ModeloInicial.secaoFixo).isEmpty)
        #expect(alma.temTopicos)
    }

    @Test func migraPerfilMarkdownAntigoParaSecaoDasNotas() {
        let antigo = """
            # Perfil de trabalho

            - Usa Swift Testing [1]
            * Prefere funções curtas
              em português [2]

            ## Fontes

            [1] /Users/eu/CLAUDE.md
            """
        let doc = DocumentoMarkdown.de(perfilMarkdownAntigo: antigo)
        #expect(doc.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Usa Swift Testing", "Prefere funções curtas em português"])
        #expect(doc.topicos(da: ModeloInicial.secaoTrabalho).isEmpty)
    }
}
