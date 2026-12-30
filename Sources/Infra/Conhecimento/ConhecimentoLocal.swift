#if canImport(SQLite3) && canImport(Accelerate) && canImport(CoreML) && canImport(Tokenizers)
import Aplicacao
import Dominio
import Foundation

/// Liga fontes, modelo e índice deste Mac.
public struct ConhecimentoLocal: Sendable {
    public let indexador: Indexador
    public let recuperador: Recuperador
    public let indice: IndiceSQLite
    /// Falso enquanto `scripts/instalar-modelo.sh` não roda: a busca é só por palavras.
    public let comModelo: Bool

    public static var pasta: URL { Configuracao.pasta.appendingPathComponent("conhecimento") }
    /// O que o assistente sabe de você (MEMORIA.md). Só a parte de trabalho entra no índice e nas tarefas.
    public static var memoria: MemoriaEmMarkdown { MemoriaEmMarkdown(pasta: pasta) }
    /// A personalidade do assistente (SOUL.md). Fica fora do índice e das tarefas.
    public static var alma: AlmaEmArquivo { AlmaEmArquivo(pasta: pasta) }
    /// Versões anteriores e registros de mudança do MEMORIA.md e do SOUL.md.
    public static var historico: HistoricoEmArquivo { HistoricoEmArquivo(pasta: pasta.appendingPathComponent("historico")) }
    /// A Procedência de cada Tópico do MEMORIA.md (`MEMORIA.procedencia.json`).
    public static var fichasDaMemoria: FichasEmArquivo { FichasEmArquivo.aoLado(de: memoria.arquivo) }
    /// Pendências acompanhadas pelo Vigia, pelo Consolidador e pela pessoa (`pendencias.json`).
    public static var pendencias: PendenciasEmArquivo { PendenciasEmArquivo(arquivo: pasta.appendingPathComponent("pendencias.json")) }
    /// Diário de Episódios (`diario.json`).
    public static var diario: DiarioEmArquivo { DiarioEmArquivo(arquivo: pasta.appendingPathComponent("diario.json")) }
    /// Os Itens do Feed e as Reações (`feed.json`). Ficam fora do índice e das tarefas.
    public static var feed: FeedEmArquivo { FeedEmArquivo(arquivo: pasta.appendingPathComponent("feed.json")) }
    /// O que o Observador anotou da tela, sem imagens (`tela.json`). Fica fora do índice e das tarefas.
    public static var tela: TelaEmArquivo { TelaEmArquivo(arquivo: pasta.appendingPathComponent("tela.json")) }
    /// O Espaço do assistente (`mundo.json`). Fica fora do índice e das tarefas.
    public static var mundo: MundoEmArquivo { MundoEmArquivo(arquivo: pasta.appendingPathComponent("mundo.json")) }
    /// As imagens das matérias do Feed (`capas-do-feed/`).
    public static var capasDoFeed: CapasEmDisco { CapasEmDisco(pasta: pasta.appendingPathComponent("capas-do-feed")) }
    /// Memórias de projeto (`projetos/<dono>/<repo>.md`) com Procedência e Histórico próprios.
    public static var projetos: ProjetosEmMarkdown {
        ProjetosEmMarkdown(pasta: pasta.appendingPathComponent("projetos"), historico: pasta.appendingPathComponent("historico"))
    }
    /// Marcas de consolidação e data da última revisão da personalidade.
    public static var estadoDoConsolidador: URL { pasta.appendingPathComponent("consolidador.json") }
    /// O que `memoria perfil` destilou e você ainda não aceitou.
    public static var perfilProposto: URL { memoria.proposto }

    /// O que do índice pode ser enviado ao Claude para destilar o perfil.
    public static func permissoesDoPerfil(_ liberados: [String], casa: String = NSHomeDirectory()) -> Destilador.Permissoes {
        let liberados = Set(liberados.map { $0.lowercased() })
        var fontes = ["notas", "claude"]
        var semOrigens: [String] = []
        for assistente in ["codex", "kiro"] {
            if liberados.contains(assistente) { fontes.append(assistente) } else { semOrigens.append("/.\(assistente)/") }
        }
        return Destilador.Permissoes(fontes: fontes, semOrigens: semOrigens, semPastas: liberados.contains("workplace") ? [] : [casa + "/workplace"])
    }

    /// Barato: o modelo só é carregado quando há texto para codificar.
    ///
    /// `fontesDoApp` são as que dependem de uma permissão dada ao app (agenda, e-mail). Sem elas, o que já
    /// foi indexado delas fica como está. Vão por último: a primeira carga demora e não pode atrasar o resto.
    public init(pastasExcluidas: [String] = [], fontesDoApp: [any FonteDeConhecimento] = [], anotador: (any Anotador)? = nil) throws {
        let indice = try IndiceSQLite(arquivo: Self.pasta.appendingPathComponent("indice.db"))
        comModelo = CodificadorE5.instalado()
        let codificador: any Codificador = comModelo ? CodificadorE5() : SemModelo()
        let projetos = ProjetosLocais(excluidas: pastasExcluidas)
        self.indice = indice
        let claude = FonteClaude(projetos: projetos)
        let codex = FonteCodex(projetos: projetos)
        let kiro = FonteKiro(projetos: projetos)
        let repositorios = FonteDeRepositorio(projetos: projetos) {
            claude.pastasDeTrabalho() + codex.pastasDeTrabalho() + kiro.pastasDeTrabalho()
        }
        let agente = FonteDoAgente(memoria: MemoriaEmArquivo(arquivo: Configuracao.pasta.appendingPathComponent("estado.json")))
        indexador = Indexador(
            fontes: [
                FonteDeNotas(projetos: projetos, memoria: Self.memoria),
                FonteDoDiario(arquivo: Self.diario),
                FonteDeProjetos(pasta: Self.projetos.pasta),
                claude, codex, kiro, repositorios, agente,
            ] + fontesDoApp,
            indice: indice, codificador: codificador, pastasEsquecidas: projetos.excluidasPeloUsuario, anotador: anotador
        )
        recuperador = Recuperador(indice: indice, codificador: codificador, padrao: comModelo ? .hibrido : .palavras)
    }
}

/// Abre o índice só para responder e solta o modelo em seguida: o app não fica com ~400 MB parados.
public struct BuscaSobDemanda: Buscador {
    private let pastasExcluidas: [String]

    public init(pastasExcluidas: [String] = []) { self.pastasExcluidas = pastasExcluidas }

    public func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
        try await ConhecimentoLocal(pastasExcluidas: pastasExcluidas).recuperador.buscar(pergunta, filtro: filtro, limite: limite)
    }
}
#endif
