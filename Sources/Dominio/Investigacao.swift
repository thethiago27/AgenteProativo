import Foundation

/// Aponta um Item da memória ou um Trecho, com o que o Alcance precisa saber para mostrá-lo.
public struct ReferenciaDeItem: Hashable, Sendable {
    public enum Tipo: String, Hashable, Sendable, CaseIterable {
        case episodio, decisao, topico, pendencia, plano, etapa, registro, prDoAgente, acompanhamento, hipotese, trecho
    }

    public let tipo: Tipo
    /// Estável entre chamadas: o UUID, `dono/repo#n`, `episodio#i` ou documento, seção e texto de um Tópico.
    public let id: String
    public let titulo: String
    public let data: Date?
    public let projeto: Repositorio?
    /// Item pessoal pelo que ele é, sem contar o lugar.
    public let pessoal: Bool
    /// Tópico do MEMORIA.md fora das Seções de trabalho.
    public let doPerfil: Bool

    public init(
        tipo: Tipo, id: String, titulo: String, data: Date? = nil, projeto: Repositorio? = nil, pessoal: Bool = false,
        doPerfil: Bool = false
    ) {
        self.tipo = tipo
        self.id = id
        self.titulo = titulo
        self.data = data
        self.projeto = projeto
        self.pessoal = pessoal
        self.doPerfil = doPerfil
    }
}

/// Um Tópico do MEMORIA.md ou de uma Memória de projeto, com a Procedência e as Sugestões guardadas dele.
public struct TopicoDoAcervo: Hashable, Sendable {
    public enum Documento: Hashable, Sendable {
        case memoria
        case projeto(Repositorio)
    }

    public let documento: Documento
    public let secao: String
    public let texto: String
    public let procedencia: Procedencia?
    public var sugestoes: [SugestaoGuardada]

    public init(documento: Documento, secao: String, texto: String, procedencia: Procedencia? = nil, sugestoes: [SugestaoGuardada] = []) {
        self.documento = documento
        self.secao = secao
        self.texto = texto
        self.procedencia = procedencia
        self.sugestoes = sugestoes
    }

    public var projeto: Repositorio? {
        if case .projeto(let repositorio) = documento { repositorio } else { nil }
    }

    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .topico, id: "\(projeto?.description ?? "memoria")/\(secao)/\(texto)", titulo: texto,
            data: procedencia.map { $0.mudado ?? $0.registrado }, projeto: projeto,
            doPerfil: documento == .memoria && !ModeloInicial.ehSecaoDeTrabalho(secao)
        )
    }

    /// Uma Sugestão guardada veio de uma leitura de e-mail, agenda ou página: é sempre pessoal.
    public func referencia(da sugestao: SugestaoGuardada) -> ReferenciaDeItem {
        let topico = referencia
        return ReferenciaDeItem(
            tipo: .topico, id: "\(topico.id)#\(sugestao.id.uuidString)", titulo: sugestao.texto ?? "apagar: \(texto)",
            data: sugestao.quando, projeto: topico.projeto, pessoal: true, doPerfil: topico.doPerfil
        )
    }
}

/// O que as Ferramentas de investigação precisam saber de um Acompanhamento.
public struct ResumoDoAcompanhamento: Hashable, Sendable {
    public let id: UUID
    public let titulo: String
    public let tipo: String
    public let projeto: Repositorio?
    public let estado: EstadoDoAcompanhamento
    /// E-mail ou reunião.
    public let pessoal: Bool

    public init(id: UUID, titulo: String, tipo: String, projeto: Repositorio?, estado: EstadoDoAcompanhamento, pessoal: Bool) {
        self.id = id
        self.titulo = titulo
        self.tipo = tipo
        self.projeto = projeto
        self.estado = estado
        self.pessoal = pessoal
    }

    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(tipo: .acompanhamento, id: id.uuidString, titulo: titulo, projeto: projeto, pessoal: pessoal)
    }
}

public struct SituacaoDoAgente: Hashable, Sendable {
    public var pausa: String?
    public var adiadoAte: Date?
    public var emAndamento: Evento?
    public var fila: [Evento]
    public var inicios: [Date]

    public init(pausa: String? = nil, adiadoAte: Date? = nil, emAndamento: Evento? = nil, fila: [Evento] = [], inicios: [Date] = []) {
        self.pausa = pausa
        self.adiadoAte = adiadoAte
        self.emAndamento = emAndamento
        self.fila = fila
        self.inicios = inicios
    }
}

public struct FalhaDaFonte: Hashable, Sendable {
    public let fonte: String
    public let motivo: String

    public init(fonte: String, motivo: String) {
        self.fonte = fonte
        self.motivo = motivo
    }
}

/// Tudo que o App guarda, lido de uma vez para uma chamada.
public struct RetratoDaMemoria: Hashable, Sendable {
    public var agora: Date
    public var fuso: TimeZone
    public var episodios: [Episodio] = []
    public var topicos: [TopicoDoAcervo] = []
    public var pendencias: [Pendencia] = []
    public var planos: [Plano] = []
    public var registros: [Registro] = []
    public var prsDoAgente: [EstadoDePRDoAgente] = []
    public var acompanhamentos: [ResumoDoAcompanhamento] = []
    public var hipoteses: [Hipotese] = []
    public var agente: SituacaoDoAgente?
    public var falhas: [FalhaDaFonte] = []

    public init(agora: Date, fuso: TimeZone) {
        self.agora = agora
        self.fuso = fuso
    }
}

// MARK: A referência de cada Item

extension Episodio {
    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .episodio, id: id.uuidString, titulo: titulo, data: quando, projeto: projeto.flatMap { Repositorio($0) },
            pessoal: pessoal
        )
    }
}

extension Pendencia {
    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .pendencia, id: id.uuidString, titulo: titulo, data: concluida ?? desde,
            projeto: projeto.flatMap { Repositorio($0) }, pessoal: pessoal
        )
    }
}

extension Plano {
    private var criacao: Date? { criadoEm == .distantPast ? nil : criadoEm }

    /// O projeto é o das Etapas quando todas são do mesmo.
    public var referencia: ReferenciaDeItem {
        let repositorios = Set(etapas.map(\.repositorio))
        return ReferenciaDeItem(
            tipo: .plano, id: id.uuidString, titulo: objetivo, data: criacao,
            projeto: repositorios.count == 1 ? repositorios.first : nil
        )
    }

    /// A data é a da Evidência mais nova da Etapa ou a da criação do Plano.
    public func referencia(da etapa: Etapa) -> ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .etapa, id: etapa.id.uuidString, titulo: etapa.resultadoEsperado,
            data: etapa.evidencias.map(\.verificadaEm).max() ?? criacao, projeto: etapa.repositorio
        )
    }
}

extension Evento {
    /// O título só quando o autor tem acesso ao repositório: o de fora é texto de terceiro.
    public var tituloSeguro: String {
        autorConfiavel ? titulo : "evento de autor de fora em \(repositorio.description)"
    }
}

extension Registro {
    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(tipo: .registro, id: id.uuidString, titulo: evento.tituloSeguro, data: quando, projeto: evento.repositorio)
    }
}

extension EstadoDePRDoAgente {
    public var referencia: ReferenciaDeItem {
        let nome = "\(repositorio.description)#\(numero)"
        return ReferenciaDeItem(tipo: .prDoAgente, id: nome, titulo: "PR \(nome)", data: atualizadoEm, projeto: repositorio)
    }
}

extension Hipotese {
    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .hipotese, id: id.uuidString, titulo: texto, data: concluida ?? criada,
            projeto: projeto.flatMap { Repositorio($0) }, pessoal: pessoal
        )
    }
}

extension Trecho {
    public var referencia: ReferenciaDeItem {
        ReferenciaDeItem(
            tipo: .trecho, id: "\(origem)\u{1F}\(titulo)\u{1F}\(texto)", titulo: titulo, data: data, projeto: Repositorio(escopo),
            pessoal: TipoDeTrecho.pessoais.contains(tipo) || escopo == Escopo.pessoal
        )
    }
}

// MARK: Texto e ordem

// O texto de cada Item que entra na Ligação.

extension Episodio {
    var textoParaLigar: String { ([titulo, resumo] + decisoes).joined(separator: " ") }
}

extension Pendencia {
    var textoParaLigar: String { "\(titulo) \(detalhe)" }
}

extension Registro {
    /// De um autor de fora, nada: ele nunca é Ligado a coisa nenhuma.
    var textoParaLigar: String { evento.autorConfiavel ? "\(evento.titulo) \(detalhe.prefix(400))" : "" }
}

extension Etapa {
    var textoParaLigar: String { "\(resultadoEsperado) \(motivo ?? "")" }
    var aprovada: Bool { veredito == .aprovado || estado == .aprovada }
}

extension Hipotese {
    var textoParaLigar: String { "\(texto) \(comoConfirmar)" }
}

extension Situacao {
    public var legivel: String { self == .semMudanca ? "sem mudança" : rawValue }
}

extension VereditoDaEtapa {
    public var legivel: String { self == .semEvidencia ? "sem evidência" : rawValue }
}

extension ReferenciaDeItem {
    /// O desempate de todas as respostas: da mais nova para a mais antiga, o sem data por último, e depois o `id`.
    public static func antes(_ um: ReferenciaDeItem, _ outro: ReferenciaDeItem) -> Bool {
        let (dataDeUm, dataDoOutro) = (um.data ?? .distantPast, outro.data ?? .distantPast)
        return dataDeUm != dataDoOutro ? dataDeUm > dataDoOutro : um.id < outro.id
    }
}

extension RetratoDaMemoria {
    public var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        return calendario
    }

    /// Dias de calendário no fuso, nunca negativos.
    func dias(de inicio: Date, ate fim: Date) -> Int {
        let calendario = calendario
        let dias = calendario.dateComponents([.day], from: calendario.startOfDay(for: inicio), to: calendario.startOfDay(for: fim)).day
        return max(0, dias ?? 0)
    }

    /// "27/12/2026".
    public func dia(_ data: Date) -> String {
        let partes = calendario.dateComponents([.year, .month, .day], from: data)
        return String(format: "%02d/%02d/%04d", partes.day ?? 0, partes.month ?? 0, partes.year ?? 0)
    }
}

// MARK: Alcance

/// Os Itens e os Trechos que uma chamada pode devolver, pelo lugar de onde ela vem.
public struct AlcanceDaInvestigacao: Hashable, Sendable {
    public enum Lugar: Hashable, Sendable { case assunto, sessaoSozinha, delegacao, claudeCode }

    public let lugar: Lugar
    /// Pedido e permitido no lugar.
    public let pessoais: Bool
    /// Nulo: todos.
    public let projetos: Set<Repositorio>?
    public let pendencias: Bool
    public let agente: Bool

    public static func doAssunto(pessoais: Bool) -> Self {
        Self(lugar: .assunto, pessoais: pessoais, projetos: nil, pendencias: true, agente: true)
    }

    public static func daSessaoSozinha(pessoais: Bool, comPendencias: Bool) -> Self {
        Self(lugar: .sessaoSozinha, pessoais: pessoais, projetos: nil, pendencias: comPendencias, agente: true)
    }

    public static func daDelegacao(_ escopo: PermissoesEfetivas, pessoais: Bool) -> Self {
        Self(
            lugar: .delegacao, pessoais: pessoais && escopo.ferramentas.contains(.pessoal), projetos: escopo.projetos,
            pendencias: escopo.ferramentas.contains(.pendencias), agente: escopo.ferramentas.contains(.agente)
        )
    }

    /// O mesmo lugar, sem o que é pessoal.
    public var semPessoais: Self {
        Self(lugar: lugar, pessoais: false, projetos: projetos, pendencias: pendencias, agente: agente)
    }

    /// Nunca nada pessoal.
    public static let doClaudeCode = Self(lugar: .claudeCode, pessoais: false, projetos: nil, pendencias: true, agente: true)

    public func ehPessoal(_ item: ReferenciaDeItem) -> Bool {
        if item.pessoal { return true }
        if item.doPerfil, lugar == .delegacao || lugar == .claudeCode { return true }
        return item.tipo == .pendencia && item.projeto == nil && lugar == .delegacao
    }

    public func permite(_ item: ReferenciaDeItem) -> Bool {
        let pessoal = ehPessoal(item)
        if pessoal, !pessoais { return false }
        switch item.tipo {
        case .pendencia where !pendencias: return false
        case .registro, .plano, .etapa, .prDoAgente: if !agente { return false }
        default: break
        }
        guard let projetos else { return true }
        if let projeto = item.projeto { return projetos.contains(projeto) }
        // Numa Delegação sem projeto no escopo, vazio não quer dizer todos.
        return pessoal || !projetos.isEmpty
    }

    /// Os de uma pasta sem repositório também ficam de fora de um lugar com projetos limitados.
    public func permite(_ trecho: Trecho) -> Bool {
        let item = trecho.referencia
        if ehPessoal(item) { return pessoais }
        guard let projetos else { return true }
        if let projeto = item.projeto { return projetos.contains(projeto) }
        return trecho.escopo == Escopo.global && !projetos.isEmpty
    }

    /// O Retrato sem nada que o lugar não pode ver. Nenhuma ferramenta recebe outro.
    public func filtrar(_ retrato: RetratoDaMemoria) -> RetratoDaMemoria {
        var filtrado = retrato
        filtrado.episodios = retrato.episodios.filter { permite($0.referencia) }
        filtrado.topicos = retrato.topicos.compactMap { topico in
            guard permite(topico.referencia) else { return nil }
            var copia = topico
            copia.sugestoes = topico.sugestoes.filter { permite(topico.referencia(da: $0)) }
            return copia
        }
        filtrado.pendencias = retrato.pendencias.filter { permite($0.referencia) }
        filtrado.planos = !agente ? [] : retrato.planos.compactMap { plano in
            var copia = plano
            copia.etapas = plano.etapas.filter { permite(plano.referencia(da: $0)) }
            return copia.etapas.isEmpty ? nil : copia
        }
        filtrado.registros = retrato.registros.filter { permite($0.referencia) }
        filtrado.prsDoAgente = retrato.prsDoAgente.filter { permite($0.referencia) }
        filtrado.acompanhamentos = retrato.acompanhamentos.filter { permite($0.referencia) }
        filtrado.hipoteses = retrato.hipoteses.filter { permite($0.referencia) }
        filtrado.agente = !agente ? nil : retrato.agente.map { situacao in
            var copia = situacao
            if let projetos {
                copia.fila = situacao.fila.filter { projetos.contains($0.repositorio) }
                copia.emAndamento = situacao.emAndamento.flatMap { projetos.contains($0.repositorio) ? $0 : nil }
            }
            return copia
        }
        return filtrado
    }
}
