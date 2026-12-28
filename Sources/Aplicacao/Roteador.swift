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

    public init(
        catalogo: [ModeloDeSubagente] = ModeloDeSubagente.catalogo, reserva: String, decisor: any DecisorDeModelo,
        motores: [Provedor: any MotorDeSubagentes], confiancaMinima: Double = 0.5
    ) {
        self.catalogo = catalogo.sorted { ($0.faixa, $0.id) < ($1.faixa, $1.id) }
        self.reserva = reserva
        self.decisor = decisor
        self.motores = motores
        self.confiancaMinima = confiancaMinima
    }

    func motor(de modelo: ModeloDeSubagente) -> (any MotorDeSubagentes)? { motores[modelo.provedor] }

    /// `acimaDe` é a faixa que já tentou e não resolveu.
    public func escolher(_ subtarefa: Subtarefa, acimaDe faixa: Int = 0) async throws -> Escolha {
        let candidatos = await livres(catalogo.filter { $0.faixa > faixa })
        guard let primeiro = candidatos.first else {
            throw SemModelo(description: faixa == 0
                ? "Nenhum modelo livre: falta login ou os planos estão no teto."
                : "Não há modelo mais forte livre para refazer.")
        }
        if candidatos.count == 1 { return Escolha(modelo: primeiro, esforco: .medium, motivo: "único modelo livre") }

        let parecer: Parecer
        do {
            parecer = try await decisor.opinar(subtarefa, entre: candidatos)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return Escolha(modelo: padrao(entre: candidatos), esforco: .medium, motivo: "sem opinião do Gemini: \(error)")
        }
        let esforco = Esforco(dificuldade: parecer.dificuldade)
        let certeza = "\(Int((parecer.confianca * 100).rounded()))%"
        if parecer.confianca >= confiancaMinima, let escolhido = candidatos.first(where: { $0.id == parecer.modelo }) {
            return Escolha(modelo: escolhido, esforco: esforco, motivo: "Gemini, \(certeza) de confiança")
        }
        // Na dúvida, vale a dificuldade: a faixa mais leve que ela pede. Dentro dela, a preferência do Gemini.
        let faixaSuficiente = (candidatos.first { $0.faixa >= parecer.dificuldade } ?? candidatos[candidatos.count - 1]).faixa
        let daFaixa = candidatos.filter { $0.faixa == faixaSuficiente }
        let suficiente = daFaixa.first { $0.id == parecer.modelo } ?? daFaixa[0]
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
