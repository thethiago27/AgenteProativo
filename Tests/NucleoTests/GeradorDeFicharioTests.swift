import Foundation
import Testing
@testable import Dominio

/// Confere os geradores de Procedência e Fichario, que as propriedades 22 a 26 usam. Não testa o `Fichario`.
@Suite struct GeradorDeFicharioTests {
    private static let agora = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func ficharioCoerenteTemUmaFichaPorTopico() {
        verificarPropriedade("Fichario coerente com o documento") { g in
            let documento = g.documentoMarkdown(maxTopicosPorSecao: 6)
            let fichario = g.fichario(coerenteCom: documento, agora: Self.agora)
            let esperadas = Set(documento.todosOsTopicos.filter { !$0.texto.isEmpty }.map { $0.secao + "\n" + $0.texto })
            #expect(Set(fichario.fichas.map { $0.secao + "\n" + $0.texto }) == esperadas, "semente \(g.semente)")
            #expect(fichario.fichas.count == esperadas.count, "semente \(g.semente): ficha repetida")
            for ficha in fichario.fichas {
                let p = ficha.procedencia
                #expect(p.registrado <= Self.agora && (p.mudado ?? p.registrado) >= p.registrado, "semente \(g.semente): datas fora de ordem")
                #expect(p.registrado.timeIntervalSince1970 == p.registrado.timeIntervalSince1970.rounded(), "semente \(g.semente)")
                #expect(p.reverEm == PoliticaDeRevisao.data(confianca: p.confianca, secao: ficha.secao, desde: p.confirmado ?? p.mudado ?? p.registrado))
                #expect(ficha.sugestoes.isEmpty || p.confianca == .alta, "semente \(g.semente): Sugestão numa ficha que não é alta")
            }
        }
    }

    @Test func edicaoDeForaMudaSoOQueDiz() {
        verificarPropriedade("Edição de fora") { g in
            let documento = g.documentoMarkdown(maxTopicosPorSecao: 6, comSecoesVazias: false)
            let edicao = g.edicaoDeFora(em: documento)
            #expect(edicao.antes == documento, "semente \(g.semente)")
            let antes = Dictionary(uniqueKeysWithValues: documento.todosOsTopicos.map { ($0.texto, $0.secao) })
            let depois = Dictionary(uniqueKeysWithValues: edicao.depois.todosOsTopicos.map { ($0.texto, $0.secao) })
            for passo in edicao.passos {
                switch passo {
                case .acrescentou(let secao, let texto):
                    #expect(antes[texto] == nil && depois[texto] == secao, "semente \(g.semente): \(passo)")
                case .trocou(let secao, let de, let para):
                    #expect(antes[de] == secao && depois[de] == nil && depois[para] == secao, "semente \(g.semente): \(passo)")
                case .apagou(let secao, let texto):
                    #expect(antes[texto] == secao && depois[texto] == nil, "semente \(g.semente): \(passo)")
                case .moveu(let texto, let de, let para):
                    #expect(antes[texto] == de && depois[texto] == para && de != para, "semente \(g.semente): \(passo)")
                }
            }
            // Nenhum Tópico some ou aparece sem um passo que diga.
            let ditos = Set(edicao.passos.flatMap { passo -> [String] in
                switch passo {
                case .acrescentou(_, let texto), .apagou(_, let texto), .moveu(let texto, _, _): [texto]
                case .trocou(_, let de, let para): [de, para]
                }
            })
            #expect(Set(antes.keys).symmetricDifference(Set(depois.keys)).isSubset(of: ditos), "semente \(g.semente)")
        }
    }

    @Test func finaisDeProcedenciaEstaoNoFimDoTopico() {
        let fuso = TimeZone(identifier: "America/Sao_Paulo")!
        var todosOsFinais = 0
        verificarPropriedade("Finais de procedência") { g in
            let gerado = g.documentoComFinaisDeProcedencia()
            let topicos = gerado.documento.todosOsTopicos.filter { !$0.texto.isEmpty }
            for topico in topicos {
                if let final = gerado.finais[topico.texto] {
                    #expect(topico.texto.hasSuffix(final.texto), "semente \(g.semente)")
                    #expect(Calendar(identifier: .gregorian).range(of: .day, in: .month, for: final.inicioDoDia(em: fuso)) != nil)
                    todosOsFinais += 1
                } else {
                    let terminaComFinal = topico.texto.range(of: #"registrado em \d{2}/\d{2}/\d{4}\.$"#, options: .regularExpression) != nil
                    #expect(!terminaComFinal, "semente \(g.semente): final sem registro: \(topico.texto)")
                }
            }
            #expect(Set(gerado.finais.keys).isSubset(of: Set(topicos.map(\.texto))), "semente \(g.semente)")
        }
        #expect(todosOsFinais > 0)
    }
}
