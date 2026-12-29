import Aplicacao
import Dominio
import Foundation

/// Porta de fontes do piloto de PR (demais fontes entram na tarefa 14.4).
public struct FontesDoPilotoDePR: FontesDeAcompanhamento {
    private let leitorDePR: LeitorDePR

    public init(leitorDePR: LeitorDePR) {
        self.leitorDePR = leitorDePR
    }

    public func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try await leitorDePR.ler(repo, numero: numero, cache: &cache)
    }

    public func conta(de alvo: AlvoDeAcompanhamento) async throws -> String {
        switch alvo {
        case .pr, .release:
            return try await leitorDePR.contaAtual()
        case .rss, .pagina, .preco:
            return "publico"
        case let .email(conta, _, _):
            return conta
        case let .reuniao(calendario, _, _):
            return calendario
        }
    }
}
