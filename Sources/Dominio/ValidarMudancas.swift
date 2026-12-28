import Foundation

/// Uma mudança como o Claude a propôs no JSON da Passada ou da Revisão. Nada disto vale antes de passar por `ValidarMudancas`.
public struct MudancaProposta: Codable, Hashable, Sendable {
    public enum Acao: String, Codable, Sendable { case acrescentar, trocar, apagar }
    public enum Fonte: String, Codable, Sendable { case pessoa, leitura }

    public var acao: Acao
    public var secao: String
    /// O texto do tópico que a mudança troca ou apaga.
    public var alvo: String?
    public var texto: String?
    public var fonte: Fonte?
    /// De onde veio, quando a fonte é uma leitura: "um e-mail de Ana", "uma página de swift.org".
    public var deOnde: String?
    /// Repositório `dono/repo`, preenchido nas mudanças da chave `projetos`.
    public var projeto: String?

    public init(
        acao: Acao, secao: String, alvo: String? = nil, texto: String? = nil,
        fonte: Fonte? = nil, deOnde: String? = nil, projeto: String? = nil
    ) {
        self.acao = acao
        self.secao = secao
        self.alvo = alvo
        self.texto = texto
        self.fonte = fonte
        self.deOnde = deOnde
        self.projeto = projeto
    }
}

/// Fica só com as mudanças que valem. É onde as travas das atualizações automáticas moram: nenhum texto do Claude
/// passa daqui sem o limite de quantidade, o de tamanho, a limpeza de segredos e a prova de onde veio.
public enum ValidarMudancas {
    public static let limiteNaMemoria = 20
    public static let maximoDeCaracteresNaMemoria = 800
    public static let limiteNoProjeto = 10
    public static let maximoDeCaracteresNoProjeto = 800
    public static let limiteNaAlma = 5
    public static let maximoDeCaracteresNaAlma = 300
    static let maximoDoTitulo = 80
    static let maximoDaOrigem = 80

    public enum Alvo: Sendable {
        /// `mensagensDaPessoa` são as que a Passada enviou. `data` é a de hoje, como vai no texto de procedência.
        /// Com `condensar` ligado (memória acima de `Consolidador.limiarParaCondensar`), o Consolidador também pode apagar tópicos vencidos fora do trabalho.
        case memoria(mensagensDaPessoa: [String], data: String, condensar: Bool = false)
        /// Só aceita projetos enviados na Passada, fonte "pessoa" ancorada nas mensagens da pessoa e as seções do projeto.
        case projeto(enviados: Set<Repositorio>, mensagensDaPessoa: [String])
        case alma
    }

    public static func validar(_ propostas: [MudancaProposta], para alvo: Alvo) -> [DocumentoMarkdown.Mudanca] {
        validarComProcedencia(propostas, para: alvo, conversas: [], agora: Date(timeIntervalSince1970: 0)).map(\.mudanca)
    }

    public static func validarComProcedencia(
        _ propostas: [MudancaProposta], para alvo: Alvo, conversas: [UUID], agora: Date
    ) -> [MudancaComProcedencia] {
        var aceitas: [MudancaComProcedencia] = []
        let limite = switch alvo {
        case .memoria: limiteNaMemoria
        case .projeto: limiteNoProjeto
        case .alma: limiteNaAlma
        }
        for proposta in propostas {
            guard aceitas.count < limite else { break }
            let valida: MudancaComProcedencia? = switch alvo {
            case .memoria(let mensagens, let data, let condensar):
                paraAMemoria(proposta, mensagens: mensagens, data: data, condensar: condensar, conversas: conversas, agora: agora)
            case .projeto(let enviados, let mensagens):
                paraOProjeto(proposta, enviados: enviados, mensagens: mensagens, conversas: conversas, agora: agora)?.mudanca
            case .alma:
                paraAAlma(proposta, conversas: conversas, agora: agora)
            }
            if let valida { aceitas.append(valida) }
        }
        return aceitas
    }

    /// Valida as propostas da chave `projetos` devolvendo cada mudança junto com o repositório dela.
    public static func validarPorProjeto(
        _ propostas: [MudancaProposta], enviados: Set<Repositorio>, mensagensDaPessoa: [String], conversas: [UUID], agora: Date
    ) -> [(repositorio: Repositorio, mudanca: MudancaComProcedencia)] {
        var aceitas: [(repositorio: Repositorio, mudanca: MudancaComProcedencia)] = []
        for proposta in propostas {
            guard aceitas.count < limiteNoProjeto else { break }
            if let valida = paraOProjeto(proposta, enviados: enviados, mensagens: mensagensDaPessoa, conversas: conversas, agora: agora) {
                aceitas.append(valida)
            }
        }
        return aceitas
    }

    // MARK: Memória

    private static func paraAMemoria(
        _ proposta: MudancaProposta, mensagens: [String], data: String, condensar: Bool, conversas: [UUID], agora: Date
    ) -> MudancaComProcedencia? {
        let secao = titulo(proposta.secao)
        guard !secao.isEmpty, !ModeloInicial.ehSecaoNotas(secao) else { return nil }
        let alvo = proposta.alvo.map(alvoLimpo) ?? ""
        let texto = proposta.texto.map(umaLinha) ?? ""
        // O que não veio da pessoa, ou não tem nenhuma palavra das mensagens dela, veio de uma Leitura.
        let origem = proposta.acao == .apagar ? alvo : texto
        let deLeitura = proposta.fonte != .pessoa || !ancorado(origem, em: mensagens)
        if deLeitura, ModeloInicial.ehSecaoDeTrabalho(secao) { return nil }

        let origemLimpa = origemDaLeitura(proposta.deOnde)
        let procedencia: Procedencia = if deLeitura {
            Procedencia(
                origem: .leitura(deOnde: origemLimpa), registrado: agora, confianca: .baixa,
                reverEm: PoliticaDeRevisao.data(confianca: .baixa, secao: secao, desde: agora)
            )
        } else {
            Procedencia(
                origem: .conversa(conversas), registrado: agora, confianca: .media,
                reverEm: PoliticaDeRevisao.data(confianca: .media, secao: secao, desde: agora)
            )
        }

        switch proposta.acao {
        case .apagar:
            guard !alvo.isEmpty else { return nil }
            // Um e-mail ou uma página não apaga o que a pessoa contou. Na condensação, tópicos vencidos fora do trabalho podem sair.
            let podeCondensar = condensar && proposta.fonte != .leitura && !ModeloInicial.ehSecaoDeTrabalho(secao)
            guard !deLeitura || podeCondensar else { return nil }
            let proc = podeCondensar && deLeitura
                ? Procedencia(origem: .conversa(conversas), registrado: agora, confianca: .media, reverEm: PoliticaDeRevisao.data(confianca: .media, secao: secao, desde: agora))
                : procedencia
            return MudancaComProcedencia(mudanca: .apagar(secao: secao, alvo: alvo), procedencia: proc)
        case .acrescentar, .trocar:
            guard !texto.isEmpty, proposta.acao == .acrescentar || !alvo.isEmpty else { return nil }
            guard let pronto = comProcedencia(texto, deLeitura: deLeitura, deOnde: proposta.deOnde, data: data) else { return nil }
            let mudanca: DocumentoMarkdown.Mudanca = proposta.acao == .acrescentar
                ? .acrescentar(secao: secao, texto: pronto)
                : .trocar(secao: secao, alvo: alvo, texto: pronto)
            return MudancaComProcedencia(mudanca: mudanca, procedencia: procedencia)
        }
    }

    // MARK: Projeto

    private static func paraOProjeto(
        _ proposta: MudancaProposta, enviados: Set<Repositorio>, mensagens: [String], conversas: [UUID], agora: Date
    ) -> (repositorio: Repositorio, mudanca: MudancaComProcedencia)? {
        guard let textoProjeto = proposta.projeto, let repo = Repositorio(textoProjeto), enviados.contains(repo) else { return nil }
        guard proposta.fonte == .pessoa else { return nil }
        let secao = titulo(proposta.secao)
        guard !secao.isEmpty, ModeloInicial.ehSecaoDoProjeto(secao) else { return nil }

        let alvo = proposta.alvo.map(alvoLimpo) ?? ""
        let texto = proposta.texto.map(umaLinha) ?? ""
        let referencia = proposta.acao == .apagar ? alvo : texto
        guard ancorado(referencia, em: mensagens) else { return nil }

        let procedencia = Procedencia(
            origem: .conversa(conversas), registrado: agora, confianca: .media,
            reverEm: PoliticaDeRevisao.data(confianca: .media, secao: secao, desde: agora)
        )

        switch proposta.acao {
        case .apagar:
            guard !alvo.isEmpty else { return nil }
            return (repo, MudancaComProcedencia(mudanca: .apagar(secao: secao, alvo: alvo), procedencia: procedencia))
        case .acrescentar, .trocar:
            guard !texto.isEmpty, proposta.acao == .acrescentar || !alvo.isEmpty else { return nil }
            let pronto = texto.count <= maximoDeCaracteresNoProjeto ? texto : String(texto.prefix(maximoDeCaracteresNoProjeto - 1)) + "…"
            guard Segredos.ocultar(pronto) == pronto, pronto.count <= maximoDeCaracteresNoProjeto else { return nil }
            let mudanca: DocumentoMarkdown.Mudanca = proposta.acao == .acrescentar
                ? .acrescentar(secao: secao, texto: pronto)
                : .trocar(secao: secao, alvo: alvo, texto: pronto)
            return (repo, MudancaComProcedencia(mudanca: mudanca, procedencia: procedencia))
        }
    }

    /// Até 800 caracteres. De uma Leitura, termina com "Isso veio de …, registrado em …." Nulo quando o resultado não é estável
    /// diante da limpeza de segredos.
    private static func comProcedencia(_ corpo: String, deLeitura: Bool, deOnde: String?, data: String) -> String? {
        let maximo = maximoDeCaracteresNaMemoria
        var pronto: String
        if deLeitura {
            let origem = origemDaLeitura(deOnde)
            let sufixo = "Isso veio de \(origem), registrado em \(umaLinha(data))."
            var corpo = corpo
            if corpo.hasSuffix(sufixo) { corpo = String(corpo.dropLast(sufixo.count)).trimmingCharacters(in: .whitespaces) }
            guard !corpo.isEmpty else { return nil }
            let espaco = maximo - sufixo.count - 1
            guard espaco >= 2 else { return nil }
            pronto = (corpo.count <= espaco ? corpo : String(corpo.prefix(espaco - 1)) + "…") + " " + sufixo
        } else {
            pronto = corpo.count <= maximo ? corpo : String(corpo.prefix(maximo - 1)) + "…"
        }
        return Segredos.ocultar(pronto) == pronto && pronto.count <= maximo ? pronto : nil
    }

    static func origemDaLeitura(_ deOnde: String?) -> String {
        let origem = String(umaLinha(deOnde ?? "").prefix(maximoDaOrigem)).trimmingCharacters(in: .whitespaces)
        return origem.isEmpty ? "uma leitura" : origem
    }

    // MARK: Alma

    private static func paraAAlma(_ proposta: MudancaProposta, conversas: [UUID], agora: Date) -> MudancaComProcedencia? {
        let secao = titulo(proposta.secao)
        guard !secao.isEmpty, !ModeloInicial.ehSecaoFixo(secao) else { return nil }
        let alvo = proposta.alvo.map(alvoLimpo) ?? ""
        let procedencia = Procedencia(origem: .conversa(conversas), registrado: agora, confianca: .media)
        switch proposta.acao {
        case .apagar:
            guard !alvo.isEmpty else { return nil }
            return MudancaComProcedencia(mudanca: .apagar(secao: secao, alvo: alvo), procedencia: procedencia)
        case .acrescentar, .trocar:
            var texto = proposta.texto.map(umaLinha) ?? ""
            guard !texto.isEmpty, proposta.acao == .acrescentar || !alvo.isEmpty else { return nil }
            if texto.count > maximoDeCaracteresNaAlma { texto = String(texto.prefix(maximoDeCaracteresNaAlma - 1)) + "…" }
            guard Segredos.ocultar(texto) == texto else { return nil }
            let mudanca: DocumentoMarkdown.Mudanca = proposta.acao == .acrescentar
                ? .acrescentar(secao: secao, texto: texto)
                : .trocar(secao: secao, alvo: alvo, texto: texto)
            return MudancaComProcedencia(mudanca: mudanca, procedencia: procedencia)
        }
    }

    // MARK: Limpeza

    /// Uma linha, sem comentário HTML, sem marca de bloco e sem segredo.
    static func umaLinha(_ texto: String) -> String {
        var limpo = DocumentoMarkdown.emUmaLinha(DocumentoMarkdown.sanear(texto))
        // O Claude pode escrever a linha já como tópico.
        while limpo.hasPrefix("- ") { limpo = String(limpo.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        return limpo
    }

    static func titulo(_ texto: String) -> String {
        var limpo = DocumentoMarkdown.emUmaLinha(DocumentoMarkdown.sanear(texto))
        while limpo.hasPrefix("#") { limpo = String(limpo.dropFirst()) }
        limpo = limpo.trimmingCharacters(in: .whitespaces)
        return limpo.count <= maximoDoTitulo ? limpo : String(limpo.prefix(maximoDoTitulo)).trimmingCharacters(in: .whitespaces)
    }

    /// O alvo é o texto de um tópico que já está no arquivo, sem o número que o Claude viu.
    static func alvoLimpo(_ texto: String) -> String {
        let limpo = umaLinha(texto)
        return limpo.replacingOccurrences(of: #"^\[\d+\]\s*"#, with: "", options: .regularExpression)
    }

    // MARK: Procedência

    /// Há ao menos uma palavra do texto nas mensagens da pessoa? Sem acento nem maiúsculas, e sem as palavras comuns demais.
    public static func ancorado(_ texto: String, em mensagens: [String]) -> Bool {
        let nossas = palavras(de: texto)
        guard !nossas.isEmpty else { return false }
        return mensagens.contains { !nossas.isDisjoint(with: palavras(de: $0)) }
    }

    private static func palavras(de texto: String) -> Set<String> {
        Set(texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 && !vazias.contains($0) })
    }

    /// Curtas e comuns demais para provar alguma coisa.
    private static let vazias: Set<String> = [
        "que", "com", "uma", "umas", "uns", "das", "dos", "nas", "nos", "nao", "sem", "por", "pra", "pro", "ele", "ela",
        "eles", "elas", "mas", "tem", "ser", "sou", "esta", "isso", "isto", "esse", "essa", "meu", "minha", "seu", "sua",
        "muito", "mais", "quando", "como", "para", "dele", "dela", "foi", "era", "tambem",
    ]
}
