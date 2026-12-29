import Foundation

public enum DestinoDoModelo: String, Codable, Sendable {
    case anthropic, openai
}

public struct LicaoEscolhida: Hashable, Sendable {
    public let identidade: IdentidadeDaLicao
    public let texto: String
    public let motivo: String
    public let incluida: Bool

    public init(identidade: IdentidadeDaLicao, texto: String, motivo: String, incluida: Bool) {
        self.identidade = identidade
        self.texto = texto
        self.motivo = motivo
        self.incluida = incluida
    }
}

public enum SeletorDeLicoes {
    public static let orcamentoPadrao = 8_000

    /// Escolhe Lições aceitas na ordem permanente › contextual (≥2 termos em comum com o assunto) › não classificada,
    /// mantendo a ordem do documento dentro de cada grupo e cortando do fim para caber no orçamento em Lições inteiras.
    /// Devolve vazio no destino OpenAI.
    public static func escolher(
        _ licoes: [Licao], assunto: String, orcamento: Int = orcamentoPadrao, destino: DestinoDoModelo
    ) -> [LicaoEscolhida] {
        guard destino == .anthropic else { return [] }
        let termosDoAssunto = Set(Termos.de(assunto, maximo: .max))

        var permanentes: [(Licao, String)] = []
        var contextuais: [(Licao, String)] = []
        var naoClassificadas: [(Licao, String)] = []

        for licao in licoes where licao.aceita {
            switch licao.aplicacao {
            case .permanente:
                permanentes.append((licao, "permanente"))
            case .contextual:
                let comuns = Termos.de(licao.texto, maximo: .max).filter { termosDoAssunto.contains($0) }
                guard comuns.count >= 2 else { continue }
                contextuais.append((licao, "contexto: termos \(comuns.joined(separator: ", "))"))
            case .naoClassificada:
                naoClassificadas.append((licao, "não classificada"))
            }
        }

        let ordenadas = permanentes + contextuais + naoClassificadas
        let limite = max(0, orcamento)
        var usado = 0
        var cortando = false
        var resultado: [LicaoEscolhida] = []
        resultado.reserveCapacity(ordenadas.count)

        for (licao, motivo) in ordenadas {
            let tamanho = licao.texto.count
            if !cortando && usado + tamanho <= limite {
                usado += tamanho
                resultado.append(LicaoEscolhida(
                    identidade: licao.identidade, texto: licao.texto, motivo: motivo, incluida: true
                ))
            } else {
                cortando = true
                resultado.append(LicaoEscolhida(
                    identidade: licao.identidade, texto: licao.texto, motivo: "cortada pelo orçamento", incluida: false
                ))
            }
        }
        return resultado
    }

    /// Filtra para um projeto específico dentro dos repositórios marcados antes de selecionar.
    public static func escolher(
        _ licoes: [Licao], para projeto: Repositorio, marcados: Set<Repositorio>,
        assunto: String, orcamento: Int = orcamentoPadrao, destino: DestinoDoModelo
    ) -> [LicaoEscolhida] {
        guard marcados.contains(projeto) else { return [] }
        return escolher(licoes.filter { $0.projeto == projeto }, assunto: assunto, orcamento: orcamento, destino: destino)
    }
}
