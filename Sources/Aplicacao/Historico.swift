import Dominio
import Foundation
import Synchronization

/// Os dois arquivos que têm versões guardadas.
public enum ArquivoHistorico: String, Codable, CaseIterable, Sendable {
    case memoria = "MEMORIA"
    case alma = "SOUL"
}

/// Quem mudou um dos arquivos.
public enum AutorDaMudanca: String, Codable, Sendable {
    case consolidador, lapidador, aprendiz, janela, apresentacao, notas, desfazer, versao, revisao, operacional
}

/// Onde a Procedência de um documento Markdown fica guardada (`<documento>.procedencia.json`).
public protocol ArquivoDeFichas: Sendable {
    /// Nulo quando ainda não existe.
    func carregar() throws -> Fichario?
    /// Como `carregar`, sem tocar no disco nem num arquivo estragado.
    func carregarSemMexer() throws -> Fichario?
    func salvar(_ fichario: Fichario) throws
}

extension ArquivoDeFichas {
    public func carregarSemMexer() throws -> Fichario? { try carregar() }
}

/// Identifica um Tópico dentro de um documento para revisão (Confirmar, Corrigir, Esquecer, Aceitar, Recusar).
public struct ReferenciaDeTopico: Hashable, Sendable {
    public let secao: String
    public let texto: String

    public init(secao: String, texto: String) {
        self.secao = secao
        self.texto = texto
    }

    public init(_ item: ItemParaRevisar) {
        self.secao = item.secao
        self.texto = item.texto
    }
}

/// O que `aplicar` com Procedência fez: o que entrou no texto e quantas mudanças de Leitura viraram Sugestão guardada.
public struct ResultadoDaAplicacao: Hashable, Sendable {
    public let aplicadas: [DocumentoMarkdown.ResultadoDaMudanca]
    public let sugestoes: Int

    public init(aplicadas: [DocumentoMarkdown.ResultadoDaMudanca], sugestoes: Int) {
        self.aplicadas = aplicadas
        self.sugestoes = sugestoes
    }
}

/// Uma gravação: quem, quando, de quais conversas, e o texto de antes e de depois de cada mudança.
public struct RegistroDeMudanca: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let quem: AutorDaMudanca
    public let quando: Date
    public let conversas: [UUID]
    /// O que a Revisão contou do que mudou.
    public let resumo: String?
    public let mudancas: [DocumentoMarkdown.ResultadoDaMudanca]
    public var desfeito: Bool

    public init(
        id: UUID = UUID(), quem: AutorDaMudanca, quando: Date, conversas: [UUID] = [], resumo: String? = nil,
        mudancas: [DocumentoMarkdown.ResultadoDaMudanca], desfeito: Bool = false
    ) {
        self.id = id
        self.quem = quem
        self.quando = quando
        self.conversas = conversas
        self.resumo = resumo
        self.mudancas = mudancas
        self.desfeito = desfeito
    }
}

/// Uma cópia do arquivo como era antes de uma gravação.
public struct VersaoGuardada: Hashable, Identifiable, Sendable {
    public let id: String
    public let quando: Date
    public let texto: String

    public init(id: String, quando: Date, texto: String) {
        self.id = id
        self.quando = quando
        self.texto = texto
    }
}

/// Guarda as versões anteriores dos dois arquivos e o registro de cada mudança.
public protocol Historico: Sendable {
    func guardarVersao(_ texto: String, de arquivo: ArquivoHistorico, quando: Date) throws
    /// As mais novas primeiro.
    func versoes(de arquivo: ArquivoHistorico) throws -> [VersaoGuardada]
    func apagarVersoes(de arquivo: ArquivoHistorico) throws
    func registrar(_ registro: RegistroDeMudanca, em arquivo: ArquivoHistorico) throws
    /// Os mais novos primeiro.
    func registros(de arquivo: ArquivoHistorico, limite: Int) throws -> [RegistroDeMudanca]
    func marcarDesfeito(_ registro: RegistroDeMudanca.ID, em arquivo: ArquivoHistorico) throws
}

/// Lê, muda e grava um dos arquivos com a trava de conflito, guardando a versão anterior, o registro e a Procedência.
/// Falhar ao guardar o histórico ou a Procedência nunca impede a gravação do documento.
final class EditorDeDocumento: Sendable {
    let arquivo: any ArquivoDeDocumento
    let historico: (any Historico)?
    let fichas: (any ArquivoDeFichas)?
    let qual: ArquivoHistorico
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone
    private let falha = Mutex<String?>(nil)
    private let falhaFichas = Mutex<String?>(nil)

    init(
        arquivo: any ArquivoDeDocumento, historico: (any Historico)?, fichas: (any ArquivoDeFichas)? = nil,
        qual: ArquivoHistorico, agora: @escaping @Sendable () -> Date,
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivo = arquivo
        self.historico = historico
        self.fichas = fichas
        self.qual = qual
        self.agora = agora
        self.fuso = fuso
    }

    /// A última falha ao guardar o histórico.
    var falhaNoHistorico: String? { falha.withLock { $0 } }

    /// A última falha ao ler ou gravar a Procedência.
    var falhaNasFichas: String? { falhaFichas.withLock { $0 } }

    func tentarNoHistorico(_ operacao: () throws -> Void) {
        do { try operacao() } catch { falha.withLock { $0 = "\(error)" } }
    }

    func tentarNasFichas(_ operacao: () throws -> Void) {
        do {
            try operacao()
            falhaFichas.withLock { $0 = nil }
        } catch {
            falhaFichas.withLock { $0 = "\(error)" }
        }
    }

    // MARK: Fichário e Reconciliação

    /// Carrega o Fichario reconciliado com `documento` (ou migra na primeira vez). Diz também se ele mudou.
    private func ficharioReconciliado(para documento: DocumentoMarkdown, em quando: Date) -> (fichario: Fichario, mudou: Bool) {
        guard let fichas else { return (Fichario(criadoEm: quando), false) }
        do {
            if let existente = try fichas.carregar() {
                let reconciliado = existente.reconciliado(com: documento, agora: quando)
                return (reconciliado, reconciliado != existente)
            }
            return (Fichario.migrar(documento, agora: quando, fuso: fuso()), true)
        } catch {
            falhaFichas.withLock { $0 = "\(error)" }
            return (Fichario.migrar(documento, agora: quando, fuso: fuso()), true)
        }
    }

    /// Lê o documento e reconcilia o Fichario. Se algo mudou (edição de fora ou primeira vez), grava só o Fichario.
    func lerEReconciliar() throws -> (documento: DocumentoMarkdown, fichario: Fichario) {
        let documento = try arquivo.carregar()
        guard fichas != nil else { return (documento, Fichario(criadoEm: agora())) }
        let (fichario, mudou) = ficharioReconciliado(para: documento, em: agora())
        if mudou { tentarNasFichas { try fichas?.salvar(fichario) } }
        return (documento, fichario)
    }

    /// Como `lerEReconciliar`, sem gravar nada: a Reconciliação fica só na memória.
    func lerSemGravar() throws -> (documento: DocumentoMarkdown, fichario: Fichario) {
        let documento = try arquivo.carregarSemCriar()
        let quando = agora()
        guard let fichas else { return (documento, Fichario(criadoEm: quando)) }
        let guardado = (try? fichas.carregarSemMexer()) ?? nil
        let fichario = guardado.map { $0.reconciliado(com: documento, agora: quando) }
            ?? Fichario.migrar(documento, agora: quando, fuso: fuso())
        return (documento, fichario)
    }

    func procedencias() throws -> [FichaDeTopico] {
        try lerEReconciliar().fichario.fichas
    }

    func paraRevisar(hoje: Date) throws -> [ItemParaRevisar] {
        let (documento, fichario) = try lerEReconciliar()
        return fichario.itensParaRevisar(em: documento, hoje: hoje)
    }

    // MARK: Mudanças

    /// A Procedência padrão de cada autor quando quem chama não passa uma própria.
    private func procedenciaPadrao(de quem: AutorDaMudanca, conversas: [UUID], em quando: Date) -> Procedencia {
        switch quem {
        case .janela, .apresentacao, .notas, .desfazer, .versao, .revisao:
            Procedencia(origem: .voce, registrado: quando, confianca: .alta)
        case .aprendiz, .consolidador, .lapidador:
            Procedencia(origem: .conversa(conversas), registrado: quando, confianca: .media)
        case .operacional:
            Procedencia(origem: .agente(tarefa: conversas.first ?? UUID()), registrado: quando, confianca: .media)
        }
    }

    /// Relê o disco, muda e grava seguindo a ordem: Fichario unido, documento com `seAindaFor`, Fichario final.
    /// Se o arquivo mudou no meio, relê e refaz tudo (inclusive o Fichario), até 3 vezes.
    @discardableResult
    func mudar(
        quem: AutorDaMudanca, conversas: [UUID] = [], resumo: String? = nil, limiteDeCaracteres: Int? = nil,
        procedencia procedenciaFixa: Procedencia? = nil,
        _ operacao: (inout DocumentoMarkdown) throws -> [DocumentoMarkdown.ResultadoDaMudanca]
    ) throws -> (documento: DocumentoMarkdown, resultados: [DocumentoMarkdown.ResultadoDaMudanca]) {
        for _ in 0..<3 {
            let antes = try arquivo.carregar()
            let quando = agora()
            let ficharioAntes = fichas != nil ? ficharioReconciliado(para: antes, em: quando).fichario : nil
            var depois = antes
            let resultados = try operacao(&depois)
            guard !resultados.isEmpty, depois != antes else { return (antes, []) }
            if let limite = limiteDeCaracteres, depois.texto.count > limite { return (antes, []) }

            let procedencia = procedenciaFixa ?? procedenciaPadrao(de: quem, conversas: conversas, em: quando)
            let ficharioDepois = ficharioAntes?.registrando(resultados, procedencia)
            if let ficharioAntes, let ficharioDepois {
                tentarNasFichas { try fichas?.salvar(ficharioAntes.unido(com: ficharioDepois)) }
            }
            do {
                try arquivo.salvar(depois, seAindaFor: antes.texto)
            } catch is ConflitoDeArquivo {
                continue
            }
            if let ficharioDepois {
                tentarNasFichas { try fichas?.salvar(ficharioDepois) }
            }
            registrar(antes: antes.texto, quem: quem, conversas: conversas, resumo: resumo, resultados: resultados)
            return (depois, resultados)
        }
        throw ConflitoDeArquivo()
    }

    /// Aplica uma lista de mudanças com Procedência própria, separando Sugestões guardadas (Leitura sobre Confiança alta).
    func aplicar(
        _ mudancas: [MudancaComProcedencia], de quem: AutorDaMudanca, conversas: [UUID] = [],
        resumo: String? = nil, limiteDeCaracteres: Int? = nil
    ) throws -> (documento: DocumentoMarkdown, resultado: ResultadoDaAplicacao) {
        for _ in 0..<3 {
            let antes = try arquivo.carregar()
            let quando = agora()
            let ficharioAntes = ficharioReconciliado(para: antes, em: quando).fichario
            let (paraAplicar, sugeridas) = ficharioAntes.separar(mudancas, em: antes)

            var depois = antes
            var aplicadas: [(DocumentoMarkdown.ResultadoDaMudanca, Procedencia)] = []
            for item in paraAplicar {
                if let resultado = depois.aplicar(item.mudanca) {
                    aplicadas.append((resultado, item.procedencia))
                }
            }
            if let limite = limiteDeCaracteres, depois.texto.count > limite {
                return (antes, ResultadoDaAplicacao(aplicadas: [], sugestoes: 0))
            }

            let novasSugestoes = Self.contarNovasSugestoes(antes: ficharioAntes, sugeridas: sugeridas)
            var ficharioDepois = ficharioAntes.unido(com: sugeridas)
            for (resultado, procedencia) in aplicadas {
                ficharioDepois = ficharioDepois.registrando([resultado], procedencia)
            }

            let resultados = aplicadas.map(\.0)
            if resultados.isEmpty || depois == antes {
                if novasSugestoes > 0 {
                    tentarNasFichas { try fichas?.salvar(ficharioDepois) }
                }
                return (antes, ResultadoDaAplicacao(aplicadas: [], sugestoes: novasSugestoes))
            }

            if fichas != nil {
                tentarNasFichas { try fichas?.salvar(ficharioAntes.unido(com: ficharioDepois)) }
            }
            do {
                try arquivo.salvar(depois, seAindaFor: antes.texto)
            } catch is ConflitoDeArquivo {
                continue
            }
            if fichas != nil {
                tentarNasFichas { try fichas?.salvar(ficharioDepois) }
            }
            registrar(antes: antes.texto, quem: quem, conversas: conversas, resumo: resumo, resultados: resultados)
            return (depois, ResultadoDaAplicacao(aplicadas: resultados, sugestoes: novasSugestoes))
        }
        throw ConflitoDeArquivo()
    }

    private static func contarNovasSugestoes(antes: Fichario, sugeridas: Fichario) -> Int {
        var total = 0
        for ficha in sugeridas.fichas {
            let anteriores = antes.ficha(da: ficha.secao, ficha.texto)?.sugestoes.count ?? 0
            total += max(0, ficha.sugestoes.count - anteriores)
        }
        return total
    }

    // MARK: Revisão de Tópicos

    /// Dá Confiança alta ao Tópico, guarda a data de confirmação e recalcula a Data de revisão.
    @discardableResult
    func confirmar(_ topico: ReferenciaDeTopico) throws -> Bool {
        let (_, fichario) = try lerEReconciliar()
        guard let indice = fichario.fichas.firstIndex(where: { $0.secao == topico.secao && $0.texto == topico.texto }) else { return false }
        let quando = agora()
        var novo = fichario
        novo.fichas[indice].procedencia.confianca = .alta
        novo.fichas[indice].procedencia.confirmado = quando
        novo.fichas[indice].procedencia.reverEm = PoliticaDeRevisao.data(confianca: .alta, secao: topico.secao, desde: quando)
        tentarNasFichas { try fichas?.salvar(novo) }
        return true
    }

    /// Troca o texto do Tópico com origem "você" e Confiança alta.
    func corrigir(_ topico: ReferenciaDeTopico, para texto: String) throws -> (documento: DocumentoMarkdown, mudou: Bool) {
        let quando = agora()
        let proc = Procedencia(
            origem: .voce, registrado: quando, mudado: quando, confirmado: quando, confianca: .alta,
            reverEm: PoliticaDeRevisao.data(confianca: .alta, secao: topico.secao, desde: quando)
        )
        let (documento, resultados) = try mudar(quem: .revisao, procedencia: proc) { doc in
            doc.aplicar(.trocar(secao: topico.secao, alvo: topico.texto, texto: texto)).map { [$0] } ?? []
        }
        return (documento, !resultados.isEmpty)
    }

    /// Apaga o Tópico com registro no Histórico.
    func esquecer(_ topico: ReferenciaDeTopico) throws -> (documento: DocumentoMarkdown, mudou: Bool) {
        let (documento, resultados) = try mudar(quem: .revisao) { doc in
            doc.aplicar(.apagar(secao: topico.secao, alvo: topico.texto)).map { [$0] } ?? []
        }
        return (documento, !resultados.isEmpty)
    }

    /// Aplica uma Sugestão guardada com origem "você" e Confiança alta.
    func aceitar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws -> (documento: DocumentoMarkdown, mudou: Bool) {
        let (atual, fichario) = try lerEReconciliar()
        guard let ficha = fichario.ficha(da: topico.secao, topico.texto),
              let escolhida = ficha.sugestoes.first(where: { $0.id == sugestao })
        else { return (atual, false) }

        let mudanca: DocumentoMarkdown.Mudanca = switch escolhida.acao {
        case .trocar: .trocar(secao: topico.secao, alvo: topico.texto, texto: escolhida.texto ?? "")
        case .apagar: .apagar(secao: topico.secao, alvo: topico.texto)
        }
        let quando = agora()
        let proc = Procedencia(
            origem: .voce, registrado: quando, mudado: quando, confirmado: quando, confianca: .alta,
            reverEm: PoliticaDeRevisao.data(confianca: .alta, secao: topico.secao, desde: quando)
        )
        let (documento, resultados) = try mudar(quem: .revisao, procedencia: proc) { doc in
            doc.aplicar(mudanca).map { [$0] } ?? []
        }
        if resultados.isEmpty {
            _ = try recusar(sugestao, em: topico)
        }
        return (documento, !resultados.isEmpty)
    }

    /// Descarta uma Sugestão guardada sem alterar o texto do documento.
    @discardableResult
    func recusar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws -> Bool {
        let (_, fichario) = try lerEReconciliar()
        guard let indice = fichario.fichas.firstIndex(where: { $0.secao == topico.secao && $0.texto == topico.texto }) else { return false }
        var novo = fichario
        let antes = novo.fichas[indice].sugestoes.count
        novo.fichas[indice].sugestoes.removeAll { $0.id == sugestao }
        guard novo.fichas[indice].sugestoes.count < antes else { return false }
        tentarNasFichas { try fichas?.salvar(novo) }
        return true
    }

    /// Sobe para alta a Confiança das fichas registradas por uma tarefa do Agente (quando o PR é aceito).
    @discardableResult
    func subirConfianca(da tarefa: UUID) throws -> Bool {
        let (_, fichario) = try lerEReconciliar()
        let quando = agora()
        var novo = fichario
        var mudou = false
        for indice in novo.fichas.indices {
            guard novo.fichas[indice].procedencia.origem == .agente(tarefa: tarefa) else { continue }
            novo.fichas[indice].procedencia.confianca = .alta
            novo.fichas[indice].procedencia.confirmado = quando
            novo.fichas[indice].procedencia.reverEm = PoliticaDeRevisao.data(
                confianca: .alta, secao: novo.fichas[indice].secao, desde: quando
            )
            mudou = true
        }
        if mudou { tentarNasFichas { try fichas?.salvar(novo) } }
        return mudou
    }

    // MARK: Histórico e Desfazer

    func registrar(
        antes: String, quem: AutorDaMudanca, conversas: [UUID], resumo: String?, resultados: [DocumentoMarkdown.ResultadoDaMudanca],
        guardandoAVersao: Bool = true
    ) {
        guard let historico else { return }
        let quando = agora()
        tentarNoHistorico {
            if guardandoAVersao { try historico.guardarVersao(antes, de: qual, quando: quando) }
            try historico.registrar(
                RegistroDeMudanca(quem: quem, quando: quando, conversas: conversas, resumo: resumo, mudancas: resultados), em: qual
            )
        }
    }

    /// Guarda uma versão sem registrar mudança nenhuma. Para guardar a atual antes de gravar outra por cima.
    func guardarVersao(_ texto: String) {
        guard let historico else { return }
        let quando = agora()
        tentarNoHistorico { try historico.guardarVersao(texto, de: qual, quando: quando) }
    }

    func registros(limite: Int = 30) -> [RegistroDeMudanca] {
        guard let historico else { return [] }
        return (try? historico.registros(de: qual, limite: limite)) ?? []
    }

    func versoes() -> [VersaoGuardada] {
        guard let historico else { return [] }
        return (try? historico.versoes(de: qual)) ?? []
    }

    /// Volta cada tópico que ainda tem o texto de depois e mantém os outros. Tópicos restaurados ganham Confiança alta.
    func desfazer(_ registro: RegistroDeMudanca) throws -> DocumentoMarkdown.ResultadoDoDesfazer {
        var (revertidos, mantidos) = (0, 0)
        try mudar(quem: .desfazer) { documento in
            (revertidos, mantidos) = (0, 0)
            var inversos: [DocumentoMarkdown.ResultadoDaMudanca] = []
            for resultado in registro.mudancas.reversed() {
                if documento.reverter(resultado) {
                    revertidos += 1
                    inversos.append(Self.inverso(resultado))
                } else {
                    mantidos += 1
                }
            }
            return inversos
        }
        if revertidos > 0 { tentarNoHistorico { try historico?.marcarDesfeito(registro.id, em: qual) } }
        return DocumentoMarkdown.ResultadoDoDesfazer(revertidos: revertidos, mantidos: mantidos)
    }

    /// O que um desfazer fez, visto como uma mudança.
    static func inverso(_ resultado: DocumentoMarkdown.ResultadoDaMudanca) -> DocumentoMarkdown.ResultadoDaMudanca {
        DocumentoMarkdown.ResultadoDaMudanca(
            secao: resultado.secao, antes: resultado.depois, depois: resultado.antes,
            linhasAntes: resultado.depois.map { ["- \($0)"] }, posicaoNaSecao: resultado.posicaoNaSecao
        )
    }

    /// Grava o que a pessoa escreveu na janela, se o arquivo ainda for o que ela abriu.
    func salvarTexto(_ texto: String, seAindaFor esperado: String?, quem: AutorDaMudanca) throws -> DocumentoMarkdown {
        let antes = try arquivo.carregar()
        let novo = DocumentoMarkdown(texto)
        guard novo != antes else { return antes }
        let quando = agora()
        let ficharioAntes = fichas != nil ? ficharioReconciliado(para: antes, em: quando).fichario : nil
        let ficharioDepois = ficharioAntes?.reconciliado(com: novo, agora: quando)
        if let ficharioAntes, let ficharioDepois {
            tentarNasFichas { try fichas?.salvar(ficharioAntes.unido(com: ficharioDepois)) }
        }
        if let esperado { try arquivo.salvar(novo, seAindaFor: esperado) } else { try arquivo.salvar(novo) }
        if let ficharioDepois {
            tentarNasFichas { try fichas?.salvar(ficharioDepois) }
        }
        registrar(antes: antes.texto, quem: quem, conversas: [], resumo: nil, resultados: Self.diferenca(de: antes, para: novo))
        return novo
    }

    /// O que a pessoa tirou e o que pôs, por seção, como mudanças que dão para desfazer.
    static func diferenca(de antes: DocumentoMarkdown, para depois: DocumentoMarkdown) -> [DocumentoMarkdown.ResultadoDaMudanca] {
        var simulado = antes
        var resultados: [DocumentoMarkdown.ResultadoDaMudanca] = []
        var restantes = depois.todosOsTopicos.map { ($0.secao, $0.texto) }
        var tirados: [DocumentoMarkdown.Topico] = []
        for topico in antes.todosOsTopicos {
            if let posicao = restantes.firstIndex(where: { $0.0 == topico.secao && $0.1 == topico.texto }) {
                restantes.remove(at: posicao)
            } else {
                tirados.append(topico)
            }
        }
        for topico in tirados {
            if let resultado = simulado.aplicar(.apagar(secao: topico.secao, alvo: topico.texto)) { resultados.append(resultado) }
        }
        for (secao, texto) in restantes where !texto.isEmpty {
            if let resultado = simulado.aplicar(.acrescentar(secao: secao, texto: texto)) { resultados.append(resultado) }
        }
        return resultados
    }
}
