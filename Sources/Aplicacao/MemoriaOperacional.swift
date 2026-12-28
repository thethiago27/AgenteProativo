import Dominio
import Foundation

/// Escreve nas Seções operacionais (Funcionou, Falhou, Precisou de você) da Memória de projeto o que as tarefas ensinaram.
public actor MemoriaOperacional {
    private let projetos: CadernoDeProjetos
    private let agora: @Sendable () -> Date

    public init(projetos: CadernoDeProjetos, agora: @escaping @Sendable () -> Date = { .now }) {
        self.projetos = projetos
        self.agora = agora
    }

    /// Registra a Lição em Funcionou ou Falhou e as recusas da pessoa em Precisou de você (uma vez por tarefa).
    public func terminou(_ registro: Registro, recusas: [String]) async {
        let repo = registro.evento.repositorio
        let quando = agora()
        let procedencia = Procedencia(origem: .agente(tarefa: registro.id), registrado: quando, confianca: .media)
        var mudancas: [MudancaComProcedencia] = []
        var secoesTocadas: [String] = []

        if let secao = Operacional.secao(para: registro.situacao), let licao = Licao.extrair(de: registro.detalhe) {
            mudancas.append(MudancaComProcedencia(mudanca: .acrescentar(secao: secao, texto: licao), procedencia: procedencia))
            secoesTocadas.append(secao)
        }

        let recusasLimpas = recusas.map { Self.limpar($0) }.filter { !$0.isEmpty }
        if !recusasLimpas.isEmpty {
            let titulo = Self.limpar(registro.evento.titulo)
            let lista = recusasLimpas.joined(separator: "; ")
            let texto = Self.limpar("\(titulo): recusou \(lista)")
            if !texto.isEmpty {
                mudancas.append(MudancaComProcedencia(
                    mudanca: .acrescentar(secao: Operacional.secaoPrecisouDeVoce, texto: texto), procedencia: procedencia
                ))
                secoesTocadas.append(Operacional.secaoPrecisouDeVoce)
            }
        }

        guard !mudancas.isEmpty else { return }
        _ = try? await projetos.aplicar(mudancas, em: repo, de: .operacional)
        for secao in secoesTocadas { await podar(secao: secao, em: repo) }
    }

    /// Registra em Falhou que a pessoa desfez o PR da tarefa.
    public func desfeito(_ registro: Registro) async {
        let repo = registro.evento.repositorio
        let titulo = Self.limpar(registro.evento.titulo)
        let texto = Self.limpar("\(titulo) — você desfez")
        guard !texto.isEmpty else { return }
        let proc = Procedencia(origem: .agente(tarefa: registro.id), registrado: agora(), confianca: .media)
        _ = try? await projetos.aplicar(
            [MudancaComProcedencia(mudanca: .acrescentar(secao: Operacional.secaoFalhou, texto: texto), procedencia: proc)],
            em: repo, de: .operacional
        )
        await podar(secao: Operacional.secaoFalhou, em: repo)
    }

    /// PR aceito sobe a Lição da tarefa para Confiança alta; fechado sem aceitar registra em Falhou (exceto se já foi desfeito).
    public func desfecho(_ estado: EstadoDoPR, de registro: Registro?) async {
        if registro?.situacao == .desfeito { return }
        switch estado.situacao {
        case .aberto:
            return
        case .aceito:
            _ = try? await projetos.subirConfianca(da: estado.registro, em: estado.repositorio)
        case .fechado:
            let titulo = Self.limpar(registro?.evento.titulo ?? estado.titulo)
            let texto = Self.limpar("\(titulo) — fechado sem aceitar")
            guard !texto.isEmpty else { return }
            let proc = Procedencia(origem: .agente(tarefa: estado.registro), registrado: agora(), confianca: .media)
            _ = try? await projetos.aplicar(
                [MudancaComProcedencia(mudanca: .acrescentar(secao: Operacional.secaoFalhou, texto: texto), procedencia: proc)],
                em: estado.repositorio, de: .operacional
            )
            await podar(secao: Operacional.secaoFalhou, em: estado.repositorio)
        }
    }

    private func podar(secao: String, em repositorio: Repositorio) async {
        guard let doc = try? await projetos.atual(repositorio),
              let fichas = try? await projetos.procedencias(de: repositorio)
        else { return }
        let excedentes = Operacional.excedentes(em: doc, Fichario(criadoEm: agora(), fichas: fichas), secao: secao)
        guard !excedentes.isEmpty else { return }
        let proc = Procedencia(origem: .voce, registrado: agora(), confianca: .media)
        let mudancas = excedentes.map { MudancaComProcedencia(mudanca: $0, procedencia: proc) }
        _ = try? await projetos.aplicar(mudancas, em: repositorio, de: .operacional)
    }

    private static func limpar(_ texto: String) -> String {
        Licao.extrair(de: "Lição: \(texto)") ?? ""
    }
}
