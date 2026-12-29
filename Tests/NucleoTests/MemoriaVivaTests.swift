@testable import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing

private final class DocumentoEmMemoria: ArquivoDeDocumento, @unchecked Sendable {
    let caminho: URL? = nil
    private let texto = Mutex<String>("")

    init(_ inicial: String) { texto.withLock { $0 = inicial } }

    var bruto: String { texto.withLock { $0 } }

    func definirExterno(_ novo: String) { texto.withLock { $0 = novo } }

    func carregar() throws -> DocumentoMarkdown { DocumentoMarkdown(texto.withLock { $0 }) }

    func salvar(_ documento: DocumentoMarkdown) throws {
        texto.withLock { $0 = documento.texto }
    }

    func salvar(_ documento: DocumentoMarkdown, seAindaFor esperado: String) throws {
        try texto.withLock { atual in
            if atual != esperado { throw ConflitoDeArquivo() }
            atual = documento.texto
        }
    }
}

private final class FichasEmMemoria: ArquivoDeFichas, @unchecked Sendable {
    private let dado = Mutex<Fichario?>(nil)
    func carregar() throws -> Fichario? { dado.withLock { $0 } }
    func salvar(_ fichario: Fichario) throws { dado.withLock { $0 = fichario } }
    func limpar() { dado.withLock { $0 = nil } }
}

private final class HistoricoVazio: Historico, @unchecked Sendable {
    func registrar(_ registro: RegistroDeMudanca, em arquivo: ArquivoHistorico) throws {}
    func registros(de arquivo: ArquivoHistorico, limite: Int) throws -> [RegistroDeMudanca] { [] }
    func marcarDesfeito(_ id: UUID, em arquivo: ArquivoHistorico) throws {}
    func guardarVersao(_ texto: String, de arquivo: ArquivoHistorico, quando: Date) throws {}
    func versoes(de arquivo: ArquivoHistorico) throws -> [VersaoGuardada] { [] }
    func apagarVersoes(de arquivo: ArquivoHistorico) throws {}
    func lerVersao(_ id: UUID, de arquivo: ArquivoHistorico) throws -> String? { nil }
}

private final class ProjetosEmMemoria: ArquivosDeProjetos, @unchecked Sendable {
    private let docs = Mutex<[Repositorio: DocumentoEmMemoria]>([:])
    private let fichasMapa = Mutex<[Repositorio: FichasEmMemoria]>([:])
    private let hist = HistoricoVazio()

    func configurar(_ repo: Repositorio, markdown: String) -> (DocumentoEmMemoria, FichasEmMemoria) {
        let d = DocumentoEmMemoria(markdown)
        let f = FichasEmMemoria()
        docs.withLock { $0[repo] = d }
        fichasMapa.withLock { $0[repo] = f }
        return (d, f)
    }

    func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento {
        docs.withLock { mapa in
            if let d = mapa[repositorio] { return d }
            let d = DocumentoEmMemoria(ModeloInicial.projeto(repositorio))
            mapa[repositorio] = d
            return d
        }
    }

    func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas {
        fichasMapa.withLock { mapa in
            if let f = mapa[repositorio] { return f }
            let f = FichasEmMemoria()
            mapa[repositorio] = f
            return f
        }
    }

    func historico(_ repositorio: Repositorio) -> any Historico { hist }
}

private final class ExposicoesEmMemoria: ArquivoDeExposicoes, @unchecked Sendable {
    private let lista = Mutex<[Exposicao]>([])
    func carregar() throws -> [Exposicao] { lista.withLock { $0 } }
    func salvar(_ exposicoes: [Exposicao]) throws { lista.withLock { $0 = exposicoes } }
}

@Suite("MemoriaVivaTests")
struct MemoriaVivaTests {
    private let repoA = Repositorio("exemplo/alpha")!
    private let repoB = Repositorio("exemplo/beta")!

    @Test func migracaoSemMudarMarkdownByteAByteEIsolamentoEntreProjetosContraditorios() async throws {
        let projetos = ProjetosEmMemoria()
        let mdOriginalA = "## Regras\n- Sempre usar Postgres nos testes de integração\n- Rodar Colima antes de subir docker\n"
        let mdOriginalB = "## Regras\n- Nunca usar Postgres; usar SQLite em memória\n"
        let (docA, _) = projetos.configurar(repoA, markdown: mdOriginalA)
        _ = projetos.configurar(repoB, markdown: mdOriginalB)

        let registro = RegistroDeExposicoes(arquivo: ExposicoesEmMemoria())
        let caderno = CadernoDeProjetos(arquivos: projetos, conhecidos: { [repoA, repoB] }, registroDeExposicoes: registro)

        let licoesA = try await caderno.licoes(de: repoA)
        // Markdown preservado byte a byte!
        #expect(docA.bruto == mdOriginalA)
        #expect(licoesA.count == 2)
        #expect(licoesA.allSatisfy { $0.identidade.revisao == 1 && $0.aplicacao == .naoClassificada })

        // Isolamento: selecionar para repoA não traz nada de repoB e vice-versa.
        let selA = await caderno.selecionarLicoes(para: repoA, marcados: [repoA, repoB], assunto: "testes Postgres")
        let selB = await caderno.selecionarLicoes(para: repoB, marcados: [repoA, repoB], assunto: "testes Postgres")
        #expect(selA.allSatisfy { $0.texto.contains("Postgres") || $0.texto.contains("Colima") })
        #expect(!selA.contains { $0.texto.contains("SQLite") })
        #expect(selB.contains { $0.texto.contains("SQLite") })
        #expect(!selB.contains { $0.texto.contains("Colima") })
    }

    @Test func guardaApresentaUmaVezPorSessaoPulaSegredosERegistroSeparaSinais() async throws {
        let projetos = ProjetosEmMemoria()
        _ = projetos.configurar(repoA, markdown: "## Regras\n- Confira se o Colima está rodando antes de testes de integração\n- Regra de observação\n")
        let registro = RegistroDeExposicoes(arquivo: ExposicoesEmMemoria())
        let caderno = CadernoDeProjetos(arquivos: projetos, conhecidos: { [repoA] }, registroDeExposicoes: registro)

        let licoes = try await caderno.licoes(de: repoA)
        let licaoApresentar = try #require(licoes.first { $0.texto.contains("Colima") })
        let licaoObservar = try #require(licoes.first { $0.texto.contains("observação") })

        try await caderno.definirGatilho(
            licaoApresentar.identidade.id,
            gatilho: GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "instrucoes", comparacao: .conteudo, texto: "integracao", modo: .apresentacao),
            ferramentas: GuardaDeLicoes.ferramentasDoApp,
            em: repoA
        )
        try await caderno.definirGatilho(
            licaoObservar.identidade.id,
            gatilho: GatilhoDaLicao(ferramenta: "abrir_pagina", campo: "endereco", comparacao: .conteudo, texto: "docs", modo: .observacao),
            ferramentas: GuardaDeLicoes.ferramentasDoApp,
            em: repoA
        )

        let guarda = GuardaDeLicoes(cadernoDeProjetos: caderno, registro: registro)
        let sessao1 = UUID(), turno1 = UUID()

        // 1. Campo com segredo conhecido: pula gatilho e não registra nada!
        let comSegredo = await guarda.avaliar(
            escopoSessao: sessao1, canal: .sessaoDeAssunto, turno: turno1, repositorio: repoA,
            ferramenta: "propor_tarefa", argumentos: ["instrucoes": "rodar integracao com ghp_1234567890abcdef1234567890abcdef"]
        )
        #expect(comSegredo == nil)
        #expect(await registro.todas().isEmpty)

        // 2. Primeira chamada combina em apresentação: devolve orientação e registra correspondência + inclusão!
        let orient1 = await guarda.avaliar(
            escopoSessao: sessao1, canal: .sessaoDeAssunto, turno: turno1, repositorio: repoA,
            ferramenta: "propor_tarefa", argumentos: ["instrucoes": "Rodar testes de integração agora"]
        )
        #expect(orient1?.identidade == licaoApresentar.identidade)

        // 3. Segunda chamada na MESMA sessão passa sem orientação!
        let orient2 = await guarda.avaliar(
            escopoSessao: sessao1, canal: .sessaoDeAssunto, turno: UUID(), repositorio: repoA,
            ferramenta: "propor_tarefa", argumentos: ["instrucoes": "Rodar testes de integração agora"]
        )
        #expect(orient2 == nil)

        // 4. Outra sessão pode reapresentar!
        let orientOutraSessao = await guarda.avaliar(
            escopoSessao: UUID(), canal: .sessaoDeAssunto, turno: UUID(), repositorio: repoA,
            ferramenta: "propor_tarefa", argumentos: ["instrucoes": "Rodar testes de integração agora"]
        )
        #expect(orientOutraSessao != nil)

        // 5. Modo observação: registra SOMENTE correspondência, sem inclusão nem envio!
        let obs = await guarda.avaliar(
            escopoSessao: sessao1, canal: .sessaoDeAssunto, turno: UUID(), repositorio: repoA,
            ferramenta: "abrir_pagina", argumentos: ["endereco": "https://exemplo.org/docs"]
        )
        #expect(obs == nil)
        let expObs = await registro.recentes(de: licaoObservar.identidade.id)
        #expect(expObs.map(\.sinal) == [.correspondencia])

        // 6. Esquecer a lição apaga as exposições dela!
        try await caderno.esquecer(ReferenciaDeTopico(secao: licaoApresentar.secao, texto: licaoApresentar.texto), em: repoA)
        #expect(await registro.recentes(de: licaoApresentar.identidade.id).isEmpty)
    }

    @Test func reconciliacaoReordenacaoMudancaDeSecaoEdicaoDuplicatasPerdaDeProcedenciaERecriacao() async throws {
        let projetos = ProjetosEmMemoria()
        let (doc, fichas) = projetos.configurar(repoA, markdown: "## Regras\n- Regra A\n- Regra B\n\n## Notas\n- Nota C\n")
        let registro = RegistroDeExposicoes(arquivo: ExposicoesEmMemoria())
        let caderno = CadernoDeProjetos(arquivos: projetos, conhecidos: { [repoA] }, registroDeExposicoes: registro)

        let iniciais = try await caderno.licoes(de: repoA)
        let lA = try #require(iniciais.first { $0.texto == "Regra A" })
        let lB = try #require(iniciais.first { $0.texto == "Regra B" })
        let lC = try #require(iniciais.first { $0.texto == "Nota C" })

        try await caderno.mudarAplicacao(lA.identidade.id, para: .permanente, em: repoA)
        try await caderno.definirGatilho(
            lA.identidade.id,
            gatilho: GatilhoDaLicao(ferramenta: "propor_tarefa", campo: "titulo", comparacao: .conteudo, texto: "build", modo: .apresentacao),
            ferramentas: GuardaDeLicoes.ferramentasDoApp,
            em: repoA
        )

        // 1. Reordenação inequívoca e mudança inequívoca de seção preservam ID, revisão, aplicação e gatilho!
        doc.definirExterno("## Regras\n- Regra B\n\n## Notas\n- Regra A\n- Nota C\n")
        let aposMover = try await caderno.licoes(de: repoA)
        let lAMovida = try #require(aposMover.first { $0.texto == "Regra A" })
        #expect(lAMovida.identidade == lA.identidade)
        #expect(lAMovida.aplicacao == .permanente)
        #expect(lAMovida.gatilho?.modo == .apresentacao)

        // 2. Corrigir no app mantém ID, incrementa revisão (1 -> 2), desliga gatilho e registra reensino!
        try await caderno.corrigir(ReferenciaDeTopico(secao: "Notas", texto: "Regra A"), para: "Regra A atualizada", em: repoA)
        let aposCorrigir = try await caderno.licoes(de: repoA)
        let lAEditada = try #require(aposCorrigir.first { $0.texto == "Regra A atualizada" })
        #expect(lAEditada.identidade.id == lA.identidade.id)
        #expect(lAEditada.identidade.revisao == 2)
        #expect(lAEditada.gatilho?.modo == .desligado)
        #expect(await registro.recentes(de: lA.identidade.id).contains { $0.sinal == .reensino && $0.identidade.revisao == 2 })

        // 3. Exclusão observada + recriação posterior ganha ID novo!
        doc.definirExterno("## Regras\n- Regra B\n\n## Notas\n- Regra A atualizada\n")
        _ = try await caderno.licoes(de: repoA) // observa exclusão de Nota C
        doc.definirExterno("## Regras\n- Regra B\n\n## Notas\n- Regra A atualizada\n- Nota C\n")
        let aposRecriar = try await caderno.licoes(de: repoA)
        let lCRecriada = try #require(aposRecriar.first { $0.texto == "Nota C" })
        #expect(lCRecriada.identidade.id != lC.identidade.id)
        #expect(lCRecriada.identidade.revisao == 1)

        // 4. Duplicata ambígua no documento gera novo ID e gatilho desligado!
        doc.definirExterno("## Regras\n- Regra B\n- Regra B\n")
        let aposDup = try await caderno.licoes(de: repoA)
        let lBDup = try #require(aposDup.first { $0.texto == "Regra B" })
        #expect(lBDup.identidade.id != lB.identidade.id)

        // 5. Perda de procedência gera IDs novos limpos!
        fichas.limpar()
        let aposPerda = try await caderno.licoes(de: repoA)
        #expect(aposPerda.first?.identidade.id != lBDup.identidade.id)
    }

    @Test func copiaParaOutroProjetoGanhaIDNovoEEquipeRecusaLicaoParaGPT() async throws {
        let projetos = ProjetosEmMemoria()
        _ = projetos.configurar(repoA, markdown: "## Regras\n- Nunca rodar migrate reset em homologacao\n")
        _ = projetos.configurar(repoB, markdown: "## Regras\n")
        let caderno = CadernoDeProjetos(arquivos: projetos, conhecidos: { [repoA, repoB] })

        let licaoA = try #require(try await caderno.licoes(de: repoA).first)
        let copiaB = try #require(try await caderno.copiar(licaoA, para: repoB))
        #expect(copiaB.identidade.id != licaoA.identidade.id)
        #expect(copiaB.identidade.revisao == 1)
        #expect(copiaB.projeto == repoB)

        // Verifica que Equipe recusa instruções contendo texto de lição para subagente GPT (Req 13.10).
        let modeloGPT = ModeloDeSubagente(id: "gpt-5", nome: "GPT-5", provedor: .gpt, faixa: 2, descricao: "GPT")
        let motorGPT = MotorSubagenteFalso()
        let decisor = DecisorGPTFixo(modelo: "gpt-5")
        let roteador = Roteador(catalogo: [modeloGPT], reserva: "gpt-5", decisor: decisor, motores: [.gpt: motorGPT])
        let equipe = Equipe(
            Subagentes(roteador: roteador), pasta: URL(fileURLWithPath: "/tmp"),
            licoesIncluidas: ["Nunca rodar migrate reset em homologacao"]
        ) { _, _ in true }

        _ = try await equipe.despachar([
            Subtarefa(papel: .investigar, resumo: "Checar banco", instrucoes: "Lembre-se: Nunca rodar migrate reset em homologacao ao revisar scripts."),
        ])
        let sit = await equipe.esperar(ate: .seconds(5))
        #expect(sit.novos.count == 1)
        #expect(sit.novos.first?.quem.etapa == .falhou)
        #expect(sit.novos.first?.texto.contains("GPT") == true)
        #expect(motorGPT.chamadas.withLock { $0 } == 0)
        await equipe.encerrar()
    }
}

private final class MotorSubagenteFalso: MotorDeSubagentes, @unchecked Sendable {
    let chamadas = Mutex(0)
    func livres(_ modelos: [String]) async -> [String] { modelos }
    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String {
        chamadas.withLock { $0 += 1 }
        return "ok"
    }
}

private struct DecisorGPTFixo: DecisorDeModelo {
    let modelo: String
    func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer {
        Parecer(modelo: modelo, confianca: 0.9, dificuldade: 2)
    }
}
