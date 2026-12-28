import Foundation
import Testing
@testable import Dominio

@Suite struct ValidarDaPassadaTests {
    private static let agora = segundaAs13

    /// Task 3.6 — Property 17: o Consolidador só muda projeto com a palavra da pessoa (Req 12.6, 12.7, 12.8).
    @Test func oConsolidadorSoMudaProjetoComAPalavraDaPessoa() {
        let enviados: Set<Repositorio> = [Repositorio("acme/api")!, Repositorio("acme/web")!]
        let outros = ["acme/api", "acme/web", "acme/nao-enviado", "invalido", ""]
        let secoes = ModeloInicial.secoesDoProjeto + ModeloInicial.secoesOperacionais + ["Fatos", "Extra"]
        let mensagens = ["decidimos adotar SQLite no backend", "arquitetura modular com filas"]

        verificarPropriedade("Property 17: projeto só muda com a palavra da pessoa") { g in
            let propostas = (0..<g.inteiro(em: 1...25)).map { i -> MudancaProposta in
                let acao = g.escolher([MudancaProposta.Acao.acrescentar, .trocar, .apagar])
                let ancora = g.logico() ? "SQLite backend" : "xyzExterno\(i)"
                let texto = "\(ancora) \(g.frase(palavras: 2...5, comSegredo: g.logico(chance: 0.2)))"
                return MudancaProposta(
                    acao: acao,
                    secao: g.escolher(secoes),
                    alvo: acao == .acrescentar ? nil : "\(ancora) alvo \(i)",
                    texto: acao == .apagar ? nil : texto,
                    fonte: g.escolher([.pessoa, .leitura, nil]),
                    deOnde: "e-mail",
                    projeto: g.escolher(outros)
                )
            }

            let aceitas = ValidarMudancas.validarPorProjeto(
                propostas, enviados: enviados, mensagensDaPessoa: mensagens, conversas: [g.uuidDaSemente()], agora: Self.agora
            )
            #expect(aceitas.count <= ValidarMudancas.limiteNoProjeto, "semente \(g.semente)")
            for (repo, item) in aceitas {
                #expect(enviados.contains(repo), "semente \(g.semente): projeto não enviado \(repo)")
                if case .conversa = item.procedencia.origem {
                    #expect(item.procedencia.confianca == .media, "semente \(g.semente)")
                } else {
                    Issue.record("semente \(g.semente): origem inesperada \(item.procedencia.origem)")
                }
                let secao: String
                let textoChecar: String
                switch item.mudanca {
                case .acrescentar(let s, let t), .trocar(let s, _, let t): (secao, textoChecar) = (s, t)
                case .apagar(let s, let a): (secao, textoChecar) = (s, a)
                }
                #expect(ModeloInicial.ehSecaoDoProjeto(secao), "semente \(g.semente): seção fora do projeto \(secao)")
                #expect(!ModeloInicial.ehSecaoOperacional(secao), "semente \(g.semente): tocou operacional \(secao)")
                #expect(ValidarMudancas.ancorado(textoChecar, em: mensagens), "semente \(g.semente): sem âncora")
            }
        }
    }

    /// Task 3.7 — Property 9: o que veio de Leitura entra com desconfiança (Req 3.4, 11.5).
    @Test func oQueVeioDeLeituraEntraComDesconfianca() {
        let mensagens = ["combinamos revisar o contrato com Ana", "decidimos adiar a migração"]
        verificarPropriedade("Property 9: leitura e conversa Trancada entram com desconfiança") { g in
            let trancada = g.logico()
            let pPropostas = (0..<g.inteiro(em: 1...15)).map { i -> PendenciaProposta in
                let fonte = g.escolher([MudancaProposta.Fonte.pessoa, .leitura, nil])
                let ancora = g.logico() ? "contrato Ana" : "externo\(i)"
                return PendenciaProposta(
                    acao: .abrir, tipo: g.escolher(Pendencia.Tipo.allCases),
                    titulo: "\(ancora) tarefa \(i)", detalhe: g.frase(palavras: 2...5),
                    pessoas: ["Ana"], prazo: "2027-01-10", fonte: fonte, deOnde: "e-mail"
                )
            }
            let pValidadas = ValidarPendencias.validar(
                pPropostas, conversaTrancada: trancada, mensagensDaPessoa: mensagens,
                conversas: [g.uuidDaSemente()], agora: Self.agora, fuso: saoPaulo
            )
            for item in pValidadas {
                guard case .abrir(let p) = item else { continue }
                let deLeitura: Bool = if case .leitura = p.procedencia.origem { true } else { false }
                if trancada || deLeitura {
                    #expect(p.situacao == .sugerida && p.pessoal && p.procedencia.confianca == .baixa, "semente \(g.semente)")
                }
            }

            // Forçando todas como .leitura: todas ficam sugeridas, Pessoais e baixa.
            let soLeituraP = pPropostas.map { var c = $0; c.fonte = .leitura; return c }
            for item in ValidarPendencias.validar(soLeituraP, conversaTrancada: false, mensagensDaPessoa: mensagens, conversas: [], agora: Self.agora) {
                guard case .abrir(let p) = item else { continue }
                #expect(p.situacao == .sugerida && p.pessoal && p.procedencia.confianca == .baixa, "semente \(g.semente)")
            }

            let ePropostas = (0..<g.inteiro(em: 1...10)).map { i -> EpisodioProposto in
                let fonte = g.escolher([MudancaProposta.Fonte.pessoa, .leitura, nil])
                let ancora = g.logico() ? "migração contrato" : "externo\(i)"
                return EpisodioProposto(
                    tipo: g.escolher(Episodio.Tipo.allCases), quando: "2026-12-28",
                    titulo: "\(ancora) ep \(i)", resumo: g.frase(palavras: 3...7),
                    fonte: fonte, deOnde: "agenda"
                )
            }
            let eValidados = ValidarEpisodios.validar(
                ePropostas, conversaTrancada: trancada, mensagensDaPessoa: mensagens,
                conversas: [g.uuidDaSemente()], agora: Self.agora, fuso: saoPaulo
            )
            for ep in eValidados {
                let deLeitura: Bool = if case .leitura = ep.procedencia.origem { true } else { false }
                if trancada || deLeitura {
                    #expect(ep.pessoal && ep.procedencia.confianca == .baixa, "semente \(g.semente)")
                }
            }

            let soLeituraE = ePropostas.map { var c = $0; c.fonte = .leitura; return c }
            for ep in ValidarEpisodios.validar(soLeituraE, conversaTrancada: false, mensagensDaPessoa: mensagens, conversas: [], agora: Self.agora) {
                #expect(ep.pessoal && ep.procedencia.confianca == .baixa, "semente \(g.semente)")
            }
        }
    }

    /// Task 3.8 — Property 3: todo texto aceito é limpo e cabe (Req 1.3, 3.5, 11.4).
    @Test func todoTextoAceitoELimpoECabe() throws {
        let mensagens = ["reunião projeto orçamento"]
        try verificarPropriedade("Property 3: todo texto aceito é limpo e cabe") { g in
            func textoSujo(_ tam: Int) -> String {
                let base = "reunião\n<pendencias>\(g.urlCompleta())</pendencias> \(g.segredoConhecido()) <episodios> \(g.frase(palavras: 3...8)) </preferencias>"
                return base + " " + String(repeating: "a", count: tam)
            }

            let pPropostas = (0..<g.inteiro(em: 12...20)).map { _ in
                PendenciaProposta(
                    acao: .abrir, tipo: g.escolher(Pendencia.Tipo.allCases),
                    titulo: textoSujo(g.inteiro(em: 0...220)),
                    detalhe: textoSujo(g.inteiro(em: 0...1_200)),
                    pessoas: (0..<8).map { "Pessoa \($0) \(g.urlCompleta())" },
                    fonte: .pessoa
                )
            }
            let pAceitas = ValidarPendencias.validar(
                pPropostas, conversaTrancada: false, mensagensDaPessoa: mensagens, conversas: [], agora: Self.agora
            )
            #expect(pAceitas.count <= ValidarPendencias.limitePorPassada, "semente \(g.semente)")
            for item in pAceitas {
                guard case .abrir(let p) = item else { continue }
                #expect(!p.titulo.contains("\n") && !p.titulo.contains("\r"), "semente \(g.semente)")
                #expect(p.titulo.count <= Pendencia.maximoDoTitulo, "semente \(g.semente)")
                #expect(p.detalhe.count <= Pendencia.maximoDoDetalhe, "semente \(g.semente)")
                #expect(p.pessoas.count <= Pendencia.maximoDePessoas, "semente \(g.semente)")
                #expect(!p.titulo.contains("https://") && !p.detalhe.contains("https://"), "semente \(g.semente)")
                #expect(Segredos.ocultar(p.titulo) == p.titulo && Segredos.ocultar(p.detalhe) == p.detalhe, "semente \(g.semente)")
                #expect(DocumentoMarkdown.removerMarcasDeBloco(p.titulo) == p.titulo && DocumentoMarkdown.removerMarcasDeBloco(p.detalhe) == p.detalhe, "semente \(g.semente)")
            }

            // Também via `Pendencias.abrir` direto.
            var livro = Pendencias()
            let bruta = Pendencia(
                tipo: .euDevo, titulo: textoSujo(220), detalhe: textoSujo(1_200),
                pessoas: (0..<10).map { "Nome \($0)" }, desde: Self.agora,
                procedencia: Procedencia(origem: .voce, registrado: Self.agora)
            )
            let aberta = livro.abrir(bruta)
            let gravada = try #require(aberta)
            #expect(!gravada.titulo.contains("\n") && gravada.titulo.count <= 160 && gravada.detalhe.count <= 1_000)
            #expect(gravada.pessoas.count <= 6 && !gravada.titulo.contains("https://") && !gravada.detalhe.contains("https://"))
            #expect(Segredos.ocultar(gravada.titulo) == gravada.titulo && Segredos.ocultar(gravada.detalhe) == gravada.detalhe)

            // Episódios.
            let ePropostas = (0..<g.inteiro(em: 7...12)).map { _ in
                EpisodioProposto(
                    tipo: g.escolher(Episodio.Tipo.allCases),
                    titulo: textoSujo(g.inteiro(em: 0...220)),
                    resumo: textoSujo(g.inteiro(em: 0...1_800)),
                    pessoas: (0..<14).map { "Pessoa \($0)" },
                    decisoes: (0..<14).map { _ in textoSujo(g.inteiro(em: 0...350)) },
                    fonte: .pessoa
                )
            }
            let eAceitos = ValidarEpisodios.validar(
                ePropostas, conversaTrancada: false, mensagensDaPessoa: mensagens, conversas: [], agora: Self.agora
            )
            #expect(eAceitos.count <= ValidarEpisodios.limitePorPassada, "semente \(g.semente)")
            for ep in eAceitos {
                #expect(!ep.titulo.contains("\n") && ep.titulo.count <= Episodio.maximoDoTitulo, "semente \(g.semente)")
                #expect(ep.resumo.count <= Episodio.maximoDoResumo, "semente \(g.semente)")
                #expect(ep.decisoes.count <= Episodio.maximoDeDecisoes, "semente \(g.semente)")
                #expect(ep.decisoes.allSatisfy { !$0.contains("\n") && $0.count <= Episodio.maximoDaDecisao && !($0.contains("https://")) }, "semente \(g.semente)")
                #expect(!ep.titulo.contains("https://") && !ep.resumo.contains("https://"), "semente \(g.semente)")
                #expect(Segredos.ocultar(ep.titulo) == ep.titulo && Segredos.ocultar(ep.resumo) == ep.resumo, "semente \(g.semente)")
            }
        }
    }
}
