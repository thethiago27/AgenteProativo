import Dominio
import Foundation

public protocol ArquivoDeEspecialistas: Sendable {
    func carregar() throws -> [PerfilDeEspecialista]
    func salvar(_ perfis: [PerfilDeEspecialista]) throws
}

public struct ErroDeEspecialista: Error, Hashable, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// Gerencia os Perfis de especialista com as validações de nome, objetivo, ferramentas de leitura e orçamento (Req 24).
public actor Especialistas {
    private let arquivo: any ArquivoDeEspecialistas
    private var perfis: [PerfilDeEspecialista]?

    public init(arquivo: any ArquivoDeEspecialistas) {
        self.arquivo = arquivo
    }

    @discardableResult
    public func listar() throws -> [PerfilDeEspecialista] {
        if let perfis { return perfis }
        let lidos = try arquivo.carregar()
        perfis = lidos
        return lidos
    }

    public func buscar(nome: String) throws -> PerfilDeEspecialista? {
        let chave = nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return try listar().first { $0.nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == chave }
    }

    public func criar(_ perfil: PerfilDeEspecialista) throws {
        let atuais = try listar()
        if let motivo = perfil.invalidez(nomes: atuais.map(\.nome)) {
            throw ErroDeEspecialista(motivo)
        }
        let novos = atuais + [perfil]
        try arquivo.salvar(novos)
        perfis = novos
    }

    public func atualizar(nomeAnterior: String, para perfil: PerfilDeEspecialista) throws {
        let atuais = try listar()
        let chaveAnterior = nomeAnterior.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let idx = atuais.firstIndex(where: { $0.nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == chaveAnterior }) else {
            throw ErroDeEspecialista("Especialista não encontrado.")
        }
        let outrosNomes = atuais.enumerated().compactMap { $0.offset == idx ? nil : $0.element.nome }
        if let motivo = perfil.invalidez(nomes: outrosNomes) {
            throw ErroDeEspecialista(motivo)
        }
        var novos = atuais
        novos[idx] = perfil
        try arquivo.salvar(novos)
        perfis = novos
    }

    public func apagar(nome: String) throws {
        let atuais = try listar()
        let chave = nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let novos = atuais.filter { $0.nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != chave }
        guard novos.count != atuais.count else { return }
        try arquivo.salvar(novos)
        perfis = novos
    }
}
