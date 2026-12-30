import Dominio
import Foundation

public protocol FonteDeEventos: Sendable {
    func buscar() async throws -> [Evento]
}

public protocol Triador: Sendable {
    func triar(_ evento: Evento) async throws -> Triagem
}

public struct Tarefa: Sendable {
    public let instrucoes: String
    public let pasta: URL
    /// Nulo usa as ferramentas de código do motor. Vazio não dá nenhuma: só pensar e responder.
    public let ferramentas: [String]?
    /// Nulo usa o modelo configurado no motor.
    public let modelo: String?
    public let esforco: Esforco?
    /// Investiga e revisa, mas não muda nada na pasta.
    public let somenteLeitura: Bool
    /// Quem ele pode despachar. Só o agente principal tem uma.
    public let equipe: Equipe?
    /// Falso não deixa cópia da conversa em `~/.claude/projects`. Uma sessão sem ferramentas nunca deixa.
    public let guardarSessao: Bool
    /// Nulo usa o do motor: grava só na pasta da tarefa e alcança só os domínios do `config.json`.
    public let sandbox: SandboxDaSessao?
    /// O projeto em que ela trabalha, para achar as Lições dele. Nulo quando não é de um só.
    public let repositorio: Repositorio?

    public init(
        instrucoes: String, pasta: URL, ferramentas: [String]? = nil, modelo: String? = nil, esforco: Esforco? = nil,
        somenteLeitura: Bool = false, equipe: Equipe? = nil, guardarSessao: Bool = true, sandbox: SandboxDaSessao? = nil,
        repositorio: Repositorio? = nil
    ) {
        self.instrucoes = instrucoes
        self.pasta = pasta
        self.ferramentas = ferramentas
        self.modelo = modelo
        self.esforco = esforco
        self.somenteLeitura = somenteLeitura
        self.equipe = equipe
        self.guardarSessao = guardarSessao
        self.sandbox = sandbox
        self.repositorio = repositorio
    }
}

/// O sandbox de uma sessão que mexe fora da pasta dela. Ele limita só os comandos do Terminal: ler e editar arquivos
/// passa pelo `autorizar`.
public struct SandboxDaSessao: Hashable, Sendable {
    /// Onde os comandos gravam, além da pasta da sessão.
    public var gravaveis: [String]
    /// Onde nenhum comando grava, mesmo dentro das graváveis. Aceita `~`.
    public var semEscrita: [String]
    /// Os únicos domínios que os comandos alcançam.
    public var dominios: [String]
    /// Um comando pode pedir para rodar sem o sandbox. O pedido chega ao `autorizar` como `Acao.comandoForaDoSandbox`.
    public var podeSair: Bool

    public init(gravaveis: [String] = [], semEscrita: [String] = [], dominios: [String] = [], podeSair: Bool = false) {
        self.gravaveis = gravaveis
        self.semEscrita = semEscrita
        self.dominios = dominios
        self.podeSair = podeSair
    }
}

/// Quem pensa e mexe no código: o Claude via ACP ou o GPT via Codex. Trocar por API é escrever outro adaptador.
public protocol MotorDeAgente: Sendable {
    /// Devolve o resumo escrito pelo agente. `autorizar` é consultado a cada ferramenta que pede permissão.
    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String
}

/// Um motor que roda o modelo que a tarefa pedir.
public protocol MotorDeSubagentes: MotorDeAgente {
    /// Dos modelos pedidos, os que dá para usar agora. Vazio sem login ou com o plano no teto.
    func livres(_ modelos: [String]) async -> [String]
}

/// O que chega enquanto o Claude responde numa conversa.
public enum Novidade: Hashable, Sendable {
    case texto(String)
    /// Está usando uma ferramenta, pelo nome curto. `titulo` é o que ela faz, como "Read ~/Downloads". Chega de novo
    /// quando o título fica completo.
    case ferramenta(String, titulo: String? = nil)
}

/// A sessão não existe mais: o processo caiu ou foi encerrado. Abra outra e conte de novo o que foi dito.
public struct SessaoPerdida: Error, Hashable, CustomStringConvertible {
    public let description = "O Claude caiu. Mande de novo."
    public init() {}
}

/// O que uma conversa alcança além das ferramentas do app: arquivos e Terminal do Mac.
public struct Alcance: Sendable {
    /// Do Claude Code, como `Read` e `Bash`. As da internet ficam de fora: quem abre páginas é o app.
    public var nativas: [String]
    public var sandbox: SandboxDaSessao?
    /// Consultado a cada ferramenta nativa que pede permissão.
    public var autorizar: @Sendable (Acao) async -> Bool

    public init(nativas: [String], sandbox: SandboxDaSessao?, autorizar: @escaping @Sendable (Acao) async -> Bool) {
        self.nativas = nativas
        self.sandbox = sandbox
        self.autorizar = autorizar
    }
}

/// O tamanho do contexto que o adaptador informou num `usage_update`.
public struct UsoDoContexto: Hashable, Sendable {
    public let usados: Int
    /// O `size` do `usage_update`, quando veio.
    public let tamanho: Int?

    public init(usados: Int, tamanho: Int? = nil) {
        self.usados = usados
        self.tamanho = tamanho
    }
}

/// Uma conversa de várias mensagens. O modelo só alcança as ferramentas entregues ao abrir.
public protocol MotorDeConversa: Sendable {
    /// Devolve o id da sessão, que vale até `fechar` ou `encerrar`. Sem `alcance`, só as ferramentas do app.
    /// A conversa nunca fica guardada no Claude Code: pode ter e-mail, e o app já guarda a dele.
    func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String
    /// Volta quando a resposta termina. Cancelar a tarefa interrompe a resposta, e a sessão continua valendo.
    func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws
    func fechar(_ sessao: String) async
    /// Solta o processo. Todas as sessões se perdem.
    func encerrar() async
    /// O último `usage_update` da Sessão. Nulo quando o Adaptador não mandou nenhum.
    func contexto(_ sessao: String) async -> UsoDoContexto?
}

extension MotorDeConversa {
    public func contexto(_ sessao: String) async -> UsoDoContexto? { nil }
}

/// O pedido que o Claude manda para `mudar_pendencia`.
public struct PedidoDePendencia: Hashable, Sendable {
    public enum Acao: String, Codable, Sendable { case abrir, concluir, adiar, descartar }

    public let acao: Acao
    /// Código curto (`P1`…) ou UUID, nas ações `concluir`, `adiar` e `descartar`.
    public let id: String?
    public let tipo: Pendencia.Tipo?
    public let titulo: String?
    public let detalhe: String?
    public let prazo: Date?
    public let pessoas: [String]
    public let projeto: String?
    public let ate: Date?
    public let motivo: String?

    public init(
        acao: Acao, id: String? = nil, tipo: Pendencia.Tipo? = nil, titulo: String? = nil, detalhe: String? = nil,
        prazo: Date? = nil, pessoas: [String] = [], projeto: String? = nil, ate: Date? = nil, motivo: String? = nil
    ) {
        self.acao = acao
        self.id = id
        self.tipo = tipo
        self.titulo = titulo
        self.detalhe = detalhe
        self.prazo = prazo
        self.pessoas = pessoas
        self.projeto = projeto
        self.ate = ate
        self.motivo = motivo
    }
}

/// O pedido que o Claude manda para `acompanhar`.
public struct PedidoDeAcompanhamento: Hashable, Sendable {
    public let tipo: String
    public let alvo: String
    public let titulo: String?
    public let cron: String?
    public let fim: Date?
    public let pedeAnalise: Bool
    public let trecho: String?
    public let produto: String?
    public let variante: String?
    public let moeda: String?
    public let limiteEmCentavos: Int?
    public let conta: String?
    public let participante: String?
    public let calendario: String?
    public let ocorrencia: Date?

    public init(
        tipo: String, alvo: String, titulo: String? = nil, cron: String? = nil, fim: Date? = nil,
        pedeAnalise: Bool = false, trecho: String? = nil, produto: String? = nil, variante: String? = nil,
        moeda: String? = nil, limiteEmCentavos: Int? = nil, conta: String? = nil,
        participante: String? = nil, calendario: String? = nil, ocorrencia: Date? = nil
    ) {
        self.tipo = tipo
        self.alvo = alvo
        self.titulo = titulo
        self.cron = cron
        self.fim = fim
        self.pedeAnalise = pedeAnalise
        self.trecho = trecho
        self.produto = produto
        self.variante = variante
        self.moeda = moeda
        self.limiteEmCentavos = limiteEmCentavos
        self.conta = conta
        self.participante = participante
        self.calendario = calendario
        self.ocorrencia = ocorrencia
    }
}

/// Uma etapa pedida pelo Claude na ferramenta `planejar`.
public struct PedidoDeEtapa: Hashable, Sendable {
    public let codigo: String
    public let repositorio: String
    public let resultadoEsperado: String
    public let criterios: [CriterioDeAceite]
    public let dependeDe: [String]
    public let orcamentoDeTentativas: Int

    public init(
        codigo: String, repositorio: String, resultadoEsperado: String,
        criterios: [CriterioDeAceite], dependeDe: [String] = [], orcamentoDeTentativas: Int = 2
    ) {
        self.codigo = codigo
        self.repositorio = repositorio
        self.resultadoEsperado = resultadoEsperado
        self.criterios = criterios
        self.dependeDe = dependeDe
        self.orcamentoDeTentativas = orcamentoDeTentativas
    }
}

/// O pedido que o Claude manda para `planejar`.
public struct PedidoDePlano: Hashable, Sendable {
    public let objetivo: String
    public let etapas: [PedidoDeEtapa]

    public init(objetivo: String, etapas: [PedidoDeEtapa]) {
        self.objetivo = objetivo
        self.etapas = etapas
    }
}

/// O que o Claude pode fazer numa conversa. O texto devolvido é o que ele lê; um erro também.
public protocol FerramentasDoChat: Sendable {
    /// O que esta conversa alcança além de consultar a memória. Cada uma acrescenta ferramentas.
    var capacidades: Set<CapacidadeDoChat> { get }
    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String
    /// Só com `.pessoal`.
    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String
    /// Só com `.agente`.
    func verAgente() async throws -> String
    /// Só com `.tarefas`.
    func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String
    /// Só com `.mac`.
    func moverParaLixeira(_ caminhos: [String]) async throws -> String
    /// Só com `.pesquisa`.
    func pesquisar(_ consulta: String) async throws -> String
    /// Só com `.paginas`.
    func abrirPagina(_ endereco: String) async throws -> String
    /// Só com `.navegador`.
    func navegar(_ endereco: String) async throws -> String
    func verPagina(parte: Int) async throws -> String
    func agirNaPagina(_ acoes: [AcaoNaPagina]) async throws -> String
    func usarLogin(_ nome: String?) async throws -> String
    func pedirControle(_ motivo: String) async throws -> String
    /// Só com `.rotinas`.
    func criarRotina(_ pedido: PedidoDeRotina) async throws -> String
    /// Só com `.acompanhar`.
    func acompanhar(_ pedido: PedidoDeAcompanhamento) async throws -> String
    /// Só com `.planejar`.
    func planejar(_ pedido: PedidoDePlano) async throws -> String
    /// Só com `.delegar`.
    func delegar(_ pedido: PedidoDeDelegacao) async throws -> String
    /// Só com `.pendencias`.
    func verPendencias(pessoais: Bool) async throws -> String
    /// Só com `.mudarPendencias`.
    func mudarPendencia(_ pedido: PedidoDePendencia) async throws -> String
    /// Só com `.agenda`.
    func usarAgenda(_ pedido: PedidoNaAgenda) async throws -> String
    /// Só com `.avisos`, como a de baixo.
    func avisar(_ titulo: String, _ mensagem: String) async throws -> String
    func avisar(_ titulo: String, _ mensagem: String, assunto: String?) async throws -> String
    /// Com `.avisos` ou `.feed`.
    func nadaNovo(_ motivo: String) async throws -> String
    /// Só com `.feed`.
    func publicarNoFeed(_ proposta: PropostaDeItem) async throws -> String
    /// Só com `.espaco`. `terminar` pede também `.visita`.
    func usarEspaco(_ pedido: PedidoNoEspaco) async throws -> String
    /// Só com `.assuntos`.
    func verAssunto(_ codigo: String) async throws -> String
    /// Só com `.investigar`.
    func investigar(_ pedido: PedidoDeInvestigacao) async throws -> String
    /// Só com `.hipoteses`.
    func registrarHipotese(_ pedido: PedidoDeHipotese) async throws -> String
    /// Só com `.simular`.
    func simular(_ pedido: PedidoDeSimulacao) async throws -> String
    /// Quantos caracteres a ferramenta acabou de devolver ao Claude, para a Estimativa. Sem efeito por padrão.
    func entregou(_ caracteres: Int) async
}

public enum CapacidadeDoChat: Hashable, Sendable, CaseIterable {
    /// Consultar os e-mails e a agenda no índice.
    case pessoal
    /// Ver o que o agente dos repositórios faz.
    case agente
    /// Propor uma tarefa para o agente, num cartão.
    case tarefas
    /// Arquivos e Terminal do Mac, com a Lixeira.
    case mac
    /// Pesquisar na internet. Precisa do login do ChatGPT.
    case pesquisa
    /// Abrir páginas da internet.
    case paginas
    /// Chrome próprio do assistente (navegar, ver_pagina, agir_na_pagina, usar_login, pedir_controle).
    case navegador
    /// Agendar lembretes, alertas e pesquisas.
    case rotinas
    /// Criar acompanhamentos em código sem gastar o plano a cada verificação.
    case acompanhar
    /// Propor Planos com etapas verificáveis e confirmação explícita.
    case planejar
    /// Delegar análises somente leitura a um Perfil de especialista.
    case delegar
    /// Consultar o Livro de pendências (somente leitura).
    case pendencias
    /// Abrir, concluir, adiar ou descartar Pendências pelo chat.
    case mudarPendencias
    /// Ver, criar, mudar e apagar eventos no Calendário do Mac.
    case agenda
    /// Terminar com um aviso ou com nada. Só numa sessão que roda sozinha.
    case avisos
    /// Pôr Itens no Feed ou terminar sem nada. Só numa Curadoria, que não tem `.pessoal` nem `.agente`.
    case feed
    /// Ler outro Assunto da Conversa central pelo código do Índice de assuntos. Só nas Sessões dos Assuntos.
    case assuntos
    /// As oito Ferramentas de investigação.
    case investigar
    /// `registrar_hipotese` e o Cartão de hipótese. Só nas Sessões dos Assuntos.
    case hipoteses
    /// `simular_acao`. Só nas Sessões dos Assuntos.
    case simular
    /// Ver e construir no Espaço.
    case espaco
    /// Terminar uma Visita ao Espaço com um relato. Só numa sessão que roda sozinha.
    case visita
}

/// O pedido de uma Ferramenta de investigação, já conferido por quem leu os argumentos.
public enum PedidoDeInvestigacao: Hashable, Sendable {
    case decisoes(pergunta: String?, projeto: String?, periodo: DateInterval?, pessoais: Bool, limite: Int)
    case validar(hipotese: String, pessoais: Bool, limite: Int)
    case contradicoes(projeto: String?, tema: String?, pessoais: Bool, limite: Int)
    case relacoes(alvo: String, pessoais: Bool, limite: Int)
    case esforco(descricao: String, projeto: String?, pessoais: Bool, limite: Int)
    case resultado(pr: String?, repositorio: String?, pergunta: String?)
    case retomada(descricao: String?, projeto: String?, dias: Int, pessoais: Bool)
    case bloqueios(objetivo: String?, projeto: String?, pessoais: Bool)

    public var pessoais: Bool {
        switch self {
        case .decisoes(_, _, _, let pessoais, _), .validar(_, let pessoais, _), .contradicoes(_, _, let pessoais, _),
             .relacoes(_, let pessoais, _), .esforco(_, _, let pessoais, _), .retomada(_, _, _, let pessoais),
             .bloqueios(_, _, let pessoais):
            pessoais
        case .resultado:
            false
        }
    }
}

public struct PedidoDeHipotese: Hashable, Sendable {
    public let texto: String
    public let comoConfirmar: String
    public let projeto: String?
    public let pessoas: [String]

    public init(texto: String, comoConfirmar: String = "", projeto: String? = nil, pessoas: [String] = []) {
        self.texto = texto
        self.comoConfirmar = comoConfirmar
        self.projeto = projeto
        self.pessoas = pessoas
    }
}

/// A ação que `simular_acao` mostra sem fazer.
public enum PedidoDeSimulacao: Hashable, Sendable {
    case comando(String)
    case editar([String])
    case lixeira([String])
    case pagina(String)
    case navegar(String)
    case evento(MudancaNaAgenda.Tipo, codigo: String?, daquiEmDiante: Bool)
    case pendencia(PedidoDePendencia.Acao, codigo: String)
    case rotina(PedidoDeRotina)
    case tarefa(repositorio: String, titulo: String?)
}

public struct FerramentaIndisponivel: Error, CustomStringConvertible {
    public let description = "Esta ferramenta não está ligada nesta conversa."
    public init() {}
}

extension FerramentasDoChat {
    public var capacidades: Set<CapacidadeDoChat> { [.pessoal, .agente, .tarefas] }
    public func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String { throw FerramentaIndisponivel() }
    public func moverParaLixeira(_ caminhos: [String]) async throws -> String { throw FerramentaIndisponivel() }
    public func pesquisar(_ consulta: String) async throws -> String { throw FerramentaIndisponivel() }
    public func abrirPagina(_ endereco: String) async throws -> String { throw FerramentaIndisponivel() }
    public func navegar(_ endereco: String) async throws -> String { throw FerramentaIndisponivel() }
    public func verPagina(parte: Int) async throws -> String { throw FerramentaIndisponivel() }
    public func agirNaPagina(_ acoes: [AcaoNaPagina]) async throws -> String { throw FerramentaIndisponivel() }
    public func usarLogin(_ nome: String?) async throws -> String { throw FerramentaIndisponivel() }
    public func pedirControle(_ motivo: String) async throws -> String { throw FerramentaIndisponivel() }
    public func criarRotina(_ pedido: PedidoDeRotina) async throws -> String { throw FerramentaIndisponivel() }
    public func acompanhar(_ pedido: PedidoDeAcompanhamento) async throws -> String { throw FerramentaIndisponivel() }
    public func planejar(_ pedido: PedidoDePlano) async throws -> String { throw FerramentaIndisponivel() }
    public func investigar(_ pedido: PedidoDeInvestigacao) async throws -> String { throw FerramentaIndisponivel() }
    public func registrarHipotese(_ pedido: PedidoDeHipotese) async throws -> String { throw FerramentaIndisponivel() }
    public func simular(_ pedido: PedidoDeSimulacao) async throws -> String { throw FerramentaIndisponivel() }
    public func delegar(_ pedido: PedidoDeDelegacao) async throws -> String { throw FerramentaIndisponivel() }
    public func verPendencias(pessoais: Bool) async throws -> String { throw FerramentaIndisponivel() }
    public func mudarPendencia(_ pedido: PedidoDePendencia) async throws -> String { throw FerramentaIndisponivel() }
    public func usarAgenda(_ pedido: PedidoNaAgenda) async throws -> String { throw FerramentaIndisponivel() }
    public func avisar(_ titulo: String, _ mensagem: String) async throws -> String { throw FerramentaIndisponivel() }
    public func avisar(_ titulo: String, _ mensagem: String, assunto: String?) async throws -> String { try await avisar(titulo, mensagem) }
    public func nadaNovo(_ motivo: String) async throws -> String { throw FerramentaIndisponivel() }
    public func publicarNoFeed(_ proposta: PropostaDeItem) async throws -> String { throw FerramentaIndisponivel() }
    public func usarEspaco(_ pedido: PedidoNoEspaco) async throws -> String { throw FerramentaIndisponivel() }
    public func verAssunto(_ codigo: String) async throws -> String { throw FerramentaIndisponivel() }
    public func entregou(_ caracteres: Int) async {}
}

public struct Parecer: Hashable, Sendable {
    public let modelo: String
    /// De 0 a 1.
    public let confianca: Double
    /// De 1 a 4, na mesma escala de `ModeloDeSubagente.faixa`.
    public let dificuldade: Int

    public init(modelo: String, confianca: Double, dificuldade: Int) {
        self.modelo = modelo
        self.confianca = confianca
        self.dificuldade = dificuldade
    }
}

/// Opina sobre o melhor modelo para uma subtarefa. Só pode receber o papel e o resumo dela.
public protocol DecisorDeModelo: Sendable {
    func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer
}

public enum ErroDoMotor: Error, Equatable, CustomStringConvertible {
    /// O plano chegou no teto. Tentar de novo depois da data.
    case limiteDoPlano(ate: Date?)
    /// Só uma pessoa resolve: login, configuração. Pausa o agente.
    case precisaDeVoce(String)
    case falhou(String)

    public var description: String {
        switch self {
        case .limiteDoPlano: "O plano chegou no teto configurado."
        case .precisaDeVoce(let motivo), .falhou(let motivo): motivo
        }
    }
}

/// Cópia descartável do repositório onde uma tarefa acontece.
public struct Bancada: Hashable, Sendable {
    public let raiz: URL
    public let pasta: URL
    public let base: String
    public let branch: String

    public init(raiz: URL, pasta: URL, base: String, branch: String) {
        self.raiz = raiz
        self.pasta = pasta
        self.base = base
        self.branch = branch
    }
}

public protocol Oficina: Sendable {
    func preparar(_ evento: Evento) async throws -> Bancada
    func arquivosAlterados(em bancada: Bancada) async throws -> [String]
    func publicar(_ bancada: Bancada, evento: Evento, resumo: String) async throws -> PullRequest
    func descartar(_ bancada: Bancada) async
    func desfazer(_ pullRequest: PullRequest, em repositorio: Repositorio) async throws
}

/// Erros de bloqueio de publicação/recuperação de PR de Etapa que não admitem fallback publicado nem retentativa automática (Req 20.14–20.16).
public enum ErroDePublicacaoDeEtapa: Error, Hashable, CustomStringConvertible, Sendable {
    public static let marcadorDeBloqueio = "[bloqueio-publicacao]"

    case rascunhoRecusado(String)
    case recuperacaoAmbigua(String)
    case prPublicado(numero: Int)
    case consultaIncompleta(String)
    case prIncompativel(String)
    /// O trabalho das etapas anteriores não se junta sozinho ao branch principal.
    case conflitoDeOrigem(String)

    public var description: String {
        switch self {
        case .rascunhoRecusado(let m): "\(Self.marcadorDeBloqueio) \(m)"
        case .recuperacaoAmbigua(let m): "\(Self.marcadorDeBloqueio) \(m)"
        case .prPublicado(let n): "\(Self.marcadorDeBloqueio) PR #\(n) está publicado em vez de rascunho."
        case .consultaIncompleta(let m): "\(Self.marcadorDeBloqueio) \(m)"
        case .prIncompativel(let m): "\(Self.marcadorDeBloqueio) \(m)"
        case .conflitoDeOrigem(let m): "\(Self.marcadorDeBloqueio) \(m)"
        }
    }
}

public struct Pedido: Hashable, Identifiable, Sendable {
    public enum Tipo: Hashable, Sendable {
        case permissao
        case controle(site: String)
    }

    public let id: UUID
    /// O da tarefa. Nulo quando quem pede é o assistente, numa conversa.
    public let repositorio: Repositorio?
    /// A conversa em que o pedido aparece, como um cartão.
    public let conversa: Chat.ID?
    /// O título da tarefa ou da conversa.
    public let tarefa: String
    public let acao: String
    public let motivo: String
    /// O subagente que pediu. Nulo quando é o agente principal.
    public let quem: String?
    public let tipo: Tipo
    /// Nulo usa o prazo padrão da fila (5 minutos). No controle, 10 minutos.
    public let prazo: Duration?

    public init(
        id: UUID = UUID(), repositorio: Repositorio? = nil, conversa: Chat.ID? = nil, tarefa: String, acao: String, motivo: String,
        quem: String? = nil, tipo: Tipo = .permissao, prazo: Duration? = nil
    ) {
        self.id = id
        self.repositorio = repositorio
        self.conversa = conversa
        self.tarefa = tarefa
        self.acao = acao
        self.motivo = motivo
        self.quem = quem
        self.tipo = tipo
        self.prazo = prazo
    }
}

public enum Resposta: Sendable {
    case aprovado, recusado, semResposta
}

public protocol Aprovador: Sendable {
    /// Sempre volta. Sem resposta no prazo, o agente segue por outro caminho.
    func pedir(_ pedido: Pedido) async -> Resposta
}

public protocol Memoria: Sendable {
    func carregar() throws -> Estado
    func salvar(_ estado: Estado) throws
}
