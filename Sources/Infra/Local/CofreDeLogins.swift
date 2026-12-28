import Aplicacao
import Dominio
import Foundation
#if canImport(Security)
import Security
#endif

/// Guarda os Logins no Keychain do macOS, sem cópia em arquivo.
///
/// Cada item usa `kSecAttrAccount = "login:<UUID>"`, metadados JSON em `kSecAttrGeneric` e a senha em `kSecValueData`.
/// `listar()` lê só os atributos, então o macOS não pergunta nada para mostrar a lista.
public struct CofreDeLogins: ArquivoDeLogins, Sendable {
    private static let prefixo = "login:"

    public static var servicoPadrao: String {
        ProcessInfo.processInfo.environment["AGENTE_PASTA"] == nil ? "AgenteProativo" : "AgenteProativo.teste"
    }

    private let servico: String

    public init(servico: String = CofreDeLogins.servicoPadrao) {
        self.servico = servico
    }

    public func listar() throws -> [Login] {
        #if canImport(Security)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: servico,
            kSecReturnAttributes: true,
            kSecMatchLimit: kSecMatchLimitAll,
        ]
        var resultado: CFTypeRef?
        let codigo = SecItemCopyMatching(consulta as CFDictionary, &resultado)
        if codigo == errSecItemNotFound { return [] }
        guard codigo == errSecSuccess else { throw ErroDoCofre(codigo: codigo) }
        let itens = resultado as? [[CFString: Any]] ?? []
        return itens.compactMap { item -> Login? in
            guard let conta = item[kSecAttrAccount] as? String, conta.hasPrefix(Self.prefixo),
                  let id = UUID(uuidString: String(conta.dropFirst(Self.prefixo.count))),
                  let dados = item[kSecAttrGeneric] as? Data
            else { return nil }
            return try? MetadadosDoLogin.decodificar(dados, id: id)
        }.sorted { $0.nome.localizedCaseInsensitiveCompare($1.nome) == .orderedAscending }
        #else
        return []
        #endif
    }

    public func senha(de id: Login.ID) throws -> Senha {
        #if canImport(Security)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: servico,
            kSecAttrAccount: Self.conta(de: id),
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]
        var resultado: CFTypeRef?
        let codigo = SecItemCopyMatching(consulta as CFDictionary, &resultado)
        if codigo == errSecUserCanceled || codigo == errSecAuthFailed {
            throw SenhaNegada()
        }
        guard codigo == errSecSuccess, let dados = resultado as? Data else {
            throw ErroDoCofre(codigo: codigo)
        }
        return Senha(String(decoding: dados, as: UTF8.self))
        #else
        throw SenhaNegada()
        #endif
    }

    public func salvar(_ login: Login, senha: Senha?) throws {
        #if canImport(Security)
        let metadados = try MetadadosDoLogin.codificar(login)
        let conta = Self.conta(de: login.id)
        let base: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: servico,
            kSecAttrAccount: conta,
        ]
        var atualizacao: [CFString: Any] = [
            kSecAttrLabel: "Agente Proativo: login \(login.nome)",
            kSecAttrGeneric: metadados,
        ]
        if let senha {
            atualizacao[kSecValueData] = Data(senha.usar { $0 }.utf8)
        }

        let codigoUpdate = SecItemUpdate(base as CFDictionary, atualizacao as CFDictionary)
        if codigoUpdate == errSecSuccess { return }

        if codigoUpdate == errSecItemNotFound {
            guard let senha else { throw Login.Recusa("Falta a senha.") }
            var novo = base.merging(atualizacao) { $1 }
            novo[kSecValueData] = Data(senha.usar { $0 }.utf8)
            let codigoAdd = SecItemAdd(novo as CFDictionary, nil)
            guard codigoAdd == errSecSuccess else { throw ErroDoCofre(codigo: codigoAdd) }
            return
        }

        // Item criado por outra compilação (sem certificado Apple Development): lê a senha se mantida, apaga via `security` e recria.
        if codigoUpdate == errSecInvalidOwnerEdit {
            let senhaFinal: Senha = if let senha { senha } else { try self.senha(de: login.id) }
            try apagarComSecurity(conta: conta)
            var novo = base.merging(atualizacao) { $1 }
            novo[kSecValueData] = Data(senhaFinal.usar { $0 }.utf8)
            let codigoAdd = SecItemAdd(novo as CFDictionary, nil)
            guard codigoAdd == errSecSuccess else { throw ErroDoCofre(codigo: codigoAdd) }
            return
        }

        throw ErroDoCofre(codigo: codigoUpdate)
        #endif
    }

    public func apagar(_ id: Login.ID) throws {
        #if canImport(Security)
        let conta = Self.conta(de: id)
        let consulta: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: servico,
            kSecAttrAccount: conta,
        ]
        let codigo = SecItemDelete(consulta as CFDictionary)
        if codigo == errSecInvalidOwnerEdit {
            try apagarComSecurity(conta: conta)
            return
        }
        guard codigo == errSecSuccess || codigo == errSecItemNotFound else {
            throw ErroDoCofre(codigo: codigo)
        }
        #endif
    }

    private static func conta(de id: Login.ID) -> String { prefixo + id.uuidString }

    #if canImport(Security)
    private func apagarComSecurity(conta: String) throws {
        let processo = Process()
        processo.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        processo.arguments = ["delete-generic-password", "-s", servico, "-a", conta]
        processo.environment = [:]
        processo.standardInput = FileHandle.nullDevice
        processo.standardOutput = FileHandle.nullDevice
        let erros = Pipe()
        processo.standardError = erros
        try processo.run()
        processo.waitUntilExit()
        guard processo.terminationStatus == 0 else {
            let texto = String(decoding: erros.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw FalhaNaWeb(texto.isEmpty ? "Não consegui apagar o login no Keychain." : texto)
        }
    }
    #endif
}
