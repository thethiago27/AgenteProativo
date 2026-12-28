import Foundation

/// Uma ação pedida em `agir_na_pagina`.
public enum AcaoNaPagina: Hashable, Sendable {
    case clicar(codigo: String)
    case preencher(codigo: String, texto: String, enter: Bool)
    case rolar(codigo: String?, paraBaixo: Bool)
}

public enum LoteDeAcoes {
    public struct Recusa: Error, Hashable, CustomStringConvertible {
        public let description: String
        public init(_ motivo: String) { description = motivo }
    }

    public static let maximo = 10

    /// Até 10 ações, com no máximo um clique ou Enter, e só na última posição.
    public static func validar(_ acoes: [AcaoNaPagina]) throws(Recusa) {
        guard acoes.count <= maximo else {
            throw Recusa("Use no máximo \(maximo) ações por vez.")
        }
        for (indice, acao) in acoes.enumerated() {
            let finalizadora: Bool = switch acao {
            case .clicar: true
            case .preencher(_, _, let enter): enter
            case .rolar: false
            }
            if finalizadora && indice != acoes.count - 1 {
                throw Recusa("Só pode haver um clique ou Enter, e sempre na última posição.")
            }
        }
    }
}

/// Decide se o Chrome do assistente pode seguir com o carregamento de um documento (página principal ou quadro).
public enum ConferenciaDeDocumento {
    public enum Decisao: Hashable, Sendable {
        case seguir
        case barrar(String)
    }

    /// Barra quando as Travas recusam o endereço, a lista de IPs está vazia, algum IP é local, ou é a página principal em `http`.
    public static func decidir(endereco: String, ips: [String], principal: Bool) -> Decisao {
        let limpo = endereco.trimmingCharacters(in: .whitespacesAndNewlines)
        let esquema = URLComponents(string: limpo)?.scheme?.lowercased()
        do {
            _ = try EnderecoDaWeb(limpo)
        } catch {
            return .barrar(error.description)
        }
        if principal, esquema == "http" {
            return .barrar("A página principal usa http sem criptografia.")
        }
        guard !ips.isEmpty else {
            return .barrar("Não consegui resolver o endereço na rede.")
        }
        if ips.contains(where: EnderecoDaWeb.redeLocal) {
            return .barrar("O endereço aponta para a rede local ou para este Mac.")
        }
        return .seguir
    }
}
