import Dominio
import Foundation

/// O que o app conta ao Claude antes de ele montar o Feed, além do MEMORIA.md e do SOUL.md. Só vai ao Claude, e só nesta sessão.
struct ContextoDaCuradoria: Sendable {
    static let maximoDeCurtidos = 10
    static let maximoDeDescartados = 5
    static let diasDosRecentes = 30
    /// Com menos Itens que isto, uma Descoberta tomaria o lugar do que a pessoa gosta.
    static let itensParaDescoberta = 3

    let interesses: InteressesDoFeed
    let curtidos: [ItemDoFeed]
    let descartados: [ItemDoFeed]
    /// Os que chegaram nos últimos 30 dias, para ele não repetir.
    let recentes: [ItemDoFeed]
    let itensPorVez: Int

    init(_ feed: Feed, interesses: InteressesDoFeed, itensPorVez: Int, agora: Date) {
        let itens = feed.visiveis()
        self.interesses = interesses
        self.itensPorVez = itensPorVez
        curtidos = Array(itens.filter { $0.reacao == .interessa }.prefix(Self.maximoDeCurtidos))
        descartados = Array(itens.filter { $0.reacao == .naoInteressa }.prefix(Self.maximoDeDescartados))
        recentes = itens.filter { agora.timeIntervalSince($0.chegou) <= Double(Self.diasDosRecentes) * 86_400 }
    }
}

/// As ferramentas da sessão que monta o Feed: ela pesquisa, lê páginas, consulta a memória e entrega Itens.
///
/// Não há e-mail, agenda, pendências, diário, Terminal nem Chrome, e nada aqui muda algo no Mac. As travas de endereço são as da
/// conversa, e o que lá viraria uma pergunta aqui é não.
actor Curadoria: FerramentasDoChat {
    static let maximoDePesquisas = 12
    static let maximoDePaginas = 15
    /// Tudo o que o revisor sabe do que a pessoa quer. É fixa: os gostos dela e o que o Feed aprendeu não podem ir junto.
    static let intencao = "Procure na internet notícias, achados e promoções que combinem com os meus gostos e os reúna para eu ver depois."
    /// O diário da pessoa fica de fora até na parte de trabalho.
    static let tiposDaMemoria = TipoDeTrecho.deTrabalho.subtracting([.episodio])

    /// O que ela deixou.
    struct Colheita: Sendable {
        /// Na ordem em que foram aceitos.
        var itens: [ItemDoFeed]
        /// Quantos itens propostos foram recusados pela triagem em código.
        var recusados: Int = 0
        /// Algum texto da internet parecia dar ordens ao Claude.
        var suspeito: Bool
        /// O que o Claude disse em `nada_novo`.
        var motivo: String?
        /// Por que a sessão não terminou bem. Os Itens aceitos antes valem assim mesmo.
        var falha: (any Error)?
    }

    nonisolated let capacidades: Set<CapacidadeDoChat>
    private let consultas: Consultas
    private let navegador: Navegador?
    private let porteiro: Porteiro
    private let pasta: URL
    private let vestigios: Vestigios
    private let agora: @Sendable () -> Date
    private let anotador: (any Anotador)?
    /// Só para o Navegador lembrar de onde veio cada endereço. Nenhuma conversa tem este id.
    private let sessao = UUID()
    private var triagem: TriagemDoFeed
    private var recusados = 0
    private var pesquisas = 0
    private var paginas = 0
    private var suspeito = false
    private var motivo: String?
    private var semCota: PesquisaSemCota?
    private var fechada = false

    /// `vestigios` são os trechos pessoais do MEMORIA.md, para reconhecer um endereço que leve um deles.
    init(
        _ contexto: TriagemDoFeed.Contexto, consultas: Consultas, navegador: Navegador?, porteiro: Porteiro, pasta: URL,
        vestigios: Vestigios = Vestigios(), agora: @escaping @Sendable () -> Date = { .now },
        anotador: (any Anotador)? = nil
    ) {
        triagem = TriagemDoFeed(contexto)
        self.consultas = consultas
        self.navegador = navegador
        self.porteiro = porteiro
        self.pasta = pasta
        self.vestigios = vestigios
        self.agora = agora
        self.anotador = anotador
        capacidades = navegador.map { $0.pesquisa ? [.pesquisa, .paginas, .feed] : [.paginas, .feed] } ?? [.feed]
    }

    /// Uma ferramenta atrasada não muda mais nada.
    func fechar() async -> Colheita {
        fechada = true
        await navegador?.esquecer(sessao)
        return Colheita(itens: triagem.aceitos, recusados: recusados, suspeito: suspeito, motivo: motivo, falha: semCota)
    }

    private func conferir() throws {
        if fechada { throw CancellationError() }
    }

    // MARK: Consultar

    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
        try conferir()
        let achados = try await consultas.memoria(pergunta, projeto: projeto, limite: limite, tipos: Self.tiposDaMemoria)
        try conferir()
        return achados.isEmpty ? Consultas.nadaNaMemoria : Consultas.apresentar(achados, aPartirDe: 1)
    }

    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { throw FerramentaIndisponivel() }

    func verAgente() async throws -> String { throw FerramentaIndisponivel() }

    // MARK: Na internet

    func pesquisar(_ consulta: String) async throws -> String {
        guard let navegador, navegador.pesquisa else { throw FerramentaIndisponivel() }
        try conferir()
        // Contada antes de esperar: várias chamadas ao mesmo tempo passariam do máximo.
        guard pesquisas < Self.maximoDePesquisas else {
            throw Atendente.Recusa("Você já fez as \(Self.maximoDePesquisas) pesquisas desta vez. Use o que já achou ou termine.")
        }
        pesquisas += 1
        do {
            return try receber(try await navegador.pesquisar(consulta, em: sessao))
        } catch let erro as ErroDoMotor {
            if case .limiteDoPlano(let ate) = erro { semCota = PesquisaSemCota(ate: ate) }
            throw erro
        }
    }

    func abrirPagina(_ texto: String) async throws -> String {
        guard let navegador else { throw FerramentaIndisponivel() }
        try conferir()
        guard paginas < Self.maximoDePaginas else {
            throw Atendente.Recusa("Você já abriu as \(Self.maximoDePaginas) páginas desta vez. Use o que já leu ou termine.")
        }
        paginas += 1
        let endereco = try EnderecoDaWeb(texto)
        let chegada = try await navegador.abrir(endereco, em: sessao, suas: [Self.intencao]) { [weak self] acao in
            await self?.autorizar(acao) ?? false
        }
        // O site pode ter mandado para outro endereço: a pessoa chega à mesma página pelos dois.
        let final = chegada.endereco.flatMap { try? EnderecoDaWeb($0.absoluteString) }
        return try receber(chegada, abertas: [endereco] + (final.map { [$0] } ?? []))
    }

    /// Guarda os endereços que o Claude passa a ver. É contra eles que o Link de cada Item é conferido.
    private func receber(_ chegada: Navegador.Chegada, abertas: [EnderecoDaWeb] = []) throws -> String {
        try conferir()
        let citados = Set(EnderecoDaWeb.achar(em: chegada.texto).map(\.chave))
        let lidas = Set(abertas.map(\.chave))
        triagem.contexto.vistos.formUnion(citados.union(lidas))
        for chave in lidas { triagem.contexto.abertas[chave] = agora() }
        if chegada.suspeita {
            suspeito = true
            triagem.contexto.suspeitos.formUnion(citados.union(lidas))
        }
        return chegada.texto
    }

    private func autorizar(_ acao: Acao) async -> Bool {
        await porteiro.autorizar(acao, pasta: pasta, contexto: Porteiro.Contexto(
            conversa: nil, titulo: "Feed", leuPessoal: false, vestigios: vestigios, intencao: [Self.intencao]
        ))
    }

    // MARK: Entregar

    func publicarNoFeed(_ proposta: PropostaDeItem) async throws -> String {
        try conferir()
        switch triagem.aceitar(proposta, agora: agora()) {
        case .success:
            anotador?.decidir(
                .feed,
                "Feed aceito: \(proposta.titulo)",
                resultado: "aceito",
                campos: ["titulo": proposta.titulo, "endereco": proposta.link]
            )
            let (quantos, maximo) = (triagem.aceitos.count, triagem.contexto.itensPorVez)
            return triagem.cheia ? "Guardado. O feed desta vez está completo, com \(maximo). Pode terminar."
                : "Guardado: \(quantos) de \(maximo). Mande outro se achar algo que valha a pena, ou termine."
        case .failure(let recusa):
            recusados += 1
            anotador?.decidir(
                .feed,
                "Feed recusado: \(proposta.titulo)",
                resultado: "recusado",
                motivo: recusa.description,
                campos: ["titulo": proposta.titulo, "endereco": proposta.link]
            )
            throw recusa
        }
    }

    func nadaNovo(_ motivo: String) async throws -> String {
        try conferir()
        guard triagem.aceitos.isEmpty else { return "Os itens guardados vão para o feed. Pode terminar." }
        let motivo = String(motivo.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        self.motivo = motivo.isEmpty ? "O assistente não achou nada que valesse a pena." : motivo
        return "Certo: nada entra no feed desta vez. Pode terminar."
    }
}
