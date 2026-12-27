import Dominio
import Foundation

/// Acha no índice o que responde a uma pergunta.
public struct Recuperador: Sendable {
    /// Os modos isolados existem para a avaliação mostrar quanto cada um contribui.
    public enum Modo: String, CaseIterable, Sendable {
        case hibrido, sentido, palavras
    }

    /// Um arquivo longo não pode ocupar sozinho todas as posições.
    private static let maximoPorOrigem = 2

    private let indice: any Indice
    private let codificador: any Codificador
    private let padrao: Modo
    private let agora: @Sendable () -> Date

    public init(
        indice: any Indice, codificador: any Codificador, padrao: Modo = .hibrido, agora: @escaping @Sendable () -> Date = { .now }
    ) {
        self.indice = indice
        self.codificador = codificador
        self.padrao = padrao
        self.agora = agora
    }

    /// Três em cada cinco vagas são do que você registrou (notas, regras, perfil), o resto é de conversas
    /// e outras fontes. Numa lista só, as conversas, sete vezes mais numerosas, afogavam as notas.
    ///
    /// Medido em 27/12/2026 com 20 perguntas sobre as notas (resposta no top 5): lista única 9,
    /// vagas separadas 17. Rode `memoria avaliar` antes de mudar o padrão, o modelo ou as vagas.
    ///
    /// Quando a busca inclui a agenda e a pergunta cita um dia, só vale o que é daquele período, com a agenda
    /// na frente e em ordem: "o que tenho amanhã?" pede uma lista, não o trecho mais parecido.
    ///
    /// Não há corte por relevância: com o e5, perguntas sem nenhuma relação chegam a cossenos maiores
    /// que os de respostas certas. Quem usa o resultado tem de saber que pode haver trecho fora do assunto.
    public func buscar(_ pergunta: String, filtro: Filtro = .nenhum, limite: Int = 5, modo: Modo? = nil) async throws -> [Achado] {
        let modo = modo ?? padrao
        guard limite > 0, pergunta.contains(where: { !$0.isWhitespace }) else { return [] }
        var filtro = filtro
        var agenda: [Achado] = []
        if filtro.tipos?.contains(.evento) == true, let periodo = filtro.periodo ?? Periodo.de(pergunta, agora: agora()) {
            filtro.periodo = periodo
            filtro.tipos?.remove(.evento)
            agenda = try await indice.noPeriodo(periodo, tipos: [.evento], limite: limite)
                .map { Achado(trecho: $0, pontuacao: 1, posicaoPorSentido: nil, posicaoPorPalavra: nil) }
        }
        let limite = limite - agenda.count
        guard limite > 0, filtro.tipos?.isEmpty != true else { return agenda }
        let vetor = modo == .palavras ? [] : try await codificador.codificarPergunta(pergunta)
        let termos = modo == .sentido ? [] : Termos.de(pergunta)

        // E-mail e agenda só entram a pedido: um filtro esquecido não pode levá-los para um PR.
        let tipos = filtro.tipos ?? TipoDeTrecho.deTrabalho
        let registrados = try await ordenar(
            vetor, termos, Filtro(tipos: tipos.intersection(TipoDeTrecho.registrados), escopos: filtro.escopos, periodo: filtro.periodo), limite: limite
        )
        let outros = try await ordenar(
            vetor, termos, Filtro(tipos: tipos.subtracting(TipoDeTrecho.registrados), escopos: filtro.escopos, periodo: filtro.periodo), limite: limite
        )

        // Cada lado fica com as suas vagas. O que um não preencher, o outro aproveita.
        let vagas = (limite * 3 + 4) / 5
        let primeiros = registrados.prefix(max(vagas, limite - outros.count))
        let depois = outros.prefix(limite - primeiros.count)
        return agenda + Array(primeiros) + Array(depois)
    }

    /// As posições informadas em cada achado são dentro do seu lado.
    private func ordenar(_ vetor: [Float], _ termos: [String], _ filtro: Filtro, limite: Int) async throws -> [Achado] {
        guard filtro.tipos?.isEmpty != true else { return [] }
        let candidatos = max(50, limite * 8)
        let porSentido = vetor.isEmpty
            ? [] : try await indice.porSentido(vetor, modelo: codificador.nome, filtro: filtro, limite: candidatos)
        let porPalavras = termos.isEmpty ? [] : try await indice.porPalavras(termos, filtro: filtro, limite: candidatos)
        let pontos = Fusao.porPosicao([porSentido, porPalavras])
        let ordenados = pontos.keys.sorted { (pontos[$0]!, $1) > (pontos[$1]!, $0) }
        let trechos = try await indice.trechos(ordenados)
        let posicaoPorSentido = Dictionary(uniqueKeysWithValues: porSentido.enumerated().map { ($1, $0 + 1) })
        let posicaoPorPalavra = Dictionary(uniqueKeysWithValues: porPalavras.enumerated().map { ($1, $0 + 1) })

        var achados: [Achado] = []
        var usados: [String: Int] = [:]
        for id in ordenados {
            guard let trecho = trechos[id], usados[trecho.origem, default: 0] < Self.maximoPorOrigem else { continue }
            usados[trecho.origem, default: 0] += 1
            achados.append(Achado(
                trecho: trecho, pontuacao: pontos[id]!,
                posicaoPorSentido: posicaoPorSentido[id], posicaoPorPalavra: posicaoPorPalavra[id]
            ))
            if achados.count == limite { break }
        }
        return achados
    }
}

extension Recuperador: Buscador {
    public func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
        try await buscar(pergunta, filtro: filtro, limite: limite, modo: nil)
    }
}
