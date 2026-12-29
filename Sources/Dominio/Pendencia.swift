import Foundation

/// Algo que termina: o que a pessoa ficou de fazer, o que ficaram de entregar a ela, um prazo ou um PR esperando por ela.
public struct Pendencia: Codable, Hashable, Identifiable, Sendable {
    public enum Tipo: String, Codable, CaseIterable, Sendable {
        case euDevo, meDevem, prazo, revisao

        public var titulo: String {
            switch self {
            case .euDevo: "Eu devo"
            case .meDevem: "Me devem"
            case .prazo: "Prazo"
            case .revisao: "Revisão"
            }
        }
    }

    public enum Situacao: String, Codable, Sendable {
        case sugerida, aberta, feita, descartada
    }

    public static let maximoDoTitulo = 160
    public static let maximoDoDetalhe = 1_000
    public static let maximoDePessoas = 6

    public let id: UUID
    public var tipo: Tipo
    /// Uma linha, até 160 caracteres.
    public var titulo: String
    /// Até 1.000 caracteres.
    public var detalhe: String
    /// Só nomes, até 6.
    public var pessoas: [String]
    /// Repositório `dono/repo`.
    public var projeto: String?
    public var prazo: Date?
    /// Começo da espera: a mensagem que pediu, o pedido na conversa ou a abertura do PR.
    public var desde: Date
    public var situacao: Situacao
    public var esperarAte: Date?
    public var concluida: Date?
    public var motivo: String?
    /// Chave de origem, só do Vigia. Garante que a mesma fonte não abre duas nem reabre uma descartada.
    public var chave: String?
    public var pessoal: Bool
    public var procedencia: Procedencia
    /// A última vez em que o mesmo lado escreveu de novo enquanto a Pendência esperava resposta.
    public var cobrada: Date?

    public init(
        id: UUID = UUID(), tipo: Tipo, titulo: String, detalhe: String = "", pessoas: [String] = [],
        projeto: String? = nil, prazo: Date? = nil, desde: Date, situacao: Situacao = .aberta,
        esperarAte: Date? = nil, concluida: Date? = nil, motivo: String? = nil, chave: String? = nil,
        pessoal: Bool = false, procedencia: Procedencia, cobrada: Date? = nil
    ) {
        self.id = id
        self.tipo = tipo
        self.titulo = titulo
        self.detalhe = detalhe
        self.pessoas = pessoas
        self.projeto = projeto
        self.prazo = prazo
        self.desde = desde
        self.situacao = situacao
        self.esperarAte = esperarAte
        self.concluida = concluida
        self.motivo = motivo
        self.chave = chave
        self.pessoal = pessoal
        self.procedencia = procedencia
        self.cobrada = cobrada
    }

    /// Remove links completos, marcas de bloco, comentários HTML e segredos, e corta no teto.
    static func limparTexto(_ texto: String, maximo: Int, umaLinha: Bool) -> String {
        var atual = texto
        while true {
            let novo = DocumentoMarkdown.removerMarcasDeBloco(DocumentoMarkdown.removerComentariosHTML(Links.soSite(atual)))
            if novo == atual { break }
            atual = novo
        }
        atual = Segredos.ocultar(atual)
        if umaLinha {
            atual = DocumentoMarkdown.emUmaLinha(atual)
        } else {
            atual = atual.replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if atual.count > maximo {
            atual = maximo >= 2 ? String(atual.prefix(maximo - 1)) + "…" : String(atual.prefix(maximo))
            let estabilizado = Segredos.ocultar(Links.soSite(atual))
            if estabilizado != atual {
                atual = estabilizado.count <= maximo ? estabilizado : String(estabilizado.prefix(maximo))
            }
        }
        return atual
    }

    static func limparPessoas(_ lista: [String], maximo: Int = maximoDePessoas) -> [String] {
        var vistas: Set<String> = []
        var resultado: [String] = []
        for item in lista {
            let nome = limparTexto(item, maximo: 80, umaLinha: true)
            guard !nome.isEmpty else { continue }
            let chave = nome.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR")).lowercased()
            guard vistas.insert(chave).inserted else { continue }
            resultado.append(nome)
            if resultado.count == maximo { break }
        }
        return resultado
    }

    static func limparProjeto(_ projeto: String?) -> String? {
        guard let projeto = projeto?.trimmingCharacters(in: .whitespacesAndNewlines), !projeto.isEmpty else { return nil }
        return Repositorio(projeto)?.description
    }

    /// A mesma Pendência, limpa e dentro dos tetos. Nulo se o título ficou vazio.
    func saneada() -> Pendencia? {
        let tituloLimpo = Self.limparTexto(titulo, maximo: Self.maximoDoTitulo, umaLinha: true)
        guard !tituloLimpo.isEmpty else { return nil }
        var copia = self
        copia.titulo = tituloLimpo
        copia.detalhe = Self.limparTexto(detalhe, maximo: Self.maximoDoDetalhe, umaLinha: false)
        copia.pessoas = Self.limparPessoas(pessoas)
        copia.projeto = Self.limparProjeto(projeto)
        copia.motivo = motivo.map { Self.limparTexto($0, maximo: 200, umaLinha: true) }.flatMap { $0.isEmpty ? nil : $0 }
        if copia.situacao == .feita {
            copia.concluida = copia.concluida ?? copia.procedencia.mudado ?? copia.procedencia.registrado
            copia.esperarAte = nil
        } else {
            copia.concluida = nil
            if copia.situacao != .aberta { copia.esperarAte = nil }
        }
        return copia
    }
}

/// Uma ação da pessoa (ou do Assistente) sobre uma Pendência.
public enum AcaoNaPendencia: Hashable, Sendable {
    case confirmar
    case concluir(motivo: String?)
    case adiar(ate: Date)
    case descartar(motivo: String?)
    case reabrir
    case editar(titulo: String, detalhe: String, prazo: Date?)
}

/// O que uma operação mudou numa Pendência, guardado na mensagem da conversa para oferecer Desfazer.
public struct MudancaNaPendencia: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    /// Nulo quando a Pendência foi aberta agora.
    public let antes: Pendencia?
    public let depois: Pendencia
    public var desfeita: Bool

    public init(id: UUID = UUID(), antes: Pendencia?, depois: Pendencia, desfeita: Bool = false) {
        self.id = id
        self.antes = antes
        self.depois = depois
        self.desfeita = desfeita
    }
}

/// A Situação da Pendência não permite essa ação, ou a Pendência não existe.
public struct TransicaoInvalida: Error, Hashable, CustomStringConvertible, Sendable {
    public let description: String

    public init(_ motivo: String) { description = motivo }
}

/// Os grupos da aba Pendências, na ordem em que aparecem.
public struct GruposDePendencias: Hashable, Sendable {
    public let paraConfirmar: [Pendencia]
    public let atrasadas: [Pendencia]
    public let hoje: [Pendencia]
    public let esperandoResposta: [Pendencia]
    public let proximas: [Pendencia]
    public let feitasRecentes: [Pendencia]

    public init(
        paraConfirmar: [Pendencia] = [], atrasadas: [Pendencia] = [], hoje: [Pendencia] = [],
        esperandoResposta: [Pendencia] = [], proximas: [Pendencia] = [], feitasRecentes: [Pendencia] = []
    ) {
        self.paraConfirmar = paraConfirmar
        self.atrasadas = atrasadas
        self.hoje = hoje
        self.esperandoResposta = esperandoResposta
        self.proximas = proximas
        self.feitasRecentes = feitasRecentes
    }

    public var todos: [Pendencia] {
        paraConfirmar + atrasadas + hoje + esperandoResposta + proximas + feitasRecentes
    }
}

/// O conteúdo do `conhecimento/pendencias.json`.
public struct Pendencias: Codable, Hashable, Sendable {
    public static let diasParaPodar = 90
    public static let diasDeFeitasRecentes = 7

    /// Liga o Vigia. Nasce ligado, mas só roda com o assistente ligado.
    public var acompanhar = true
    public internal(set) var itens: [Pendencia]
    /// Estado da última conferência válida e motivo de falha por fonte do Vigia (Req 23.9). Opcional para abrir arquivos antigos.
    public var fontesDoVigia: [String: EstadoDaFonte]?
    /// Último estado lido de cada PR do Agente (Req 23.10). Opcional para abrir arquivos antigos.
    public var prsDoAgente: [EstadoDePRDoAgente]?

    public init(
        acompanhar: Bool = true, itens: [Pendencia] = [],
        fontesDoVigia: [String: EstadoDaFonte]? = nil, prsDoAgente: [EstadoDePRDoAgente]? = nil
    ) {
        self.acompanhar = acompanhar
        self.itens = itens
        self.fontesDoVigia = fontesDoVigia
        self.prsDoAgente = prsDoAgente
    }

    /// Limpa links e segredos e corta nos tetos. Nulo quando a Chave de origem já existe ou o título ficou vazio.
    @discardableResult
    public mutating func abrir(_ nova: Pendencia) -> Pendencia? {
        if let chave = nova.chave, itens.contains(where: { $0.chave == chave }) { return nil }
        guard let limpa = nova.saneada() else { return nil }
        itens.append(limpa)
        return limpa
    }

    /// Aplica uma ação seguindo a tabela de transições. Lança `TransicaoInvalida` sem mudar nada quando não é permitida.
    public mutating func aplicar(_ acao: AcaoNaPendencia, em id: Pendencia.ID, agora: Date) throws(TransicaoInvalida) -> (antes: Pendencia, depois: Pendencia) {
        guard let indice = itens.firstIndex(where: { $0.id == id }) else {
            throw TransicaoInvalida("Pendência não encontrada.")
        }
        let antes = itens[indice]
        var depois = antes

        switch (antes.situacao, acao) {
        case (.sugerida, .confirmar):
            depois.situacao = .aberta
            depois.concluida = nil
            depois.procedencia.confianca = .alta
            depois.procedencia.confirmado = agora

        case (.sugerida, .descartar(let motivo)), (.aberta, .descartar(let motivo)):
            depois.situacao = .descartada
            depois.concluida = nil
            depois.esperarAte = nil
            depois.motivo = motivo.map { Pendencia.limparTexto($0, maximo: 200, umaLinha: true) }.flatMap { $0.isEmpty ? nil : $0 }
            depois.procedencia.mudado = agora

        case (.sugerida, .editar(let titulo, let detalhe, let prazo)), (.aberta, .editar(let titulo, let detalhe, let prazo)):
            let tituloLimpo = Pendencia.limparTexto(titulo, maximo: Pendencia.maximoDoTitulo, umaLinha: true)
            guard !tituloLimpo.isEmpty else { throw TransicaoInvalida("O título da pendência não pode ficar vazio.") }
            depois.situacao = .aberta
            depois.concluida = nil
            depois.titulo = tituloLimpo
            depois.detalhe = Pendencia.limparTexto(detalhe, maximo: Pendencia.maximoDoDetalhe, umaLinha: false)
            depois.prazo = prazo
            depois.procedencia.origem = .voce
            depois.procedencia.confianca = .alta
            depois.procedencia.mudado = agora
            if antes.situacao == .sugerida { depois.procedencia.confirmado = agora }

        case (.aberta, .concluir(let motivo)):
            depois.situacao = .feita
            depois.concluida = agora
            depois.esperarAte = nil
            depois.motivo = motivo.map { Pendencia.limparTexto($0, maximo: 200, umaLinha: true) }.flatMap { $0.isEmpty ? nil : $0 }
            depois.procedencia.mudado = agora

        case (.aberta, .adiar(let ate)):
            depois.esperarAte = ate
            depois.procedencia.mudado = agora

        case (.feita, .reabrir), (.descartada, .reabrir):
            depois.situacao = .aberta
            depois.concluida = nil
            depois.esperarAte = nil
            depois.motivo = nil
            depois.procedencia.mudado = agora

        default:
            throw TransicaoInvalida("Não dá para fazer essa ação com a pendência \(antes.situacao.rawValue).")
        }

        itens[indice] = depois
        return (antes, depois)
    }

    /// Volta atrás uma abertura ou mudança, desde que a Pendência continue exatamente como a mudança deixou.
    @discardableResult
    public mutating func restaurar(antes: Pendencia?, depois: Pendencia) -> Bool {
        guard let indice = itens.firstIndex(where: { $0.id == depois.id }), itens[indice] == depois else { return false }
        if let antes {
            itens[indice] = antes
        } else {
            itens.remove(at: indice)
        }
        return true
    }

    /// Abertas e não adiadas para depois de `agora`.
    public func visiveis(em agora: Date) -> [Pendencia] {
        itens.filter { $0.situacao == .aberta && ($0.esperarAte.map { $0 <= agora } ?? true) }
    }

    /// Partição da aba Pendências: cada sugerida ou aberta entra em exatamente um grupo, e feitas dos últimos 7 dias em `feitasRecentes`.
    public func grupos(em agora: Date, fuso: TimeZone = .current) -> GruposDePendencias {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let inicioDeHoje = calendario.startOfDay(for: agora)
        let inicioDeAmanha = calendario.date(byAdding: .day, value: 1, to: inicioDeHoje) ?? inicioDeHoje.addingTimeInterval(86_400)
        let seteDiasAtras = agora.addingTimeInterval(-Double(Self.diasDeFeitasRecentes) * 86_400)

        var paraConfirmar: [Pendencia] = []
        var atrasadas: [Pendencia] = []
        var hoje: [Pendencia] = []
        var esperandoResposta: [Pendencia] = []
        var proximas: [Pendencia] = []
        var feitasRecentes: [Pendencia] = []

        for item in itens {
            switch item.situacao {
            case .sugerida:
                paraConfirmar.append(item)
            case .aberta:
                if let prazo = item.prazo, prazo < inicioDeHoje {
                    atrasadas.append(item)
                } else if let prazo = item.prazo, prazo < inicioDeAmanha {
                    hoje.append(item)
                } else if item.tipo == .meDevem {
                    esperandoResposta.append(item)
                } else {
                    proximas.append(item)
                }
            case .feita:
                if let concluida = item.concluida, concluida >= seteDiasAtras, concluida <= agora {
                    feitasRecentes.append(item)
                }
            case .descartada:
                break
            }
        }
        return GruposDePendencias(
            paraConfirmar: paraConfirmar, atrasadas: atrasadas, hoje: hoje,
            esperandoResposta: esperandoResposta, proximas: proximas, feitasRecentes: feitasRecentes
        )
    }

    /// Dias de calendário no `fuso` desde `pendencia.desde` até `agora`: muda na virada do dia.
    public func diasDeEspera(_ pendencia: Pendencia, em agora: Date, fuso: TimeZone = .current) -> Int {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let inicio = calendario.startOfDay(for: pendencia.desde)
        let fim = calendario.startOfDay(for: agora)
        return max(0, calendario.dateComponents([.day], from: inicio, to: fim).day ?? 0)
    }

    /// Apaga as feitas ou descartadas há mais de 90 dias, mantendo as outras na mesma ordem.
    public mutating func podar(em agora: Date) {
        let teto = Double(Self.diasParaPodar) * 86_400
        itens.removeAll { item in
            switch item.situacao {
            case .feita:
                let referencia = item.concluida ?? item.procedencia.mudado ?? item.procedencia.registrado
                return agora.timeIntervalSince(referencia) > teto
            case .descartada:
                let referencia = item.procedencia.mudado ?? item.procedencia.registrado
                return agora.timeIntervalSince(referencia) > teto
            case .sugerida, .aberta:
                return false
            }
        }
    }
}
