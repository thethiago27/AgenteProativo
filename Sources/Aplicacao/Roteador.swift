import Dominio

/// Escolhe o modelo de cada subtarefa: o mais leve que resolve.
///
/// O código decide quem pode concorrer e o que fazer na dúvida. O modelo de decisão só opina
/// entre os candidatos, e a falta dele nunca impede a subtarefa.
public struct Roteador: Sendable {
    public struct SemModelo: Error, CustomStringConvertible {
        public let description: String
    }

    private let catalogo: [ModeloDeSubagente]
    /// O modelo do agente principal, usado quando não há opinião.
    private let reserva: String
    private let decisor: any DecisorDeModelo
    private let motores: [Provedor: any MotorDeSubagentes]
    private let confiancaMinima: Double
    private let anotador: (any Anotador)?

    public init(
        catalogo: [ModeloDeSubagente] = ModeloDeSubagente.catalogo, reserva: String, decisor: any DecisorDeModelo,
        motores: [Provedor: any MotorDeSubagentes], confiancaMinima: Double = 0.5,
        anotador: (any Anotador)? = nil
    ) {
        self.catalogo = catalogo.sorted { ($0.faixa, $0.id) < ($1.faixa, $1.id) }
        self.reserva = reserva
        self.decisor = decisor
        self.motores = motores
        self.confiancaMinima = confiancaMinima
        self.anotador = anotador
    }

    func motor(de modelo: ModeloDeSubagente) -> (any MotorDeSubagentes)? { motores[modelo.provedor] }

    /// `acimaDe` é a faixa que já tentou e não resolveu.
    public func escolher(_ subtarefa: Subtarefa, acimaDe faixa: Int = 0) async throws -> Escolha {
        let candidatos = await livres(catalogo.filter { $0.faixa > faixa })
        let listaCandidatos = candidatos.map(\.id).joined(separator: ", ")
        let baseCampos: [String: String] = [
            "papel": subtarefa.papel.rawValue,
            "subtarefa": subtarefa.resumo,
            "candidatos": listaCandidatos,
            "faixa": "\(faixa)",
            "corte": "\(confiancaMinima)",
        ]
        guard let primeiro = candidatos.first else {
            let desc = faixa == 0
                ? "Nenhum modelo livre: falta login ou os planos estão no teto."
                : "Não há modelo mais forte livre para refazer."
            anotador?.decidir(.roteador, "Sem modelo livre: \(subtarefa.resumo)", resultado: "nenhum", motivo: desc, campos: baseCampos, falhou: true)
            throw SemModelo(description: desc)
        }
        if candidatos.count == 1 {
            var campos = baseCampos
            campos["escolhido"] = primeiro.id
            anotador?.decidir(.roteador, "Roteador escolheu \(primeiro.id)", resultado: primeiro.id, motivo: "único modelo livre", campos: campos)
            return Escolha(modelo: primeiro, esforco: .medium, motivo: "único modelo livre")
        }

        let parecer: Parecer
        do {
            parecer = try await decisor.opinar(subtarefa, entre: candidatos)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let escolhido = padrao(entre: candidatos)
            var campos = baseCampos
            campos["parecer"] = "falha: \(error)"
            campos["escolhido"] = escolhido.id
            anotador?.decidir(.roteador, "Roteador (sem Decisor): \(escolhido.id)", resultado: escolhido.id, motivo: "sem Decisor", campos: campos)
            return Escolha(modelo: escolhido, esforco: .medium, motivo: "sem opinião do Gemini: \(error)")
        }
        let esforco = Esforco(dificuldade: parecer.dificuldade)
        let certeza = "\(Int((parecer.confianca * 100).rounded()))%"
        var campos = baseCampos
        campos["parecer"] = parecer.modelo
        campos["confianca"] = "\(parecer.confianca)"
        campos["dificuldade"] = "\(parecer.dificuldade)"
        if parecer.confianca >= confiancaMinima, let escolhido = candidatos.first(where: { $0.id == parecer.modelo }) {
            campos["escolhido"] = escolhido.id
            anotador?.decidir(.roteador, "Roteador escolheu \(escolhido.id)", resultado: escolhido.id, motivo: "escolha do Decisor", campos: campos)
            return Escolha(modelo: escolhido, esforco: esforco, motivo: "Gemini, \(certeza) de confiança")
        }
        // Na dúvida, vale a dificuldade: a faixa mais leve que ela pede. Dentro dela, a preferência do Gemini.
        let faixaSuficiente = (candidatos.first { $0.faixa >= parecer.dificuldade } ?? candidatos[candidatos.count - 1]).faixa
        let daFaixa = candidatos.filter { $0.faixa == faixaSuficiente }
        let suficiente = daFaixa.first { $0.id == parecer.modelo } ?? daFaixa[0]
        campos["escolhido"] = suficiente.id
        anotador?.decidir(.roteador, "Roteador escolheu \(suficiente.id) (abaixo do corte)", resultado: suficiente.id, motivo: "confiança abaixo do corte", campos: campos)
        return Escolha(modelo: suficiente, esforco: esforco, motivo: "Gemini em dúvida (\(certeza)), dificuldade \(parecer.dificuldade) de 4")
    }

    private func livres(_ modelos: [ModeloDeSubagente]) async -> [ModeloDeSubagente] {
        let porProvedor = Dictionary(grouping: modelos, by: \.provedor)
        return await withTaskGroup(of: [String].self) { grupo in
            for (provedor, grupoDeModelos) in porProvedor {
                guard let motor = motores[provedor] else { continue }
                grupo.addTask { await motor.livres(grupoDeModelos.map(\.id)) }
            }
            let ids = await grupo.reduce(into: Set<String>()) { $0.formUnion($1) }
            return modelos.filter { ids.contains($0.id) }
        }
    }

    /// `reserva` pode ser um apelido, como `sonnet`.
    private func padrao(entre candidatos: [ModeloDeSubagente]) -> ModeloDeSubagente {
        candidatos.first { $0.id == reserva || $0.id.contains("-\(reserva)-") }
            ?? candidatos.first { $0.faixa >= 2 } ?? candidatos[0]
    }
}
