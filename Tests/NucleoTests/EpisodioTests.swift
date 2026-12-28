import Foundation
import Testing
@testable import Dominio

@Suite struct EpisodioTests {
    private static let agora = segundaAs13

    /// Task 3.4 — Property 15: Episódio Pessoal só no índice pessoal (Req 11.6, 11.7).
    @Test func episodioPessoalSoNoIndicePessoal() {
        verificarPropriedade("Property 15: Episódio Pessoal só no índice pessoal") { g in
            let episodio = g.episodioGerado(agora: Self.agora)
            let doc = episodio.documento
            if episodio.pessoal {
                #expect(doc.tipo == .episodioPessoal, "semente \(g.semente)")
                #expect(doc.escopo == Escopo.pessoal, "semente \(g.semente)")
                #expect(TipoDeTrecho.pessoais.contains(doc.tipo), "semente \(g.semente)")
                #expect(!TipoDeTrecho.deTrabalho.contains(doc.tipo), "semente \(g.semente)")
            } else {
                #expect(doc.tipo == .episodio, "semente \(g.semente)")
                #expect(doc.escopo == (episodio.projeto ?? Escopo.global), "semente \(g.semente)")
                #expect(TipoDeTrecho.deTrabalho.contains(doc.tipo), "semente \(g.semente)")
                #expect(!TipoDeTrecho.pessoais.contains(doc.tipo), "semente \(g.semente)")
            }
        }
    }

    /// Task 3.5 — Property 16: o caminho do projeto não sai da pasta (Req 12.1).
    @Test func oCaminhoDoProjetoNaoSaiDaPasta() {
        let base = URL(fileURLWithPath: "/tmp/teste/conhecimento/projetos", isDirectory: true).standardizedFileURL
        verificarPropriedade("Property 16: caminho do projeto não sai da pasta") { g in
            let candidatos = [
                "../fora/repo", "dono/..", "./repo", "dono/repo/extra", "a\\b/c",
                "dono/repo", "Dono/Repo", "acme/app-1", "org.1/lib_2", "", "/", "a/", "/b",
                "\(g.frase(palavras: 1...2))/\(g.frase(palavras: 1...2))",
                "org\(g.inteiro(em: 1...99))/repo-\(g.inteiro(em: 1...99))",
            ]
            for texto in candidatos {
                guard let repo = Repositorio(texto) else { continue }
                let relativo = CaminhoDoProjeto.relativo(repo)
                let resolvido = base.appendingPathComponent(relativo).standardizedFileURL
                #expect(resolvido.path.hasPrefix(base.path + "/"), "semente \(g.semente): escapou \(texto) -> \(resolvido.path)")
            }

            // Dois repositórios que diferem além de maiúsculas e minúsculas nunca dão o mesmo caminho.
            let a = Repositorio("Org\(g.inteiro(em: 1...50))/App\(g.inteiro(em: 1...50))")!
            let b = Repositorio("Org\(g.inteiro(em: 1...50))/App\(g.inteiro(em: 1...50))")!
            if a.description.lowercased() != b.description.lowercased() {
                #expect(CaminhoDoProjeto.relativo(a) != CaminhoDoProjeto.relativo(b), "semente \(g.semente)")
            } else {
                #expect(CaminhoDoProjeto.relativo(a) == CaminhoDoProjeto.relativo(b), "semente \(g.semente)")
            }
        }
    }

    /// Task 3.10 (parte de Episódios) — Property 4: a poda guarda só o que deve (Req 11.8).
    @Test func aPodaDeEpisodiosGuardaSoOQueDeve() {
        verificarPropriedade("Property 4: poda de Episódios") { g in
            var lista: [Episodio] = []
            // Em algumas iterações testa também o teto de 2.000.
            let total = g.logico(chance: 0.1) ? g.inteiro(em: 2_005...2_050) : g.inteiro(em: 0...40)
            for i in 0..<total {
                let idadeDias = g.inteiro(em: 0...420)
                let quando = Self.agora.addingTimeInterval(-TimeInterval(idadeDias * 86_400 + i))
                lista.append(Episodio(
                    id: g.uuidDaSemente(), tipo: .conversa, quando: quando, titulo: "Ep \(i)", resumo: "Resumo \(i)",
                    procedencia: Procedencia(origem: .conversa([]), registrado: quando)
                ))
            }
            var episodios = Episodios(itens: lista)
            episodios.podar(em: Self.agora)

            let limite = Self.agora.addingTimeInterval(-365 * 86_400)
            #expect(episodios.itens.count <= Episodios.maximoDeEpisodios, "semente \(g.semente)")
            #expect(episodios.itens.allSatisfy { $0.quando >= limite }, "semente \(g.semente): manteve antigo")

            let mantidos = Set(episodios.itens.map(\.id))
            let descartadosRecentes = lista.filter { $0.quando >= limite && !mantidos.contains($0.id) }
            if let maisAntigoMantido = episodios.itens.map(\.quando).min(),
               let maisNovoDescartado = descartadosRecentes.map(\.quando).max() {
                #expect(maisNovoDescartado <= maisAntigoMantido, "semente \(g.semente): descartou mais novo que mantido")
            }
        }
    }

    @Test func registrarNaoDuplicaMesmoDiaEMesmoTitulo() {
        var diario = Episodios()
        let proc = Procedencia(origem: .conversa([]), registrado: Self.agora)
        let primeiro = Episodio(tipo: .decisao, quando: Self.agora, titulo: "Migrar banco", resumo: "Original", procedencia: proc)
        let repetido = Episodio(tipo: .decisao, quando: Self.agora.addingTimeInterval(1_800), titulo: "migrar banco.", resumo: "Novo", procedencia: proc)
        let outroDia = Episodio(tipo: .decisao, quando: Self.agora.addingTimeInterval(86_400), titulo: "Migrar banco", resumo: "Outro dia", procedencia: proc)
        diario.registrar([primeiro, repetido, outroDia], fuso: saoPaulo)
        #expect(diario.itens.count == 2)
        #expect(diario.itens[0].resumo == "Original")
        #expect(diario.itens[1].resumo == "Outro dia")
    }
}
