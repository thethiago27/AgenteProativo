#if os(macOS)
import Dominio
import Foundation
import UserNotifications

/// Notificações do sistema. Só existem no app empacotado: rodando direto pelo Swift não há identificador.
@MainActor
struct Avisos {
    private let central: UNUserNotificationCenter?

    init() {
        central = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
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

    func enviar(titulo: String, texto: String) {
        let conteudo = UNMutableNotificationContent()
        conteudo.title = titulo
        conteudo.body = texto
        central?.add(UNNotificationRequest(identifier: UUID().uuidString, content: conteudo, trigger: nil))
    }
}
#endif
