import Foundation

/// O que uma Leitura quis mudar num Tópico de Confiança alta e o App não aplicou. Espera a pessoa decidir.
public struct SugestaoGuardada: Codable, Hashable, Identifiable, Sendable {
    public enum Acao: String, Codable, Sendable { case trocar, apagar }

    public let id: UUID
    public let acao: Acao
    /// O texto novo, já com o final "Isso veio de …". Nulo quando a mudança apaga.
    public let texto: String?
    /// De onde a Leitura veio: "um e-mail de Ana".
    public let deOnde: String
    public let quando: Date

    public init(id: UUID = UUID(), acao: Acao, texto: String?, deOnde: String, quando: Date) {
        self.id = id
        self.acao = acao
        self.texto = texto
        self.deOnde = deOnde
        self.quando = quando
    }
}

/// A Procedência de um Tópico, achado pela seção e pelo texto, com identidade opcional de Lição (Req 12).
public struct FichaDeTopico: Codable, Hashable, Sendable {
    public static let maximoDeSugestoes = 5

    public let secao: String
    public let texto: String
    public var procedencia: Procedencia
    /// Até `maximoDeSugestoes`, as mais antigas primeiro.
    public var sugestoes: [SugestaoGuardada]
    /// Campos de Lição (Req 12, 15). Opcionais no JSON para compatibilidade com arquivos antigos.
    public var idDaLicao: UUID?
    public var revisao: Int?
    public var aplicacao: Aplicacao?
    public var gatilho: GatilhoDaLicao?

    public init(
        secao: String, texto: String, procedencia: Procedencia, sugestoes: [SugestaoGuardada] = [],
        idDaLicao: UUID? = nil, revisao: Int? = nil, aplicacao: Aplicacao? = nil, gatilho: GatilhoDaLicao? = nil
    ) {
        self.secao = secao
        self.texto = texto
        self.procedencia = procedencia
        self.sugestoes = sugestoes
        self.idDaLicao = idDaLicao
        self.revisao = revisao
        self.aplicacao = aplicacao
        self.gatilho = gatilho
    }
}

/// Um Tópico que pede a atenção da pessoa, com o que a ficha dele diz.
public struct ItemParaRevisar: Hashable, Identifiable, Sendable {
    public enum Motivo: String, Hashable, Sendable {
        /// A Data de revisão chegou.
        case vencido
        case confiancaBaixa
        case sugestaoGuardada
    }

    public let secao: String
    public let texto: String
    public let procedencia: Procedencia
    public let sugestoes: [SugestaoGuardada]
    /// Ao menos um, sem repetir, nesta ordem: vencido, Confiança baixa, Sugestão guardada.
    public let motivos: [Motivo]

    public var id: String { secao + "\n" + texto }

    public init(secao: String, texto: String, procedencia: Procedencia, sugestoes: [SugestaoGuardada], motivos: [Motivo]) {
        self.secao = secao
        self.texto = texto
        self.procedencia = procedencia
        self.sugestoes = sugestoes
        self.motivos = motivos
    }
}

/// Um Tópico é o mesmo enquanto tem a mesma seção e o mesmo texto.
private struct ChaveDeTopico: Hashable {
    let secao: String
    let texto: String

    init(secao: String, texto: String) {
        self.secao = secao
        self.texto = texto
    }

    init(_ ficha: FichaDeTopico) { self.init(secao: ficha.secao, texto: ficha.texto) }

    init(_ topico: DocumentoMarkdown.Topico) { self.init(secao: topico.secao, texto: topico.texto) }
}

/// A Procedência de todos os Tópicos de um documento, guardada ao lado dele (`<documento>.procedencia.json`).
///
/// O texto do documento é a fonte de verdade: o Fichario só diz de onde cada Tópico veio. Uma edição de fora é percebida ao
/// reconciliar. Dois Tópicos com a mesma seção e o mesmo texto dividem a ficha, e um Tópico vazio não tem ficha.
public struct Fichario: Codable, Hashable, Sendable {
    public var criadoEm: Date
    public var fichas: [FichaDeTopico]

    public init(criadoEm: Date, fichas: [FichaDeTopico] = []) {
        self.criadoEm = criadoEm
        self.fichas = fichas
    }

    public func ficha(da secao: String, _ texto: String) -> FichaDeTopico? {
        fichas.first { $0.secao == secao && $0.texto == texto }
    }

    // MARK: Primeira vez

    /// A Procedência de um documento que ainda não tem uma. Um Tópico que termina com "Isso veio de X, registrado em D." vem de
    /// uma leitura, com Confiança baixa, e entrou no início do dia D, no `fuso`. Os outros têm a origem "sem registro" e Confiança
    /// média, e entram em `agora`.
    public static func migrar(_ documento: DocumentoMarkdown, agora: Date, fuso: TimeZone) -> Fichario {
        let fichas = topicos(de: documento).map { topico -> FichaDeTopico in
            let procedencia: Procedencia
            if let final = finalDeProcedencia(topico.texto, fuso: fuso) {
                // Com uma data que não existe, vale o dia em que a ficha nasce.
                let registrado = final.dia ?? agora
                procedencia = nova(origem: .leitura(deOnde: final.deOnde), secao: topico.secao, em: registrado)
            } else {
                procedencia = nova(origem: .semRegistro, secao: topico.secao, em: agora)
            }
            return FichaDeTopico(secao: topico.secao, texto: topico.texto, procedencia: procedencia)
        }
        return Fichario(criadoEm: agora, fichas: fichas)
    }

    /// Preenche `idDaLicao`, `revisao = 1` e `aplicacao = .naoClassificada` onde faltam, sem tocar no Markdown (Req 12.1, 12.6).
    public func comIdentidadesDeLicao() -> (fichario: Fichario, mudou: Bool) {
        var novas = fichas
        var mudou = false
        for indice in novas.indices {
            if novas[indice].idDaLicao == nil {
                novas[indice].idDaLicao = UUID()
                mudou = true
            }
            if novas[indice].revisao == nil {
                novas[indice].revisao = 1
                mudou = true
            }
            if novas[indice].aplicacao == nil {
                novas[indice].aplicacao = .naoClassificada
                mudou = true
            }
        }
        return (Fichario(criadoEm: criadoEm, fichas: novas), mudou)
    }

    // MARK: Edição de fora

    private static func normalizado(_ texto: String) -> String {
        DocumentoMarkdown.emUmaLinha(texto)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
    }

    /// Dá uma ficha a cada Tópico do documento, na ordem dele, sem mexer no texto.
    /// Para identidade de Lição (Req 12.8, 12.9): associa primeiro correspondências ÚNICAS por seção e texto normalizado,
    /// depois correspondências ÚNICAS por texto normalizado entre seções. Em ambiguidade ou ausência de continuidade, emite ID novo
    /// com revisão 1, aplicação não classificada e gatilho desligado.
    public func reconciliado(com documento: DocumentoMarkdown, agora: Date) -> Fichario {
        let topicosBrutos = documento.todosOsTopicos.filter { !$0.texto.isEmpty }
        let contagemExataPorChave = Dictionary(grouping: topicosBrutos, by: ChaveDeTopico.init).mapValues(\.count)
        let topicos = Self.topicos(de: documento)

        let contagemNormChaveTopicos = Dictionary(grouping: topicosBrutos) { "\(Self.normalizado($0.secao))|\(Self.normalizado($0.texto))" }.mapValues(\.count)
        let contagemNormChaveFichas = Dictionary(grouping: fichas) { "\(Self.normalizado($0.secao))|\(Self.normalizado($0.texto))" }.mapValues(\.count)
        let contagemNormTextoTopicos = Dictionary(grouping: topicosBrutos) { Self.normalizado($0.texto) }.mapValues(\.count)
        let contagemNormTextoFichas = Dictionary(grouping: fichas) { Self.normalizado($0.texto) }.mapValues(\.count)

        var porChave: [ChaveDeTopico: [Int]] = [:]
        var porNormChave: [String: [Int]] = [:]
        var porTexto: [String: [Int]] = [:]
        var porNormTexto: [String: [Int]] = [:]
        for (posicao, ficha) in fichas.enumerated() {
            porChave[ChaveDeTopico(ficha), default: []].append(posicao)
            porNormChave["\(Self.normalizado(ficha.secao))|\(Self.normalizado(ficha.texto))", default: []].append(posicao)
            porTexto[ficha.texto, default: []].append(posicao)
            porNormTexto[Self.normalizado(ficha.texto), default: []].append(posicao)
        }
        var usadas: Set<Int> = []
        var achadas = [FichaDeTopico?](repeating: nil, count: topicos.count)

        // 1. Mesma seção e texto exato ou normalizado.
        for (posicao, topico) in topicos.enumerated() {
            let chaveExata = ChaveDeTopico(topico)
            let chaveNorm = "\(Self.normalizado(topico.secao))|\(Self.normalizado(topico.texto))"
            let indice = porChave[chaveExata]?.first(where: { !usadas.contains($0) })
                ?? porNormChave[chaveNorm]?.first(where: { !usadas.contains($0) })
            guard let achada = indice else { continue }
            usadas.insert(achada)
            let antiga = fichas[achada]
            let ambiguo = (contagemExataPorChave[chaveExata] ?? 0) > 1
                || (contagemNormChaveTopicos[chaveNorm] ?? 0) > 1
                || (contagemNormChaveFichas[chaveNorm] ?? 0) > 1
            if ambiguo {
                // Duplicata ambígua: novo ID, revisão 1, aplicação não classificada, sem gatilho.
                achadas[posicao] = FichaDeTopico(
                    secao: topico.secao, texto: topico.texto, procedencia: antiga.procedencia, sugestoes: antiga.sugestoes,
                    idDaLicao: antiga.idDaLicao == nil ? nil : UUID(),
                    revisao: antiga.revisao == nil ? nil : 1,
                    aplicacao: antiga.aplicacao == nil ? nil : .naoClassificada,
                    gatilho: nil
                )
            } else {
                let textoMudou = antiga.texto != topico.texto
                var gatilho = antiga.gatilho
                if textoMudou { gatilho?.modo = .desligado }
                achadas[posicao] = FichaDeTopico(
                    secao: topico.secao, texto: topico.texto, procedencia: antiga.procedencia, sugestoes: antiga.sugestoes,
                    idDaLicao: antiga.idDaLicao,
                    revisao: antiga.revisao.map { textoMudou ? $0 + 1 : $0 },
                    aplicacao: antiga.aplicacao,
                    gatilho: gatilho
                )
            }
        }
        // 2. Transferência para outra seção: só herda identidade de Lição quando única e inequívoca.
        for (posicao, topico) in topicos.enumerated() where achadas[posicao] == nil {
            let normTexto = Self.normalizado(topico.texto)
            let indice = porTexto[topico.texto]?.first(where: { !usadas.contains($0) })
                ?? porNormTexto[normTexto]?.first(where: { !usadas.contains($0) })
            guard let achada = indice else { continue }
            usadas.insert(achada)
            let antiga = fichas[achada]
            let inequivoca = (contagemNormTextoTopicos[normTexto] ?? 0) == 1 && (contagemNormTextoFichas[normTexto] ?? 0) == 1
            if inequivoca {
                let textoMudou = antiga.texto != topico.texto
                var gatilho = antiga.gatilho
                if textoMudou { gatilho?.modo = .desligado }
                achadas[posicao] = FichaDeTopico(
                    secao: topico.secao, texto: topico.texto, procedencia: antiga.procedencia, sugestoes: antiga.sugestoes,
                    idDaLicao: antiga.idDaLicao,
                    revisao: antiga.revisao.map { textoMudou ? $0 + 1 : $0 },
                    aplicacao: antiga.aplicacao,
                    gatilho: gatilho
                )
            } else {
                achadas[posicao] = FichaDeTopico(
                    secao: topico.secao, texto: topico.texto, procedencia: antiga.procedencia, sugestoes: antiga.sugestoes,
                    idDaLicao: antiga.idDaLicao == nil ? nil : UUID(),
                    revisao: antiga.revisao == nil ? nil : 1,
                    aplicacao: antiga.aplicacao == nil ? nil : .naoClassificada,
                    gatilho: nil
                )
            }
        }
        let tinhaIdentidades = fichas.contains { $0.idDaLicao != nil }
        let fichasDoDocumento = topicos.enumerated().map { posicao, topico in
            achadas[posicao] ?? FichaDeTopico(
                secao: topico.secao, texto: topico.texto, procedencia: Self.nova(origem: .voce, secao: topico.secao, em: agora),
                idDaLicao: tinhaIdentidades ? UUID() : nil,
                revisao: tinhaIdentidades ? 1 : nil,
                aplicacao: tinhaIdentidades ? .naoClassificada : nil,
                gatilho: nil
            )
        }
        return Fichario(criadoEm: criadoEm, fichas: fichasDoDocumento)
    }

    // MARK: Mudanças do App

    /// O Fichario depois de o App aplicar `resultados`. Cada Tópico novo ou trocado ganha a origem, a Confiança e as datas de
    /// `procedencia`, e a Data de revisão sai da política, pela seção dele. Quem tem ficha e é trocado guarda o `registrado`
    /// de antes e ganha `mudado`. A ficha de um Tópico trocado ou apagado sai, com as Sugestões guardadas dele.
    public func registrando(_ resultados: [DocumentoMarkdown.ResultadoDaMudanca], _ procedencia: Procedencia) -> Fichario {
        var novas = fichas
        @discardableResult
        func tirar(_ secao: String, _ texto: String) -> FichaDeTopico? {
            guard let posicao = novas.firstIndex(where: { $0.secao == secao && $0.texto == texto }) else { return nil }
            return novas.remove(at: posicao)
        }

        for resultado in resultados {
            let anterior = resultado.antes.flatMap { tirar(resultado.secao, $0) }
            guard let depois = resultado.depois else { continue }
            // Uma ficha que já tenha o texto novo é de um Tópico que o App apagou na mesma leva: a nova vale no lugar dela.
            tirar(resultado.secao, depois)
            novas.append(Self.ficha(secao: resultado.secao, texto: depois, modelo: procedencia, anterior: anterior))
        }
        return Fichario(criadoEm: criadoEm, fichas: novas)
    }

    /// As fichas de antes e as de `novo` juntas, com as de `novo` na frente quando a seção e o texto são os mesmos. É o que vai
    /// ao disco antes do documento: se o App for interrompido, o documento antigo ainda acha as fichas dele, e o novo, as dele.
    public func unido(com novo: Fichario) -> Fichario {
        let doNovo = Set(novo.fichas.map(ChaveDeTopico.init))
        return Fichario(criadoEm: criadoEm, fichas: fichas.filter { !doNovo.contains(ChaveDeTopico($0)) } + novo.fichas)
    }

    // MARK: Leitura sobre o que é certo

    /// Separa o que vai ser aplicado do que vira Sugestão guardada. Uma mudança de Leitura que troca ou apaga um Tópico de
    /// Confiança alta não é aplicada: `sugeridas` tem a ficha desse Tópico com a Sugestão a mais, para ir ao disco por cima do
    /// Fichario com `unido`. As outras mudanças seguem em `aplicar`, na ordem em que vieram.
    ///
    /// Uma ficha guarda até 5 Sugestões. Com a ficha cheia, a nova é descartada: o Tópico fica como está e a pessoa decide as que
    /// já esperam. Uma Sugestão igual a uma que a ficha já tem (mesma ação e mesmo texto) também não entra. Assim repetir a
    /// chamada com as mesmas mudanças, como no recomeço de um conflito, devolve a mesma coisa.
    public func separar(
        _ mudancas: [MudancaComProcedencia], em documento: DocumentoMarkdown
    ) -> (aplicar: [MudancaComProcedencia], sugeridas: Fichario) {
        var aplicar: [MudancaComProcedencia] = []
        var tocadas: [ChaveDeTopico: FichaDeTopico] = [:]
        var ordem: [ChaveDeTopico] = []

        for mudanca in mudancas {
            guard case .leitura(let deOnde) = mudanca.procedencia.origem else {
                aplicar.append(mudanca)
                continue
            }
            let acao: SugestaoGuardada.Acao
            let secao: String
            let alvo: String
            let texto: String?
            switch mudanca.mudanca {
            case .acrescentar:
                aplicar.append(mudanca)
                continue
            case .trocar(let doAlvo, let aAchar, let novo):
                (acao, secao, alvo, texto) = (.trocar, doAlvo, aAchar, novo)
            case .apagar(let doAlvo, let aAchar):
                (acao, secao, alvo, texto) = (.apagar, doAlvo, aAchar, nil)
            }
            guard let topico = Self.achar(alvo, em: secao, de: documento) else {
                aplicar.append(mudanca)
                continue
            }
            let chave = ChaveDeTopico(topico)
            guard let ficha = tocadas[chave] ?? ficha(da: topico.secao, topico.texto), ficha.procedencia.confianca == .alta else {
                aplicar.append(mudanca)
                continue
            }
            var guardadas = ficha.sugestoes
            if guardadas.count < FichaDeTopico.maximoDeSugestoes, !guardadas.contains(where: { $0.acao == acao && $0.texto == texto }) {
                guardadas.append(SugestaoGuardada(acao: acao, texto: texto, deOnde: deOnde, quando: mudanca.procedencia.registrado))
            }
            if tocadas[chave] == nil { ordem.append(chave) }
            tocadas[chave] = FichaDeTopico(
                secao: ficha.secao, texto: ficha.texto, procedencia: ficha.procedencia, sugestoes: guardadas,
                idDaLicao: ficha.idDaLicao, revisao: ficha.revisao, aplicacao: ficha.aplicacao, gatilho: ficha.gatilho
            )
        }
        return (aplicar, Fichario(criadoEm: criadoEm, fichas: ordem.compactMap { tocadas[$0] }))
    }

    // MARK: Revisão

    /// Os Tópicos do documento com a Data de revisão até `hoje`, com Confiança baixa ou com Sugestão guardada, na ordem do
    /// documento e cada um uma vez. O Fichario precisa estar reconciliado com o documento: um Tópico sem ficha fica de fora.
    public func itensParaRevisar(em documento: DocumentoMarkdown, hoje: Date) -> [ItemParaRevisar] {
        var porChave: [ChaveDeTopico: FichaDeTopico] = [:]
        for ficha in fichas where porChave[ChaveDeTopico(ficha)] == nil { porChave[ChaveDeTopico(ficha)] = ficha }
        return Self.topicos(de: documento).compactMap { topico in
            guard let ficha = porChave[ChaveDeTopico(topico)] else { return nil }
            var motivos: [ItemParaRevisar.Motivo] = []
            if let rever = ficha.procedencia.reverEm, rever <= hoje { motivos.append(.vencido) }
            if ficha.procedencia.confianca == .baixa { motivos.append(.confiancaBaixa) }
            if !ficha.sugestoes.isEmpty { motivos.append(.sugestaoGuardada) }
            guard !motivos.isEmpty else { return nil }
            return ItemParaRevisar(
                secao: ficha.secao, texto: ficha.texto, procedencia: ficha.procedencia, sugestoes: ficha.sugestoes, motivos: motivos
            )
        }
    }

    // MARK: Apoio

    /// Os Tópicos com texto, na ordem do documento, sem repetir seção e texto.
    private static func topicos(de documento: DocumentoMarkdown) -> [DocumentoMarkdown.Topico] {
        var vistos: Set<ChaveDeTopico> = []
        return documento.todosOsTopicos.filter { !$0.texto.isEmpty && vistos.insert(ChaveDeTopico($0)).inserted }
    }

    /// O Tópico que uma mudança troca ou apaga, achado como o `DocumentoMarkdown` o acha: o texto igual e, depois, o parecido.
    private static func achar(_ alvo: String, em secao: String, de documento: DocumentoMarkdown) -> DocumentoMarkdown.Topico? {
        let alvo = DocumentoMarkdown.emUmaLinha(alvo)
        guard !alvo.isEmpty else { return nil }
        let topicos = documento.topicos(da: secao)
        return topicos.first { $0.texto == alvo } ?? topicos.first { DocumentoMarkdown.iguais($0.texto, alvo) }
    }

    /// A Procedência de um Tópico que entra em `quando`, com a Confiança da origem e a Data de revisão da política.
    private static func nova(origem: OrigemDaInformacao, secao: String, em quando: Date) -> Procedencia {
        let confianca = origem.confiancaPadrao
        return Procedencia(
            origem: origem, registrado: quando, confianca: confianca,
            reverEm: PoliticaDeRevisao.data(confianca: confianca, secao: secao, desde: quando)
        )
    }

    private static func ficha(
        secao: String, texto: String, modelo: Procedencia, anterior: FichaDeTopico?
    ) -> FichaDeTopico {
        let registrado = anterior?.procedencia.registrado ?? modelo.registrado
        let mudado = anterior == nil ? modelo.mudado : (modelo.mudado ?? modelo.registrado)
        let desde = mudado ?? registrado
        let procedencia = Procedencia(
            origem: modelo.origem, registrado: registrado, mudado: mudado, confirmado: modelo.confirmado, confianca: modelo.confianca,
            reverEm: PoliticaDeRevisao.data(confianca: modelo.confianca, secao: secao, desde: desde)
        )
        // Quando um Tópico muda de texto no App, mantém ID, soma 1 à revisão, preserva Aplicação e desliga o Gatilho (Req 12.2, 12.7, 12.8).
        let idDaLicao: UUID?
        let revisao: Int?
        let aplicacao: Aplicacao?
        var gatilho: GatilhoDaLicao?
        if let anterior {
            idDaLicao = anterior.idDaLicao
            revisao = anterior.revisao.map { anterior.texto == texto ? $0 : $0 + 1 }
            aplicacao = anterior.aplicacao
            gatilho = anterior.gatilho
            if anterior.texto != texto { gatilho?.modo = .desligado }
        } else {
            idDaLicao = nil
            revisao = nil
            aplicacao = nil
            gatilho = nil
        }
        return FichaDeTopico(
            secao: secao, texto: texto, procedencia: procedencia,
            idDaLicao: idDaLicao, revisao: revisao, aplicacao: aplicacao, gatilho: gatilho
        )
    }

    /// "Isso veio de X, registrado em 27/12/2026." no fim do texto. `dia` é o início do dia no fuso, ou nulo se a data não existe.
    private static func finalDeProcedencia(_ texto: String, fuso: TimeZone) -> (deOnde: String, dia: Date?)? {
        // Vale o último "Isso veio de": o que vem antes é o texto do Tópico.
        guard let inicio = texto.range(of: "Isso veio de ", options: .backwards),
              let achado = texto[inicio.upperBound...].wholeMatch(of: /(.+), registrado em (\d{1,2})\/(\d{1,2})\/(\d{4})\.?/)
        else { return nil }
        let deOnde = String(achado.1).trimmingCharacters(in: .whitespaces)
        guard !deOnde.isEmpty else { return nil }
        return (deOnde, inicioDoDia(dia: Int(achado.2), mes: Int(achado.3), ano: Int(achado.4), fuso: fuso))
    }

    private static func inicioDoDia(dia: Int?, mes: Int?, ano: Int?, fuso: TimeZone) -> Date? {
        guard let dia, let mes, let ano else { return nil }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        guard let data = calendario.date(from: DateComponents(year: ano, month: mes, day: dia)) else { return nil }
        // O calendário aceita 31/02 e empurra para março: só vale a data que volta igual.
        let partes = calendario.dateComponents([.year, .month, .day], from: data)
        guard partes.year == ano, partes.month == mes, partes.day == dia else { return nil }
        return calendario.startOfDay(for: data)
    }
}
