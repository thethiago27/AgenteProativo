import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

private final class FerramentasChatFalsas: FerramentasDoChat, @unchecked Sendable {
    let capacidades: Set<CapacidadeDoChat>
    let chamadasPropor = Mutex(0)
    let partes = Mutex<[Int]>([])
    let tentativas = Mutex<[Int]>([])
    let limites = Mutex<[Int?]>([])

    init(capacidades: Set<CapacidadeDoChat> = [.acompanhar, .planejar, .delegar, .tarefas]) {
        self.capacidades = capacidades
    }

    func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "ok" }
    func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "ok" }
    func verAgente() async throws -> String { "ok" }
    func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String {
        chamadasPropor.withLock { $0 += 1 }
        return "Proposta criada!"
    }
    func verPagina(parte: Int) async throws -> String {
        partes.withLock { $0.append(parte) }
        return "ok"
    }
    func planejar(_ pedido: PedidoDePlano) async throws -> String {
        tentativas.withLock { $0 += pedido.etapas.map(\.orcamentoDeTentativas) }
        return "ok"
    }
    func acompanhar(_ pedido: PedidoDeAcompanhamento) async throws -> String {
        limites.withLock { $0.append(pedido.limiteEmCentavos) }
        return "ok"
    }
}

private final class ExposicoesEmMemoriaInfra: ArquivoDeExposicoes, @unchecked Sendable {
    let lista = Mutex<[Exposicao]>([])
    func carregar() throws -> [Exposicao] { lista.withLock { $0 } }
    func salvar(_ exposicoes: [Exposicao]) throws { lista.withLock { $0 = exposicoes } }
}

@Suite("ConfiguracaoEACPTests")
struct ConfiguracaoEACPTests {
    @Test func configuracaoLeELimitaAcompanhamentosEExposicoesEmDias() throws {
        // Padrões quando omitidos (Req 26.1–26.4).
        let padrao = try JSONDecoder().decode(Configuracao.self, from: Data("{}".utf8))
        #expect(padrao.limitesDeAcompanhamento == LimitesDoAcompanhamento(errosSeguidos: 3, analises: 10, esperaPelosChecksEmMinutos: 15))
        #expect(padrao.prazoDeExposicoesEmDias == 90)

        // Valores abaixo do mínimo são limitados ao mínimo.
        let abaixo = try JSONDecoder().decode(Configuracao.self, from: Data("""
        {"assistente":{"acompanhamentos":{"errosSeguidos":0,"analises":-5,"esperaPelosChecksEmMinutos":1}},"licoes":{"exposicoesEmDias":2}}
        """.utf8))
        #expect(abaixo.limitesDeAcompanhamento == LimitesDoAcompanhamento(errosSeguidos: 1, analises: 0, esperaPelosChecksEmMinutos: 5))
        #expect(abaixo.prazoDeExposicoesEmDias == 7)

        // Valores acima do máximo são limitados ao máximo.
        let acima = try JSONDecoder().decode(Configuracao.self, from: Data("""
        {"assistente":{"acompanhamentos":{"errosSeguidos":99,"analises":200,"esperaPelosChecksEmMinutos":500}},"licoes":{"exposicoesEmDias":999}}
        """.utf8))
        #expect(acima.limitesDeAcompanhamento == LimitesDoAcompanhamento(errosSeguidos: 10, analises: 50, esperaPelosChecksEmMinutos: 60))
        #expect(acima.prazoDeExposicoesEmDias == 365)

        // Valores dentro da faixa preservados exatamente.
        let dentro = try JSONDecoder().decode(Configuracao.self, from: Data("""
        {"assistente":{"acompanhamentos":{"errosSeguidos":6,"analises":25,"esperaPelosChecksEmMinutos":30}},"licoes":{"exposicoesEmDias":180}}
        """.utf8))
        #expect(dentro.limitesDeAcompanhamento == LimitesDoAcompanhamento(errosSeguidos: 6, analises: 25, esperaPelosChecksEmMinutos: 30))
        #expect(dentro.prazoDeExposicoesEmDias == 180)
    }

    /// O modelo escolhe os números, e um absurdo não pode encerrar o app.
    @Test func numeroAbsurdoNaoDerrubaOApp() async throws {
        let ferramentas = FerramentasChatFalsas(capacidades: [.acompanhar, .planejar, .navegador])
        let servidor = ServidorDoChat(ferramentas: ferramentas, guardaDeLicoes: nil, sessaoDeGuarda: UUID())
        let absurdos: [Double] = [1e30, -1e30, .infinity, -.infinity, .nan, 3.7]
        for numero in absurdos {
            _ = await servidor.chamar("ver_pagina", ["parte": .numero(numero)])
            _ = await servidor.chamar("acompanhar", ["tipo": "preco", "alvo": "https://exemplo.org", "limite_centavos": .numero(numero)])
            _ = await servidor.chamar("planejar", ["objetivo": "x", "etapas": [[
                "codigo": "E1", "repositorio": "dono/app", "resultado_esperado": "x", "criterios": ["prEmRascunho"], "tentativas": .numero(numero),
            ]]])
        }
        #expect(ferramentas.partes.withLock { $0 } == [10_000, 1, 10_000, 1, 1, 3])
        #expect(ferramentas.tentativas.withLock { $0 } == [5, 1, 5, 1, 2, 3])
        #expect(ferramentas.limites.withLock { $0 } == [100_000_000_000_000, 0, 100_000_000_000_000, 0, nil, 3])
        for numero in absurdos {
            let limite = JSON.numero(numero).comoInteiro(em: 1...10)
            #expect(numero.isNaN ? limite == nil : (1...10).contains(limite ?? 0))
        }
    }

    @Test func servidorDoChatDeclaraNovasFerramentasEGuardaDeLicoesInterceptaUmaVez() async throws {
        let repo = Repositorio("dono/app")!
        let licao = Licao(
            identidade: IdentidadeDaLicao(id: UUID(), revisao: 1),
            projeto: repo, secao: "Regras",
            texto: "Sempre incluir testes de regressão antes de propor tarefa de migração.",
            aplicacao: .contextual,
            gatilho: GatilhoDaLicao(
                ferramenta: "propor_tarefa", campo: "titulo",
                comparacao: .conteudo, texto: "migracao", modo: .apresentacao
            ),
            confianca: .alta,
            aceita: true
        )
        let arquivoExp = ExposicoesEmMemoriaInfra()
        let registro = RegistroDeExposicoes(arquivo: arquivoExp)
        let guarda = GuardaDeLicoes(carregarLicoes: { $0 == repo ? [licao] : [] }, registro: registro)
        let ferr = FerramentasChatFalsas()
        let servidor = ServidorDoChat(
            ferramentas: ferr,
            guardaDeLicoes: guarda,
            sessaoDeGuarda: UUID()
        )

        // Declara acompanhar, planejar e delegar.
        let nomes = servidor.oferecidas.compactMap { $0["name"].comoTexto }
        #expect(nomes.contains("acompanhar"))
        #expect(nomes.contains("planejar"))
        #expect(nomes.contains("delegar"))

        // 1ª chamada de propor_tarefa com "Migração" -> Guarda intercepta e devolve Orientação sem executar!
        let args: JSON = [
            "repositorio": "dono/app",
            "titulo": "Fazer migração do banco",
            "instrucoes": "Alterar schema",
        ]
        let primeira = await servidor.chamar("propor_tarefa", args)
        let texto1 = primeira["result"]["content"].comoLista.first?["text"].comoTexto ?? ""
        #expect(texto1.contains("Orientação de memória do projeto dono/app"))
        #expect(ferr.chamadasPropor.withLock { $0 } == 0)

        // Registro gravou correspondência, inclusão e envioConfirmado!
        let exposicoes = try await registro.ler().filter { $0.identidade.id == licao.identidade.id }
        #expect(exposicoes.contains { $0.sinal == .correspondencia })
        #expect(exposicoes.contains { $0.sinal == .inclusao })
        #expect(exposicoes.contains { $0.sinal == .envioConfirmado })

        // 2ª chamada na mesma sessão -> Guarda deixa seguir sem Orientação e executa a ferramenta!
        let segunda = await servidor.chamar("propor_tarefa", args)
        let texto2 = segunda["result"]["content"].comoLista.first?["text"].comoTexto ?? ""
        #expect(texto2 == "Proposta criada!")
        #expect(ferr.chamadasPropor.withLock { $0 } == 1)
    }
}
