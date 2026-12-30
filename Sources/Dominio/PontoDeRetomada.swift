import Foundation

public struct EntradaDaLinha: Hashable, Sendable {
    public let referencia: ReferenciaDeItem
    public let data: Date
    /// Uma linha do que aconteceu.
    public let linha: String
}

/// Onde o trabalho parou: o que aconteceu no período, o que está em aberto e o próximo passo registrado.
public struct PontoDeRetomada: Hashable, Sendable {
    public let periodo: DateInterval
    /// Da mais nova para a mais antiga. O último passo registrado é a primeira.
    public let linhaDoTempo: [EntradaDaLinha]
    public let emAberto: [ReferenciaDeItem]
    /// Nulo: "nenhum próximo passo registrado".
    public let proximoPasso: String?
}

public enum Retomadas {
    public static let maximoNaLinha = 15
    static let maximoDaLinha = 200

    /// Os `trechos` chegam do Índice, já dentro do Alcance.
    public static func montar(
        descricao: String?, projeto: Repositorio?, dias: Int, trechos: [Achado], em retrato: RetratoDaMemoria
    ) -> PontoDeRetomada {
        let consulta = descricao.map(Ligacao.termos)
        let periodo = DateInterval(start: retrato.agora.addingTimeInterval(-Double(max(0, dias)) * 86_400), end: retrato.agora)

        func nosFiltros(_ referencia: ReferenciaDeItem, _ texto: String) -> Bool {
            if let projeto, referencia.projeto != projeto { return false }
            guard let consulta else { return true }
            return Ligacao.ligado(Ligacao.termos(texto), a: consulta)
        }

        var linha: [EntradaDaLinha] = []
        func entrar(_ referencia: ReferenciaDeItem, _ data: Date?, _ texto: String, ligaPor: String) {
            guard let data, data >= periodo.start, data <= periodo.end, nosFiltros(referencia, ligaPor) else { return }
            linha.append(EntradaDaLinha(referencia: referencia, data: data, linha: Corte.emUmaLinha(texto, ate: maximoDaLinha)))
        }

        for episodio in retrato.episodios {
            let texto = episodio.resumo.isEmpty ? episodio.titulo : "\(episodio.titulo): \(episodio.resumo)"
            entrar(episodio.referencia, episodio.quando, texto, ligaPor: episodio.textoParaLigar)
        }
        for registro in retrato.registros {
            let pr = registro.pullRequest.map { ", PR \($0.url)" } ?? ""
            entrar(
                registro.referencia, registro.quando, "\(registro.situacao.legivel): \(registro.evento.tituloSeguro)\(pr)",
                ligaPor: registro.textoParaLigar
            )
        }
        for pendencia in retrato.pendencias {
            entrar(
                pendencia.referencia, pendencia.concluida ?? pendencia.desde,
                "Pendência \(pendencia.situacao.rawValue): \(pendencia.titulo)", ligaPor: pendencia.textoParaLigar
            )
        }
        for plano in retrato.planos {
            for etapa in plano.etapas {
                let veredito = etapa.veredito.map { "Veredito \($0.legivel)" } ?? "Etapa verificada"
                let motivo = etapa.motivo.map { " (\($0))" } ?? ""
                entrar(
                    plano.referencia(da: etapa), etapa.evidencias.map(\.verificadaEm).max(),
                    "\(veredito): \(etapa.resultadoEsperado)\(motivo)", ligaPor: etapa.textoParaLigar
                )
            }
        }
        for hipotese in retrato.hipoteses {
            entrar(
                hipotese.referencia, hipotese.concluida ?? hipotese.criada,
                "\(hipotese.codigo) \(hipotese.situacao.rawValue): \(hipotese.texto)", ligaPor: hipotese.textoParaLigar
            )
        }
        for topico in retrato.topicos where topico.projeto != nil {
            entrar(
                topico.referencia, topico.referencia.data, "Anotado em \(topico.secao): \(topico.texto)", ligaPor: topico.texto
            )
        }
        for achado in trechos {
            let trecho = achado.trecho
            entrar(
                trecho.referencia, trecho.data, "\(trecho.titulo): \(trecho.texto)", ligaPor: "\(trecho.titulo) \(trecho.texto)"
            )
        }
        linha.sort { um, outro in
            um.data != outro.data ? um.data > outro.data : um.referencia.id < outro.referencia.id
        }

        return PontoDeRetomada(
            periodo: periodo, linhaDoTempo: Array(linha.prefix(maximoNaLinha)),
            emAberto: emAberto(em: retrato, nosFiltros: nosFiltros), proximoPasso: proximoPasso(em: retrato, nosFiltros: nosFiltros)
        )
    }

    /// Os Planos que ainda andam, do mais antigo para o mais novo.
    private static func planosAbertos(_ retrato: RetratoDaMemoria) -> [Plano] {
        retrato.planos.filter { $0.situacao == .ativo || $0.situacao == .pausado }
            .sorted { $0.criadoEm != $1.criadoEm ? $0.criadoEm < $1.criadoEm : $0.id.uuidString < $1.id.uuidString }
    }

    /// Com qualquer data: a tarefa em andamento e a fila, as Pendências abertas, as Etapas não aprovadas e as Hipóteses abertas.
    private static func emAberto(
        em retrato: RetratoDaMemoria, nosFiltros: (ReferenciaDeItem, String) -> Bool
    ) -> [ReferenciaDeItem] {
        var abertos: [ReferenciaDeItem] = []
        if let agente = retrato.agente {
            for evento in (agente.emAndamento.map { [$0] } ?? []) + agente.fila {
                let referencia = ReferenciaDeItem(
                    tipo: .registro, id: evento.id, titulo: evento.tituloSeguro, projeto: evento.repositorio
                )
                let texto = evento.autorConfiavel ? "\(evento.titulo) \(evento.detalhe.prefix(400))" : ""
                if nosFiltros(referencia, texto) { abertos.append(referencia) }
            }
        }
        let pendencias = retrato.pendencias.filter { $0.situacao == .aberta && nosFiltros($0.referencia, $0.textoParaLigar) }
        abertos += pendencias.map(\.referencia).sorted(by: ReferenciaDeItem.antes)

        let etapas = planosAbertos(retrato).flatMap { plano in
            plano.etapas.filter { !$0.aprovada && nosFiltros(plano.referencia(da: $0), $0.textoParaLigar) }
                .map { plano.referencia(da: $0) }
        }
        abertos += etapas

        let hipoteses = retrato.hipoteses.filter { $0.situacao == .aberta && nosFiltros($0.referencia, $0.textoParaLigar) }
        abertos += hipoteses.map(\.referencia).sorted(by: ReferenciaDeItem.antes)
        return abertos
    }

    /// O próximo evento da Etapa não aprovada mais antiga que tem um ou, sem ela, a Pendência aberta de prazo mais próximo.
    private static func proximoPasso(
        em retrato: RetratoDaMemoria, nosFiltros: (ReferenciaDeItem, String) -> Bool
    ) -> String? {
        for plano in planosAbertos(retrato) {
            for etapa in plano.etapas where !etapa.aprovada && nosFiltros(plano.referencia(da: etapa), etapa.textoParaLigar) {
                if let proximo = etapa.proximoEvento, !proximo.isEmpty { return Corte.emUmaLinha(proximo, ate: maximoDaLinha) }
            }
        }
        let comPrazo = retrato.pendencias.filter {
            $0.situacao == .aberta && $0.prazo != nil && nosFiltros($0.referencia, $0.textoParaLigar)
        }
        let primeira = comPrazo.min {
            $0.prazo != $1.prazo ? $0.prazo! < $1.prazo! : $0.id.uuidString < $1.id.uuidString
        }
        return primeira.map {
            "\(Corte.emUmaLinha($0.titulo, ate: maximoDaLinha)), prazo \(retrato.dia($0.prazo!))"
        }
    }
}
