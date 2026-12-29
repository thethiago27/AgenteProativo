import Foundation

/// Percebe quando um e-mail faz um pedido que espera resposta, em português ou inglês.
public enum PedidoNoEmail {
    private static let frases: [String] = [
        // Português
        "poderia", "pode me", "pode enviar", "pode mandar", "pode confirmar", "pode verificar", "pode revisar",
        "pode passar", "pode responder", "aguardo", "aguardando", "no aguardo", "orcamento", "por favor",
        "favor enviar", "favor confirmar", "gentileza", "preciso de", "precisamos de", "preciso que",
        "consegue", "me envie", "me mande", "me avise", "me retorne", "solicito", "gostaria de",
        "fico no aguardo", "assim que possivel", "quando puder",
        // Inglês
        "could you", "would you", "can you", "please", "looking forward", "let me know", "get back to me",
        "awaiting", "quote", "estimate", "follow up", "following up", "kindly", "send me", "please confirm",
        "need your", "waiting for", "waiting on",
    ]

    private static let expressao: NSRegularExpression = {
        let alternativas = frases.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return try! NSRegularExpression(pattern: #"(?<![a-z0-9])(?:\#(alternativas))(?![a-z0-9])"#)
    }()

    public static func tem(_ corpo: String) -> Bool {
        if corpo.contains("?") { return true }
        let simples = normalizar(corpo)
        guard !simples.isEmpty else { return false }
        return expressao.firstMatch(in: simples, range: NSRange(simples.startIndex..., in: simples)) != nil
    }

    fileprivate static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

/// Percebe quando o título de um compromisso marca uma data a cumprir.
public enum PalavrasDePrazo {
    private static let palavras: [String] = [
        // Português
        "entrega", "prazo", "vencimento", "vence", "limite", "fechamento", "submissao",
        "envio", "apresentacao", "lancamento", "pagamento", "renovacao",
        // Inglês
        "deadline", "due", "delivery", "submission", "milestone", "cutoff", "expiry", "expiration",
    ]

    private static let expressao: NSRegularExpression = {
        let alternativas = palavras.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return try! NSRegularExpression(pattern: #"(?<![a-z0-9])(?:\#(alternativas))(?![a-z0-9])"#)
    }()

    public static func tem(_ titulo: String) -> Bool {
        let simples = PedidoNoEmail.normalizar(titulo)
        guard !simples.isEmpty else { return false }
        return expressao.firstMatch(in: simples, range: NSRange(simples.startIndex..., in: simples)) != nil
    }
}

/// Uma conversa de e-mail reconstruída a partir dos trechos do índice.
public struct ConversaDeEmail: Hashable, Sendable {
    public struct Mensagem: Hashable, Sendable {
        public let data: Date
        public let daPessoa: Bool
        public let pedido: Bool
        /// Só o nome de quem enviou, sem endereço de e-mail.
        public let de: String
        /// Só para reconhecer quem respondeu. Não vai para o Livro nem para um modelo.
        public let endereco: String?
        public let assunto: String

        public init(data: Date, daPessoa: Bool, pedido: Bool, de: String, endereco: String? = nil, assunto: String) {
            self.data = data
            self.daPessoa = daPessoa
            self.pedido = pedido
            self.de = de
            self.endereco = endereco
            self.assunto = assunto
        }
    }

    public let origem: String
    /// Da mais antiga para a mais nova.
    public let mensagens: [Mensagem]

    public init(origem: String, mensagens: [Mensagem]) {
        self.origem = origem
        self.mensagens = mensagens.sorted {
            ($0.data, $0.daPessoa ? 1 : 0, $0.de, $0.assunto, $0.pedido ? 1 : 0)
                < ($1.data, $1.daPessoa ? 1 : 0, $1.de, $1.assunto, $1.pedido ? 1 : 0)
        }
    }

    private struct ChaveDeMensagem: Hashable {
        let data: Date
        let daPessoa: Bool
        let assunto: String
    }

    /// Um e-mail longo vira vários trechos: vale o primeiro de cada mensagem. A ordem da entrada não importa.
    public static func agrupar(_ trechos: [Trecho]) -> [ConversaDeEmail] {
        var porOrigem: [String: [ChaveDeMensagem: Trecho]] = [:]
        for trecho in trechos where trecho.tipo == .email && !trecho.origem.isEmpty {
            let daPessoa = ehDaPessoa(trecho)
            let chave = ChaveDeMensagem(data: trecho.data, daPessoa: daPessoa, assunto: trecho.titulo)
            if let atual = porOrigem[trecho.origem]?[chave] {
                if vemAntes(trecho, que: atual) { porOrigem[trecho.origem, default: [:]][chave] = trecho }
            } else {
                porOrigem[trecho.origem, default: [:]][chave] = trecho
            }
        }

        return porOrigem.keys.sorted().map { origem in
            let mensagens = (porOrigem[origem]?.values ?? [:].values).map { trecho -> Mensagem in
                let (de, corpo) = separarCabecalho(trecho.texto)
                return Mensagem(
                    data: trecho.data, daPessoa: ehDaPessoa(trecho), pedido: PedidoNoEmail.tem(corpo),
                    de: nomeDoRemetente(de), endereco: enderecoDeEmail(de), assunto: trecho.titulo
                )
            }
            return ConversaDeEmail(origem: origem, mensagens: mensagens)
        }
    }

    private static func ehDaPessoa(_ trecho: Trecho) -> Bool {
        trecho.etiquetas.contains { DocumentoMarkdown.iguais($0, "e-mail enviado") }
    }

    /// O primeiro trecho de um e-mail fatiado começa com o cabeçalho `De:`. Em empate, desempata pelo texto para não depender da ordem.
    private static func vemAntes(_ um: Trecho, que outro: Trecho) -> Bool {
        let umTemCabecalho = comecaComCabecalho(um.texto)
        let outroTemCabecalho = comecaComCabecalho(outro.texto)
        if umTemCabecalho != outroTemCabecalho { return umTemCabecalho }
        return um.texto < outro.texto
    }

    private static func comecaComCabecalho(_ texto: String) -> Bool {
        let primeira = texto.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return primeira.lowercased().hasPrefix("de:")
    }

    /// Separa as linhas de cabeçalho (`De:`, `Para:`) do corpo do e-mail.
    static func separarCabecalho(_ texto: String) -> (de: String, corpo: String) {
        let linhas = texto.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var de = ""
        var indice = 0
        while indice < linhas.count {
            let linha = linhas[indice].trimmingCharacters(in: .whitespaces)
            let minuscula = linha.lowercased()
            if minuscula.hasPrefix("de:") {
                de = String(linha.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                indice += 1
            } else if minuscula.hasPrefix("para:") || minuscula.hasPrefix("cc:") {
                indice += 1
            } else if linha.isEmpty, indice > 0 {
                indice += 1
                break
            } else {
                break
            }
        }
        return (de, linhas[indice...].joined(separator: "\n"))
    }

    /// `maria@ex.com`, de `Maria <maria@ex.com>` ou do endereço sozinho. Nulo se só houver um nome.
    public static func enderecoDeEmail(_ texto: String) -> String? {
        texto.firstMatch(of: /[^\s<>"',;:()]+@[^\s<>"',;:()]+/).map { $0.0.lowercased() }
    }

    /// Extrai só o nome de quem enviou, descartando o endereço de e-mail.
    static func nomeDoRemetente(_ remetente: String) -> String {
        var texto = remetente.trimmingCharacters(in: .whitespacesAndNewlines)
        if let abre = texto.firstIndex(of: "<") {
            let antes = String(texto[..<abre]).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
            if !antes.isEmpty { return antes }
            texto = String(texto[texto.index(after: abre)...])
            if let fecha = texto.firstIndex(of: ">") { texto = String(texto[..<fecha]) }
        }
        if let arroba = texto.firstIndex(of: "@") {
            texto = String(texto[..<arroba])
        }
        return texto.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
    }
}

/// Um PR em rascunho aberto pelo Agente, para o Vigia conferir o estado no GitHub.
public struct PullRequestDoAgente: Hashable, Sendable {
    public let registro: Registro.ID
    public let repositorio: Repositorio
    public let numero: Int
    public let titulo: String
    public let url: String
    public let criadoEm: Date

    public init(registro: Registro.ID, repositorio: Repositorio, numero: Int, titulo: String, url: String, criadoEm: Date) {
        self.registro = registro
        self.repositorio = repositorio
        self.numero = numero
        self.titulo = titulo
        self.url = url
        self.criadoEm = criadoEm
    }
}

/// Como está um PR do Agente no GitHub.
public struct EstadoDoPR: Hashable, Sendable {
    public enum Situacao: String, Codable, Sendable { case aberto, aceito, fechado }

    public let registro: Registro.ID
    public let repositorio: Repositorio
    public let numero: Int
    public let titulo: String
    public let url: String
    public let criadoEm: Date
    public let situacao: Situacao
    public let branch: String
    public let rascunho: Bool

    public init(
        registro: Registro.ID, repositorio: Repositorio, numero: Int, titulo: String, url: String,
        criadoEm: Date, situacao: Situacao, branch: String = "", rascunho: Bool = true
    ) {
        self.registro = registro
        self.repositorio = repositorio
        self.numero = numero
        self.titulo = titulo
        self.url = url
        self.criadoEm = criadoEm
        self.situacao = situacao
        self.branch = branch
        self.rascunho = rascunho
    }
}

/// Um PR aberto no GitHub que espera a revisão da pessoa.
public struct PRPedido: Hashable, Sendable {
    public let repositorio: Repositorio
    public let numero: Int
    public let titulo: String
    public let url: String
    public let autor: String
    public let criadoEm: Date

    public init(repositorio: Repositorio, numero: Int, titulo: String, url: String, autor: String, criadoEm: Date) {
        self.repositorio = repositorio
        self.numero = numero
        self.titulo = titulo
        self.url = url
        self.autor = autor
        self.criadoEm = criadoEm
    }
}

/// O que o Vigia leu de uma fonte para atualizar as Pendências dela.
public enum LeituraDoVigia: Sendable {
    case emails([ConversaDeEmail], seguimentoEmDias: Int)
    case agenda([Compromisso], horizonte: DateInterval)
    case github(doAgente: [EstadoDoPR], revisoes: [PRPedido])
}

/// O que mudou numa sincronização do Vigia.
public struct BalancoDaSincronizacao: Hashable, Sendable {
    public var abertas: [Pendencia]
    public var fechadas: [Pendencia]
    public var descartadas: [Pendencia]

    public init(abertas: [Pendencia] = [], fechadas: [Pendencia] = [], descartadas: [Pendencia] = []) {
        self.abertas = abertas
        self.fechadas = fechadas
        self.descartadas = descartadas
    }
}

// MARK: Sincronização

extension Pendencias {
    /// Aplica a leitura de uma fonte do Vigia, sem mexer nas Pendências das outras fontes.
    public mutating func sincronizar(_ leitura: LeituraDoVigia, em agora: Date) -> BalancoDaSincronizacao {
        switch leitura {
        case .emails(let conversas, let seguimentoEmDias):
            return sincronizarEmails(conversas, seguimentoEmDias: max(1, seguimentoEmDias), em: agora)
        case .agenda(let compromissos, let horizonte):
            return sincronizarAgenda(compromissos, horizonte: horizonte, em: agora)
        case .github(let doAgente, let revisoes):
            return sincronizarGitHub(doAgente: doAgente, revisoes: revisoes, em: agora)
        }
    }

    private mutating func sincronizarEmails(
        _ conversas: [ConversaDeEmail], seguimentoEmDias: Int, em agora: Date
    ) -> BalancoDaSincronizacao {
        var balanco = BalancoDaSincronizacao()
        let minimo = TimeInterval(seguimentoEmDias) * 86_400
        let maximo: TimeInterval = 30 * 86_400

        for conversa in conversas.sorted(by: { $0.origem < $1.origem }) {
            let mensagens = conversa.mensagens
            guard !mensagens.isEmpty else { continue }
            let prefixo = "email:\(conversa.origem)@"

            var continuaAberta = false
            for indice in itens.indices where itens[indice].situacao == .aberta && (itens[indice].chave?.hasPrefix(prefixo) == true) {
                let desde = itens[indice].desde
                let maisNovas = mensagens.filter { $0.data > desde }
                if itens[indice].tipo == .meDevem {
                    if maisNovas.contains(where: { !$0.daPessoa }) {
                        itens[indice].situacao = .feita
                        itens[indice].concluida = agora
                        itens[indice].esperarAte = nil
                        itens[indice].motivo = "chegou resposta"
                        itens[indice].procedencia.mudado = agora
                        balanco.fechadas.append(itens[indice])
                    } else {
                        if let cobranca = maisNovas.last(where: \.daPessoa) { itens[indice].cobrada = cobranca.data }
                        continuaAberta = true
                    }
                } else if itens[indice].tipo == .euDevo {
                    if maisNovas.contains(where: \.daPessoa) {
                        itens[indice].situacao = .feita
                        itens[indice].concluida = agora
                        itens[indice].esperarAte = nil
                        itens[indice].motivo = "você respondeu"
                        itens[indice].procedencia.mudado = agora
                        balanco.fechadas.append(itens[indice])
                    } else {
                        if let cobranca = maisNovas.last(where: { !$0.daPessoa }) { itens[indice].cobrada = cobranca.data }
                        continuaAberta = true
                    }
                } else {
                    continuaAberta = true
                }
            }
            if continuaAberta { continue }

            guard let ultima = mensagens.last else { continue }
            let espera = agora.timeIntervalSince(ultima.data)
            guard espera >= minimo, espera <= maximo, ultima.pedido else { continue }

            let tipo: Pendencia.Tipo
            let titulo: String
            let pessoas: [String]
            let assunto = ultima.assunto.isEmpty ? "e-mail" : ultima.assunto

            if ultima.daPessoa {
                tipo = .meDevem
                titulo = "Resposta sobre \"\(assunto)\""
                let outros = mensagens.filter { !$0.daPessoa && !$0.de.isEmpty }.map(\.de)
                pessoas = Array(outros.reversed())
            } else if mensagens.contains(where: \.daPessoa) {
                tipo = .euDevo
                titulo = "Responder \"\(assunto)\""
                pessoas = ultima.de.isEmpty ? [] : [ultima.de]
            } else {
                continue
            }

            let chave = "\(prefixo)\(Int(ultima.data.timeIntervalSince1970))"
            let nova = Pendencia(
                tipo: tipo, titulo: titulo, detalhe: "", pessoas: pessoas, projeto: nil, prazo: nil,
                desde: ultima.data, situacao: .aberta, chave: chave, pessoal: true,
                procedencia: Procedencia(origem: .vigia(chave: chave), registrado: agora, confianca: .media)
            )
            if let aberta = abrir(nova) { balanco.abertas.append(aberta) }
        }
        return balanco
    }

    private mutating func sincronizarAgenda(
        _ compromissos: [Compromisso], horizonte: DateInterval, em agora: Date
    ) -> BalancoDaSincronizacao {
        var balanco = BalancoDaSincronizacao()
        var chavesAtivas: Set<String> = []
        let ordenados = compromissos.sorted { ($0.inicio, $0.titulo) < ($1.inicio, $1.titulo) }

        for compromisso in ordenados {
            guard compromisso.inicio >= horizonte.start, compromisso.inicio <= horizonte.end else { continue }
            guard PalavrasDePrazo.tem(compromisso.titulo) else { continue }
            let chave = Self.chaveDaAgenda(compromisso)
            chavesAtivas.insert(chave)

            let nova = Pendencia(
                tipo: .prazo, titulo: compromisso.titulo, detalhe: compromisso.notas, pessoas: compromisso.participantes,
                projeto: nil, prazo: compromisso.inicio, desde: agora, situacao: .aberta, chave: chave, pessoal: true,
                procedencia: Procedencia(origem: .vigia(chave: chave), registrado: agora, confianca: .media)
            )
            if let aberta = abrir(nova) { balanco.abertas.append(aberta) }
        }

        for indice in itens.indices {
            let item = itens[indice]
            guard item.situacao == .aberta, item.tipo == .prazo, let chave = item.chave, chave.hasPrefix("agenda:") else { continue }
            guard let prazo = item.prazo, prazo > agora, prazo >= horizonte.start, prazo <= horizonte.end else { continue }
            guard !chavesAtivas.contains(chave) else { continue }
            itens[indice].situacao = .descartada
            itens[indice].esperarAte = nil
            itens[indice].motivo = "saiu da agenda"
            itens[indice].procedencia.mudado = agora
            balanco.descartadas.append(itens[indice])
        }
        return balanco
    }

    private mutating func sincronizarGitHub(
        doAgente: [EstadoDoPR], revisoes: [PRPedido], em agora: Date
    ) -> BalancoDaSincronizacao {
        var balanco = BalancoDaSincronizacao()
        var chavesAbertas: Set<String> = []

        for pr in doAgente.sorted(by: { $0.url < $1.url }) {
            let chave = "pr:\(pr.url)"
            switch pr.situacao {
            case .aberto:
                chavesAbertas.insert(chave)
                let nova = Pendencia(
                    tipo: .revisao, titulo: "Revisar PR #\(pr.numero): \(pr.titulo)",
                    detalhe: "PR em rascunho aberto pelo agente em \(pr.repositorio).",
                    pessoas: [], projeto: pr.repositorio.description, prazo: nil, desde: pr.criadoEm,
                    situacao: .aberta, chave: chave, pessoal: false,
                    procedencia: Procedencia(origem: .vigia(chave: chave), registrado: agora, confianca: .media)
                )
                if let aberta = abrir(nova) { balanco.abertas.append(aberta) }
            case .aceito, .fechado:
                let motivo = pr.situacao == .aceito ? "PR aceito" : "PR fechado"
                for indice in itens.indices where itens[indice].situacao == .aberta && itens[indice].chave == chave {
                    itens[indice].situacao = .feita
                    itens[indice].concluida = agora
                    itens[indice].esperarAte = nil
                    itens[indice].motivo = motivo
                    itens[indice].procedencia.mudado = agora
                    balanco.fechadas.append(itens[indice])
                }
            }
        }

        for pr in revisoes.sorted(by: { $0.url < $1.url }) {
            let chave = "pr:\(pr.url)"
            chavesAbertas.insert(chave)
            let nova = Pendencia(
                tipo: .revisao, titulo: "Revisar PR #\(pr.numero): \(pr.titulo)",
                detalhe: pr.autor.isEmpty ? "Revisão pedida em \(pr.repositorio)." : "Revisão pedida por \(pr.autor) em \(pr.repositorio).",
                pessoas: pr.autor.isEmpty ? [] : [pr.autor], projeto: pr.repositorio.description, prazo: nil, desde: pr.criadoEm,
                situacao: .aberta, chave: chave, pessoal: false,
                procedencia: Procedencia(origem: .vigia(chave: chave), registrado: agora, confianca: .media)
            )
            if let aberta = abrir(nova) { balanco.abertas.append(aberta) }
        }

        for indice in itens.indices {
            let item = itens[indice]
            guard item.situacao == .aberta, item.tipo == .revisao, let chave = item.chave, chave.hasPrefix("pr:") else { continue }
            guard !chavesAbertas.contains(chave) else { continue }
            itens[indice].situacao = .feita
            itens[indice].concluida = agora
            itens[indice].esperarAte = nil
            itens[indice].motivo = "revisado ou fechado"
            itens[indice].procedencia.mudado = agora
            balanco.fechadas.append(itens[indice])
        }
        return balanco
    }

    public static func chaveDaAgenda(_ compromisso: Compromisso) -> String {
        let dia = compromisso.inicio.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        return "agenda:\(dia):\(Preparacoes.serie(compromisso.titulo))"
    }
}
