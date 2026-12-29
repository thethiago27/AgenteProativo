import Foundation

extension Comparador {
    public static func comparar(
        criterio: Criterio, referencia: Referencia?, anteriores: [Condicao], leitura: Acompanhamento.Leitura,
        geracaoNova: Bool, inicioDaEspera: Date?, esperaPelosChecks: TimeInterval, agora: Date
    ) -> ResultadoDaComparacao {
        guard leitura.completa else { return .init(condicoes: anteriores, pendentes: ["Leitura incompleta"]) }
        var fatos = Avaliacao()
        let anterior = geracaoNova ? nil : referencia?.campos
        switch (criterio, leitura.campos) {
        case let (.prontoParaRevisao, .pr(p)):
            let aguardando = agora.timeIntervalSince(inicioDaEspera ?? agora) < esperaPelosChecks
            fatos = pr(p, conta: leitura.conta, aguardando: aguardando)
        case let (.release, .release(r)):
            fatos.incluir(.init([r.repo.description, r.tag]), .novidade)
        case let (.rss, .rss(feed)):
            for id in feed.itens { fatos.incluir(.init([id]), .novidade) }
        case let (.pagina(titulo), .pagina(p)) where p.titulo == titulo:
            if case let .pagina(antes) = anterior, antes.hashesDasLinhas != p.hashesDasLinhas {
                let (entraram, sairam) = diferenca(antes.hashesDasLinhas, p.hashesDasLinhas)
                fatos.detalhes.append("Linhas incluídas: \(entraram). Removidas: \(sairam).")
                fatos.incluir(.init([p.url, titulo]), .bloqueio, pontual: true)
            }
        case let (.preco(limite), .preco(p)):
            if p.centavos < limite {
                fatos.incluir(.init([p.produto, p.variante ?? "", p.moeda]), .bloqueio)
            }
        case let (.email(participante, desde), .email(e)):
            if participante.lowercased() != leitura.conta.lowercased(),
               e.mensagens.contains(where: { $0.data > desde && $0.veio(de: participante) }) {
                fatos.desfecho = .respondido
            }
        case let (.reuniao, .reuniao(r)):
            if r.cancelada { fatos.desfecho = .cancelado }
            else if r.inicio <= agora { fatos.desfecho = .iniciada }
            else if case let .reuniao(antes) = anterior, antes.inicio != r.inicio {
                fatos.incluir(.init([r.calendario, r.evento, String(r.ocorrencia.timeIntervalSince1970)]),
                              .bloqueio, pontual: true)
            }
        default: return .init(condicoes: anteriores, pendentes: ["Fonte incompatível"])
        }
        return reconciliar(fatos, anteriores: geracaoNova ? [] : anteriores, inicial: geracaoNova)
    }

    /// Comprimento da subsequência comum mais longa, guardando uma única linha.
    static func diferenca(_ antes: [String], _ depois: [String]) -> (Int, Int) {
        var linha = Array(repeating: 0, count: depois.count + 1)
        for a in antes {
            var diagonal = 0
            for (j, b) in depois.enumerated() {
                let acima = linha[j + 1]
                linha[j + 1] = a == b ? diagonal + 1 : max(acima, linha[j])
                diagonal = acima
            }
        }
        let comuns = linha[depois.count]
        return (depois.count - comuns, antes.count - comuns)
    }
}
