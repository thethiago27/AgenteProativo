import Foundation

/// Uma Pendência como o Claude propôs no JSON da Passada.
public struct PendenciaProposta: Codable, Hashable, Sendable {
    public enum Acao: String, Codable, Sendable { case abrir, concluir }

    public var acao: Acao
    /// Código curto (`P1`…) ou UUID de uma Pendência aberta, na ação `concluir`.
    public var id: String?
    public var tipo: Pendencia.Tipo?
    public var titulo: String?
    public var detalhe: String?
    public var pessoas: [String]?
    public var projeto: String?
    /// Data `AAAA-MM-DD`.
    public var prazo: String?
    public var fonte: MudancaProposta.Fonte?
    public var deOnde: String?
    public var motivo: String?

    public init(
        acao: Acao, id: String? = nil, tipo: Pendencia.Tipo? = nil, titulo: String? = nil, detalhe: String? = nil,
        pessoas: [String]? = nil, projeto: String? = nil, prazo: String? = nil, fonte: MudancaProposta.Fonte? = nil,
        deOnde: String? = nil, motivo: String? = nil
    ) {
        self.acao = acao
        self.id = id
        self.tipo = tipo
        self.titulo = titulo
        self.detalhe = detalhe
        self.pessoas = pessoas
        self.projeto = projeto
        self.prazo = prazo
        self.fonte = fonte
        self.deOnde = deOnde
        self.motivo = motivo
    }
}

/// Uma operação validada em Pendências, pronta para ir ao `Livro`.
public enum PendenciaValidada: Hashable, Sendable {
    case abrir(Pendencia)
    case concluir(id: Pendencia.ID, motivo: String?)
}

/// Valida as propostas de Pendências da Passada.
public enum ValidarPendencias {
    public static let limitePorPassada = 10

    public static func validar(
        _ propostas: [PendenciaProposta], abertasPorCodigo: [String: Pendencia.ID] = [:],
        conversaTrancada: Bool, mensagensDaPessoa: [String], conversas: [UUID], agora: Date, fuso: TimeZone = .current
    ) -> [PendenciaValidada] {
        var aceitas: [PendenciaValidada] = []
        var concluidas: Set<Pendencia.ID> = []

        for proposta in propostas {
            guard aceitas.count < limitePorPassada else { break }
            switch proposta.acao {
            case .concluir:
                guard proposta.fonte != .leitura, !conversaTrancada else { continue }
                guard let bruto = proposta.id?.trimmingCharacters(in: .whitespacesAndNewlines), !bruto.isEmpty else { continue }
                let chave = bruto.uppercased()
                let id = abertasPorCodigo[chave] ?? abertasPorCodigo[bruto] ?? UUID(uuidString: bruto).flatMap { uuid in
                    abertasPorCodigo.values.contains(uuid) ? uuid : nil
                }
                guard let id, concluidas.insert(id).inserted else { continue }
                let motivo = proposta.motivo.map { Pendencia.limparTexto($0, maximo: 200, umaLinha: true) }.flatMap { $0.isEmpty ? nil : $0 }
                aceitas.append(.concluir(id: id, motivo: motivo))

            case .abrir:
                guard let tipo = proposta.tipo, let tituloBruto = proposta.titulo else { continue }
                let titulo = Pendencia.limparTexto(tituloBruto, maximo: Pendencia.maximoDoTitulo, umaLinha: true)
                guard !titulo.isEmpty else { continue }
                let detalhe = Pendencia.limparTexto(proposta.detalhe ?? "", maximo: Pendencia.maximoDoDetalhe, umaLinha: false)
                guard Segredos.ocultar(titulo) == titulo, Segredos.ocultar(detalhe) == detalhe else { continue }

                let textoParaAncora = detalhe.isEmpty ? titulo : "\(titulo) \(detalhe)"
                let deLeitura = proposta.fonte != .pessoa || !ValidarMudancas.ancorado(textoParaAncora, em: mensagensDaPessoa)
                let desconfiada = conversaTrancada || deLeitura

                let origem: OrigemDaInformacao = deLeitura
                    ? .leitura(deOnde: ValidarMudancas.origemDaLeitura(proposta.deOnde))
                    : .conversa(conversas)
                let confianca: Confianca = desconfiada ? .baixa : .media
                let procedencia = Procedencia(origem: origem, registrado: agora, confianca: confianca)
                let pendencia = Pendencia(
                    tipo: tipo,
                    titulo: titulo,
                    detalhe: detalhe,
                    pessoas: Pendencia.limparPessoas(proposta.pessoas ?? []),
                    projeto: Pendencia.limparProjeto(proposta.projeto),
                    prazo: proposta.prazo.flatMap { Self.dataISO($0, fuso: fuso) },
                    desde: agora,
                    situacao: desconfiada ? .sugerida : .aberta,
                    pessoal: desconfiada,
                    procedencia: procedencia
                )
                aceitas.append(.abrir(pendencia))
            }
        }
        return aceitas
    }

    static func dataISO(_ texto: String, fuso: TimeZone) -> Date? {
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let achado = limpo.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
              let ano = Int(achado.1), let mes = Int(achado.2), let dia = Int(achado.3)
        else { return nil }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        guard let data = calendario.date(from: DateComponents(year: ano, month: mes, day: dia)) else { return nil }
        let partes = calendario.dateComponents([.year, .month, .day], from: data)
        guard partes.year == ano, partes.month == mes, partes.day == dia else { return nil }
        return calendario.startOfDay(for: data)
    }
}

/// Um Episódio como o Claude propôs no JSON da Passada.
public struct EpisodioProposto: Codable, Hashable, Sendable {
    public var tipo: Episodio.Tipo
    /// Data `AAAA-MM-DD`.
    public var quando: String?
    public var titulo: String
    public var resumo: String
    public var pessoas: [String]?
    public var projeto: String?
    public var decisoes: [String]?
    public var fonte: MudancaProposta.Fonte?
    public var deOnde: String?

    public init(
        tipo: Episodio.Tipo, quando: String? = nil, titulo: String, resumo: String,
        pessoas: [String]? = nil, projeto: String? = nil, decisoes: [String]? = nil,
        fonte: MudancaProposta.Fonte? = nil, deOnde: String? = nil
    ) {
        self.tipo = tipo
        self.quando = quando
        self.titulo = titulo
        self.resumo = resumo
        self.pessoas = pessoas
        self.projeto = projeto
        self.decisoes = decisoes
        self.fonte = fonte
        self.deOnde = deOnde
    }
}

/// Valida as propostas de Episódios da Passada.
public enum ValidarEpisodios {
    public static let limitePorPassada = 5

    public static func validar(
        _ propostas: [EpisodioProposto], conversaTrancada: Bool, mensagensDaPessoa: [String],
        conversas: [UUID], agora: Date, fuso: TimeZone = .current
    ) -> [Episodio] {
        var aceitos: [Episodio] = []
        for proposta in propostas {
            guard aceitos.count < limitePorPassada else { break }
            let titulo = Pendencia.limparTexto(proposta.titulo, maximo: Episodio.maximoDoTitulo, umaLinha: true)
            let resumo = Pendencia.limparTexto(proposta.resumo, maximo: Episodio.maximoDoResumo, umaLinha: false)
            guard !titulo.isEmpty, !resumo.isEmpty else { continue }
            guard Segredos.ocultar(titulo) == titulo, Segredos.ocultar(resumo) == resumo else { continue }

            let decisoes = Array((proposta.decisoes ?? []).compactMap { texto -> String? in
                let limpa = Pendencia.limparTexto(texto, maximo: Episodio.maximoDaDecisao, umaLinha: true)
                return limpa.isEmpty || Segredos.ocultar(limpa) != limpa ? nil : limpa
            }.prefix(Episodio.maximoDeDecisoes))

            let deLeitura = proposta.fonte != .pessoa || !ValidarMudancas.ancorado("\(titulo) \(resumo)", em: mensagensDaPessoa)
            let desconfiado = conversaTrancada || deLeitura
            let origem: OrigemDaInformacao = deLeitura
                ? .leitura(deOnde: ValidarMudancas.origemDaLeitura(proposta.deOnde))
                : .conversa(conversas)
            let confianca: Confianca = desconfiado ? .baixa : .media
            let quando = proposta.quando.flatMap { ValidarPendencias.dataISO($0, fuso: fuso) } ?? agora

            aceitos.append(Episodio(
                tipo: proposta.tipo,
                quando: quando,
                titulo: titulo,
                resumo: resumo,
                pessoas: Pendencia.limparPessoas(proposta.pessoas ?? [], maximo: Episodio.maximoDePessoas),
                projeto: Pendencia.limparProjeto(proposta.projeto),
                decisoes: decisoes,
                pessoal: desconfiado,
                procedencia: Procedencia(origem: origem, registrado: agora, confianca: confianca),
                conversas: conversas
            ))
        }
        return aceitos
    }
}
