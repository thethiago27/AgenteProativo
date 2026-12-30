import Foundation

public struct CaminhoDaDecisao: Hashable, Sendable {
    public enum Etapa: Hashable, Sendable {
        case politica(veredito: String, motivo: String?)
        case desconfianca(String)
        /// Sessão que roda sozinha: só página passa.
        case semConversa
        case semAprovador
        case molde(aprovado: Bool)
        case endereco(liberado: Bool)
        case revisor(seguro: Bool, motivo: String?)
        case revisorFalhou(String)
        case pedido(resposta: String)
        case cancelado

        public var texto: String {
            switch self {
            case .politica(let veredito, let motivo):
                if let motivo, !motivo.isEmpty { return "política: \(veredito) (\(motivo))" }
                return "política: \(veredito)"
            case .desconfianca(let motivo):
                return "desconfiança: \(motivo)"
            case .semConversa:
                return "sem conversa"
            case .semAprovador:
                return "sem aprovador"
            case .molde(let aprovado):
                return aprovado ? "molde: aprovado" : "molde: nenhum"
            case .endereco(let liberado):
                return liberado ? "endereço: liberado" : "endereço: não liberado"
            case .revisor(let seguro, let motivo):
                let resultado = seguro ? "seguro" : "perguntar"
                if let motivo, !motivo.isEmpty { return "revisor: \(resultado) (\(motivo))" }
                return "revisor: \(resultado)"
            case .revisorFalhou(let erro):
                return "revisor falhou: \(erro)"
            case .pedido(let resposta):
                return "você: \(resposta)"
            case .cancelado:
                return "cancelado"
            }
        }
    }

    public private(set) var etapas: [Etapa] = []

    public init(etapas: [Etapa] = []) {
        self.etapas = etapas
    }

    public mutating func passar(_ etapa: Etapa) {
        etapas.append(etapa)
    }

    /// "política: revisar (comando novo) › revisor: perguntar (…) › você: aprovado"
    public var texto: String {
        etapas.map(\.texto).joined(separator: " › ")
    }
}
