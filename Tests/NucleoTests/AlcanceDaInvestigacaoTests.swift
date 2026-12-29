import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

/// O lugar de onde a chamada vem, nos termos do Requisito 2.
private enum Lugar {
    case assunto
    case sozinha(comPendencias: Bool)
    case delegacao(PermissoesEfetivas)
    case claudeCode
}

/// O predicado de referência, escrito a partir do Requisito 2 sem usar o `AlcanceDaInvestigacao`.
private struct Referencia {
    enum Classe { case pendencia, agente, outro }

    let lugar: Lugar
    let pede: Bool

    var podePessoais: Bool {
        switch lugar {
        case .claudeCode: false
        case .delegacao(let escopo): pede && escopo.ferramentas.contains(.pessoal)
        case .assunto, .sozinha: pede
        }
    }

    var ehDelegacao: Bool { if case .delegacao = lugar { true } else { false } }
    var ehClaudeCode: Bool { if case .claudeCode = lugar { true } else { false } }

    func pessoal(_ pessoalPeloQueE: Bool, doPerfil: Bool = false, classe: Classe = .outro, projeto: Repositorio?) -> Bool {
        pessoalPeloQueE || (doPerfil && (ehDelegacao || ehClaudeCode)) || (classe == .pendencia && projeto == nil && ehDelegacao)
    }

    func permite(_ pessoalPeloQueE: Bool, doPerfil: Bool = false, classe: Classe = .outro, projeto: Repositorio?) -> Bool {
        let pessoal = pessoal(pessoalPeloQueE, doPerfil: doPerfil, classe: classe, projeto: projeto)
        if pessoal, !podePessoais { return false }
        switch lugar {
        case .sozinha(let comPendencias): return classe != .pendencia || comPendencias
        case .assunto, .claudeCode: return true
        case .delegacao(let escopo):
            if classe == .pendencia, !escopo.ferramentas.contains(.pendencias) { return false }
            if classe == .agente, !escopo.ferramentas.contains(.agente) { return false }
            if let projeto { return escopo.projetos.contains(projeto) }
            return pessoal || !escopo.projetos.isEmpty
        }
    }

    func permite(_ trecho: Trecho) -> Bool {
        if TipoDeTrecho.pessoais.contains(trecho.tipo) || trecho.escopo == Escopo.pessoal { return podePessoais }
        guard case .delegacao(let escopo) = lugar else { return true }
        if let projeto = Repositorio(trecho.escopo) { return escopo.projetos.contains(projeto) }
        return trecho.escopo == Escopo.global && !escopo.projetos.isEmpty
    }

    func alcance() -> AlcanceDaInvestigacao {
        switch lugar {
        case .assunto: .doAssunto(pessoais: pede)
        case .sozinha(let comPendencias): .daSessaoSozinha(pessoais: pede, comPendencias: comPendencias)
        case .delegacao(let escopo): .daDelegacao(escopo, pessoais: pede)
        case .claudeCode: .doClaudeCode
        }
    }
}

private func marcas(_ textos: [String]) -> Set<String> {
    Set(textos.flatMap { texto in texto.matches(of: /qz[0-9]+zq/).map { String($0.output) } })
}

/// As marcas dos Itens que o predicado deixa passar e, entre elas, as dos pessoais. `citadas` são as que um Item pessoal
/// repete: uma Sugestão de apagar leva o texto do Tópico.
private func permitidas(
    _ retrato: RetratoDaMemoria, _ trechos: [Achado], _ referencia: Referencia
) -> (todas: Set<String>, pessoais: Set<String>, citadas: Set<String>) {
    var todas: Set<String> = []
    var pessoais: Set<String> = []
    var citadas: Set<String> = []
    func juntar(
        _ textos: [String], pessoal: Bool, doPerfil: Bool = false, classe: Referencia.Classe = .outro, projeto: Repositorio?
    ) {
        guard referencia.permite(pessoal, doPerfil: doPerfil, classe: classe, projeto: projeto) else { return }
        todas.formUnion(marcas(textos))
        if referencia.pessoal(pessoal, doPerfil: doPerfil, classe: classe, projeto: projeto) { pessoais.formUnion(marcas(textos)) }
    }
    func repositorio(_ texto: String?) -> Repositorio? { texto.flatMap { Repositorio($0) } }

    for episodio in retrato.episodios {
        juntar(
            [episodio.titulo, episodio.resumo] + episodio.decisoes, pessoal: episodio.pessoal, projeto: repositorio(episodio.projeto)
        )
    }
    for topico in retrato.topicos {
        let doPerfil = topico.documento == .memoria && !["Trabalho", "Trabalho, das suas notas"].contains(topico.secao)
        juntar([topico.texto], pessoal: false, doPerfil: doPerfil, projeto: topico.projeto)
        guard referencia.permite(false, doPerfil: doPerfil, projeto: topico.projeto) else { continue }
        for sugestao in topico.sugestoes {
            juntar([sugestao.texto ?? ""], pessoal: true, doPerfil: doPerfil, projeto: topico.projeto)
            if sugestao.texto == nil, referencia.permite(true, doPerfil: doPerfil, projeto: topico.projeto) {
                citadas.formUnion(marcas([topico.texto]))
            }
        }
    }
    for pendencia in retrato.pendencias {
        juntar(
            [pendencia.titulo, pendencia.detalhe], pessoal: pendencia.pessoal, classe: .pendencia,
            projeto: repositorio(pendencia.projeto)
        )
    }
    for plano in retrato.planos {
        for etapa in plano.etapas {
            let textos = [etapa.resultadoEsperado, etapa.motivo ?? "", etapa.proximoEvento ?? ""] + etapa.evidencias.map(\.motivo)
            juntar(textos, pessoal: false, classe: .agente, projeto: etapa.repositorio)
            // O objetivo aparece com qualquer Etapa que passe.
            juntar([plano.objetivo], pessoal: false, classe: .agente, projeto: etapa.repositorio)
        }
    }
    for registro in retrato.registros {
        juntar([registro.evento.titulo, registro.detalhe], pessoal: false, classe: .agente, projeto: registro.evento.repositorio)
    }
    for acompanhamento in retrato.acompanhamentos {
        juntar([acompanhamento.titulo], pessoal: acompanhamento.pessoal, projeto: acompanhamento.projeto)
    }
    for hipotese in retrato.hipoteses {
        juntar([hipotese.texto, hipotese.comoConfirmar], pessoal: hipotese.pessoal, projeto: repositorio(hipotese.projeto))
    }
    if let agente = retrato.agente {
        // A situação do agente não é um Registro: o Requisito 2.6 pede só o projeto, e o 2.9 a deixa fora sem `agente`.
        for evento in agente.fila + (agente.emAndamento.map { [$0] } ?? []) {
            juntar([evento.titulo, evento.detalhe], pessoal: false, classe: .agente, projeto: evento.repositorio)
        }
    }
    // O motivo da pausa não é de projeto nenhum.
    if case .delegacao(let escopo) = referencia.lugar {
        if escopo.ferramentas.contains(.agente) { todas.formUnion(marcas([retrato.agente?.pausa ?? ""])) }
    } else {
        todas.formUnion(marcas([retrato.agente?.pausa ?? ""]))
    }
    for achado in trechos where referencia.permite(achado.trecho) {
        let encontradas = marcas([achado.trecho.titulo, achado.trecho.texto])
        todas.formUnion(encontradas)
        if TipoDeTrecho.pessoais.contains(achado.trecho.tipo) || achado.trecho.escopo == Escopo.pessoal {
            pessoais.formUnion(encontradas)
        }
    }
    return (todas, pessoais, citadas)
}

struct AlcanceDaInvestigacaoTests {
    /// Property 1: nada sai do Alcance.
    @Test func propriedade1NadaSaiDoAlcance() async throws {
        var comTexto = 0
        var comPessoal = 0
        try await verificarPropriedadeAsync("Property 1: nada sai do Alcance", iteracoes: 600) { g in
            g.marcar = true
            let retrato = g.retratoDaMemoria()
            let trechos = g.trechos()
            let pede = g.logico(chance: 0.7)
            let lugar: Lugar = switch g.inteiro(em: 0...3) {
            case 0: .assunto
            case 1: .sozinha(comPendencias: g.logico())
            case 2: .delegacao(PermissoesEfetivas(
                    ferramentas: Set(FerramentaDeLeitura.allCases.filter { _ in g.logico() }),
                    projetos: Set(Gerador.repositoriosDoAcervo.filter { _ in g.logico(chance: 0.4) })
                ))
            default: .claudeCode
            }
            let referencia = Referencia(lugar: lugar, pede: pede)
            let alcance = referencia.alcance()
            let pedido = g.pedidoDeInvestigacao(retrato, pessoais: pede)
            let consultas = Consultas(buscador: BuscadorFixo(achados: trechos), estadoDoAgente: { Estado() })
            let investigador = Investigador(acervo: AcervoFixo(fixo: retrato), consultas: consultas)

            let resultado = try await investigador.responder(pedido, alcance: alcance)

            let semente: Comment = "semente \(g.semente), \(pedido), \(alcance)"
            let (todas, pessoais, citadas) = permitidas(retrato, trechos, referencia)
            let texto = resultado.texto(aPartirDe: 1)
            let noTexto = marcas([texto])
            if !noTexto.isEmpty { comTexto += 1 }
            #expect(noTexto.subtracting(todas).isEmpty, semente)
            #expect(resultado.achados.allSatisfy { referencia.permite($0.trecho) }, semente)
            // Só se marca como pessoal o que é pessoal.
            #expect(marcas(resultado.pessoais).subtracting(pessoais.union(citadas)).isEmpty, semente)
            if !referencia.podePessoais { #expect(resultado.pessoais.isEmpty, semente) }
            if resultado.temPessoal { comPessoal += 1 }
            // Tudo o que é pessoal e aparece no texto também vai para os Vestígios.
            #expect(noTexto.intersection(pessoais).subtracting(marcas(resultado.pessoais)).isEmpty, semente)
            let filtrado = alcance.filtrar(retrato)
            #expect(alcance.filtrar(filtrado) == filtrado, semente)
        }
        // A propriedade não vale nada se as respostas saem vazias.
        #expect(comTexto > 300)
        #expect(comPessoal > 30)
    }
}
