import Foundation

public struct ColetorDoTurno: Sendable {
    public enum Situacao: String, Codable, Sendable {
        case pendente, emAndamento, concluida, falhou, recusada
    }

    public enum Novidade: Hashable, Sendable {
        case texto(String)
        case pensamento(String)
        case ferramentaComecou(id: String, nome: String, nativa: Bool, tipo: String?, titulo: String?, entrada: String?)
        case ferramentaMudou(id: String, titulo: String?, entrada: String?, saida: String?, situacao: Situacao?, codigoDeSaida: Int?)
        case plano([String])
        case uso(usados: Int, tamanho: Int?)
        case aviso(String)
    }

    private struct FerramentaAtiva: Sendable {
        let id: String
        var nome: String
        let nativa: Bool
        var tipo: String?
        var titulo: String?
        var entrada: String?
        var saida: String?
        let inicio: Date
    }

    private let rastro: Rastro
    private let comeco: Date
    private let comConteudo: Bool

    private var bufferTexto = ""
    private var caracteresTextoPendente = 0
    private var totalCaracteresTexto = 0

    private var bufferPensamento = ""
    private var caracteresPensamentoPendente = 0
    private var totalCaracteresPensamento = 0

    private var ativas: [FerramentaAtiva] = []
    private var encerradas: Set<String> = []
    private var ferramentasVistas: Set<String> = []

    private var ultimoUso: (usados: Int, tamanho: Int?)?
    private var avisos: [String: Int] = [:]
    private var ordemDosAvisos: [String] = []

    public init(rastro: Rastro, comeco: Date, comConteudo: Bool) {
        self.rastro = rastro
        self.comeco = comeco
        self.comConteudo = comConteudo
    }

    /// A chamada mais antiga de ferramenta do App em andamento com o mesmo nome, quando há.
    public func chamadaAtivaDoApp(nome: String) -> String? {
        ativas.first { !$0.nativa && $0.nome == nome }?.id
    }

    /// Os Passos que esta novidade fecha, na ordem.
    public mutating func receber(_ novidade: Novidade, em: Date) -> [PassoDaTrilha] {
        switch novidade {
        case .texto(let pedaco):
            if comConteudo { bufferTexto += pedaco }
            caracteresTextoPendente += pedaco.count
            totalCaracteresTexto += pedaco.count
            return []

        case .pensamento(let pedaco):
            if comConteudo { bufferPensamento += pedaco }
            caracteresPensamentoPendente += pedaco.count
            totalCaracteresPensamento += pedaco.count
            return []

        case .ferramentaComecou(let id, let nome, let nativa, let tipo, let titulo, let entrada):
            guard !encerradas.contains(id) else { return [] }
            if let indice = ativas.firstIndex(where: { $0.id == id }) {
                if let tipo { ativas[indice].tipo = tipo }
                if let titulo { ativas[indice].titulo = titulo }
                if comConteudo, let entrada { ativas[indice].entrada = entrada }
                return []
            }
            var passos = descarregarTextos(em: em)
            let ativa = FerramentaAtiva(
                id: id, nome: nome, nativa: nativa, tipo: tipo, titulo: titulo,
                entrada: comConteudo ? entrada : nil, saida: nil, inicio: em
            )
            ativas.append(ativa)
            ferramentasVistas.insert(id)
            passos.append(passoInicioDeFerramenta(ativa, em: em))
            return passos

        case .ferramentaMudou(let id, let titulo, let entrada, let saida, let situacao, let codigoDeSaida):
            guard !encerradas.contains(id) else { return [] }
            var passos: [PassoDaTrilha] = []
            let indice: Int
            if let existente = ativas.firstIndex(where: { $0.id == id }) {
                indice = existente
            } else {
                passos.append(contentsOf: descarregarTextos(em: em))
                let ativa = FerramentaAtiva(
                    id: id, nome: titulo ?? id, nativa: true, tipo: nil, titulo: titulo,
                    entrada: comConteudo ? entrada : nil, saida: comConteudo ? saida : nil, inicio: em
                )
                ativas.append(ativa)
                ferramentasVistas.insert(id)
                passos.append(passoInicioDeFerramenta(ativa, em: em))
                indice = ativas.count - 1
            }

            if let titulo { ativas[indice].titulo = titulo }
            if comConteudo {
                if let entrada { ativas[indice].entrada = entrada }
                if let saida { ativas[indice].saida = saida }
            }

            if let situacao, situacao == .concluida || situacao == .falhou || situacao == .recusada {
                let ativa = ativas.remove(at: indice)
                encerradas.insert(id)
                passos.append(passoFimDeFerramenta(ativa, situacao: situacao.rawValue, falhou: situacao != .concluida, codigoDeSaida: codigoDeSaida, em: em))
            }
            return passos

        case .plano(let entradas):
            let resumo = entradas.joined(separator: " | ")
            return [PassoDaTrilha(
                quando: em,
                tipo: .plano,
                rastro: rastro,
                descricao: "Plano (\(entradas.count))",
                campos: ["entradas": "\(entradas.count)", "plano": resumo]
            )]

        case .uso(let usados, let tamanho):
            ultimoUso = (usados, tamanho)
            return []

        case .aviso(let tipo):
            if avisos[tipo] == nil { ordemDosAvisos.append(tipo) }
            avisos[tipo, default: 0] += 1
            return []
        }
    }

    /// O texto e o pensamento que sobraram, as ferramentas sem fim (interrompida), um `adaptador.aviso` por tipo e o `modelo.fim`.
    public mutating func terminar(motivo: String?, falhou: Bool, em: Date) -> [PassoDaTrilha] {
        var passos = descarregarTextos(em: em)

        let pendentes = ativas
        ativas.removeAll()
        for ativa in pendentes {
            encerradas.insert(ativa.id)
            passos.append(passoFimDeFerramenta(ativa, situacao: "interrompida", falhou: true, codigoDeSaida: nil, em: em))
        }

        for tipo in ordemDosAvisos {
            let vezes = avisos[tipo] ?? 1
            passos.append(PassoDaTrilha(
                quando: em,
                tipo: .avisoDoAdaptador,
                rastro: rastro,
                descricao: "Aviso do adaptador: \(tipo) (\(vezes)×)",
                campos: ["tipo": tipo, "vezes": "\(vezes)"]
            ))
        }

        var campos: [String: String] = [
            "caracteresDeTexto": "\(totalCaracteresTexto)",
            "caracteresDePensamento": "\(totalCaracteresPensamento)",
            "ferramentas": "\(ferramentasVistas.count)",
        ]
        if let motivo { campos["motivo"] = motivo }
        if let ultimoUso {
            campos["contexto"] = "\(ultimoUso.usados)"
            if let tamanho = ultimoUso.tamanho { campos["tamanhoDoContexto"] = "\(tamanho)" }
        }
        let descricaoFim = motivo.map { "Fim do turno: \($0)" } ?? "Fim do turno"
        passos.append(PassoDaTrilha(
            quando: em,
            tipo: .fimDoTurno,
            rastro: rastro,
            descricao: descricaoFim,
            campos: campos,
            duracao: max(0, em.timeIntervalSince(comeco)),
            falhou: falhou
        ))

        return passos
    }

    private mutating func descarregarTextos(em: Date) -> [PassoDaTrilha] {
        var passos: [PassoDaTrilha] = []
        if caracteresPensamentoPendente > 0 {
            let conteudo = comConteudo ? ["pensamento": bufferPensamento] : [:]
            passos.append(PassoDaTrilha(
                quando: em,
                tipo: .pensamento,
                rastro: rastro,
                descricao: "Pensamento (\(caracteresPensamentoPendente) caracteres)",
                campos: ["caracteres": "\(caracteresPensamentoPendente)"],
                conteudo: conteudo
            ))
            bufferPensamento = ""
            caracteresPensamentoPendente = 0
        }
        if caracteresTextoPendente > 0 {
            let conteudo = comConteudo ? ["texto": bufferTexto] : [:]
            passos.append(PassoDaTrilha(
                quando: em,
                tipo: .texto,
                rastro: rastro,
                descricao: "Texto (\(caracteresTextoPendente) caracteres)",
                campos: ["caracteres": "\(caracteresTextoPendente)"],
                conteudo: conteudo
            ))
            bufferTexto = ""
            caracteresTextoPendente = 0
        }
        return passos
    }

    private func rastroDeFerramenta(_ id: String) -> Rastro {
        var r = rastro
        r.chamada = id
        return r
    }

    private func passoInicioDeFerramenta(_ ativa: FerramentaAtiva, em: Date) -> PassoDaTrilha {
        var campos: [String: String] = [
            "nome": ativa.nome,
            "nativa": ativa.nativa ? "sim" : "nao",
        ]
        if let tipo = ativa.tipo { campos["tipo"] = tipo }
        if let titulo = ativa.titulo { campos["titulo"] = titulo }
        let descricao = ativa.titulo.map { "\($0)" } ?? ativa.nome
        return PassoDaTrilha(
            quando: em,
            tipo: .ferramentaInicio,
            rastro: rastroDeFerramenta(ativa.id),
            descricao: descricao,
            campos: campos
        )
    }

    private func passoFimDeFerramenta(
        _ ativa: FerramentaAtiva, situacao: String, falhou: Bool, codigoDeSaida: Int?, em: Date
    ) -> PassoDaTrilha {
        var campos: [String: String] = [
            "nome": ativa.nome,
            "nativa": ativa.nativa ? "sim" : "nao",
            "situacao": situacao,
        ]
        if let tipo = ativa.tipo { campos["tipo"] = tipo }
        if let titulo = ativa.titulo { campos["titulo"] = titulo }
        if let codigoDeSaida { campos["codigoDeSaida"] = "\(codigoDeSaida)" }

        var conteudo: [String: String] = [:]
        if comConteudo {
            if let entrada = ativa.entrada { conteudo["entrada"] = entrada }
            if let saida = ativa.saida { conteudo["saida"] = saida }
        }
        let rotulo = ativa.titulo ?? ativa.nome
        return PassoDaTrilha(
            quando: em,
            tipo: .ferramentaFim,
            rastro: rastroDeFerramenta(ativa.id),
            descricao: "\(rotulo), \(situacao)",
            campos: campos,
            duracao: max(0, em.timeIntervalSince(ativa.inicio)),
            falhou: falhou,
            conteudo: conteudo
        )
    }
}
