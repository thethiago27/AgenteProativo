import Foundation

/// Lista fechada de operações somente de leitura. Capacidades de escrita
/// do chat não são representáveis no perfil persistido.
public enum FerramentaDeLeitura: String, Codable, Sendable, CaseIterable {
    case pesquisa, paginas, memoria, pessoal, pendencias, agente
    /// As oito Ferramentas de investigação.
    case investigar
}

public struct OrcamentoDeEspecialista: Hashable, Sendable, Codable {
    public let pesquisas: Int
    public let paginas: Int
    public let minutos: Int

    public init(pesquisas: Int, paginas: Int, minutos: Int) {
        self.pesquisas = pesquisas
        self.paginas = paginas
        self.minutos = minutos
    }
}

public struct PerfilDeEspecialista: Hashable, Sendable, Codable {
    public let nome: String
    public let objetivo: String
    public let ferramentas: Set<FerramentaDeLeitura>
    public let projetos: [Repositorio]
    public let orcamento: OrcamentoDeEspecialista

    public init(nome: String, objetivo: String, ferramentas: Set<FerramentaDeLeitura>, projetos: [Repositorio], orcamento: OrcamentoDeEspecialista) {
        self.nome = nome
        self.objetivo = objetivo
        self.ferramentas = ferramentas
        self.projetos = projetos
        self.orcamento = orcamento
    }

    public func invalidez(nomes: [String]) -> String? {
        let chave = nome.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !chave.isEmpty else { return "Nome vazio" }
        guard !nomes.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == chave })
        else { return "Nome repetido" }
        guard objetivo.count <= 1000 else { return "Objetivo longo demais" }
        guard (0...12).contains(orcamento.pesquisas), (0...15).contains(orcamento.paginas),
              (1...10).contains(orcamento.minutos) else { return "Orçamento inválido" }
        return nil
    }
}

public struct PermissoesEfetivas: Hashable, Sendable {
    public let ferramentas: Set<FerramentaDeLeitura>
    public let projetos: Set<Repositorio>
    public let vazio: Bool

    public init(ferramentas: Set<FerramentaDeLeitura>, projetos: Set<Repositorio>, exigeProjeto: Bool = false) {
        self.ferramentas = ferramentas
        self.projetos = projetos
        vazio = ferramentas.isEmpty || (exigeProjeto && projetos.isEmpty)
    }

    public static func interseccao(perfil: Self, pedido: Self, modelo: Self, autorizadas: Self) -> Self {
        let limites = [perfil, modelo, autorizadas]
        return Self(ferramentas: limites.reduce(pedido.ferramentas) { $0.intersection($1.ferramentas) },
                    projetos: limites.reduce(pedido.projetos) { $0.intersection($1.projetos) },
                    exigeProjeto: !pedido.projetos.isEmpty)
    }
}

public struct Afirmacao: Hashable, Sendable, Codable {
    public let id: UUID
    public let texto: String
    public let fonte: String
    public let projeto: Repositorio?

    public init(id: UUID, texto: String, fonte: String, projeto: Repositorio?) {
        self.id = id
        self.texto = texto
        self.fonte = fonte
        self.projeto = projeto
    }
}

public struct ParecerDeEspecialista: Hashable, Sendable, Codable {
    public let afirmacoes: [Afirmacao]

    public init(afirmacoes: [Afirmacao]) {
        self.afirmacoes = afirmacoes
    }
}

public struct Divergencia: Hashable, Sendable, Codable {
    public let afirmacao: UUID
    public let motivo: String

    public init(afirmacao: UUID, motivo: String) {
        self.afirmacao = afirmacao
        self.motivo = motivo
    }
}

public struct Relatorio: Hashable, Sendable, Codable {
    public let parecer: ParecerDeEspecialista
    public let divergencias: [Divergencia]
    /// Verdadeiro quando a resposta do Conferente não deu para ler: nada foi confirmado. Não existia nas primeiras versões.
    public let naoConferido: Bool?

    public init(parecer: ParecerDeEspecialista, divergencias: [Divergencia], naoConferido: Bool = false) {
        self.parecer = parecer
        self.divergencias = divergencias
        self.naoConferido = naoConferido ? true : nil
    }

    /// `conferencia` é nula quando o Conferente não respondeu direito.
    public static func montar(_ parecer: ParecerDeEspecialista, conferencia: [Divergencia]?, projetos: Set<Repositorio>) -> Self {
        let permitidas = parecer.afirmacoes.filter { $0.projeto.map(projetos.contains) ?? true }
        let ids = Set(permitidas.map(\.id))
        return Self(
            parecer: .init(afirmacoes: permitidas), divergencias: (conferencia ?? []).filter { ids.contains($0.afirmacao) },
            naoConferido: conferencia == nil
        )
    }
}

