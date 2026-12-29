import Foundation

extension Comparador {
    static func pr(_ pr: FatosDoPR, conta: String, aguardando: Bool) -> Avaliacao {
        var fatos = Avaliacao(revisao: pr.commit)
        switch pr.situacao {
        case .integrado: fatos.desfecho = .integrado
        case .fechado: fatos.desfecho = .fechado
        case .aberto: break
        }
        guard fatos.desfecho == nil else { return fatos }
        let base = [conta, pr.repo.description, String(pr.numero)]
        if pr.conflito == nil { fatos.pendentes.append("GitHub calcula conflitos") }
        if pr.conflito == true { fatos.incluir(.init(base + ["conflito"]), .bloqueio) }
        if pr.atrasado { fatos.incluir(.init(base + ["branch atrasado"]), .bloqueio) }
        if pr.checks.isEmpty {
            if pr.workflowAtivo && aguardando { fatos.pendentes.append("Aguardando checks") }
            else { fatos.detalhes.append("Sem checks") }
        }
        for check in pr.checks {
            let t = check.trabalho
            switch check.estado {
            case .falha, .cancelado, .tempoEsgotado, .exigeAprovacao:
                fatos.incluir(.init(base + [pr.commit, t.arquivo, t.evento, t.nome]), .bloqueio)
            case .fila, .emAndamento: fatos.pendentes.append(t.nome)
            case .sucesso, .pulado, .neutro: break
            }
        }
        var decisoes = [String: DecisaoDaRevisao]()
        for item in pr.interacoes where !item.robo {
            let autor = item.autor.lowercased()
            if let decisao = item.decisao, decisao != .comentario { decisoes[autor] = decisao }
            if item.possuiTexto && autor != conta.lowercased() && autor != pr.autor.lowercased() {
                let tipo = item.decisao == nil ? "comentário" : "revisão"
                fatos.incluir(.init(base + [tipo, String(item.id)]), .novidade)
            }
        }
        for (autor, decisao) in decisoes where decisao == .mudancas {
            fatos.incluir(.init(base + ["mudanças", autor]), .bloqueio)
        }
        if !fatos.ativas.values.contains(.bloqueio) && fatos.pendentes.isEmpty {
            fatos.desfecho = .prontoParaRevisao(rascunho: pr.rascunho)
        }
        return fatos
    }
}
