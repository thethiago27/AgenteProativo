import Dominio
import Foundation

/// Onde cada Memória de projeto guarda o texto, a Procedência e o Histórico.
public protocol ArquivosDeProjetos: Sendable {
    /// Carrega do modelo inicial quando o arquivo ainda não existe.
    func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento
    func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas
    func historico(_ repositorio: Repositorio) -> any Historico
}

/// Lê e muda as Memórias de projeto (`conhecimento/projetos/<dono>/<repo>.md`), um pedido de cada vez.
public actor CadernoDeProjetos {
    public static let maximoDoArquivo = 20_000
    public static let maximoParaTarefa = 8_000
    public static let maximoDeProjetos = 50

    private let arquivos: any ArquivosDeProjetos
    private let listarConhecidos: @Sendable () async -> [Repositorio]
    private let registroDeExposicoes: RegistroDeExposicoes?
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone

    public nonisolated let mudancas: AsyncStream<Repositorio>
    private let avisar: AsyncStream<Repositorio>.Continuation

    public init(
        arquivos: any ArquivosDeProjetos,
        conhecidos: @escaping @Sendable () async -> [Repositorio],
        registroDeExposicoes: RegistroDeExposicoes? = nil,
        agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivos = arquivos
        self.listarConhecidos = conhecidos
        self.registroDeExposicoes = registroDeExposicoes
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(8))
    }

    private func editor(de repositorio: Repositorio) -> EditorDeDocumento {
        EditorDeDocumento(
            arquivo: arquivos.documento(repositorio),
            historico: arquivos.historico(repositorio),
            fichas: arquivos.fichas(repositorio),
            qual: .memoria,
            agora: agora,
            fuso: fuso
        )
    }

    public func conhecidos() async -> [Repositorio] {
        var vistos: Set<String> = []
        var lista: [Repositorio] = []
        for repo in await listarConhecidos() {
            let chave = repo.description.lowercased()
            guard vistos.insert(chave).inserted else { continue }
            lista.append(repo)
            if lista.count == Self.maximoDeProjetos { break }
        }
        return lista
    }

    public nonisolated func caminho(de repositorio: Repositorio) -> URL? {
        arquivos.documento(repositorio).caminho
    }

    /// Lê e reconcilia a Procedência e as identidades de Lição (sem tocar no Markdown). Também limpa exposições órfãs (Req 12.6, 14.7).
    public func ler(_ repositorio: Repositorio) async throws -> DocumentoMarkdown {
        let ed = editor(de: repositorio)
        let (documento, fichario) = try ed.lerEReconciliar()
        let (comIDs, mudou) = fichario.comIdentidadesDeLicao()
        if mudou { ed.tentarNasFichas { try ed.fichas?.salvar(comIDs) } }
        let idsValidos = Set(comIDs.fichas.compactMap(\.idDaLicao))
        try? await registroDeExposicoes?.limparOrfas(idsExistentes: idsValidos, projeto: repositorio)
        return documento
    }

    /// O documento e a Procedência sem gravar nada nem limpar exposições, para as Ferramentas de investigação.
    public func lerSemGravar(_ repositorio: Repositorio) throws -> (documento: DocumentoMarkdown, fichas: [FichaDeTopico]) {
        let (documento, fichario) = try editor(de: repositorio).lerSemGravar()
        return (documento, fichario.fichas)
    }

    public func atual(_ repositorio: Repositorio) throws -> DocumentoMarkdown {
        try arquivos.documento(repositorio).carregar()
    }

    /// Todas as Lições do projeto, preenchendo ID, Revisão (1) e Aplicação (não classificada) ao abrir sem mudar o Markdown (Req 12.1, 12.6).
    public func licoes(de repositorio: Repositorio) async throws -> [Licao] {
        let ed = editor(de: repositorio)
        let (_, fichario) = try ed.lerEReconciliar()
        let (comIDs, mudou) = fichario.comIdentidadesDeLicao()
        if mudou { ed.tentarNasFichas { try ed.fichas?.salvar(comIDs) } }
        let idsValidos = Set(comIDs.fichas.compactMap(\.idDaLicao))
        try? await registroDeExposicoes?.limparOrfas(idsExistentes: idsValidos, projeto: repositorio)

        return comIDs.fichas.compactMap { ficha in
            guard let id = ficha.idDaLicao else { return nil }
            return Licao(
                identidade: IdentidadeDaLicao(id: id, revisao: ficha.revisao ?? 1),
                projeto: repositorio,
                secao: ficha.secao,
                texto: ficha.texto,
                aplicacao: ficha.aplicacao ?? .naoClassificada,
                gatilho: ficha.gatilho,
                confianca: ficha.procedencia.confianca,
                aceita: true
            )
        }
    }

    /// Muda a Aplicação de uma Lição (só quando a pessoa muda — Req 12.7, 14.2).
    public func mudarAplicacao(_ idDaLicao: UUID, para aplicacao: Aplicacao, em repositorio: Repositorio) throws {
        let ed = editor(de: repositorio)
        let (_, fichario) = try ed.lerEReconciliar()
        var (atual, _) = fichario.comIdentidadesDeLicao()
        guard let idx = atual.fichas.firstIndex(where: { $0.idDaLicao == idDaLicao }) else { return }
        atual.fichas[idx].aplicacao = aplicacao
        try ed.fichas?.salvar(atual)
    }

    /// Define ou altera o Gatilho de uma Lição após validar ferramenta, campo e texto (Req 15.1–15.3).
    public func definirGatilho(
        _ idDaLicao: UUID, gatilho: GatilhoDaLicao, ferramentas: [String: Set<String>], em repositorio: Repositorio
    ) throws {
        if let motivo = gatilho.invalidez(ferramentas: ferramentas) {
            throw ErroDeGatilho(description: motivo)
        }
        let ed = editor(de: repositorio)
        let (_, fichario) = try ed.lerEReconciliar()
        var (atual, _) = fichario.comIdentidadesDeLicao()
        guard let idx = atual.fichas.firstIndex(where: { $0.idDaLicao == idDaLicao }) else { return }
        atual.fichas[idx].gatilho = gatilho
        try ed.fichas?.salvar(atual)
    }

    public func mudarModoDoGatilho(_ idDaLicao: UUID, para modo: ModoDoGatilho, em repositorio: Repositorio) throws {
        let ed = editor(de: repositorio)
        let (_, fichario) = try ed.lerEReconciliar()
        var (atual, _) = fichario.comIdentidadesDeLicao()
        guard let idx = atual.fichas.firstIndex(where: { $0.idDaLicao == idDaLicao }), atual.fichas[idx].gatilho != nil else { return }
        atual.fichas[idx].gatilho?.modo = modo
        try ed.fichas?.salvar(atual)
    }

    /// Põe o Gatilho da Lição no modo desligado (Req 14.5).
    public func desligarGatilho(_ idDaLicao: UUID, em repositorio: Repositorio) throws {
        try mudarModoDoGatilho(idDaLicao, para: .desligado, em: repositorio)
    }

    /// Copia uma Lição para outra Memória de projeto com ID novo e Revisão 1, sem herdar Gatilho (Req 12.3).
    @discardableResult
    public func copiar(_ licao: Licao, para destino: Repositorio) async throws -> Licao? {
        let proc = Procedencia(origem: .voce, registrado: agora(), confianca: licao.confianca)
        let res = try aplicar(
            [MudancaComProcedencia(mudanca: .acrescentar(secao: licao.secao, texto: licao.texto), procedencia: proc)],
            em: destino, de: .janela
        )
        guard !res.aplicadas.isEmpty else { return nil }
        let lista = try await licoes(de: destino)
        return lista.first { $0.secao == licao.secao && DocumentoMarkdown.iguais($0.texto, licao.texto) }
    }

    /// Limpo, até 8.000 caracteres, cortado em Tópicos inteiros. Nulo sem nenhum Tópico.
    public func texto(paraTarefa repositorio: Repositorio) -> String? {
        guard let documento = try? arquivos.documento(repositorio).carregar(), documento.temTopicos else { return nil }
        let cortado = documento.paraPrompt(maximo: Self.maximoParaTarefa, porTopico: true).texto
        return cortado.isEmpty ? nil : cortado
    }

    /// Seleciona Lições pelo `SeletorDeLicoes` para uma tarefa específica (Req 13).
    public func selecionarLicoes(
        para repositorio: Repositorio, marcados: Set<Repositorio>, assunto: String,
        orcamento: Int = SeletorDeLicoes.orcamentoPadrao, destino: DestinoDoModelo = .anthropic
    ) async -> [LicaoEscolhida] {
        guard marcados.contains(repositorio), let todas = try? await licoes(de: repositorio) else { return [] }
        return SeletorDeLicoes.escolher(todas, para: repositorio, marcados: marcados, assunto: assunto, orcamento: orcamento, destino: destino)
    }

    /// Descarta a lista inteira quando o resultado passaria de 20.000 caracteres.
    /// Recusa do autor `operacional` qualquer mudança fora das Seções operacionais.
    @discardableResult
    public func aplicar(
        _ mudancas: [MudancaComProcedencia], em repositorio: Repositorio, de quem: AutorDaMudanca,
        conversas: [UUID] = [], resumo: String? = nil
    ) throws -> ResultadoDaAplicacao {
        let permitidas: [MudancaComProcedencia]
        if quem == .operacional {
            permitidas = mudancas.filter { item in
                let secao: String = switch item.mudanca {
                case .acrescentar(let s, _), .trocar(let s, _, _), .apagar(let s, _): s
                }
                return ModeloInicial.ehSecaoOperacional(secao)
            }
        } else {
            permitidas = mudancas
        }
        guard !permitidas.isEmpty else { return ResultadoDaAplicacao(aplicadas: [], sugestoes: 0) }
        let (_, resultado) = try editor(de: repositorio).aplicar(
            permitidas, de: quem, conversas: conversas, resumo: resumo, limiteDeCaracteres: Self.maximoDoArquivo
        )
        if !resultado.aplicadas.isEmpty { avisar.yield(repositorio) }
        return resultado
    }

    @discardableResult
    public func salvarTexto(_ texto: String, em repositorio: Repositorio, seAindaFor esperado: String? = nil) throws -> DocumentoMarkdown {
        let documento = try editor(de: repositorio).salvarTexto(texto, seAindaFor: esperado, quem: .janela)
        avisar.yield(repositorio)
        return documento
    }

    // MARK: Histórico e Revisão

    public func registrosRecentes(de repositorio: Repositorio, limite: Int = 30) -> [RegistroDeMudanca] {
        editor(de: repositorio).registros(limite: limite)
    }

    public func versoesGuardadas(de repositorio: Repositorio) -> [VersaoGuardada] {
        editor(de: repositorio).versoes()
    }

    @discardableResult
    public func desfazer(registro: RegistroDeMudanca, em repositorio: Repositorio) throws -> DocumentoMarkdown.ResultadoDoDesfazer {
        let resultado = try editor(de: repositorio).desfazer(registro)
        if resultado.revertidos > 0 { avisar.yield(repositorio) }
        return resultado
    }

    public func procedencias(de repositorio: Repositorio) throws -> [FichaDeTopico] {
        try editor(de: repositorio).procedencias()
    }

    public func paraRevisar(de repositorio: Repositorio, hoje: Date) throws -> [ItemParaRevisar] {
        try editor(de: repositorio).paraRevisar(hoje: hoje)
    }

    public func confirmar(_ topico: ReferenciaDeTopico, em repositorio: Repositorio) throws {
        _ = try editor(de: repositorio).confirmar(topico)
    }

    public func corrigir(_ topico: ReferenciaDeTopico, para texto: String, em repositorio: Repositorio) async throws {
        // Garante que a ficha já tem ID de Lição antes de trocar o texto, para preservar o ID e somar 1 à revisão (Req 12.2).
        _ = try? await licoes(de: repositorio)
        let ed = editor(de: repositorio)
        let (_, mudou) = try ed.corrigir(topico, para: texto)
        if mudou {
            let novas = (try? await licoes(de: repositorio)) ?? []
            if let atualizada = novas.first(where: { $0.secao == topico.secao && DocumentoMarkdown.iguais($0.texto, texto) }) {
                try? await registroDeExposicoes?.registrarReensino(identidade: atualizada.identidade, projeto: repositorio)
            }
            avisar.yield(repositorio)
        }
    }

    public func esquecer(_ topico: ReferenciaDeTopico, em repositorio: Repositorio) async throws {
        let antes = (try? await licoes(de: repositorio)) ?? []
        let removida = antes.first { $0.secao == topico.secao && $0.texto == topico.texto }
        let (_, mudou) = try editor(de: repositorio).esquecer(topico)
        if mudou {
            if let removida {
                try? await registroDeExposicoes?.apagar(idDaLicao: removida.identidade.id)
            }
            avisar.yield(repositorio)
        }
    }

    public func aceitar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico, de repositorio: Repositorio) throws {
        let (_, mudou) = try editor(de: repositorio).aceitar(sugestao, em: topico)
        if mudou { avisar.yield(repositorio) }
    }

    public func recusar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico, de repositorio: Repositorio) throws {
        _ = try editor(de: repositorio).recusar(sugestao, em: topico)
    }

    /// Sobe para alta a Confiança da Lição registrada por uma tarefa cujo PR foi aceito.
    @discardableResult
    public func subirConfianca(da tarefa: UUID, em repositorio: Repositorio) throws -> Bool {
        try editor(de: repositorio).subirConfianca(da: tarefa)
    }
}

public struct ErroDeGatilho: Error, Hashable, CustomStringConvertible {
    public let description: String
    public init(description: String) { self.description = description }
}
