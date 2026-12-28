#if os(macOS)
import Aplicacao
import AppKit
import Dominio
import Foundation
import Infra
import Observation

/// As contas e as chaves que o app usa. Confere, guarda no Keychain ou no config.json e avisa o `Painel` quando algo muda.
@MainActor @Observable
final class Conexoes {
    enum Servico: Hashable { case claude, chatgpt, gemini, github }

    enum Situacao: Hashable {
        case conferindo
        /// Com quem, como "ChatGPT plus".
        case ligado(String)
        case desligado
        case erro(String)

        var ligada: Bool { if case .ligado = self { true } else { false } }
    }

    private(set) var situacoes: [Servico: Situacao] = [:]
    /// Os que estão no meio de um pedido seu.
    private(set) var ocupados: Set<Servico> = []
    /// Por que o último pedido não deu certo. A situação continua sendo a de antes.
    private(set) var falhas: [Servico: String] = [:]

    private(set) var repositorios: [RepositorioDoGitHub] = []
    private(set) var escolhidos: [Repositorio] = []
    /// O que o token não lê em cada escolhido.
    private(set) var semAcesso: [Repositorio: [String]] = [:]

    private(set) var assistente = true
    private(set) var subagentes = false
    private(set) var gptNosSubagentes = false
    private(set) var erroAoGuardar: String?

    /// Os ajustes já prontos para usar. Nulo enquanto o app se prepara.
    var configuracao: Configuracao?
    /// Quem liga tudo de novo com os ajustes novos.
    var aoMudar: () -> Void = {}

    private var login: Task<Void, Never>?

    func situacao(_ servico: Servico) -> Situacao { situacoes[servico] ?? .conferindo }

    // MARK: Conferir

    /// O que está no disco. Rápido e sem perguntas do macOS.
    func ler() {
        do {
            let configuracao = try Configuracao.carregar()
            assistente = configuracao.assistente != nil
            subagentes = configuracao.subagentes != nil
            gptNosSubagentes = configuracao.subagentes?.comGPT ?? false
            escolhidos = configuracao.repositorios
            erroAoGuardar = nil
        } catch {
            erroAoGuardar = "\(error)"
        }
        situacoes[.gemini] = CofreDeToken.tem(.gemini) ? .ligado("Chave no Keychain") : .desligado
        if !CofreDeToken.tem(.github) { situacoes[.github] = .desligado }
    }

    /// Fala com cada serviço, sem enviar nenhum prompt.
    ///
    /// Em tarefas próprias: a tela recomeça quando o app acaba de se preparar, e um pedido cortado no meio apareceria como falta de conexão.
    func conferir() {
        ler()
        Task { await conferirClaude() }
        Task { await conferirChatGPT() }
        Task { await conferirGitHub() }
    }

    private func conferirClaude() async {
        guard let configuracao, !ocupados.contains(.claude) else { return }
        ocupados.insert(.claude)
        defer { ocupados.remove(.claude) }
        do {
            let conta = try await configuracao.comMotorAvulso { motor, pasta in try await motor.diagnosticar(pasta: pasta).conta }
            situacoes[.claude] = .ligado(conta)
        } catch {
            situacoes[.claude] = .erro(Self.texto(error))
        }
    }

    // MARK: ChatGPT

    private static let chaveDoChatGPT = "chatgptLigado:\(Configuracao.pasta.path)"

    /// Como estava na última vez. O app abre com isto, sem esperar o Codex responder.
    static var chatgptLigado: Bool { UserDefaults.standard.bool(forKey: chaveDoChatGPT) }

    func conferirChatGPT() async {
        guard let configuracao, !ocupados.contains(.chatgpt) else { return }
        guard let codex = configuracao.codex else { return anotarChatGPT(nil) }
        do {
            let plano = try await codex.conta()
            // Você pode ter começado a entrar enquanto ele respondia.
            if !ocupados.contains(.chatgpt) { anotarChatGPT(plano) }
        } catch {
            situacoes[.chatgpt] = .erro(Self.texto(error))
        }
    }

    private func anotarChatGPT(_ plano: String?) {
        situacoes[.chatgpt] = plano.map(Situacao.ligado) ?? .desligado
        guard (plano != nil) != Self.chatgptLigado else { return }
        UserDefaults.standard.set(plano != nil, forKey: Self.chaveDoChatGPT)
        aoMudar()
    }

    func entrarNoChatGPT() {
        pedir(.chatgpt) {
            guard var configuracao = self.configuracao else { return }
            if configuracao.codex == nil {
                try await Configuracao.instalarCodex()
                configuracao.acharCodex()
                self.configuracao = configuracao
            }
            guard let codex = configuracao.codex else { throw FonteIndisponivel("não achei o Codex, que faz o login do ChatGPT") }
            defer { NSApplication.shared.virParaFrente() }
            self.anotarChatGPT(try await codex.entrar { url in _ = await MainActor.run { NSWorkspace.shared.open(url) } })
        }
    }

    func cancelarLogin() { login?.cancel() }

    func sairDoChatGPT() {
        pedir(.chatgpt) {
            try await self.configuracao?.codex?.sair()
            self.anotarChatGPT(nil)
        }
    }

    // MARK: Gemini

    /// Verdadeiro se a chave serviu e foi guardada.
    func guardarGemini(_ colada: String) async -> Bool {
        let chave = CofreDeToken.limpar(colada)
        guard !chave.isEmpty else { return false }
        return await pedir(.gemini) {
            try await ChaveDoGemini.conferir(chave)
            try await CofreDeToken.guardar(chave, como: .gemini)
            // Vale já: o revisor lê a chave a cada uso.
            self.situacoes[.gemini] = .ligado("Chave no Keychain")
        }.value
    }

    func apagarGemini() {
        pedir(.gemini) {
            try await CofreDeToken.apagar(.gemini)
            self.situacoes[.gemini] = .desligado
        }
    }

    // MARK: GitHub

    func guardarGitHub(_ colado: String) async -> Bool {
        let token = CofreDeToken.limpar(colado)
        guard !token.isEmpty else { return false }
        let deu = await pedir(.github) {
            _ = try await ClienteGitHub(token: { token }).usuario()
            try await CofreDeToken.guardar(token, como: .github)
        }.value
        if deu {
            await conferirGitHub()
            if !escolhidos.isEmpty { aoMudar() }
        }
        return deu
    }

    func apagarGitHub() {
        pedir(.github) {
            try await CofreDeToken.apagar(.github)
            self.situacoes[.github] = .desligado
            self.repositorios = []
            self.semAcesso = [:]
        }
    }

    func conferirGitHub() async {
        guard CofreDeToken.tem(.github), !ocupados.contains(.github) else { return }
        ocupados.insert(.github)
        defer { ocupados.remove(.github) }
        do {
            // A leitura do Keychain pode esperar você responder ao macOS, e não pode travar a janela.
            let token = try await Task.detached { try CofreDeToken.github() }.value
            let github = ClienteGitHub(token: { token })
            async let usuario = github.usuario()
            async let lista = github.repositorios()
            (repositorios, situacoes[.github]) = try await (lista, .ligado(usuario))
            for escolhido in escolhidos { semAcesso[escolhido] = await github.semAcesso(em: escolhido) }
        } catch {
            situacoes[.github] = .erro(Self.texto(error))
        }
    }

    /// Liga ou desliga o agente num repositório.
    func alternar(_ repositorio: Repositorio) {
        let novos = escolhidos.contains(repositorio) ? escolhidos.filter { $0 != repositorio } : escolhidos + [repositorio]
        guard guardar({ try Configuracao.guardar(repositorios: novos) }) else { return }
        escolhidos = novos
        semAcesso[repositorio] = nil
        guard novos.contains(repositorio) else { return }
        Task {
            guard let token = try? await Task.detached(operation: { try CofreDeToken.github() }).value else { return }
            semAcesso[repositorio] = await ClienteGitHub(token: { token }).semAcesso(em: repositorio)
        }
    }

    // MARK: Botões

    func ligarAssistente(_ sim: Bool) { if guardar({ try Configuracao.guardar(assistente: sim) }) { assistente = sim } }
    func ligarSubagentes(_ sim: Bool) {
        if guardar({ try Configuracao.guardar(subagentes: sim) }) { ler() }
    }

    func incluirGPT(_ sim: Bool) { if guardar({ try Configuracao.guardar(gptNosSubagentes: sim) }) { gptNosSubagentes = sim } }

    private func guardar(_ operacao: () throws -> Void) -> Bool {
        do {
            try operacao()
            erroAoGuardar = nil
            aoMudar()
            return true
        } catch {
            erroAoGuardar = "Não guardei a mudança. \(error)"
            return false
        }
    }

    // MARK: Pedidos

    @discardableResult private func pedir(_ servico: Servico, _ operacao: @escaping @MainActor () async throws -> Void) -> Task<Bool, Never> {
        guard ocupados.insert(servico).inserted else { return Task { false } }
        falhas[servico] = nil
        let pedido = Task {
            var deu = false
            do {
                try await operacao()
                deu = true
            } catch is CancellationError {
            } catch {
                falhas[servico] = Self.texto(error)
            }
            ocupados.remove(servico)
            if servico == .chatgpt { login = nil }
            return deu
        }
        if servico == .chatgpt { login = Task { await withTaskCancellationHandler { _ = await pedido.value } onCancel: { pedido.cancel() } } }
        return pedido
    }

    private static func texto(_ erro: any Error) -> String {
        switch erro {
        case let erro as ErroGitHub where erro.status == 401: "O GitHub não aceitou este token. Ele pode ter vencido."
        case let erro as URLError: "Sem conexão: \(erro.localizedDescription)"
        case ErroDoMotor.precisaDeVoce(let motivo), ErroDoMotor.falhou(let motivo): motivo
        default: "\(erro)"
        }
    }
}
#endif
