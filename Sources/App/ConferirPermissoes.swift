#if os(macOS)
import CoreGraphics
import Foundation
import Infra
import UserNotifications

/// O macOS dá as permissões ao app, e o Terminal tem outras. Por isso quem responde ao `scripts/diagnostico.sh` é o
/// próprio app, aberto com este argumento: ele escreve o que pode fazer e sai, sem ligar o agente.
///
/// O script procura este texto no programa para saber se a versão instalada o entende. Textos de até 15 letras não aparecem.
let argumentoDasPermissoes = "--conferir-permissoes"

@MainActor func conferirPermissoes() async {
    let avisos: String? = switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
    case .authorized, .provisional: nil
    case .notDetermined: "ainda não perguntei. Abra o app"
    default: "desligadas. Lembretes e avisos não aparecem. Ligue em Ajustes do Sistema › Notificações"
    }
    dizer("Notificações", avisos)
    let agenda: String? = switch AgendaDoMac.acesso() {
    case .liberado: nil
    case .naoPerguntado: "ainda não perguntei. Permita em Ajustes › Conexões"
    case .negado: "negada. Libere em Ajustes do Sistema › Privacidade e Segurança › Calendários"
    }
    dizer("Agenda", agenda)
    // Só confere: não faz o macOS perguntar.
    dizer("Tela", CGPreflightScreenCaptureAccess() ? nil : "não dada. Só faz falta para aprender com a tela. Libere ao ligar em Ajustes › Tela")
    // Sem o assistente, o app não abre essas pastas, e olhar já faria o macOS perguntar.
    guard let configuracao = try? Configuracao.carregar(), configuracao.assistente != nil, configuracao.sandbox else {
        return print("      Pastas: o assistente está desligado e não as abre")
    }
    for (nome, situacao) in PermissoesDoMac.pastas() {
        let problema: String? = switch situacao {
        case .liberada: nil
        case .negada: "negada. Libere em Ajustes do Sistema › Privacidade e Segurança › Arquivos e Pastas"
        case .ausente: "a pasta não existe"
        }
        dizer(nome, problema)
    }
}

/// Uma permissão negada é escolha sua, e não uma falha: o app segue sem aquilo.
private func dizer(_ nome: String, _ problema: String?) {
    print(problema.map { "      \(nome): \($0)" } ?? "ok    \(nome): permissão dada")
}
#endif
