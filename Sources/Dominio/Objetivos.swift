import Foundation

/// Um Tópico da seção Objetivos do MEMORIA.md ou de uma Memória de projeto.
public struct Objetivo: Hashable, Sendable {
    public let texto: String
    /// Repositório `dono/repo` quando o Objetivo veio de uma Memória de projeto; nulo quando é pessoal.
    public let projeto: String?
    public let procedencia: Procedencia?

    public init(texto: String, projeto: String? = nil, procedencia: Procedencia? = nil) {
        self.texto = texto
        self.projeto = projeto
        self.procedencia = procedencia
    }
}

/// Um Objetivo junto com as Pendências, Episódios e tarefas ligados a ele na revisão da semana.
public struct ObjetivoAcompanhado: Hashable, Sendable {
    public let objetivo: Objetivo
    public let pendencias: [Pendencia.ID]
    public let episodios: [Episodio.ID]
    public let tarefas: Int
    /// Verdadeiro sem Pendência feita, Episódio nem tarefa do Agente ligados nos últimos 14 dias.
    public let parado: Bool

    public init(objetivo: Objetivo, pendencias: [Pendencia.ID], episodios: [Episodio.ID], tarefas: Int, parado: Bool) {
        self.objetivo = objetivo
        self.pendencias = pendencias
        self.episodios = episodios
        self.tarefas = tarefas
        self.parado = parado
    }
}

/// Liga Objetivos a Pendências, Episódios e tarefas e soma as horas dos compromissos da semana, tudo em código.
extension Acompanhamento {
    public static let diasParaParado = 14

    /// Duas ou mais palavras em comum pelos `Termos` do índice.
    public static func ligados(_ um: String, _ outro: String) -> Bool {
        let termosUm = Set(Termos.de(um, maximo: .max))
        guard termosUm.count >= 2 else { return false }
        let termosOutro = Set(Termos.de(outro, maximo: .max))
        return termosUm.intersection(termosOutro).count >= 2
    }

    public static func texto(de pendencia: Pendencia) -> String {
        pendencia.detalhe.isEmpty ? pendencia.titulo : "\(pendencia.titulo) \(pendencia.detalhe)"
    }

    public static func texto(de episodio: Episodio) -> String {
        episodio.resumo.isEmpty ? episodio.titulo : "\(episodio.titulo) \(episodio.resumo)"
    }

    /// A tarefa conta pelo repositório do projeto do Objetivo ou, num Objetivo pessoal, pelas palavras do título dela.
    public static func acompanhar(
        _ objetivos: [Objetivo], pendencias: [Pendencia], episodios: [Episodio], registros: [Registro], agora: Date
    ) -> [ObjetivoAcompanhado] {
        let limite = agora.addingTimeInterval(-Double(diasParaParado) * 86_400)
        func recente(_ data: Date) -> Bool { data >= limite && data <= agora }

        return objetivos.map { objetivo in
            let pendenciasLigadas = pendencias
                .filter { ligados(objetivo.texto, texto(de: $0)) }
                .sorted { $0.id.uuidString < $1.id.uuidString }
            let episodiosLigados = episodios
                .filter { ligados(objetivo.texto, texto(de: $0)) }
                .sorted { $0.id.uuidString < $1.id.uuidString }
            let tarefasLigadas = tarefas(ligadasA: objetivo, em: registros)

            let tevePendenciaFeita = pendenciasLigadas.contains { p in
                p.situacao == .feita && p.concluida.map(recente) == true
            }
            let teveEpisodio = episodiosLigados.contains { recente($0.quando) }
            let teveTarefa = tarefasLigadas.contains { recente($0.quando) }

            return ObjetivoAcompanhado(
                objetivo: objetivo,
                pendencias: pendenciasLigadas.map(\.id),
                episodios: episodiosLigados.map(\.id),
                tarefas: tarefasLigadas.count,
                parado: !tevePendenciaFeita && !teveEpisodio && !teveTarefa
            )
        }
    }

    /// As tarefas do Agente que contam para o Objetivo.
    static func tarefas(ligadasA objetivo: Objetivo, em registros: [Registro]) -> [Registro] {
        registros.filter { registro in
            guard registro.situacao != .ignorado, registro.situacao != .avisado else { return false }
            if let projeto = objetivo.projeto, !projeto.isEmpty {
                return DocumentoMarkdown.iguais(registro.evento.repositorio.description, projeto)
            }
            return ligados(objetivo.texto, registro.evento.titulo)
        }
    }

    /// Soma as durações em horas dos compromissos com hora dentro da `semana`, agrupados por título normalizado.
    public static func horasPorTitulo(_ compromissos: [Compromisso], semana: DateInterval) -> [(titulo: String, horas: Double)] {
        var porChave: [String: (titulo: String, segundos: TimeInterval)] = [:]
        for compromisso in compromissos where !compromisso.diaInteiro {
            let inicio = max(compromisso.inicio, semana.start)
            let fim = min(compromisso.fim, semana.end)
            let duracao = fim.timeIntervalSince(inicio)
            guard duracao > 0 else { continue }
            let chave = Preparacoes.serie(compromisso.titulo)
            let titulo = compromisso.titulo.trimmingCharacters(in: .whitespacesAndNewlines)
            if var atual = porChave[chave] {
                atual.segundos += duracao
                if titulo < atual.titulo { atual.titulo = titulo }
                porChave[chave] = atual
            } else {
                porChave[chave] = (titulo, duracao)
            }
        }
        return porChave.values
            .map { (titulo: $0.titulo, horas: $0.segundos / 3_600.0) }
            .sorted {
                if $0.horas != $1.horas { return $0.horas > $1.horas }
                return $0.titulo < $1.titulo
            }
    }
}
