import Foundation

public enum AlvoDaRelacao: Hashable, Sendable {
    case hipotese(Hipotese)
    case projeto(Repositorio)
    case pessoa(String)
    case tema(String)
}

/// A ordem dos casos é a da resposta.
public enum GrupoDaRelacao: String, Hashable, Sendable, CaseIterable {
    case decisoes, tarefas, pendencias, hipoteses, episodios, topicos, documentos

    public var rotulo: String {
        switch self {
        case .decisoes: "Decisões"
        case .tarefas: "Tarefas"
        case .pendencias: "Pendências"
        case .hipoteses: "Hipóteses"
        case .episodios: "Episódios"
        case .topicos: "Tópicos da memória"
        case .documentos: "Documentos"
        }
    }
}

public struct Relacao: Hashable, Sendable {
    public let referencia: ReferenciaDeItem
    public let grupo: GrupoDaRelacao
    /// "cita Ana", "do projeto", "palavras em comum: cache, build".
    public let motivo: String

    public init(referencia: ReferenciaDeItem, grupo: GrupoDaRelacao, motivo: String) {
        self.referencia = referencia
        self.grupo = grupo
        self.motivo = motivo
    }
}

public struct Contagem<Chave: Hashable & Sendable>: Hashable, Sendable {
    public let chave: Chave
    public let itens: Int
}

public struct MapaDeRelacoes: Hashable, Sendable {
    public let alvo: AlvoDaRelacao
    public let pessoas: [Contagem<String>]
    public let projetos: [Contagem<Repositorio>]
    public let relacoes: [Relacao]
    public let total: Int
}

public enum Relacoes {
    static let maximoDePalavrasNoMotivo = 5

    private struct Item {
        let referencia: ReferenciaDeItem
        let grupo: GrupoDaRelacao
        let pessoas: [String]
        /// O que entra na Ligação.
        let texto: String
    }

    /// Um Número de Hipótese, um projeto com Itens, uma pessoa citada ou, por fim, um tema.
    public static func interpretar(_ alvo: String, em retrato: RetratoDaMemoria) -> AlvoDaRelacao {
        let texto = alvo.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hipotese = retrato.hipoteses.first(where: { $0.codigo == texto.uppercased() }) { return .hipotese(hipotese) }
        let todos = itens(retrato)
        if Repositorio(texto) != nil {
            let projetos = Set(
                todos.compactMap(\.referencia.projeto) + retrato.prsDoAgente.map(\.repositorio)
                    + retrato.acompanhamentos.compactMap(\.projeto)
            )
            let parecidos = projetos.filter { $0.description.lowercased() == texto.lowercased() }
            if let projeto = parecidos.first(where: { $0.description == texto })
                ?? parecidos.min(by: { $0.description < $1.description }) {
                return .projeto(projeto)
            }
        }
        let nome = Episodios.normalizarPessoa(texto)
        let grafias = todos.flatMap(\.pessoas).filter { Episodios.normalizarPessoa($0) == nome }
        if !nome.isEmpty, let grafia = grafias.min() { return .pessoa(grafia) }
        return .tema(texto)
    }

    /// As `limite` Relações mais novas e, contadas em todas, as pessoas e os projetos que dividem Itens com o alvo.
    public static func mapear(_ alvo: AlvoDaRelacao, em retrato: RetratoDaMemoria, limite: Int) -> MapaDeRelacoes {
        var ligados: [(item: Item, motivo: String)] = []
        for item in itens(retrato) {
            if let motivo = motivo(de: item, com: alvo) { ligados.append((item, motivo)) }
        }
        ligados.sort { ReferenciaDeItem.antes($0.item.referencia, $1.item.referencia) }

        var porPessoa: [String: (grafia: String, itens: Int)] = [:]
        var porProjeto: [Repositorio: Int] = [:]
        for (item, _) in ligados {
            var nesteItem: [String: String] = [:]
            for pessoa in item.pessoas {
                let chave = Episodios.normalizarPessoa(pessoa)
                if !chave.isEmpty { nesteItem[chave] = min(nesteItem[chave] ?? pessoa, pessoa) }
            }
            if case .pessoa(let nome) = alvo { nesteItem[Episodios.normalizarPessoa(nome)] = nil }
            for (chave, grafia) in nesteItem {
                let antes = porPessoa[chave]
                porPessoa[chave] = (min(antes?.grafia ?? grafia, grafia), (antes?.itens ?? 0) + 1)
            }
            if let projeto = item.referencia.projeto { porProjeto[projeto, default: 0] += 1 }
        }
        if case .projeto(let projeto) = alvo { porProjeto[projeto] = nil }

        let pessoas = porPessoa.sorted { um, outro in
            um.value.itens != outro.value.itens ? um.value.itens > outro.value.itens : um.key < outro.key
        }.map { Contagem(chave: $0.value.grafia, itens: $0.value.itens) }
        let projetos = porProjeto.sorted { um, outro in
            um.value != outro.value ? um.value > outro.value : um.key.description < outro.key.description
        }.map { Contagem(chave: $0.key, itens: $0.value) }

        return MapaDeRelacoes(
            alvo: alvo, pessoas: pessoas, projetos: projetos,
            relacoes: ligados.prefix(max(0, limite)).map {
                Relacao(referencia: $0.item.referencia, grupo: $0.item.grupo, motivo: $0.motivo)
            },
            total: ligados.count
        )
    }

    private static func motivo(de item: Item, com alvo: AlvoDaRelacao) -> String? {
        func palavras(_ consulta: Set<String>) -> String? {
            let termos = Ligacao.termos(item.texto)
            guard Ligacao.ligado(termos, a: consulta) else { return nil }
            let comuns = consulta.intersection(termos).sorted().prefix(maximoDePalavrasNoMotivo)
            return "palavras em comum: \(comuns.joined(separator: ", "))"
        }
        func cita(_ nomes: [String]) -> String? {
            let procurados = Set(nomes.map(Episodios.normalizarPessoa))
            return item.pessoas.first { procurados.contains(Episodios.normalizarPessoa($0)) }.map { "cita \($0)" }
        }
        switch alvo {
        case .pessoa(let nome):
            return cita([nome])
        case .projeto(let projeto):
            return item.referencia.projeto == projeto ? "do projeto" : nil
        case .tema(let tema):
            return palavras(Ligacao.termos(tema))
        case .hipotese(let hipotese):
            guard item.referencia.id != hipotese.id.uuidString else { return nil }
            if let motivo = palavras(Ligacao.termos(hipotese.textoParaLigar)) { return motivo }
            if let projeto = hipotese.referencia.projeto, item.referencia.projeto == projeto { return "do projeto" }
            return cita(hipotese.pessoas)
        }
    }

    /// Uma decisão aparece em Decisões; o Episódio do tipo decisão e o Tópico de Decisões não se repetem nos outros grupos.
    private static func itens(_ retrato: RetratoDaMemoria) -> [Item] {
        var itens = Decisoes.encontrar(em: retrato, pergunta: nil, projeto: nil, periodo: nil, limite: .max).decisoes.map {
            Item(
                referencia: $0.referencia, grupo: .decisoes, pessoas: $0.pessoas,
                texto: "\($0.texto) \($0.justificativa ?? "")"
            )
        }
        for episodio in retrato.episodios where episodio.tipo != .decisao {
            itens.append(Item(
                referencia: episodio.referencia, grupo: .episodios, pessoas: episodio.pessoas, texto: episodio.textoParaLigar
            ))
        }
        for topico in retrato.topicos where topico.projeto == nil || !DocumentoMarkdown.iguais(topico.secao, Decisoes.secao) {
            itens.append(Item(referencia: topico.referencia, grupo: .topicos, pessoas: [], texto: topico.texto))
        }
        for pendencia in retrato.pendencias {
            itens.append(Item(
                referencia: pendencia.referencia, grupo: .pendencias, pessoas: pendencia.pessoas, texto: pendencia.textoParaLigar
            ))
        }
        for registro in retrato.registros {
            itens.append(Item(referencia: registro.referencia, grupo: .tarefas, pessoas: [], texto: registro.textoParaLigar))
        }
        for plano in retrato.planos {
            for etapa in plano.etapas {
                itens.append(Item(referencia: plano.referencia(da: etapa), grupo: .tarefas, pessoas: [], texto: etapa.textoParaLigar))
            }
        }
        for hipotese in retrato.hipoteses {
            itens.append(Item(
                referencia: hipotese.referencia, grupo: .hipoteses, pessoas: hipotese.pessoas, texto: hipotese.textoParaLigar
            ))
        }
        return itens
    }
}
