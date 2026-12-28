#if os(macOS)
import Dominio
import Foundation
import UserNotifications

/// Notificações do sistema. Só existem no app empacotado: rodando direto pelo Swift não há identificador.
@MainActor
struct Avisos {
    private let central: UNUserNotificationCenter?
    /// A central não segura quem a atende.
    private let entrega = Entrega()
    fileprivate nonisolated static let lembrete = "lembrete"

    /// Com o app na frente, o sistema engole as notificações. Um lembrete aparece mesmo assim.
    private final class Entrega: NSObject, UNUserNotificationCenterDelegate {
        func userNotificationCenter(
            _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
            withCompletionHandler responder: @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            responder(notification.request.content.categoryIdentifier == Avisos.lembrete ? [.banner, .list, .sound] : [])
        }
    }

    init() {
        central = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
        central?.delegate = entrega
        // @Sendable porque o sistema responde fora da thread principal.
        central?.requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    func enviar(_ registro: Registro) {
        let titulo: String? = switch registro.situacao {
        case .publicado: "PR aberto em \(registro.evento.repositorio.nome)"
        case .avisado: "Preciso da sua atenção"
        case .falhou: "Não consegui resolver"
        case .ignorado, .semMudanca, .desfeito: nil
        }
        if let titulo { enviar(titulo: titulo, texto: registro.evento.titulo) }
    }

    /// Falso quando o Mac não mostra as notificações do app: quem chama guarda o lembrete.
    func lembrar(titulo: String, texto: String) async -> Bool {
        guard let central else { return false }
        let pode = await withCheckedContinuation { continuacao in
            central.getNotificationSettings { @Sendable ajustes in
                continuacao.resume(returning: [.authorized, .provisional].contains(ajustes.authorizationStatus))
            }
        }
        guard pode else { return false }
        let conteudo = UNMutableNotificationContent()
        conteudo.title = titulo
        conteudo.body = texto
        conteudo.sound = .default
        conteudo.categoryIdentifier = Self.lembrete
        let pedido = UNNotificationRequest(identifier: UUID().uuidString, content: conteudo, trigger: nil)
        return await withCheckedContinuation { continuacao in
            central.add(pedido) { @Sendable erro in continuacao.resume(returning: erro == nil) }
        }
    }

    func enviar(titulo: String, texto: String) {
        let conteudo = UNMutableNotificationContent()
        conteudo.title = titulo
        conteudo.body = texto
        central?.add(UNNotificationRequest(identifier: UUID().uuidString, content: conteudo, trigger: nil))
    }
}
#endif
