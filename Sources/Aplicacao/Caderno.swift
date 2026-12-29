import Dominio
import Foundation

/// O MEMORIA.md em uso no app. Cada mudança passa por aqui, uma de cada vez, e só aparece depois de gravada.
///
/// Toda mudança relê o arquivo antes: a pessoa pode ter editado o texto num editor, e o `memoria perfil aceitar` também
/// mexe nele com o app aberto. A mudança é por tópico, então o que ela escreveu não se perde.
public actor Caderno {
    private let editor: EditorDeDocumento
    private let agora: @Sendable () -> Date
    private let aoApagarTudo: (@Sendable () async -> Void)?

    /// O documento a cada mudança.
    public nonisolated let mudancas: AsyncStream<DocumentoMarkdown>
    private let avisar: AsyncStream<DocumentoMarkdown>.Continuation

    /// `aoApagarTudo` descarta o que depende da memória que foi apagada, como as Leituras guardadas.
    public init(
        arquivo: any ArquivoDeDocumento, historico: (any Historico)? = nil, fichas: (any ArquivoDeFichas)? = nil,
        agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent },
        aoApagarTudo: (@Sendable () async -> Void)? = nil
    ) {
        editor = EditorDeDocumento(arquivo: arquivo, historico: historico, fichas: fichas, qual: .memoria, agora: agora, fuso: fuso)
        self.agora = agora
        self.aoApagarTudo = aoApagarTudo
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Onde o arquivo está, para abrir no editor da pessoa.
    public nonisolated var caminho: URL? { editor.arquivo.caminho }

    /// A última falha ao guardar o histórico. Não impede a gravação.
    public var falhaNoHistorico: String? { editor.falhaNoHistorico }

    /// A última falha ao ler ou gravar a Procedência.
    public var falhaNasFichas: String? { editor.falhaNasFichas }

    /// Lê do disco, reconcilia a Procedência e avisa quem acompanha.
    @discardableResult
    public func ler() throws -> DocumentoMarkdown {
        let (documento, _) = try editor.lerEReconciliar()
        avisar.yield(documento)
        return documento
    }

    /// O documento e a Procedência sem gravar nada nem avisar ninguém, para as Ferramentas de investigação.
    public func lerSemGravar() throws -> (documento: DocumentoMarkdown, fichas: [FichaDeTopico]) {
        let (documento, fichario) = try editor.lerSemGravar()
        return (documento, fichario.fichas)
    }

    /// Como está no disco, sem avisar ninguém.
    public func atual() throws -> DocumentoMarkdown { try editor.arquivo.carregar() }

    /// Nulo sem nada para contar. Uma falha ao ler conta como memória vazia: a conversa segue sem ela.
    public func texto(para destino: Perfil.Destino) -> String? {
        guard let documento = try? editor.arquivo.carregar() else { return nil }
        let texto = documento.texto(para: destino)
        return texto.isEmpty ? nil : texto
    }

    // MARK: Procedência e Revisão

    public func procedencias() throws -> [FichaDeTopico] { try editor.procedencias() }

    public func paraRevisar(hoje: Date) throws -> [ItemParaRevisar] { try editor.paraRevisar(hoje: hoje) }

    public func confirmar(_ topico: ReferenciaDeTopico) throws {
        _ = try editor.confirmar(topico)
    }

    public func corrigir(_ topico: ReferenciaDeTopico, para texto: String) throws {
        let (documento, mudou) = try editor.corrigir(topico, para: texto)
        if mudou { avisar.yield(documento) }
    }

    public func esquecer(_ topico: ReferenciaDeTopico) throws {
        let (documento, mudou) = try editor.esquecer(topico)
        if mudou { avisar.yield(documento) }
    }

    public func aceitar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws {
        let (documento, mudou) = try editor.aceitar(sugestao, em: topico)
        if mudou { avisar.yield(documento) }
    }

    public func recusar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws {
        _ = try editor.recusar(sugestao, em: topico)
    }

    // MARK: Janela

    /// Grava o texto inteiro que a pessoa escreveu. Com `esperado`, recusa (`ConflitoDeArquivo`) se o disco mudou desde que ela abriu.
    @discardableResult
    public func salvarTexto(_ texto: String, seAindaFor esperado: String? = nil) throws -> DocumentoMarkdown {
        let documento = try editor.salvarTexto(texto, seAindaFor: esperado, quem: .janela)
        avisar.yield(documento)
        return documento
    }

    // MARK: Anotar

    /// Devolve o que de fato mudou.
    public func anotar(_ fatos: [Perfil.Fato], origem: Perfil.Origem) throws -> [Perfil.Anotacao] {
        var anotacoes: [Perfil.Anotacao] = []
        let (quem, conversas) = Self.autor(origem)
        let (documento, _) = try editor.mudar(quem: quem, conversas: conversas) { documento in
            anotacoes = []
            var resultados: [DocumentoMarkdown.ResultadoDaMudanca] = []
            for fato in fatos.prefix(Perfil.maximoDeFatos) {
                let limpo = DocumentoMarkdown.emUmaLinha(Segredos.ocultar(fato.texto))
                let texto = limpo.count <= Perfil.maximoDoItem ? limpo : String(limpo.prefix(Perfil.maximoDoItem - 1)) + "…"
                guard !texto.isEmpty else { continue }
                let mudanca: DocumentoMarkdown.Mudanca
                if let alvo = fato.substitui, let achado = Self.achar(alvo, em: documento) {
                    mudanca = .trocar(secao: achado.secao, alvo: achado.texto, texto: texto)
                } else {
                    mudanca = .acrescentar(secao: fato.categoria.titulo, texto: texto)
                }
                if let resultado = documento.aplicar(mudanca) {
                    resultados.append(resultado)
                    anotacoes.append(Perfil.Anotacao(secao: resultado.secao, texto: resultado.depois ?? texto, antes: resultado.antes))
                }
            }
            return resultados
        }
        if !anotacoes.isEmpty { avisar.yield(documento) }
        return anotacoes
    }

    /// Falso quando o tópico mudou depois da anotação: ele fica como está.
    @discardableResult
    public func desfazer(_ anotacao: Perfil.Anotacao) throws -> Bool {
        var voltou = false
        let (documento, _) = try editor.mudar(quem: .desfazer) { documento in
            voltou = false
            guard documento.topicos(da: anotacao.secao).contains(where: { $0.texto == anotacao.texto }) else { return [] }
            let mudanca: DocumentoMarkdown.Mudanca = anotacao.antes.map { .trocar(secao: anotacao.secao, alvo: anotacao.texto, texto: $0) }
                ?? .apagar(secao: anotacao.secao, alvo: anotacao.texto)
            guard let resultado = documento.aplicar(mudanca) else { return [] }
            voltou = true
            return [resultado]
        }
        if voltou { avisar.yield(documento) }
        return voltou
    }

    /// Volta cada tópico do registro que ainda tem o texto de depois. Os que mudaram depois ficam.
    @discardableResult
    public func desfazer(registro: RegistroDeMudanca) throws -> DocumentoMarkdown.ResultadoDoDesfazer {
        let resultado = try editor.desfazer(registro)
        if resultado.revertidos > 0, let documento = try? editor.arquivo.carregar() { avisar.yield(documento) }
        return resultado
    }

    /// Nulo quando o texto está vazio, ou quando a seção já tem um tópico igual.
    @discardableResult
    public func acrescentar(_ texto: String, em categoria: Perfil.Categoria, origem: Perfil.Origem = .voce) throws -> Perfil.Anotacao? {
        let texto = try Perfil.normalizado(texto)
        var anotacao: Perfil.Anotacao?
        let (quem, conversas) = Self.autor(origem)
        let (documento, _) = try editor.mudar(quem: quem, conversas: conversas) { documento in
            anotacao = nil
            guard let resultado = documento.aplicar(.acrescentar(secao: categoria.titulo, texto: texto)) else { return [] }
            anotacao = Perfil.Anotacao(secao: resultado.secao, texto: texto, antes: nil)
            return [resultado]
        }
        if anotacao != nil { avisar.yield(documento) }
        return anotacao
    }

    // MARK: Consolidador e `memoria perfil`

    /// Aplica só as mudanças, sem reescrever o arquivo. Devolve as que de fato mudaram algo.
    @discardableResult
    public func aplicar(
        _ mudancas: [DocumentoMarkdown.Mudanca], de quem: AutorDaMudanca, conversas: [UUID] = [], resumo: String? = nil
    ) throws -> [DocumentoMarkdown.ResultadoDaMudanca] {
        let (documento, resultados) = try editor.mudar(quem: quem, conversas: conversas, resumo: resumo) { documento in
            mudancas.compactMap { documento.aplicar($0) }
        }
        if !resultados.isEmpty { avisar.yield(documento) }
        return resultados
    }

    /// Aplica mudanças com Procedência, transformando Leitura sobre Confiança alta em Sugestão guardada.
    @discardableResult
    public func aplicar(
        _ mudancas: [MudancaComProcedencia], de quem: AutorDaMudanca, conversas: [UUID] = [], resumo: String? = nil
    ) throws -> ResultadoDaAplicacao {
        let (documento, resultado) = try editor.aplicar(mudancas, de: quem, conversas: conversas, resumo: resumo)
        if !resultado.aplicadas.isEmpty { avisar.yield(documento) }
        return resultado
    }

    /// O `memoria perfil aceitar`: troca só os tópicos da seção "Trabalho, das suas notas".
    public func trocarNotas(por topicos: [String]) throws {
        let limpos = topicos.map { Segredos.ocultar(DocumentoMarkdown.emUmaLinha($0)) }
        let (documento, resultados) = try editor.mudar(quem: .notas) { documento in
            documento.substituirTopicos(da: ModeloInicial.secaoNotas, por: limpos)
        }
        if !resultados.isEmpty { avisar.yield(documento) }
    }

    /// Volta ao modelo inicial, apaga as versões guardadas e descarta o que dependia da memória antiga.
    public func apagarTudo() async throws {
        let modelo = DocumentoMarkdown(ModeloInicial.memoria)
        try editor.arquivo.salvar(modelo)
        editor.tentarNasFichas { try editor.fichas?.salvar(Fichario(criadoEm: agora())) }
        editor.tentarNoHistorico { try editor.historico?.apagarVersoes(de: .memoria) }
        await aoApagarTudo?()
        avisar.yield(modelo)
    }

    // MARK: Histórico

    public func registrosRecentes(limite: Int = 30) -> [RegistroDeMudanca] { editor.registros(limite: limite) }

    public func versoesGuardadas() -> [VersaoGuardada] { editor.versoes() }

    // MARK: Apoio

    private static func autor(_ origem: Perfil.Origem) -> (AutorDaMudanca, [UUID]) {
        switch origem {
        case .conversa(let id): (.aprendiz, [id])
        case .conversaInicial, .doMac: (.apresentacao, [])
        case .destilado: (.notas, [])
        case .voce: (.janela, [])
        }
    }

    private static func achar(_ texto: String, em documento: DocumentoMarkdown) -> DocumentoMarkdown.Topico? {
        let topicos = documento.todosOsTopicos
        return topicos.first { $0.texto == texto } ?? topicos.first { !texto.isEmpty && DocumentoMarkdown.iguais($0.texto, texto) }
    }
}
