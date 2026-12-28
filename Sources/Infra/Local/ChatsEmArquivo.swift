import Aplicacao
import Dominio
import Foundation

/// Um JSON por conversa. Ficam fora do índice, e `PastasProtegidas` impede as tarefas do agente de ler.
public struct ChatsEmArquivo: ArquivoDeChats {
    private let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public func listar() throws -> (chats: [Chat], ilegiveis: [String]) {
        guard FileManager.default.fileExists(atPath: pasta.path) else { return ([], []) }
        var (chats, ilegiveis): ([Chat], [String]) = ([], [])
        for arquivo in try FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil) where arquivo.pathExtension == "json" {
            do {
                chats.append(try JSONDecoder().decode(Chat.self, from: Data(contentsOf: arquivo)))
            } catch {
                ilegiveis.append(arquivo.lastPathComponent)
            }
        }
        return (chats, ilegiveis.sorted())
    }

    public func salvar(_ chat: Chat) throws {
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(chat).write(to: arquivo(chat.id), options: .atomic)
    }

    public func apagar(_ id: Chat.ID) throws {
        let arquivo = arquivo(id)
        if FileManager.default.fileExists(atPath: arquivo.path) { try FileManager.default.removeItem(at: arquivo) }
    }

    private func arquivo(_ id: Chat.ID) -> URL { pasta.appendingPathComponent("\(id.uuidString).json") }
}
