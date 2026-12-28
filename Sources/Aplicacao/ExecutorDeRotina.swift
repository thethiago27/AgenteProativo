import Dominio
import Foundation

/// Roda um alerta ou uma pesquisa e devolve o que a sessão achou.
public struct ExecutorDeRotina: Sendable {
    private let preparador: Preparador
    private let agora: @Sendable () -> Date

    public init(preparador: Preparador, agora: @escaping @Sendable () -> Date = { .now }) {
        self.preparador = preparador
        self.agora = agora
    }

    /// Lança `ErroDoMotor.limiteDoPlano` ou `PesquisaSemCota` quando é melhor tentar depois.
    public func rodar(_ rotina: Rotina) async throws -> Desfecho {
        var ajustes = Preparo.Ajustes(titulo: rotina.titulo, intencao: [rotina.pedido])
        if !rotina.umaVez { ajustes.jaAvisados = [rotina.ultimoAviso].compactMap(\.self) }
        ajustes.temQueAvisar = rotina.umaVez
        ajustes.leuPessoal = rotina.leuPessoal == true
        // O texto dela e o último aviso vão para o Claude desde o começo.
        if ajustes.leuPessoal { for texto in [rotina.titulo, rotina.objetivo, rotina.ultimoAviso ?? ""] { ajustes.vestigios.guardar(texto) } }
        return try await preparador.rodar(ajustes, Instrucoes.pedido(da: rotina, em: agora())) { Instrucoes.daRotina(perfil: $0, alma: $1, pesquisa: $2) }
    }
}
