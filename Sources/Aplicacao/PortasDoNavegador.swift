import Dominio
import Foundation

/// Identificador de uma aba no Chrome do assistente.
public struct AbaDoChrome: Hashable, Sendable {
    public let id: String

    public init(id: String) { self.id = id }
}

/// Resultado de uma navegação no Chrome do assistente.
public struct Navegacao: Hashable, Sendable {
    public struct Barrada: Hashable, Sendable {
        public let endereco: String
        public let motivo: String

        public init(endereco: String, motivo: String) {
            self.endereco = endereco
            self.motivo = motivo
        }
    }

    public let endereco: URL
    public let carregouNoPrazo: Bool
    /// Presente quando o `Fetch` barrou a página principal (por exemplo, redirecionamento para rede local ou `http`).
    public let barrada: Barrada?

    public init(endereco: URL, carregouNoPrazo: Bool = true, barrada: Barrada? = nil) {
        self.endereco = endereco
        self.carregouNoPrazo = carregouNoPrazo
        self.barrada = barrada
    }
}

/// Efeito observado depois de clicar, escrever, escolher ou enviar um formulário.
public struct Efeito: Hashable, Sendable {
    public enum Dialogo: Hashable, Sendable {
        case alertaFechado
        case confirmacaoAceita
        case confirmacaoCancelada
        case textoCancelado
    }

    public let endereco: URL
    public let mudouDeEndereco: Bool
    public let dialogo: Dialogo?
    /// Verdadeiro quando a ação disparou um download recusado ou uma escolha de arquivo cancelada.
    public let arquivoBarrado: Bool

    public init(endereco: URL, mudouDeEndereco: Bool = false, dialogo: Dialogo? = nil, arquivoBarrado: Bool = false) {
        self.endereco = endereco
        self.mudouDeEndereco = mudouDeEndereco
        self.dialogo = dialogo
        self.arquivoBarrado = arquivoBarrado
    }
}

/// Campos de login visíveis na página ativa, com a origem do quadro de cada um e da página principal.
public struct CamposDeLogin: Hashable, Sendable {
    public struct Campo: Hashable, Sendable {
        public let alvo: AlvoNaPagina
        public let origemDoQuadro: URL

        public init(alvo: AlvoNaPagina, origemDoQuadro: URL) {
            self.alvo = alvo
            self.origemDoQuadro = origemDoQuadro
        }
    }

    public let origemDaPagina: URL
    public let usuario: Campo?
    public let senha: Campo?
    public let enviar: AlvoNaPagina?

    public init(origemDaPagina: URL, usuario: Campo? = nil, senha: Campo? = nil, enviar: AlvoNaPagina? = nil) {
        self.origemDaPagina = origemDaPagina
        self.usuario = usuario
        self.senha = senha
        self.enviar = enviar
    }
}

/// Eventos assíncronos enviados pelo adaptador do Chrome ao `Piloto`.
public enum EventoDoChrome: Hashable, Sendable {
    case fechou
    case abaNova(origem: AbaDoChrome, nova: AbaDoChrome)
    case abaFechou(AbaDoChrome)
    case downloadRecusado(aba: AbaDoChrome)
    case escolhaDeArquivoCancelada(aba: AbaDoChrome)
    case dialogo(aba: AbaDoChrome, Efeito.Dialogo)
}

/// O macOS negou ou cancelou a leitura da senha no Keychain.
public struct SenhaNegada: Error, Hashable, CustomStringConvertible {
    public let description = "O macOS não liberou a senha. A pessoa precisa tocar em Permitir no aviso do Keychain."
    public init() {}
}

/// Porta que o `Piloto` usa para controlar o Chrome do assistente. Não conhece Conversa, Porteiro nem Login.
public protocol ControleDoChrome: Sendable {
    /// O Google Chrome está instalado.
    var instalado: Bool { get }
    /// Abre o Chrome se preciso. `reaberto` diz que o anterior tinha fechado ou caído.
    func abrirAba() async throws -> (aba: AbaDoChrome, reaberto: Bool)
    func fecharAba(_ aba: AbaDoChrome) async
    func navegar(_ aba: AbaDoChrome, para url: URL, prazo: Duration) async throws -> Navegacao
    func endereco(_ aba: AbaDoChrome) async throws -> URL
    func retratar(_ aba: AbaDoChrome) async throws -> RetratoDaPagina
    func clicar(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, confirmar: Bool) async throws -> Efeito
    func escrever(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, _ texto: String, enter: Bool, confirmar: Bool) async throws -> Efeito
    func escolher(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, opcao: String) async throws -> Efeito
    func rolar(_ aba: AbaDoChrome, ate alvo: AlvoNaPagina?, paraBaixo: Bool) async throws
    /// Os campos de usuário e de senha visíveis, com a origem do quadro de cada um e a da página principal.
    func camposDeLogin(_ aba: AbaDoChrome) async throws -> CamposDeLogin?
    /// Confere no próprio quadro, num mundo isolado, que o campo é de senha, que o quadro é https e que o Site é `site`.
    /// Só então foca o campo e escreve. Lança sem escrever se algo não bate.
    func escreverSenha(_ aba: AbaDoChrome, _ campo: AlvoNaPagina, _ senha: Senha, site: String) async throws
    func enviarLogin(_ aba: AbaDoChrome, _ campos: CamposDeLogin) async throws -> Efeito
    func trazerParaFrente(_ aba: AbaDoChrome) async
    func encerrar() async
    /// Abas novas, abas fechadas, o Chrome que fechou, downloads recusados, escolhas de arquivo canceladas e diálogos.
    var eventos: AsyncStream<EventoDoChrome> { get }
}

/// Porta que guarda os Logins (no Keychain na Infra, em memória nos testes).
public protocol ArquivoDeLogins: Sendable {
    /// Sem ler as senhas: o macOS não pergunta nada.
    func listar() throws -> [Login]
    /// Pode mostrar o aviso do Keychain. Lança `SenhaNegada` se a pessoa não permitir.
    func senha(de id: Login.ID) throws -> Senha
    /// `senha` nula mantém a guardada.
    func salvar(_ login: Login, senha: Senha?) throws
    func apagar(_ id: Login.ID) throws
}
