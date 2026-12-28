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
    /// O que o assistente sabe de você. Só a parte de trabalho entra no índice e nas tarefas.
    public static var perfil: PerfilEmArquivo { PerfilEmArquivo(pasta: pasta) }
    /// O que `memoria perfil` destilou e você ainda não aceitou.
    public static var perfilProposto: URL { perfil.proposto }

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
    public init(pastasExcluidas: [String] = [], fontesDoApp: [any FonteDeConhecimento] = []) throws {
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
            fontes: [FonteDeNotas(projetos: projetos, perfil: Self.perfil), claude, codex, kiro, repositorios, agente] + fontesDoApp,
            indice: indice, codificador: codificador, pastasEsquecidas: projetos.excluidasPeloUsuario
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
