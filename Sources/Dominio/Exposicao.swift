import Foundation

public enum Sinal: String, Codable, Sendable, CaseIterable {
    case correspondencia, inclusao, envioConfirmado, reensino, resultado
}
public enum Canal: String, Codable, Sendable { case tarefa, equipe, sessaoDeAssunto, sessaoDeRotina, delegacao }

public struct Exposicao: Hashable, Sendable, Codable {
    public let identidade: IdentidadeDaLicao
    public let projeto: Repositorio
    public let sinal: Sinal
    public let canal: Canal
    public let turno: UUID
    public let motivo: String
    public let data: Date
    public let registro: UUID?
    public let situacao: Situacao?

    public init(identidade: IdentidadeDaLicao, projeto: Repositorio, sinal: Sinal, canal: Canal, turno: UUID, motivo: String, data: Date, registro: UUID?, situacao: Situacao?) {
        self.identidade = identidade
        self.projeto = projeto
        self.sinal = sinal
        self.canal = canal
        self.turno = turno
        self.motivo = motivo
        self.data = data
        self.registro = registro
        self.situacao = situacao
    }

    public static func unicas(_ itens: [Self]) -> [Self] {
        struct Chave: Hashable {
            let identidade: IdentidadeDaLicao
            let sinal: Sinal
            let turno: UUID
        }
        var vistas = Set<Chave>()
        return itens.filter { vistas.insert(Chave(identidade: $0.identidade, sinal: $0.sinal, turno: $0.turno)).inserted }
    }
}

