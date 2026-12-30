#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import UserNotifications

/// Notificações do sistema. Só existem no app empacotado: rodando direto pelo Swift não há identificador.
@MainActor
struct Avisos {
    private let central: UNUserNotificationCenter?
    private let anotador: (any Anotador)?
    /// A central não segura quem a atende.
    private let entrega = Entrega()
    fileprivate nonisolated static let lembrete = "lembrete"
    /// A categoria com o botão "Abrir", e o campo que diz qual conversa.
    fileprivate nonisolated static let conversa = "conversa"
    /// A mesma, com "Agora não": você não pediu.
    fileprivate nonisolated static let sugestao = "sugestao"
    fileprivate nonisolated static let agoraNao = "agora-nao"
    /// Itens novos no Feed, com "Abrir", que leva a ele.
    fileprivate nonisolated static let feed = "feed"
    /// Novidades no Espaço, com "Abrir", que leva a ele.
    fileprivate nonisolated static let espaco = "espaco"

    /// As conversas a que você respondeu "Agora não". Quem lê é o `Painel`, e o que chegar antes dele espera.
    var dispensas: AsyncStream<Chat.ID> { entrega.dispensas }

    /// Com o app na frente, o sistema engole as notificações. O que você agendou aparece mesmo assim.
    private final class Entrega: NSObject, UNUserNotificationCenterDelegate {
        let dispensas: AsyncStream<Chat.ID>
        private let dispensar: AsyncStream<Chat.ID>.Continuation

        override init() {
            (dispensas, dispensar) = AsyncStream.makeStream()
            super.init()
        }

        func userNotificationCenter(
            _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
            withCompletionHandler responder: @escaping (UNNotificationPresentationOptions) -> Void
        ) {
            let agendada = [Avisos.lembrete, Avisos.conversa, Avisos.sugestao, Avisos.feed, Avisos.espaco].contains(notification.request.content.categoryIdentifier)
            responder(agendada ? [.banner, .list, .sound] : [])
        }

        /// Clicar na notificação faz o mesmo que o botão.
        func userNotificationCenter(
            _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler responder: @escaping () -> Void
        ) {
            if response.notification.request.content.categoryIdentifier == Avisos.feed {
                Task { @MainActor in Avisos.mostrar(LinkDoApp.abrirFeed) }
            } else if response.notification.request.content.categoryIdentifier == Avisos.espaco {
                Task { @MainActor in Avisos.mostrar(LinkDoApp.abrirEspaco) }
            } else if let id = (response.notification.request.content.userInfo[Avisos.conversa] as? String).flatMap(UUID.init) {
                if response.actionIdentifier == Avisos.agoraNao { dispensar.yield(id) } else { Task { @MainActor in Avisos.mostrar(LinkDoApp.abrir(id)) } }
            }
            responder()
        }
    }

    init(anotador: (any Anotador)? = nil) {
        self.anotador = anotador
        central = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
        central?.delegate = entrega
        let abrir = UNNotificationAction(identifier: "abrir", title: "Abrir", options: .foreground)
        let agoraNao = UNNotificationAction(identifier: Self.agoraNao, title: "Agora não")
        central?.setNotificationCategories([
            UNNotificationCategory(identifier: Self.conversa, actions: [abrir], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.sugestao, actions: [abrir, agoraNao], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.feed, actions: [abrir], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.espaco, actions: [abrir], intentIdentifiers: []),
        ])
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
        await notificar(titulo, texto, categoria: Self.lembrete)
    }

    /// O aviso de uma rotina, com "Abrir", que leva à conversa. Uma sugestão tem também "Agora não". Falso como em `lembrar`.
    func avisar(titulo: String, mensagem: String, conversa: Chat.ID, sugestao: Bool = false) async -> Bool {
        // A notificação não entende Markdown.
        let texto = (try? AttributedString(markdown: Citacoes.tirar(de: mensagem), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            .map { String($0.characters) } ?? mensagem
        return await notificar(titulo, texto, categoria: sugestao ? Self.sugestao : Self.conversa, dados: [Self.conversa: conversa.uuidString])
    }

    /// Notificação de Entrega de Acompanhamento: usa o ID da Entrega como identificador e abre `agenteproativo://conversa/<ID>` (Req 6.6).
    func avisarEntrega(id: Dominio.Entrega.ID, titulo: String, mensagem: String, conversa: Chat.ID) async -> Bool {
        let texto = (try? AttributedString(markdown: Citacoes.tirar(de: mensagem), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            .map { String($0.characters) } ?? mensagem
        return await notificar(
            titulo, texto, categoria: Self.conversa,
            dados: [Self.conversa: conversa.uuidString, "entrega": id.uuidString, "url": LinkDoApp.abrir(conversa).absoluteString],
            identificador: id.uuidString
        )
    }

    /// Chegaram Itens no Feed. Falso como em `lembrar`.
    func avisarFeed(titulo: String, texto: String) async -> Bool { await notificar(titulo, texto, categoria: Self.feed) }

    /// O assistente deixou algo no Espaço. Falso como em `lembrar`.
    func avisarEspaco(titulo: String, texto: String) async -> Bool { await notificar(titulo, texto, categoria: Self.espaco) }

    /// Só um endereço abre uma janela que ainda não existe. Vai para esta cópia do app, e não para outra que o macOS conheça.
    private static func mostrar(_ endereco: URL) {
        Task { _ = try? await NSWorkspace.shared.open([endereco], withApplicationAt: Bundle.main.bundleURL, configuration: .init()) }
    }

    private func notificar(_ titulo: String, _ texto: String, categoria: String, dados: [String: String] = [:], identificador: String = UUID().uuidString) async -> Bool {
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
        conteudo.categoryIdentifier = categoria
        conteudo.userInfo = dados
        let pedido = UNNotificationRequest(identifier: identificador, content: conteudo, trigger: nil)
        let entregue = await withCheckedContinuation { continuacao in
            central.add(pedido) { @Sendable erro in continuacao.resume(returning: erro == nil) }
        }
        anotador?.anotar(
            .notificacao,
            "Notificação (\(categoria)): \(titulo)",
            campos: [
                "titulo": titulo,
                "categoria": categoria,
                "entregue": entregue ? "sim" : "nao",
            ],
            falhou: !entregue,
            conteudo: { ["texto": texto] }
        )
        return entregue
    }

    func enviar(titulo: String, texto: String) {
        let conteudo = UNMutableNotificationContent()
        conteudo.title = titulo
        conteudo.body = texto
        central?.add(UNNotificationRequest(identifier: UUID().uuidString, content: conteudo, trigger: nil))
        anotador?.anotar(
            .notificacao,
            "Notificação (agente): \(titulo)",
            campos: ["titulo": titulo, "categoria": "agente"],
            conteudo: { ["texto": texto] }
        )
    }
}
#endif
