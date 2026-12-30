import Foundation

/// Um trabalho parecido que já terminou.
public struct Amostra: Hashable, Sendable {
    public enum Medida: Hashable, Sendable {
        case pendencia(dias: Int)
        case registro(minutos: Int?, tentativas: Int, situacao: Situacao)
        case etapa(tentativas: Int, orcamento: Int, dias: Int?)
    }

    public let referencia: ReferenciaDeItem
    public let medida: Medida
    public let comuns: Int
}

public struct ResumoNumerico: Hashable, Sendable {
    public let n: Int
    public let minimo: Double
    public let maximo: Double
    public let mediana: Double
    /// Só com n ≥ 4.
    public let primeiroQuartil: Double?
    public let terceiroQuartil: Double?
}

/// Quantos de um total deram certo.
public struct Parte: Hashable, Sendable {
    public let deram: Int
    public let de: Int
}

public enum BaseDaEstimativa: String, Hashable, Sendable {
    case fraca, razoavel, boa

    public var legivel: String { self == .razoavel ? "razoável" : rawValue }
}

public struct EstimativaDeEsforco: Hashable, Sendable {
    public let listadas: [Amostra]
    public let total: Int
    public let diasDasPendencias: ResumoNumerico?
    public let minutosDasTarefas: ResumoNumerico?
    public let tentativasDasEtapas: ResumoNumerico?
    public let diasDasEtapas: ResumoNumerico?
    public let publicadas: Parte?
    public let naPrimeiraTentativa: Parte?
    public let base: BaseDaEstimativa
}

public enum Estimativas {
    /// Os números vêm de todas as Amostras; a lista mostra as `limite` mais parecidas.
    public static func estimar(
        _ descricao: String, projeto: Repositorio?, em retrato: RetratoDaMemoria, limite: Int
    ) -> EstimativaDeEsforco {
        let consulta = Ligacao.termos(descricao)
        var amostras: [Amostra] = []

        func guardar(_ referencia: ReferenciaDeItem, ligaPor: String, medida: () -> Amostra.Medida) {
            if let projeto, referencia.projeto != projeto { return }
            let termos = Ligacao.termos(ligaPor)
            guard Ligacao.ligado(termos, a: consulta) else { return }
            amostras.append(Amostra(referencia: referencia, medida: medida(), comuns: Ligacao.comuns(consulta, termos)))
        }

        for pendencia in retrato.pendencias where pendencia.situacao == .feita {
            guard let concluida = pendencia.concluida else { continue }
            guardar(pendencia.referencia, ligaPor: pendencia.textoParaLigar) {
                .pendencia(dias: retrato.dias(de: pendencia.desde, ate: concluida))
            }
        }

        var tentativasPorAssunto: [String: Int] = [:]
        for registro in retrato.registros where registro.situacao != .ignorado && registro.situacao != .avisado {
            tentativasPorAssunto[registro.evento.assunto, default: 0] += 1
        }
        let terminadas: Set<Situacao> = [.publicado, .semMudanca, .falhou, .desfeito]
        for registro in retrato.registros where terminadas.contains(registro.situacao) {
            guardar(registro.referencia, ligaPor: registro.textoParaLigar) {
                let segundos = registro.iniciado.map { registro.quando.timeIntervalSince($0) }
                return .registro(
                    minutos: segundos.flatMap { $0 >= 0 ? Int(($0 / 60).rounded()) : nil },
                    tentativas: tentativasPorAssunto[registro.evento.assunto] ?? 0, situacao: registro.situacao
                )
            }
        }

        for plano in retrato.planos {
            for etapa in plano.etapas where etapa.aprovada {
                guardar(plano.referencia(da: etapa), ligaPor: etapa.textoParaLigar) {
                    let primeira = etapa.evidencias.filter { $0.veredito == .aprovado }.map(\.verificadaEm).min()
                    let dias = plano.criadoEm == .distantPast ? nil : primeira.map { retrato.dias(de: plano.criadoEm, ate: $0) }
                    return .etapa(tentativas: etapa.tentativas, orcamento: etapa.orcamentoDeTentativas, dias: dias)
                }
            }
        }

        var diasDasPendencias: [Double] = [], minutos: [Double] = [], tentativas: [Double] = [], diasDasEtapas: [Double] = []
        var registros = 0, publicados = 0, etapas = 0, deprimeira = 0
        for amostra in amostras {
            switch amostra.medida {
            case .pendencia(let dias):
                diasDasPendencias.append(Double(dias))
            case .registro(let duracao, _, let situacao):
                registros += 1
                if situacao == .publicado { publicados += 1 }
                if let duracao { minutos.append(Double(duracao)) }
            case .etapa(let usadas, _, let dias):
                etapas += 1
                if usadas <= 1 { deprimeira += 1 }
                tentativas.append(Double(usadas))
                if let dias { diasDasEtapas.append(Double(dias)) }
            }
        }

        amostras.sort { um, outro in
            um.comuns != outro.comuns ? um.comuns > outro.comuns : ReferenciaDeItem.antes(um.referencia, outro.referencia)
        }
        return EstimativaDeEsforco(
            listadas: Array(amostras.prefix(max(0, limite))), total: amostras.count,
            diasDasPendencias: resumo(diasDasPendencias), minutosDasTarefas: resumo(minutos),
            tentativasDasEtapas: resumo(tentativas), diasDasEtapas: resumo(diasDasEtapas),
            publicadas: registros > 0 ? Parte(deram: publicados, de: registros) : nil,
            naPrimeiraTentativa: etapas > 0 ? Parte(deram: deprimeira, de: etapas) : nil,
            base: amostras.count < 3 ? .fraca : amostras.count < 10 ? .razoavel : .boa
        )
    }

    /// Mediana e, com 4 ou mais, os quartis como medianas das metades, sem o do meio quando n é ímpar.
    public static func resumo(_ valores: [Double]) -> ResumoNumerico? {
        let ordenados = valores.sorted()
        guard let minimo = ordenados.first, let maximo = ordenados.last else { return nil }
        func mediana(_ parte: ArraySlice<Double>) -> Double {
            let meio = parte.startIndex + parte.count / 2
            return parte.count.isMultiple(of: 2) ? (parte[meio - 1] + parte[meio]) / 2 : parte[meio]
        }
        let n = ordenados.count
        return ResumoNumerico(
            n: n, minimo: minimo, maximo: maximo, mediana: mediana(ordenados[...]),
            primeiroQuartil: n >= 4 ? mediana(ordenados.prefix(n / 2)) : nil,
            terceiroQuartil: n >= 4 ? mediana(ordenados.suffix(n / 2)) : nil
        )
    }
}
