import Foundation

/// Uma decisão do Diário ou de uma Memória de projeto, com o que se sabe do porquê.
public struct DecisaoRegistrada: Hashable, Sendable {
    public enum Origem: Hashable, Sendable {
        case diario(Episodio.Tipo)
        case memoriaDoProjeto
    }

    public let referencia: ReferenciaDeItem
    public let texto: String
    /// O resumo do Episódio, até 400. Nulo num Tópico e num Episódio sem resumo.
    public let justificativa: String?
    public let pessoas: [String]
    public let origem: Origem
    public let procedencia: Procedencia?
    /// Termos em comum com a pergunta.
    public let comuns: Int
}

public enum Decisoes {
    public static let maximoDaJustificativa = 400
    static let secao = "Decisões"

    /// As decisões do Retrato que atendem os filtros, até `limite`, e quantas eram ao todo.
    public static func encontrar(
        em retrato: RetratoDaMemoria, pergunta: String?, projeto: Repositorio?, periodo: DateInterval?, limite: Int
    ) -> (decisoes: [DecisaoRegistrada], total: Int) {
        let consulta = pergunta.map(Ligacao.termos)
        var achadas: [DecisaoRegistrada] = []
        /// Texto e projeto das decisões do Diário: um Tópico que as repete sai.
        var doDiario: Set<String> = []

        func chave(_ texto: String, _ projeto: Repositorio?) -> String {
            "\(projeto?.description ?? "")\u{1F}\(DocumentoMarkdown.chaveDeComparacao(texto))"
        }

        func guardar(
            _ referencia: ReferenciaDeItem, texto: String, justificativa: String?, pessoas: [String],
            origem: DecisaoRegistrada.Origem, procedencia: Procedencia?, ligaPor: String
        ) {
            if let projeto, referencia.projeto != projeto { return }
            if let periodo, !(referencia.data.map { $0 >= periodo.start && $0 < periodo.end } ?? false) { return }
            var comuns = 0
            if let consulta {
                let termos = Ligacao.termos(ligaPor)
                guard Ligacao.ligado(termos, a: consulta) else { return }
                comuns = Ligacao.comuns(consulta, termos)
            }
            achadas.append(DecisaoRegistrada(
                referencia: referencia, texto: texto, justificativa: justificativa, pessoas: pessoas, origem: origem,
                procedencia: procedencia, comuns: comuns
            ))
        }

        for episodio in retrato.episodios {
            let textos = episodio.decisoes.isEmpty && episodio.tipo == .decisao ? [episodio.titulo] : episodio.decisoes
            let repositorio = episodio.projeto.flatMap { Repositorio($0) }
            let justificativa = episodio.resumo.isEmpty ? nil : Corte.ate(episodio.resumo, maximoDaJustificativa)
            for (posicao, texto) in textos.enumerated() {
                doDiario.insert(chave(texto, repositorio))
                let referencia = ReferenciaDeItem(
                    tipo: .decisao, id: "\(episodio.id.uuidString)#\(posicao)", titulo: texto, data: episodio.quando,
                    projeto: repositorio, pessoal: episodio.pessoal
                )
                guardar(
                    referencia, texto: texto, justificativa: justificativa, pessoas: episodio.pessoas, origem: .diario(episodio.tipo),
                    procedencia: episodio.procedencia, ligaPor: "\(episodio.titulo) \(texto) \(episodio.resumo)"
                )
            }
        }
        for topico in retrato.topicos where DocumentoMarkdown.iguais(topico.secao, secao) {
            guard let repositorio = topico.projeto, !doDiario.contains(chave(topico.texto, repositorio)) else { continue }
            guardar(
                topico.referencia, texto: topico.texto, justificativa: nil, pessoas: [], origem: .memoriaDoProjeto,
                procedencia: topico.procedencia, ligaPor: topico.texto
            )
        }

        achadas.sort { um, outro in
            um.comuns != outro.comuns ? um.comuns > outro.comuns : ReferenciaDeItem.antes(um.referencia, outro.referencia)
        }
        return (Array(achadas.prefix(max(0, limite))), achadas.count)
    }
}
