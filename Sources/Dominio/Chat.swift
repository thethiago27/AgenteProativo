import Foundation

/// De onde saiu algo que o Claude citou. O trecho em si não é guardado: o índice já o tem.
public struct Fonte: Codable, Hashable, Identifiable, Sendable {
    /// Único na conversa inteira.
    public private(set) var numero: Int
    public let tipo: TipoDeTrecho
    public let titulo: String
    public let escopo: String
    public let data: Date
    public let origem: String

    public var id: Int { numero }

    public init(numero: Int, trecho: Trecho) {
        self.numero = numero
        tipo = trecho.tipo
        titulo = trecho.titulo
        escopo = trecho.escopo
        data = trecho.data
        origem = trecho.origem
    }

    func com(numero: Int) -> Fonte {
        var outra = self
        outra.numero = numero
        return outra
    }
}

/// Uma tarefa que o Claude sugeriu numa conversa. Não faz nada até você confirmar.
public struct Proposta: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, Sendable {
        case aguardando, criada, descartada
    }

    /// O título vira a mensagem do commit e o título do PR.
    public static let maximoDoTitulo = 120
    public static let maximoDasInstrucoes = 8_000

    public let id: UUID
    public let repositorio: Repositorio
    public var titulo: String
    public var instrucoes: String
    public var situacao = Situacao.aguardando

    /// Nulo se faltar algo ou passar do tamanho.
    public init?(id: UUID = UUID(), repositorio: Repositorio, titulo: String, instrucoes: String) {
        let titulo = titulo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let instrucoes = instrucoes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !titulo.isEmpty, titulo.count <= Self.maximoDoTitulo, !instrucoes.isEmpty, instrucoes.count <= Self.maximoDasInstrucoes
        else { return nil }
        self.id = id
        self.repositorio = repositorio
        self.titulo = titulo
        self.instrucoes = instrucoes
    }

    /// O mesmo para a mesma proposta: confirmar duas vezes não cria duas tarefas.
    public var evento: Evento {
        let id = "pedido:\(id.uuidString)"
        return Evento(
            id: id, assunto: id, repositorio: repositorio, tipo: .pedido, titulo: titulo, detalhe: instrucoes, url: "", autorConfiavel: true
        )
    }
}

/// Uma rotina que nasceu numa conversa: já criada, com Desfazer, ou esperando você confirmar.
public struct CartaoDeRotina: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, Sendable {
        case aguardando, criada, descartada, desfeita
    }

    /// Como foi proposta. O que você mudar depois fica só na aba Rotinas.
    public var rotina: Rotina
    /// Por que ela pergunta antes. Nulo quando o revisor viu que você pediu.
    public let motivo: String?
    public var situacao: Situacao
    /// Dados do Acompanhamento quando `rotina.tipo == .acompanhamento`. Opcionais para abrir conversas antigas.
    public var alvo: AlvoDeAcompanhamento?
    public var criterio: Criterio?
    public var pedeAnalise: Bool?
    public var bloqueios: [String]?
    public var pendentes: [String]?
    /// Metadados de Sugestão de rotina editável (Req 22). Opcionais para abrir conversas antigas.
    public var justificativa: String?
    public var fonteDaSugestao: String?
    public var deConteudoDeFora: Bool?
    public var padraoChave: String?

    public var id: UUID { rotina.id }

    public init(
        rotina: Rotina, motivo: String?, situacao: Situacao,
        alvo: AlvoDeAcompanhamento? = nil, criterio: Criterio? = nil, pedeAnalise: Bool? = nil,
        bloqueios: [String]? = nil, pendentes: [String]? = nil,
        justificativa: String? = nil, fonteDaSugestao: String? = nil,
        deConteudoDeFora: Bool? = nil, padraoChave: String? = nil
    ) {
        self.rotina = rotina
        self.motivo = motivo
        self.situacao = situacao
        self.alvo = alvo
        self.criterio = criterio
        self.pedeAnalise = pedeAnalise
        self.bloqueios = bloqueios
        self.pendentes = pendentes
        self.justificativa = justificativa
        self.fonteDaSugestao = fonteDaSugestao
        self.deConteudoDeFora = deConteudoDeFora
        self.padraoChave = padraoChave
    }
}

/// Um plano com etapas verificáveis proposto numa conversa. Nada começa até a pessoa confirmar (Req 19.2).
public struct CartaoDePlano: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, Sendable {
        case aguardando, criado, descartado
    }

    public var id: UUID { plano.id }
    public var plano: Plano
    public var situacao: Situacao

    public init(plano: Plano, situacao: Situacao = .aguardando) {
        self.plano = plano
        self.situacao = situacao
    }
}

/// Uma delegação para um especialista com escopo explícito e custo de duas sessões (Req 25.3).
public struct CartaoDeDelegacao: Codable, Hashable, Identifiable, Sendable {
    public enum Situacao: String, Codable, Sendable {
        case aguardando, iniciada, concluida, descartada
    }

    public let id: UUID
    public let especialista: String
    public let pergunta: String
    public var ferramentas: [FerramentaDeLeitura]
    public var projetos: [Repositorio]
    public var projetosExcluidos: [Repositorio]
    public var custoEmSessoes: Int
    public var exigeProjeto: Bool
    public var situacao: Situacao
    public var motivoDeReconfirmacao: String?
    public var relatorioAssuntoId: UUID?

    public init(
        id: UUID = UUID(), especialista: String, pergunta: String,
        ferramentas: [FerramentaDeLeitura], projetos: [Repositorio], projetosExcluidos: [Repositorio],
        custoEmSessoes: Int = 2, exigeProjeto: Bool = false, situacao: Situacao = .aguardando,
        motivoDeReconfirmacao: String? = nil, relatorioAssuntoId: UUID? = nil
    ) {
        self.id = id
        self.especialista = especialista
        self.pergunta = pergunta
        self.ferramentas = ferramentas
        self.projetos = projetos
        self.projetosExcluidos = projetosExcluidos
        self.custoEmSessoes = custoEmSessoes
        self.exigeProjeto = exigeProjeto
        self.situacao = situacao
        self.motivoDeReconfirmacao = motivoDeReconfirmacao
        self.relatorioAssuntoId = relatorioAssuntoId
    }
}

public struct Mensagem: Codable, Hashable, Identifiable, Sendable {
    public enum Autor: String, Codable, Sendable {
        case voce, claude
    }

    public let id: UUID
    public let autor: Autor
    public var texto: String
    public let quando: Date
    /// As que o texto cita.
    public var fontes: [Fonte] = []
    public var propostas: [Proposta] = []
    /// Por que a resposta não chegou ao fim. Nulo quando chegou.
    public var aviso: String?
    /// O que o assistente anotou no perfil depois desta resposta. Opcional para abrir conversas de versões antigas.
    public var anotacoes: [Perfil.Anotacao]?
    /// Opcional para abrir conversas de versões antigas.
    public var rotinas: [CartaoDeRotina]?
    /// O que o assistente mudou no Livro de pendências nesta resposta. Opcional para abrir conversas antigas.
    public var pendencias: [MudancaNaPendencia]?
    /// É um Item do Feed: o texto saiu de páginas escritas por terceiros, e uma sessão nova o recebe como dado. Opcional para abrir
    /// conversas antigas.
    public var doFeed: Bool?
    /// Um Aviso do app que ainda não apareceu na tela. Nulo nas outras mensagens e nas conversas de antes.
    public var naoVista: Bool?
    /// Identificação da Entrega de um Acompanhamento, para evitar duplicação ao reabrir (Req 6.4, 6.5).
    public var entregaId: UUID?
    /// Cartões de plano esperando confirmação ou já criados (Req 19.2). Opcional para abrir conversas antigas.
    public var planos: [CartaoDePlano]?
    /// Cartões de delegação esperando confirmação ou concluídos (Req 25.3). Opcional para abrir conversas antigas.
    public var delegacoes: [CartaoDeDelegacao]?
    /// Relatório estruturado de um Especialista com suas divergências (Req 25.11–25.13).
    public var relatorio: Relatorio?
    /// Resoluções escolhidas pela pessoa por ID de afirmação divergente (Req 25.13).
    public var resolucoesDeDivergencia: [UUID: String]?
    /// Hipóteses anotadas nesta resposta, cada uma com Desfazer. Opcional para abrir conversas antigas.
    public var hipoteses: [NotaDeHipotese]?
    /// Cartões de hipótese esperando a pessoa ou já decididos. Opcional para abrir conversas antigas.
    public var cartoesDeHipotese: [CartaoDeHipotese]?

    public init(id: UUID = UUID(), autor: Autor, texto: String, quando: Date) {
        self.id = id
        self.autor = autor
        self.texto = texto
        self.quando = quando
    }
}

public struct Chat: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let criado: Date
    /// A rotina que avisa aqui. Nula nas conversas que você começou, e opcional para abrir as de versões antigas.
    public let rotina: Rotina.ID?
    /// O título de uma conversa que não começou por você.
    public var nome: String?
    public var mensagens: [Mensagem] = []
    /// O Claude já recebeu e-mail ou agenda aqui, e isso não volta atrás. Não tranca nada: só faz a memória tratar o que
    /// sair daqui como pessoal.
    public private(set) var leuPessoal = false
    /// Um texto da internet parecia dar ordens ao Claude, e isso não volta atrás. Não tranca nada: o Lapidador deixa a
    /// conversa de fora. Opcional para abrir conversas de versões antigas.
    public private(set) var leuSuspeito: Bool?
    /// Quantas fontes já foram numeradas.
    public private(set) var numeradas = 0

    public init(id: UUID = UUID(), criado: Date, rotina: Rotina.ID? = nil) {
        self.id = id
        self.criado = criado
        self.rotina = rotina
    }

    public var atualizado: Date { mensagens.last?.quando ?? criado }

    public var titulo: String {
        let linha = (nome ?? mensagens.first?.texto)?.split(whereSeparator: \.isNewline).first ?? "Nova conversa"
        return linha.count > 60 ? linha.prefix(60) + "…" : String(linha)
    }

    /// Rotina, se tem `rotina`; Item, se a primeira mensagem é do Feed; Chamada, se tem `nome`; senão, a pessoa.
    public var origem: OrigemDoAssunto {
        if rotina != nil { return .rotina }
        if primeira?.doFeed == true { return .item }
        if nome != nil { return .chamada }
        return .pessoa
    }

    public var suspeito: Bool { leuSuspeito == true }

    /// Pessoal ou suspeito.
    public var marcado: Bool { leuPessoal || suspeito }

    public var primeira: Mensagem? { mensagens.first }

    /// Tira o `naoVista` das mensagens pedidas. Falso quando nada mudou.
    public mutating func marcarVistos(_ ids: Set<Mensagem.ID>) -> Bool {
        var mudou = false
        for indice in mensagens.indices where ids.contains(mensagens[indice].id) && mensagens[indice].naoVista == true {
            mensagens[indice].naoVista = nil
            mudou = true
        }
        return mudou
    }

    public mutating func marcarPessoal() { leuPessoal = true }
    public mutating func marcarSuspeito() { leuSuspeito = true }

    public mutating func numerar(_ achados: [Achado]) -> [Fonte] {
        let primeiro = numeradas + 1
        numeradas += achados.count
        return achados.enumerated().map { Fonte(numero: primeiro + $0, trecho: $1.trecho) }
    }

    /// Para um texto que foi escrito em outra sessão: as fontes dele ganham os próximos números desta conversa.
    public mutating func renumerar(_ texto: String, _ fontes: [Fonte]) -> (texto: String, fontes: [Fonte]) {
        var novos: [Int: Int] = [:]
        let renumeradas = fontes.map { fonte in
            numeradas += 1
            novos[fonte.numero] = numeradas
            return fonte.com(numero: numeradas)
        }
        return (Citacoes.trocar(novos, em: texto), renumeradas)
    }
}

public enum Citacoes {
    private static let expressao = try! NSRegularExpression(pattern: #"\[(\d{1,5}(?:\s*[,;]\s*\d{1,5})*)\]"#)

    /// Os números citados como `[2]` ou `[2, 5]`.
    public static func em(_ texto: String) -> Set<Int> {
        let achados = expressao.matches(in: texto, range: NSRange(texto.startIndex..., in: texto))
        return Set(achados.flatMap { achado in
            Range(achado.range(at: 1), in: texto).map { texto[$0].split { !$0.isNumber }.compactMap { Int($0) } } ?? []
        })
    }

    /// Troca os números das citações. O que não está em `numeros` fica como veio.
    public static func trocar(_ numeros: [Int: Int], em texto: String) -> String {
        mudar(texto) { $0.replacing(/\d+/) { numero in Int(numero.output).flatMap { numeros[$0] }.map(String.init) ?? String(numero.output) } }
    }

    public static func tirar(de texto: String) -> String { mudar(texto) { _ in "" } }

    private static func mudar(_ texto: String, _ mudanca: (String) -> String) -> String {
        var novo = texto
        // De trás para a frente: o que ainda falta trocar continua no mesmo lugar.
        for achado in expressao.matches(in: texto, range: NSRange(texto.startIndex..., in: texto)).reversed() {
            if let faixa = Range(achado.range, in: novo) { novo.replaceSubrange(faixa, with: mudanca(String(novo[faixa]))) }
        }
        return novo
    }
}
