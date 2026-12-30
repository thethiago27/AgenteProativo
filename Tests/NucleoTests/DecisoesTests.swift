import Foundation
import Testing
@testable import Dominio

struct DecisoesTests {
    private struct Esperada {
        let id: String
        let projeto: Repositorio?
        let data: Date?
        let texto: String
        let liga: String
        var comuns = 0
    }

    /// Property 5: consultar_decisoes segue o filtro, a ordem e o limite.
    @Test func propriedade5ConsultarDecisoesSegueOFiltroAOrdemEOLimite() {
        var comResposta = 0
        verificarPropriedade("Property 5: consultar_decisoes segue o filtro, a ordem e o limite") { g in
            let retrato = g.retratoDaMemoria()
            let pergunta: String? = switch g.inteiro(em: 0...3) {
            case 0: nil
            case 1: "de o a um"
            case 2: g.escolher(Gerador.vocabulario)
            default: g.termosDoAcervo(2...4)
            }
            let projeto = g.logico(chance: 0.3) ? g.repositorioDoAcervo() : nil
            let periodo: DateInterval? = g.logico(chance: 0.3)
                ? DateInterval(start: g.dataDoAcervo(dias: 90), duration: TimeInterval(g.inteiro(em: 1...60) * 86_400))
                : nil
            let limite = g.inteiro(em: 1...20)

            var todas: [Esperada] = []
            for episodio in retrato.episodios {
                var textos = episodio.decisoes
                if textos.isEmpty, episodio.tipo == .decisao { textos = [episodio.titulo] }
                for (posicao, texto) in textos.enumerated() {
                    todas.append(Esperada(
                        id: "\(episodio.id.uuidString)#\(posicao)", projeto: episodio.projeto.flatMap { Repositorio($0) },
                        data: episodio.quando, texto: texto, liga: "\(episodio.titulo) \(texto) \(episodio.resumo)"
                    ))
                }
            }
            let doDiario = todas
            for topico in retrato.topicos where topico.secao == "Decisões" {
                guard let repositorio = topico.projeto,
                      !doDiario.contains(where: { $0.projeto == repositorio && DocumentoMarkdown.iguais($0.texto, topico.texto) })
                else { continue }
                todas.append(Esperada(
                    id: topico.referencia.id, projeto: repositorio,
                    data: topico.procedencia.map { $0.mudado ?? $0.registrado }, texto: topico.texto, liga: topico.texto
                ))
            }
            if let pergunta {
                let consulta = Set(Termos.de(pergunta, maximo: .max))
                todas = todas.compactMap { decisao in
                    let comuns = consulta.intersection(Termos.de(decisao.liga, maximo: .max)).count
                    guard !consulta.isEmpty, comuns >= min(consulta.count, 2) else { return nil }
                    var copia = decisao
                    copia.comuns = comuns
                    return copia
                }
            }
            if let projeto { todas = todas.filter { $0.projeto == projeto } }
            if let periodo {
                todas = todas.filter { decisao in decisao.data.map { $0 >= periodo.start && $0 < periodo.end } ?? false }
            }
            todas.sort { um, outro in
                if um.comuns != outro.comuns { return um.comuns > outro.comuns }
                let (dataDeUm, dataDoOutro) = (um.data ?? .distantPast, outro.data ?? .distantPast)
                return dataDeUm != dataDoOutro ? dataDeUm > dataDoOutro : um.id < outro.id
            }

            let resultado = Decisoes.encontrar(em: retrato, pergunta: pergunta, projeto: projeto, periodo: periodo, limite: limite)
            if !todas.isEmpty { comResposta += 1 }
            let semente: Comment = "semente \(g.semente)"
            #expect(resultado.total == todas.count, semente)
            #expect(resultado.decisoes.map(\.referencia.id) == todas.prefix(limite).map(\.id), semente)
            #expect(resultado.decisoes.map(\.texto) == todas.prefix(limite).map(\.texto), semente)
            #expect(resultado.decisoes.map(\.comuns) == todas.prefix(limite).map(\.comuns), semente)
        }
        #expect(comResposta > 30)
    }

    @Test func aJustificativaEhOResumoDoEpisodioAte400EOTopicoNaoTem() throws {
        var retrato = RetratoDaMemoria(agora: Date(timeIntervalSince1970: 1_800_000_000), fuso: .gmt)
        let resumo = String(repeating: "motivo ", count: 100)
        retrato.episodios = [Episodio(
            tipo: .decisao, quando: retrato.agora, titulo: "Usar SQLite", resumo: resumo, pessoas: ["Ana"], projeto: "thiago/agente",
            procedencia: Procedencia(origem: .voce, registrado: retrato.agora, confianca: .alta)
        )]
        retrato.topicos = [
            TopicoDoAcervo(documento: .projeto(Repositorio("thiago/agente")!), secao: "Decisões", texto: "usar sqlite."),
            TopicoDoAcervo(documento: .projeto(Repositorio("thiago/site")!), secao: "Decisões", texto: "Usar SQLite"),
        ]
        let decisoes = Decisoes.encontrar(em: retrato, pergunta: nil, projeto: nil, periodo: nil, limite: 10).decisoes
        // O Tópico do mesmo projeto repete o Diário e sai; o de outro projeto fica.
        #expect(decisoes.count == 2)
        #expect(decisoes[0].origem == .diario(.decisao))
        #expect(decisoes[0].pessoas == ["Ana"])
        #expect(decisoes[0].justificativa?.count == 400)
        #expect(decisoes[1].origem == .memoriaDoProjeto)
        #expect(decisoes[1].justificativa == nil)
    }
}
