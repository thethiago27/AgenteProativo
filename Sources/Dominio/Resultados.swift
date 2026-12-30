import Foundation

public enum VereditoDoResultado: String, Hashable, Sendable {
    case resolvido, naoResolvido, pendente, semEvidencia

    public var legivel: String {
        switch self {
        case .resolvido: "resolvido"
        case .naoResolvido: "não resolvido"
        case .pendente: "pendente"
        case .semEvidencia: "sem evidência"
        }
    }
}

/// Uma Ação avaliada: o que o Agente fez e se isso resolveu o problema.
public struct AvaliacaoDoResultado: Hashable, Sendable {
    public enum Acao: Hashable, Sendable {
        case registro(Registro)
        case etapa(plano: UUID, Etapa)
    }

    public let acao: Acao
    public let estadoDoPR: EstadoDePRDoAgente?
    /// Os Registros do mesmo Assunto do evento que vieram depois, do mais novo para o mais antigo.
    public let posteriores: [Registro]
    public let veredito: VereditoDoResultado
    public let regra: String
    /// Publicado há mais de 30 dias e sem Estado do PR do agente.
    public let foraDoVigia: Bool
}

public enum BuscaDoResultado: Hashable, Sendable {
    case avaliacoes([AvaliacaoDoResultado])
    case prNaoEncontrado
}

public enum Resultados {
    public static let maximoDeAcoes = 3
    /// O Vigia só acompanha os PRs deste período.
    public static let diasDoVigia = 30

    public static func veredito(
        _ registro: Registro, estado: EstadoDePRDoAgente?, posteriores: [Registro]
    ) -> (VereditoDoResultado, String) {
        switch registro.situacao {
        case .falhou, .semMudanca, .desfeito:
            return (.naoResolvido, "o Registro está como \(registro.situacao.legivel)")
        case .ignorado, .avisado:
            return (.semEvidencia, "o Agente não fez nada neste Registro")
        case .publicado:
            guard posteriores.isEmpty else { return (.naoResolvido, "veio outro Registro do mesmo Assunto do evento depois") }
            switch estado?.situacao {
            case .integrado: return (.resolvido, "o PR está integrado e nenhum Registro do mesmo Assunto do evento veio depois")
            case .fechado: return (.naoResolvido, "o PR foi fechado sem integrar")
            case .aberto: return (.pendente, "o PR está aberto e nenhum Registro do mesmo Assunto do evento veio depois")
            case nil: return (.semEvidencia, "publicado, sem Estado do PR do agente e sem Registro do mesmo Assunto do evento depois")
            }
        }
    }

    public static func veredito(_ etapa: Etapa) -> (VereditoDoResultado, String) {
        switch etapa.veredito {
        case .aprovado: (.resolvido, "o Veredito da etapa é aprovado")
        case .reprovado: (.naoResolvido, "o Veredito da etapa é reprovado")
        case .pendente: (.pendente, "o Veredito da etapa é pendente")
        case .semEvidencia: (.semEvidencia, "o Veredito da etapa é sem evidência")
        case nil: (.pendente, "a Etapa ainda não tem Veredito")
        }
    }

    /// Com `pr`, o Registro mais novo e as Etapas daquele PR. Sem ele, as até 3 Ações do repositório Ligadas à pergunta.
    public static func avaliar(
        pr: (Repositorio, Int)?, repositorio: Repositorio?, pergunta: String?, em retrato: RetratoDaMemoria
    ) -> BuscaDoResultado {
        let consulta = pergunta.map(Ligacao.termos)
        var acoes: [(acao: AvaliacaoDoResultado.Acao, referencia: ReferenciaDeItem)] = []

        let registros = retrato.registros.filter { $0.situacao != .ignorado && $0.situacao != .avisado }
        if let (repositorio, numero) = pr {
            let doPR = registros.filter { $0.evento.repositorio == repositorio && $0.pullRequest?.numero == numero }
            if let novo = doPR.min(by: { ReferenciaDeItem.antes($0.referencia, $1.referencia) }) {
                acoes.append((.registro(novo), novo.referencia))
            }
            for plano in retrato.planos {
                for etapa in plano.etapas where etapa.repositorio == repositorio && etapa.pr?.numero == numero {
                    acoes.append((.etapa(plano: plano.id, etapa), plano.referencia(da: etapa)))
                }
            }
            if acoes.isEmpty { return .prNaoEncontrado }
        } else {
            func serve(_ referencia: ReferenciaDeItem, _ texto: String) -> Bool {
                if let repositorio, referencia.projeto != repositorio { return false }
                guard let consulta else { return true }
                return Ligacao.ligado(Ligacao.termos(texto), a: consulta)
            }
            for registro in registros where serve(registro.referencia, registro.textoParaLigar) {
                acoes.append((.registro(registro), registro.referencia))
            }
            for plano in retrato.planos {
                // Uma Etapa em que nada foi feito ainda não é uma Ação.
                for etapa in plano.etapas
                where etapa.tentativas > 0 || etapa.pr != nil || etapa.veredito != nil || !etapa.evidencias.isEmpty {
                    let referencia = plano.referencia(da: etapa)
                    if serve(referencia, etapa.textoParaLigar) { acoes.append((.etapa(plano: plano.id, etapa), referencia)) }
                }
            }
        }
        acoes.sort { ReferenciaDeItem.antes($0.referencia, $1.referencia) }
        return .avaliacoes(acoes.prefix(maximoDeAcoes).map { avaliacao($0.acao, em: retrato) })
    }

    private static func avaliacao(_ acao: AvaliacaoDoResultado.Acao, em retrato: RetratoDaMemoria) -> AvaliacaoDoResultado {
        func estado(_ repositorio: Repositorio, _ numero: Int?) -> EstadoDePRDoAgente? {
            retrato.prsDoAgente.filter { $0.repositorio == repositorio && $0.numero == numero }
                .max { $0.atualizadoEm < $1.atualizadoEm }
        }
        switch acao {
        case .registro(let registro):
            let lido = estado(registro.evento.repositorio, registro.pullRequest?.numero)
            let posteriores = retrato.registros
                .filter { $0.evento.assunto == registro.evento.assunto && $0.id != registro.id && $0.quando > registro.quando }
                .sorted { ReferenciaDeItem.antes($0.referencia, $1.referencia) }
            let (veredito, regra) = veredito(registro, estado: lido, posteriores: posteriores)
            let limite = retrato.agora.addingTimeInterval(-Double(diasDoVigia) * 86_400)
            return AvaliacaoDoResultado(
                acao: acao, estadoDoPR: lido, posteriores: posteriores, veredito: veredito, regra: regra,
                foraDoVigia: registro.situacao == .publicado && lido == nil && registro.quando < limite
            )
        case .etapa(_, let etapa):
            let (veredito, regra) = veredito(etapa)
            return AvaliacaoDoResultado(
                acao: acao, estadoDoPR: estado(etapa.repositorio, etapa.pr?.numero), posteriores: [], veredito: veredito,
                regra: regra, foraDoVigia: false
            )
        }
    }
}
