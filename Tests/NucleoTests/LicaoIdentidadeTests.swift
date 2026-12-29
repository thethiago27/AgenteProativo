import Foundation
import Testing
@testable import Dominio

@Test func identidadeERevisaoDaLicaoEValidacaoDeGatilho() throws {
    let repoA = try #require(Repositorio("exemplo/a"))
    let repoB = try #require(Repositorio("exemplo/b"))
    let idOriginal = IdentidadeDaLicao(id: UUID(), revisao: 1)
    let licao1 = Licao(
        identidade: idOriginal, projeto: repoA, secao: "Regras",
        texto: "Confira se o Colima está rodando antes dos testes.",
        aplicacao: .permanente, gatilho: nil, confianca: .alta, aceita: true
    )
    #expect(licao1.identidade.revisao == 1)

    // Mudar texto mantém ID e soma 1 à revisão.
    let licaoEditada = Licao(
        identidade: IdentidadeDaLicao(id: licao1.identidade.id, revisao: licao1.identidade.revisao + 1),
        projeto: repoA, secao: "Regras",
        texto: "Confira se o Colima está ativo antes dos testes de integração.",
        aplicacao: .permanente, gatilho: nil, confianca: .alta, aceita: true
    )
    #expect(licaoEditada.identidade.id == licao1.identidade.id)
    #expect(licaoEditada.identidade.revisao == 2)

    // Cópia para outro projeto ganha ID novo e revisão 1.
    let copiaOutroProjeto = Licao(
        identidade: IdentidadeDaLicao(id: UUID(), revisao: 1),
        projeto: repoB, secao: "Regras", texto: licao1.texto,
        aplicacao: .naoClassificada, gatilho: nil, confianca: .alta, aceita: true
    )
    #expect(copiaOutroProjeto.identidade.id != licao1.identidade.id)
    #expect(copiaOutroProjeto.identidade.revisao == 1)

    // Validação de gatilho por ferramenta, campo e comprimento.
    let catalogo: [String: Set<String>] = [
        "propor_tarefa": ["repositorio", "titulo", "instrucoes"],
        "despachar": ["comando", "destino"],
    ]
    let valido = GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "instrucoes", comparacao: .conteudo, texto: "integração", modo: .desligado)
    #expect(valido.invalidez(ferramentas: catalogo) == nil)

    let ferramentaDesconhecida = GatilhoDaLicao(ferramenta: "inexistente", campo: "instrucoes", comparacao: .conteudo, texto: "x", modo: .desligado)
    #expect(ferramentaDesconhecida.invalidez(ferramentas: catalogo) == "Ferramenta desconhecida")

    let campoDesconhecido = GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "nada", comparacao: .conteudo, texto: "x", modo: .desligado)
    #expect(campoDesconhecido.invalidez(ferramentas: catalogo) == "Campo desconhecido")

    let textoVazio = GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "instrucoes", comparacao: .conteudo, texto: "   ", modo: .desligado)
    #expect(textoVazio.invalidez(ferramentas: catalogo) != nil)

    let textoLongo = GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "instrucoes", comparacao: .conteudo, texto: String(repeating: "a", count: 121), modo: .desligado)
    #expect(textoLongo.invalidez(ferramentas: catalogo) != nil)
}
