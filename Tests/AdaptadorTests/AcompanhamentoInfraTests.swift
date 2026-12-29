import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

private struct FonteEstaticaPR: FontesDeAcompanhamento {
    let resultado: ResultadoDaFonte

    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        resultado
    }

    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String { "octocat" }
}

private final class ArquivosComFalhaNaGravacao: ArquivosDeAcompanhamento, @unchecked Sendable {
    let base: AcompanhamentosEmArquivo
    let falharGravacao = Mutex(false)

    init(pasta: URL) { self.base = AcompanhamentosEmArquivo(pasta: pasta) }
    func ids() throws -> [Rotina.ID] { try base.ids() }
    func carregar(_ id: Rotina.ID) throws -> Acompanhamento? { try base.carregar(id) }
    func salvar(_ acompanhamento: Acompanhamento, id: Rotina.ID) throws {
        if falharGravacao.withLock({ $0 }) {
            throw CocoaError(.fileWriteOutOfSpace)
        }
        try base.salvar(acompanhamento, id: id)
    }
    func apagar(_ id: Rotina.ID) throws { try base.apagar(id) }
    func nomeDoArquivo(_ id: Rotina.ID) -> String { base.nomeDoArquivo(id) }
}

@Suite("AcompanhamentoInfraTests")
struct AcompanhamentoInfraTests {
    private let repo = Repositorio("dono/app")!

    private func leitura(_ falha: Bool) -> ResultadoDaFonte {
        let check = CheckDoPR(
            trabalho: Trabalho(arquivo: "ci.yml", evento: "pull_request", nome: "test"),
            estado: falha ? .falha : .emAndamento
        )
        return ResultadoDaFonte(leitura: Acompanhamento.Leitura(
            conta: "octocat",
            facetas: [.pr: .completa, .checks: .completa, .revisoes: .completa, .comentarios: .completa],
            campos: .pr(FatosDoPR(
                repo: repo, numero: 10, commit: "sha1", autor: "dev", situacao: .aberto,
                rascunho: false, conflito: false, atrasado: false, workflowAtivo: true,
                tentativas: [TentativaDoPR(commit: "sha1", execucao: 1, tentativa: 1, check: check)],
                interacoes: []
            ))
        ))
    }

    @Test func arquivoMantemBytesEntreAberturasComPermissao0600ECorrupcaoParaSoAqueleMonitor() async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("acomp-infra-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let loja = AcompanhamentosEmArquivo(pasta: pasta)
        let idBom = UUID()
        let idEstragado = UUID()

        let acomp1 = Acompanhador(arquivos: loja, fontes: FonteEstaticaPR(resultado: leitura(false)))
        _ = try await acomp1.criar(idBom, alvo: .pr(repo, numero: 10), criterio: .prontoParaRevisao, pedeAnalise: false)

        let caminhoBom = loja.arquivo(de: idBom)
        let bytesOriginais = try Data(contentsOf: caminhoBom)
        let perm = try FileManager.default.attributesOfItem(atPath: caminhoBom.path)[.posixPermissions] as? Int
        #expect(perm == 0o600)

        // Grava um segundo monitor com JSON corrompido.
        try Data("{ corrompido!".utf8).write(to: loja.arquivo(de: idEstragado))

        // Nova abertura em outro Acompanhador: preserva bytes do bom e para APENAS o corrompido com nome do arquivo (Req 11.3).
        let acomp2 = Acompanhador(arquivos: loja, fontes: FonteEstaticaPR(resultado: leitura(false)))
        await acomp2.reconciliar(idsValidos: [idBom, idEstragado], cadastroLegivel: true)

        let bytesDepois = try Data(contentsOf: caminhoBom)
        #expect(bytesDepois == bytesOriginais)

        let retratoBom = try #require(await acomp2.retrato(idBom))
        #expect(retratoBom.estado == .ativo)

        let retratoEstragado = try #require(await acomp2.retrato(idEstragado))
        if case let .parado(motivo) = retratoEstragado.estado,
           case let .arquivoIlegivel(nome, _) = motivo {
            #expect(nome == loja.nomeDoArquivo(idEstragado))
        } else {
            Issue.record("Esperado .parado(.arquivoIlegivel), veio \(retratoEstragado.estado)")
        }
    }

    @Test func falhaDeGravacaoNaoDespachaEPreservaEstadoAnterior() async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("acomp-falha-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let lojaFalha = ArquivosComFalhaNaGravacao(pasta: pasta)
        let id = UUID()
        let acompInicial = Acompanhador(arquivos: lojaFalha, fontes: FonteEstaticaPR(resultado: leitura(false)))
        _ = try await acompInicial.criar(id, alvo: .pr(repo, numero: 10), criterio: .prontoParaRevisao, pedeAnalise: false)
        let referenciaAntes = await acompInicial.retrato(id)?.ultimaLeituraCompleta

        // Agora simula erro de disco na gravação enquanto uma falha de check abriria Entrega (Req 6.3).
        lojaFalha.falharGravacao.withLock { $0 = true }
        let acompComErro = Acompanhador(arquivos: lojaFalha, fontes: FonteEstaticaPR(resultado: leitura(true)))
        let resultado = await acompComErro.verificar(id, origem: .automatica, previsto: .now)
        #expect(resultado.erroDeGravacao != nil)
        #expect(resultado.entregas.isEmpty)

        // Estado em memória e no disco preservados sem despacho.
        let retratoDepois = await acompComErro.retrato(id)
        #expect(retratoDepois?.ultimaLeituraCompleta == referenciaAntes)
        #expect(retratoDepois?.condicoesAbertas.isEmpty == true)
    }

    @Test func planosEspecialistasEExposicoesGravamCom0600EntreAberturas() throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("stores-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        // PlanosEmArquivo
        let lojaPlanos = PlanosEmArquivo(pasta: pasta.appendingPathComponent("planos"))
        let etapa = Etapa(id: UUID(), repositorio: repo, resultadoEsperado: "Testar", criterios: [.prEmRascunho], dependeDe: [], orcamentoDeTentativas: 2)
        let plano = Plano(id: UUID(), versao: 1, objetivo: "Obj", etapas: [etapa], criadoEm: Date(timeIntervalSince1970: 1_800_000_000))
        try lojaPlanos.salvar(plano)
        #expect(try lojaPlanos.carregar(plano.id) == plano)
        #expect(try FileManager.default.attributesOfItem(atPath: lojaPlanos.arquivo(de: plano.id).path)[.posixPermissions] as? Int == 0o600)

        // EspecialistasEmArquivo
        let arqEsp = pasta.appendingPathComponent("especialistas.json")
        let lojaEsp = EspecialistasEmArquivo(arquivo: arqEsp)
        let perfil = PerfilDeEspecialista(
            nome: "Segurança", objetivo: "Revisar auth", ferramentas: [.memoria],
            projetos: [repo], orcamento: OrcamentoDeEspecialista(pesquisas: 2, paginas: 3, minutos: 5)
        )
        try lojaEsp.salvar([perfil])
        #expect(try lojaEsp.carregar() == [perfil])
        #expect(try FileManager.default.attributesOfItem(atPath: arqEsp.path)[.posixPermissions] as? Int == 0o600)

        // ExposicoesEmArquivo
        let arqExp = pasta.appendingPathComponent("exposicoes.json")
        let lojaExp = ExposicoesEmArquivo(arquivo: arqExp)
        let exp = Exposicao(
            identidade: IdentidadeDaLicao(id: UUID(), revisao: 1), projeto: repo, sinal: .inclusao,
            canal: .tarefa, turno: UUID(), motivo: "permanente", data: Date(timeIntervalSince1970: 1_800_000_000),
            registro: nil, situacao: nil
        )
        try lojaExp.salvar([exp])
        #expect(try lojaExp.carregar() == [exp])
        #expect(try FileManager.default.attributesOfItem(atPath: arqExp.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func fontesCompletasLeReleaseComETagEmailSemCorpoEReuniaoEspecifica() async throws {
        let github = ClienteGitHub(token: { "tok" }) { req in
            let path = req.url?.path ?? ""
            if path.hasSuffix("/user") {
                let r = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(#"{"login":"octocat"}"#.utf8), r)
            }
            if req.value(forHTTPHeaderField: "If-None-Match") == "\"v2\"" {
                let r = HTTPURLResponse(url: req.url!, statusCode: 304, httpVersion: nil, headerFields: ["ETag": "\"v2\""])!
                return (Data(), r)
            }
            let r = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "\"v2\""])!
            return (Data(#"{"tag_name":"v2.0.0","draft":false,"prerelease":false}"#.utf8), r)
        }

        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let fontes = FontesDeAcompanhamentoCompletas(
            github: github,
            emails: { _ in
                [
                    Trecho(tipo: .email, titulo: "Proposta", texto: "De: Eu <eu@ex.com>\n\nEnviando.", escopo: "pessoal", etiquetas: ["e-mail enviado"], data: t0, origem: "thread-1"),
                    Trecho(tipo: .email, titulo: "Proposta", texto: "De: Maria <maria@ex.com>\n\nTexto secreto do corpo!", escopo: "pessoal", etiquetas: [], data: t0.addingTimeInterval(600), origem: "thread-1"),
                ]
            },
            agenda: { _ in
                [
                    Compromisso(titulo: "Daily", inicio: t0.addingTimeInterval(1_800), fim: t0.addingTimeInterval(3_600), diaInteiro: false, local: "", notas: "", participantes: [], calendario: "Trabalho"),
                    Compromisso(titulo: "Daily", inicio: t0.addingTimeInterval(5 * 86_400), fim: t0.addingTimeInterval(5 * 86_400 + 1_800), diaInteiro: false, local: "", notas: "", participantes: [], calendario: "Trabalho"),
                ]
            }
        )

        // Release com ETag + 304
        var cache = CacheDeLeitura()
        let rel1 = try await fontes.lerRelease(repo, cache: &cache)
        #expect(rel1.respostas304 == 0)
        if case let .release(f) = rel1.leitura.campos { #expect(f.tag == "v2.0.0") } else { Issue.record("Esperado release") }
        let rel2 = try await fontes.lerRelease(repo, cache: &cache)
        #expect(rel2.respostas304 == 1)

        // Email: ignora própria pessoa, sem corpo de texto
        let email = try await fontes.lerEmail(conta: "eu@ex.com", conversa: "thread-1", desde: t0)
        if case let .email(f) = email.leitura.campos {
            #expect(f.mensagens.count == 1)
            #expect(f.mensagens[0].autor == "Maria")
        } else { Issue.record("Esperado email") }

        // Reunião: captura reagendamento daquela ocorrência, ignorando a da semana seguinte
        let reuniao = try await fontes.lerReuniao(calendario: "Trabalho", evento: "Daily", ocorrencia: t0)
        if case let .reuniao(f) = reuniao.leitura.campos {
            #expect(!f.cancelada)
            #expect(f.inicio == t0.addingTimeInterval(1_800))
        } else { Issue.record("Esperado reuniao") }
    }

    private func fontes(
        emails: [Trecho] = [], agenda: @escaping @Sendable (DateInterval) async throws -> [Compromisso] = { _ in [] }
    ) -> FontesDeAcompanhamentoCompletas {
        FontesDeAcompanhamentoCompletas(github: ClienteGitHub(token: { "tok" }) { _ in throw URLError(.badURL) }, emails: { _ in emails }, agenda: agenda)
    }

    /// Req 17.13: a pessoa informa o endereço ou o nome de quem deve responder.
    @Test func respostaDeEmailEReconhecidaPeloEnderecoOuPeloNome() async throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func email(_ de: String, enviado: Bool = false) -> Trecho {
            Trecho(
                tipo: .email, titulo: "Proposta", texto: "De: \(de)\n\nTexto", escopo: "pessoal",
                etiquetas: [enviado ? "e-mail enviado" : "e-mail"], data: t0.addingTimeInterval(60), origem: "thread-1"
            )
        }
        func desfecho(_ trecho: Trecho, participante: String) async throws -> ResultadoDaComparacao.Desfecho? {
            let lida = try await fontes(emails: [trecho]).lerEmail(conta: "eu@ex.com", conversa: "thread-1", desde: t0)
            return Comparador.comparar(
                criterio: .email(participante: participante, desde: t0), referencia: nil, anteriores: [], leitura: lida.leitura,
                geracaoNova: true, inicioDaEspera: nil, esperaPelosChecks: 0, agora: t0.addingTimeInterval(120)
            ).desfecho
        }
        for participante in ["maria@ex.com", "Maria@Ex.com", "Maria Silva", "Maria Silva <maria@ex.com>"] {
            #expect(try await desfecho(email("Maria Silva <maria@ex.com>"), participante: participante) == .respondido, "\(participante)")
        }
        #expect(try await desfecho(email("maria@ex.com"), participante: "maria@ex.com") == .respondido)
        // Outra Maria, outro domínio e a própria pessoa não contam.
        #expect(try await desfecho(email("Maria Silva <maria@outro.com>"), participante: "maria@ex.com") == nil)
        #expect(try await desfecho(email("Maria <maria@ex.com>", enviado: true), participante: "maria@ex.com") == nil)
    }

    /// Sem permissão para ler o calendário, não dá para dizer que a reunião foi cancelada.
    @Test func semAcessoAoCalendarioNaoViraReuniaoCancelada() async throws {
        let semAcesso = ErroDeFonteDeAcompanhamento.semAcesso("O app não tem permissão para ler o calendário.")
        await #expect(throws: semAcesso) {
            _ = try await fontes(agenda: { _ in throw semAcesso }).lerReuniao(calendario: "Trabalho", evento: "Daily", ocorrencia: .now)
        }
    }

    /// Req 17.15–17.18: a mesma ocorrência, mesmo que tenha ido para outra semana, e nunca a do dia seguinte.
    @Test func reuniaoAdiadaEReconhecidaPelaIdentidade() async throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let dia: TimeInterval = 86_400
        func daily(_ dias: Double, em inicio: Date? = nil, serie: String? = "serie") -> Compromisso {
            let marcada = t0.addingTimeInterval(dias * dia)
            return Compromisso(
                titulo: "Daily", inicio: inicio ?? marcada, fim: (inicio ?? marcada).addingTimeInterval(900), calendario: "Trabalho",
                repete: true, identificador: serie, ocorrencia: serie == nil ? nil : marcada
            )
        }
        let agenda = Mutex<[Compromisso]>([])
        let fontes = fontes(agenda: { janela in agenda.withLock { $0.filter { janela.contains($0.inicio) } } })
        var ultima: FatosDeReuniao?
        func ler(_ compromissos: [Compromisso]) async throws -> FatosDeReuniao {
            agenda.withLock { $0 = compromissos }
            let lida = try await fontes.lerReuniao(calendario: "Trabalho", evento: "Daily", ocorrencia: t0, anterior: ultima)
            guard case let .reuniao(fatos) = lida.leitura.campos else { throw CancellationError() }
            return fatos
        }
        let outras = [daily(-1), daily(1), daily(2)]
        ultima = try await ler(outras + [daily(0)])
        #expect(ultima?.inicio == t0 && ultima?.cancelada == false && ultima?.identidade != nil)

        // Adiada para mais perto das outras, para dali a três semanas e, de novo, a partir de lá.
        for destino in [1.1, 21, 60] {
            let novo = t0.addingTimeInterval(destino * dia)
            ultima = try await ler(outras + [daily(0, em: novo)])
            #expect(ultima?.inicio == novo && ultima?.cancelada == false, "\(destino)")
        }

        // Apagada só ela: a do dia seguinte não a substitui.
        ultima = nil
        ultima = try await ler(outras + [daily(0)])
        #expect(try await ler(outras).cancelada)
        // "Esta e as seguintes" cria outra série, no mesmo dia.
        let refeita = try await ler([daily(-1), daily(0, em: t0.addingTimeInterval(3_600), serie: "nova"), daily(1, serie: "nova")])
        #expect(!refeita.cancelada && refeita.inicio == t0.addingTimeInterval(3_600))
        // Sem identificador, vale a regra do nome: até dois dias.
        ultima = nil
        #expect(try await !ler([daily(1.5, serie: nil)]).cancelada)
        #expect(try await ler([daily(3, serie: nil)]).cancelada)
    }
}
