import Foundation

/// Um Item da memória que tem a ver com uma Hipótese. Quem diz se apoia ou contradiz é o Claude.
public struct EvidenciaDaHipotese: Hashable, Sendable {
    public let referencia: ReferenciaDeItem
    public let texto: String
    /// "seção Falhou", "Pendência feita", "Registro falhou", "Veredito reprovado", "Hipótese refutada".
    public let sinal: String?
    public let comuns: Int
    public let mesmoProjeto: Bool
}

public enum Evidencias {
    /// Os Itens Ligados à consulta, do mesmo projeto primeiro, até `limite`, e quantos eram ao todo.
    /// `fora` é a própria Hipótese validada.
    public static func procurar(
        _ consulta: String, projeto: Repositorio?, fora: UUID?, em retrato: RetratoDaMemoria, limite: Int
    ) -> (evidencias: [EvidenciaDaHipotese], total: Int) {
        let termosDaConsulta = Ligacao.termos(consulta)
        var achadas: [EvidenciaDaHipotese] = []

        func guardar(_ referencia: ReferenciaDeItem, texto: String, sinal: String?, ligaPor: String) {
            let termos = Ligacao.termos(ligaPor)
            guard Ligacao.ligado(termos, a: termosDaConsulta) else { return }
            achadas.append(EvidenciaDaHipotese(
                referencia: referencia, texto: texto, sinal: sinal, comuns: Ligacao.comuns(termosDaConsulta, termos),
                mesmoProjeto: projeto != nil && referencia.projeto == projeto
            ))
        }
        func juntar(_ partes: [String]) -> String { partes.filter { !$0.isEmpty }.joined(separator: " · ") }

        for episodio in retrato.episodios {
            guardar(
                episodio.referencia, texto: juntar([episodio.titulo, episodio.resumo] + episodio.decisoes), sinal: nil,
                ligaPor: episodio.textoParaLigar
            )
        }
        for topico in retrato.topicos {
            guardar(topico.referencia, texto: topico.texto, sinal: "seção \(topico.secao)", ligaPor: topico.texto)
        }
        for pendencia in retrato.pendencias {
            guardar(
                pendencia.referencia, texto: juntar([pendencia.titulo, pendencia.detalhe]),
                sinal: "Pendência \(pendencia.situacao.rawValue)", ligaPor: pendencia.textoParaLigar
            )
        }
        for registro in retrato.registros where registro.evento.autorConfiavel {
            guardar(
                registro.referencia, texto: juntar([registro.evento.titulo, String(registro.detalhe.prefix(400))]),
                sinal: "Registro \(registro.situacao.legivel)", ligaPor: registro.textoParaLigar
            )
        }
        for plano in retrato.planos {
            for etapa in plano.etapas {
                guardar(
                    plano.referencia(da: etapa), texto: juntar([etapa.resultadoEsperado, etapa.motivo ?? ""]),
                    sinal: etapa.veredito.map { "Veredito \($0.legivel)" }, ligaPor: etapa.textoParaLigar
                )
            }
        }
        for hipotese in retrato.hipoteses where hipotese.id != fora {
            guardar(
                hipotese.referencia, texto: juntar([hipotese.texto, hipotese.comoConfirmar]),
                sinal: "Hipótese \(hipotese.situacao.rawValue)", ligaPor: hipotese.textoParaLigar
            )
        }

        achadas.sort { um, outro in
            if um.mesmoProjeto != outro.mesmoProjeto { return um.mesmoProjeto }
            if um.comuns != outro.comuns { return um.comuns > outro.comuns }
            return ReferenciaDeItem.antes(um.referencia, outro.referencia)
        }
        return (Array(achadas.prefix(max(0, limite))), achadas.count)
    }
}
