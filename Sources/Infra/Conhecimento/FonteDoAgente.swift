import Aplicacao
import Dominio
import Foundation

/// O que o próprio agente resolveu, e o que você desfez.
public struct FonteDoAgente: FonteDeConhecimento {
    public let nome = "agente"
    private let memoria: MemoriaEmArquivo

    public init(memoria: MemoriaEmArquivo) { self.memoria = memoria }

    /// Só entra o que veio de quem tem acesso ao repositório: texto de fora não vira "conhecimento".
    private func registros() throws -> [Registro] {
        try memoria.carregar().historico.filter {
            $0.evento.autorConfiavel && [.publicado, .semMudanca, .desfeito].contains($0.situacao)
        }
    }

    public func origens() async throws -> [Origem] {
        try registros().map { Origem(id: "agente:\($0.id.uuidString)", assinatura: $0.situacao.rawValue) }
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        guard let registro = try registros().first(where: { "agente:\($0.id.uuidString)" == origem.id }) else { return [] }
        let evento = registro.evento
        let desfecho = registro.situacao == .desfeito
            ? "Você desfez esta solução. Não repita o mesmo caminho."
            : "O que o agente fez: \(registro.detalhe)"
        return [Documento(
            tipo: .solucao, titulo: evento.titulo,
            texto: "Problema: \(Conversas.cortar(evento.detalhe, 1_500))\n\n\(desfecho)",
            escopo: evento.repositorio.description.lowercased(), etiquetas: [evento.repositorio.nome, "agente"],
            data: registro.quando
        )]
    }

    /// O histórico do agente é podado aos 200. O que se aprendeu fica.
    public func guarda(_ origemSumida: String) -> Bool { true }
}
