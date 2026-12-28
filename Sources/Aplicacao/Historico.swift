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
    case consolidador, lapidador, aprendiz, janela, apresentacao, notas, desfazer, versao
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

/// Lê, muda e grava um dos arquivos com a trava de conflito, guardando a versão anterior e o registro. Falhar ao guardar o
/// histórico nunca impede a gravação do arquivo.
final class EditorDeDocumento: Sendable {
    let arquivo: any ArquivoDeDocumento
    let historico: (any Historico)?
    let qual: ArquivoHistorico
    private let agora: @Sendable () -> Date
    private let falha = Mutex<String?>(nil)

    init(arquivo: any ArquivoDeDocumento, historico: (any Historico)?, qual: ArquivoHistorico, agora: @escaping @Sendable () -> Date) {
        self.arquivo = arquivo
        self.historico = historico
        self.qual = qual
        self.agora = agora
    }

    /// A última falha ao guardar o histórico.
    var falhaNoHistorico: String? { falha.withLock { $0 } }

    func tentarNoHistorico(_ operacao: () throws -> Void) {
        do { try operacao() } catch { falha.withLock { $0 = "\(error)" } }
    }

    /// Relê o disco, muda e grava. Se o arquivo mudou no meio, relê e muda de novo.
    /// Com `limiteDeCaracteres`, uma mudança que passe dele é descartada inteira.
    @discardableResult
    func mudar(
        quem: AutorDaMudanca, conversas: [UUID] = [], resumo: String? = nil, limiteDeCaracteres: Int? = nil,
        _ operacao: (inout DocumentoMarkdown) throws -> [DocumentoMarkdown.ResultadoDaMudanca]
    ) throws -> (documento: DocumentoMarkdown, resultados: [DocumentoMarkdown.ResultadoDaMudanca]) {
        for _ in 0..<3 {
            let antes = try arquivo.carregar()
            var depois = antes
            let resultados = try operacao(&depois)
            guard !resultados.isEmpty, depois != antes else { return (antes, []) }
            if let limite = limiteDeCaracteres, depois.texto.count > limite { return (antes, []) }
            do {
                try arquivo.salvar(depois, seAindaFor: antes.texto)
            } catch is ConflitoDeArquivo {
                continue
            }
            registrar(antes: antes.texto, quem: quem, conversas: conversas, resumo: resumo, resultados: resultados)
            return (depois, resultados)
        }
        throw ConflitoDeArquivo()
    }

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

    /// Volta cada tópico que ainda tem o texto de depois e mantém os outros.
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
        if let esperado { try arquivo.salvar(novo, seAindaFor: esperado) } else { try arquivo.salvar(novo) }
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
