import Foundation

/// De quem ou de que um Objetivo depende. A ordem dos casos é a ordem da resposta.
public enum CategoriaDoBloqueio: String, Hashable, Sendable, CaseIterable {
    case voce, outraPessoa, agente, fonteExterna, cota, duvida, semAtividade

    public var rotulo: String {
        switch self {
        case .voce: "depende de você"
        case .outraPessoa: "depende de outra pessoa"
        case .agente: "depende do Agente"
        case .fonteExterna: "depende de uma fonte externa"
        case .cota: "cota do plano"
        case .duvida: "dúvida em aberto"
        case .semAtividade: "sem atividade"
        }
    }
}

public struct Bloqueio: Hashable, Sendable {
    public let categoria: CategoriaDoBloqueio
    public let oQue: String
    /// O Item de onde veio. Nulo quando é o estado do Agente.
    public let origem: ReferenciaDeItem?
    public let desde: Date?
    public let proximoPasso: String?
}

public struct ExameDoObjetivo: Hashable, Sendable {
    public enum DeOnde: Hashable, Sendable {
        case memoria
        case projeto(Repositorio)
        case plano(UUID)
    }

    public let texto: String
    public let deOnde: DeOnde
    public let parado: Bool
    public let ultimaAtividade: Date?
    public let bloqueios: [Bloqueio]
}

public enum Bloqueios {
    public static let maximoDeObjetivos = 10
    public static let diasDoPrecisouDeVoce = 30
    public static let diasDoPRAberto = 3
    public static let diasDoRegistroQueFalhou = 14

    private struct Candidato {
        let texto: String
        let deOnde: ExameDoObjetivo.DeOnde
        /// Os repositórios cujos Itens também são do Objetivo. Vazio no MEMORIA.md.
        let repositorios: Set<Repositorio>
        let objetivo: Objetivo
    }

    /// Até 10 Objetivos, os parados primeiro e, entre eles, o de atividade mais antiga.
    public static func examinar(objetivo: String?, projeto: Repositorio?, em retrato: RetratoDaMemoria) -> [ExameDoObjetivo] {
        let consulta = objetivo.map(Ligacao.termos)
        let planos = retrato.planos.filter { $0.situacao == .ativo || $0.situacao == .pausado }
        var candidatos: [Candidato] = []
        for topico in retrato.topicos where DocumentoMarkdown.iguais(topico.secao, ModeloInicial.secoesDoProjeto[0]) {
            if let projeto, topico.projeto != projeto { continue }
            candidatos.append(Candidato(
                texto: topico.texto, deOnde: topico.projeto.map(ExameDoObjetivo.DeOnde.projeto) ?? .memoria,
                repositorios: Set(topico.projeto.map { [$0] } ?? []),
                objetivo: Objetivo(texto: topico.texto, projeto: topico.projeto?.description, procedencia: topico.procedencia)
            ))
        }
        for plano in planos {
            let repositorios = Set(plano.etapas.map(\.repositorio))
            if let projeto, !repositorios.contains(projeto) { continue }
            candidatos.append(Candidato(
                texto: plano.objetivo, deOnde: .plano(plano.id), repositorios: repositorios,
                objetivo: Objetivo(texto: plano.objetivo, projeto: plano.referencia.projeto?.description)
            ))
        }
        if let consulta { candidatos = candidatos.filter { Ligacao.ligado(Ligacao.termos($0.texto), a: consulta) } }

        let acompanhados = Acompanhamento.acompanhar(
            candidatos.map(\.objetivo), pendencias: retrato.pendencias, episodios: retrato.episodios,
            registros: retrato.registros, agora: retrato.agora
        )
        let pendencias = Dictionary(retrato.pendencias.map { ($0.id, $0) }, uniquingKeysWith: { um, _ in um })
        let episodios = Dictionary(retrato.episodios.map { ($0.id, $0) }, uniquingKeysWith: { um, _ in um })
        let limite = retrato.agora.addingTimeInterval(-Double(Acompanhamento.diasParaParado) * 86_400)

        var exames = zip(candidatos, acompanhados).map { candidato, acompanhado in
            var atividades = acompanhado.pendencias.compactMap { id in
                pendencias[id].flatMap { $0.situacao == .feita ? $0.concluida : nil }
            }
            atividades += acompanhado.episodios.compactMap { episodios[$0]?.quando }
            atividades += Acompanhamento.tarefas(ligadasA: candidato.objetivo, em: retrato.registros).map(\.quando)
            var parado = acompanhado.parado
            // Num Plano, uma Etapa aprovada também é movimento.
            if case .plano(let id) = candidato.deOnde, let plano = planos.first(where: { $0.id == id }) {
                let aprovadas = plano.etapas.filter(\.aprovada).compactMap { $0.evidencias.map(\.verificadaEm).max() }
                atividades += aprovadas
                if aprovadas.contains(where: { $0 >= limite && $0 <= retrato.agora }) { parado = false }
            }
            return (candidato: candidato, parado: parado, ultima: atividades.filter { $0 <= retrato.agora }.max())
        }
        exames.sort { um, outro in
            if um.parado != outro.parado { return um.parado }
            let (dataDeUm, dataDoOutro) = (um.ultima ?? .distantPast, outro.ultima ?? .distantPast)
            if dataDeUm != dataDoOutro { return dataDeUm < dataDoOutro }
            if um.candidato.texto != outro.candidato.texto { return um.candidato.texto < outro.candidato.texto }
            return "\(um.candidato.deOnde)" < "\(outro.candidato.deOnde)"
        }

        return exames.prefix(maximoDeObjetivos).map { exame in
            var achados = bloqueios(de: exame.candidato, planos: planos, em: retrato)
            if exame.parado, achados.isEmpty {
                achados = [Bloqueio(
                    categoria: .semAtividade, oQue: "nada andou nos últimos \(Acompanhamento.diasParaParado) dias", origem: nil,
                    desde: exame.ultima, proximoPasso: nil
                )]
            }
            return ExameDoObjetivo(
                texto: exame.candidato.texto, deOnde: exame.candidato.deOnde, parado: exame.parado,
                ultimaAtividade: exame.ultima, bloqueios: achados
            )
        }
    }

    private static func bloqueios(de candidato: Candidato, planos: [Plano], em retrato: RetratoDaMemoria) -> [Bloqueio] {
        let termos = Ligacao.termos(candidato.texto)
        func ligado(_ texto: String, _ repositorio: Repositorio?) -> Bool {
            if let repositorio, candidato.repositorios.contains(repositorio) { return true }
            return Ligacao.ligados(termos, Ligacao.termos(texto))
        }
        var achados: [Bloqueio] = []
        func registrar(
            _ categoria: CategoriaDoBloqueio, _ oQue: String, _ origem: ReferenciaDeItem?, desde: Date? = nil,
            proximo: String? = nil
        ) {
            achados.append(Bloqueio(
                categoria: categoria, oQue: Corte.emUmaLinha(oQue, ate: 300), origem: origem, desde: desde,
                proximoPasso: proximo.flatMap { $0.isEmpty ? nil : Corte.emUmaLinha($0, ate: 300) }
            ))
        }
        let agora = retrato.agora
        func antesDe(dias: Int) -> Date { agora.addingTimeInterval(-Double(dias) * 86_400) }

        for plano in planos {
            let doObjetivo = candidato.deOnde == .plano(plano.id)
            if plano.situacao == .pausado, doObjetivo || ligado(plano.objetivo, plano.referencia.projeto) {
                registrar(.voce, "o Plano está pausado: \(plano.objetivo)", plano.referencia)
            }
            for etapa in plano.etapas where !etapa.aprovada {
                guard doObjetivo || ligado(etapa.textoParaLigar, etapa.repositorio) else { continue }
                let origem = plano.referencia(da: etapa)
                let ultima = etapa.evidencias.map(\.verificadaEm).max()
                let proximo = etapa.proximoEvento
                let aprovada = plano.aprovacoes.contains { $0.etapaId == etapa.id && $0.versaoDoPlano == plano.versao }
                if etapa.criterios.contains(.decisaoHumana), !aprovada {
                    registrar(.voce, "a Etapa espera a sua decisão: \(etapa.resultadoEsperado)", origem, desde: ultima, proximo: proximo)
                }
                if etapa.tentativas >= etapa.orcamentoDeTentativas {
                    registrar(
                        .voce, "a Etapa gastou as \(etapa.orcamentoDeTentativas) tentativas: \(etapa.resultadoEsperado)", origem,
                        desde: ultima, proximo: proximo
                    )
                }
                if etapa.estado == .bloqueada {
                    let motivo = etapa.motivo.map { " (\($0))" } ?? ""
                    registrar(.agente, "a Etapa está bloqueada: \(etapa.resultadoEsperado)\(motivo)", origem, desde: ultima, proximo: proximo)
                }
                if etapa.estado == .aguardandoVerificacao, etapa.veredito == .pendente {
                    registrar(.fonteExterna, "a Etapa aguarda verificação: \(etapa.resultadoEsperado)", origem, desde: ultima, proximo: proximo)
                }
            }
        }

        let hoje = retrato.calendario.startOfDay(for: agora)
        for pendencia in retrato.pendencias where pendencia.situacao == .aberta {
            guard ligado(pendencia.textoParaLigar, pendencia.referencia.projeto) else { continue }
            switch pendencia.tipo {
            case .euDevo, .prazo:
                if let prazo = pendencia.prazo, prazo < hoje {
                    registrar(.voce, "venceu: \(pendencia.titulo)", pendencia.referencia, desde: prazo)
                }
            case .revisao:
                registrar(.voce, "uma revisão espera por você: \(pendencia.titulo)", pendencia.referencia, desde: pendencia.desde)
            case .meDevem:
                let pessoas = pendencia.pessoas.isEmpty ? "" : " de \(pendencia.pessoas.joined(separator: ", "))"
                let dias = retrato.dias(de: pendencia.desde, ate: agora)
                registrar(
                    .outraPessoa, "esperando\(pessoas) há \(dias) dias: \(pendencia.titulo)", pendencia.referencia,
                    desde: pendencia.desde
                )
            }
        }

        for pr in retrato.prsDoAgente where pr.situacao == .aberto {
            let daCriacao = retrato.registros.filter {
                $0.evento.repositorio == pr.repositorio && $0.pullRequest?.numero == pr.numero
            }
            guard ligado(daCriacao.map(\.textoParaLigar).joined(separator: " "), pr.repositorio) else { continue }
            // Sem o Registro que o abriu, só se sabe que já existia na última leitura do Vigia.
            let desde = daCriacao.map(\.quando).min() ?? pr.atualizadoEm
            if desde < antesDe(dias: diasDoPRAberto) {
                registrar(.voce, "o PR do Agente está aberto: \(pr.url)", pr.referencia, desde: desde)
            }
        }

        let doProjeto = candidato.deOnde != .memoria
        if let agente = retrato.agente {
            for evento in agente.fila
            where ligado(evento.autorConfiavel ? "\(evento.titulo) \(evento.detalhe.prefix(400))" : "", evento.repositorio) {
                let origem = ReferenciaDeItem(tipo: .registro, id: evento.id, titulo: evento.tituloSeguro, projeto: evento.repositorio)
                registrar(.agente, "a tarefa está na fila do Agente: \(evento.tituloSeguro)", origem)
            }
            if doProjeto, let pausa = agente.pausa {
                registrar(.voce, "o Agente está pausado: \(pausa)", nil)
            }
            if doProjeto, let adiado = agente.adiadoAte, adiado > agora {
                registrar(.cota, "o Agente espera o plano renovar", nil, proximo: "o plano renova em \(retrato.dia(adiado))")
            }
        }
        for registro in retrato.registros
        where registro.situacao == .falhou && registro.quando >= antesDe(dias: diasDoRegistroQueFalhou)
            && ligado(registro.textoParaLigar, registro.evento.repositorio) {
            registrar(.agente, "a tarefa do Agente falhou: \(registro.evento.tituloSeguro)", registro.referencia, desde: registro.quando)
        }

        for acompanhamento in retrato.acompanhamentos where ligado(acompanhamento.titulo, acompanhamento.projeto) {
            let titulo = acompanhamento.titulo
            switch acompanhamento.estado {
            case .esperaDaFonte(let ate, let motivo):
                registrar(
                    .fonteExterna, "o Acompanhamento espera a fonte (\(motivo)): \(titulo)", acompanhamento.referencia,
                    proximo: "tenta de novo em \(retrato.dia(ate))"
                )
            case .erroPassageiro(let motivo, let proxima):
                registrar(
                    .fonteExterna, "o Acompanhamento deu erro (\(motivo)): \(titulo)", acompanhamento.referencia,
                    proximo: "tenta de novo em \(retrato.dia(proxima))"
                )
            case .parado(let motivo):
                registrar(.fonteExterna, "o Acompanhamento parou (\(descricao(motivo))): \(titulo)", acompanhamento.referencia)
            case .ativo, .pausado, .expirado, .concluido:
                break
            }
        }

        let precisou = ModeloInicial.secoesOperacionais[2]
        for topico in retrato.topicos where DocumentoMarkdown.iguais(topico.secao, precisou) {
            guard let registrado = topico.procedencia?.registrado, registrado >= antesDe(dias: diasDoPrecisouDeVoce),
                  ligado(topico.texto, topico.projeto)
            else { continue }
            registrar(.voce, "\(precisou): \(topico.texto)", topico.referencia, desde: registrado)
        }

        for hipotese in retrato.hipoteses
        where hipotese.situacao == .aberta && ligado(hipotese.textoParaLigar, hipotese.referencia.projeto) {
            registrar(
                .duvida, "\(hipotese.codigo): \(hipotese.texto)", hipotese.referencia, desde: hipotese.criada,
                proximo: hipotese.comoConfirmar
            )
        }

        let ordem = Dictionary(uniqueKeysWithValues: CategoriaDoBloqueio.allCases.enumerated().map { ($1, $0) })
        return achados.sorted { um, outro in
            if um.categoria != outro.categoria { return ordem[um.categoria, default: 0] < ordem[outro.categoria, default: 0] }
            let (dataDeUm, dataDoOutro) = (um.desde ?? .distantFuture, outro.desde ?? .distantFuture)
            if dataDeUm != dataDoOutro { return dataDeUm < dataDoOutro }
            return um.oQue != outro.oQue ? um.oQue < outro.oQue : (um.origem?.id ?? "") < (outro.origem?.id ?? "")
        }
    }

    private static func descricao(_ motivo: MotivoDeParada) -> String {
        switch motivo {
        case .contaMudou: "a conta mudou"
        case .semAcesso(let detalhe): "sem acesso: \(detalhe)"
        case .errosNoMaximo(let detalhe): "erros demais: \(detalhe)"
        case .limiteDeChaves: "limite de chaves"
        case .arquivoIlegivel(let arquivo, let motivo): "arquivo ilegível \(arquivo): \(motivo)"
        }
    }
}
