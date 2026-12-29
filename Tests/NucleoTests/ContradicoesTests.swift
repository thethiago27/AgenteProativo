import Foundation
import Testing
@testable import Dominio

struct ContradicoesTests {
    private struct Par: Equatable {
        let regra: RegraDePar
        let a: ReferenciaDeItem
        let b: ReferenciaDeItem
        let textos: [String]
    }

    private func termos(_ texto: String) -> Set<String> { Set(Termos.de(texto, maximo: .max)) }

    private func ligados(_ um: String, _ outro: String) -> Bool { termos(um).intersection(termos(outro)).count >= 2 }

    private func novos<T>(_ itens: [T], _ referencia: (T) -> ReferenciaDeItem) -> [T] {
        Array(itens.sorted { ReferenciaDeItem.antes(referencia($0), referencia($1)) }.prefix(500))
    }

    /// Todos os pares de cada grupo, um a um.
    private func forcaBruta(_ retrato: RetratoDaMemoria, projeto: Repositorio?, tema: String?) -> [Par] {
        var pares: [Par] = []
        var vistos: Set<Set<String>> = []
        func juntar(_ regra: RegraDePar, _ a: ReferenciaDeItem, _ textoA: String, _ b: ReferenciaDeItem, _ textoB: String) {
            guard a.id != b.id, vistos.insert([a.id, b.id]).inserted else { return }
            pares.append(Par(regra: regra, a: a, b: b, textos: [textoA, textoB]))
        }
        for topico in retrato.topicos {
            for sugestao in topico.sugestoes {
                juntar(.sugestaoGuardada, topico.referencia, topico.texto, topico.referencia(da: sugestao), sugestao.texto ?? "apagar: \(topico.texto)")
            }
        }
        for repositorio in Gerador.repositoriosDoAcervo {
            let grupo = novos(retrato.topicos.filter { $0.projeto == repositorio && ["Funcionou", "Falhou"].contains($0.secao) }, \.referencia)
            for funcionou in grupo where funcionou.secao == "Funcionou" {
                for falhou in grupo where falhou.secao == "Falhou" && ligados(funcionou.texto, falhou.texto) {
                    juntar(.funcionouEFalhou, funcionou.referencia, funcionou.texto, falhou.referencia, falhou.texto)
                }
            }
        }
        let decisoes = Decisoes.encontrar(em: retrato, pergunta: nil, projeto: nil, periodo: nil, limite: .max).decisoes
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = retrato.fuso
        for projetoDoGrupo in Gerador.repositoriosDoAcervo.map(Optional.some) + [nil] {
            let grupo = novos(decisoes.filter { $0.referencia.projeto == projetoDoGrupo }, \.referencia)
            // O grupo já vem do mais novo para o mais antigo: o primeiro do par é o mais novo.
            for (posicao, a) in grupo.enumerated() {
                for b in grupo.dropFirst(posicao + 1) where ligados(a.texto, b.texto) {
                    guard !DocumentoMarkdown.iguais(a.texto, b.texto), let dataDeA = a.referencia.data, let dataDeB = b.referencia.data,
                          !calendario.isDate(dataDeA, inSameDayAs: dataDeB)
                    else { continue }
                    juntar(.decisoesDiferentes, a.referencia, a.texto, b.referencia, b.texto)
                }
            }
        }
        let hipoteses = novos(retrato.hipoteses, \.referencia)
        for confirmada in hipoteses where confirmada.situacao == .confirmada {
            for refutada in hipoteses
            where refutada.situacao == .refutada && ligados("\(confirmada.texto) \(confirmada.comoConfirmar)", "\(refutada.texto) \(refutada.comoConfirmar)") {
                juntar(.hipotesesOpostas, confirmada.referencia, confirmada.texto, refutada.referencia, refutada.texto)
            }
        }
        for (_, secao) in Dictionary(grouping: retrato.topicos, by: { "\($0.projeto?.description ?? "")|\($0.secao)" }) {
            let grupo = novos(secao, \.referencia)
            for (posicao, a) in grupo.enumerated() {
                for b in grupo.dropFirst(posicao + 1) where ligados(a.texto, b.texto) {
                    juntar(.parecidos, a.referencia, a.texto, b.referencia, b.texto)
                }
            }
        }
        if let projeto { pares = pares.filter { $0.a.projeto == projeto || $0.b.projeto == projeto } }
        if let tema {
            let consulta = termos(tema)
            pares = pares.filter { par in
                par.textos.contains { !consulta.isEmpty && termos($0).intersection(consulta).count >= min(consulta.count, 2) }
            }
        }
        return pares.sorted { um, outro in
            let (sugestaoEmUm, sugestaoNoOutro) = (um.regra == .sugestaoGuardada, outro.regra == .sugestaoGuardada)
            if sugestaoEmUm != sugestaoNoOutro { return sugestaoEmUm }
            let dataDeUm = max(um.a.data ?? .distantPast, um.b.data ?? .distantPast)
            let dataDoOutro = max(outro.a.data ?? .distantPast, outro.b.data ?? .distantPast)
            if dataDeUm != dataDoOutro { return dataDeUm > dataDoOutro }
            return um.a.id != outro.a.id ? um.a.id < outro.a.id : um.b.id < outro.b.id
        }
    }

    /// Property 11: os Candidatos a contradição são os mesmos da força bruta.
    @Test func propriedade11OsCandidatosAContradicaoSaoOsMesmosDaForcaBruta() {
        var regrasVistas: Set<RegraDePar> = []
        verificarPropriedade("Property 11: os Candidatos a contradição são os mesmos da força bruta") { g in
            let retrato = g.retratoDaMemoria()
            let projeto = g.logico(chance: 0.25) ? g.repositorioDoAcervo() : nil
            let tema: String? = g.logico(chance: 0.25) ? g.termosDoAcervo(1...3) : nil
            let limite = g.inteiro(em: 1...15)

            let esperados = forcaBruta(retrato, projeto: projeto, tema: tema)
            let resultado = Contradicoes.detectar(em: retrato, projeto: projeto, tema: tema, limite: limite)

            regrasVistas.formUnion(esperados.map(\.regra))
            let semente: Comment = "semente \(g.semente)"
            #expect(resultado.total == esperados.count, semente)
            #expect(
                resultado.candidatos.map { "\($0.regra.rawValue) \($0.a.referencia.id) \($0.b.referencia.id)" }
                    == esperados.prefix(limite).map { "\($0.regra.rawValue) \($0.a.id) \($0.b.id)" },
                semente
            )
            for candidato in resultado.candidatos {
                let (a, b) = (candidato.a.referencia.data, candidato.b.referencia.data)
                if (a ?? .distantPast) == (b ?? .distantPast) {
                    #expect(candidato.maisNovo == nil, semente)
                } else {
                    #expect(candidato.maisNovo?.data == max(a ?? .distantPast, b ?? .distantPast), semente)
                }
            }
        }
        // Sem isto, um gerador que nunca produzisse uma das Regras de par deixaria a propriedade passar à toa.
        #expect(regrasVistas == Set(RegraDePar.allCases))
    }

    @Test func soOs500MaisNovosDeCadaGrupoSaoComparados() {
        var retrato = RetratoDaMemoria(agora: Date(timeIntervalSince1970: 1_800_000_000), fuso: .gmt)
        func topico(_ texto: String, _ idade: Int) -> TopicoDoAcervo {
            let quando = retrato.agora.addingTimeInterval(-TimeInterval(idade * 60))
            return TopicoDoAcervo(
                documento: .memoria, secao: "Fatos", texto: texto,
                procedencia: Procedencia(origem: .voce, registrado: quando, confianca: .alta)
            )
        }
        let novo = topico("sandbox porteiro", 0)
        let outros = (1...499).map { topico("assunto\($0) isolado\($0)", $0) }
        let velho = topico("porteiro sandbox antigo", 1_000)

        retrato.topicos = [novo] + outros + [velho]
        #expect(Contradicoes.detectar(em: retrato, projeto: nil, tema: nil, limite: 8).total == 0)

        retrato.topicos = [novo] + outros.dropLast() + [velho]
        #expect(Contradicoes.detectar(em: retrato, projeto: nil, tema: nil, limite: 8).total == 1)
    }
}
