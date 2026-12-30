import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite("Agente na Trilha")
struct AgenteNaTrilhaTests {
    private struct TriadorMutavel: Triador {
        struct Erro: Error, CustomStringConvertible { let description = "falha simulada" }
        let resultado: Result<Triagem, Erro>
        func triar(_ evento: Evento) async throws -> Triagem { try resultado.get() }
    }

    @Test("Property 10: o Agente grava a triagem e a autonomia que aplicou")
    func agenteGravaTriagemEAutonomia() async throws {
        try await verificarPropriedadeAsync("o Agente grava a triagem e a autonomia que aplicou", iteracoes: 100) { g in
            let anotador = AnotadorEmMemoria(querConteudo: true)
            let agora = Date(timeIntervalSince1970: 1_767_100_000)

            var limites = Limites()
            limites.tentativasPorAssunto = g.inteiro(em: 1...3)
            limites.tarefasPorDia = 10

            let assunto = "assunto-\(g.inteiro(em: 1...5))"
            var estadoInicial = Estado()
            let jaNaFila = g.logico(chance: 0.25)
            if jaNaFila {
                estadoInicial.fila.append(evento("ja-fila", assunto: assunto))
            }
            let tentativasAntes = g.inteiro(em: 0...(limites.tentativasPorAssunto + 1))
            if tentativasAntes > 0 {
                estadoInicial.tentativas[assunto] = Tentativas(quantas: tentativasAntes, ultima: agora)
            }
            // Pausa só para testar captar() sem executar tarefas ainda
            estadoInicial.pausa = nil
            // Limita tarefasPorDia a 0 quando testando só a triagem, ou executa 1 tarefa quando testando autonomia
            let testarAutonomia = !jaNaFila && tentativasAntes < limites.tentativasPorAssunto && g.logico(chance: 0.5)
            if !testarAutonomia {
                limites.tarefasPorDia = 0
            }

            let confiavel = testarAutonomia ? true : g.logico(chance: 0.7)
            let ev = evento("ev-\(g.inteiro(em: 100...999))", assunto: assunto, tipo: g.escolher([.ciFalhou, .issue, .dependenciaVulneravel]), confiavel: confiavel)

            let triagemEsperada: Result<Triagem, TriadorMutavel.Erro> = testarAutonomia
                ? .success(Triagem(motivo: "agir", decisao: .agir))
                : (g.logico(chance: 0.75)
                    ? .success(Triagem(motivo: "motivo-\(g.inteiro(em: 1...99))", decisao: g.escolher([.ignorar, .avisar, .agir])))
                    : .failure(TriadorMutavel.Erro()))

            // Prepara ação de autonomia se for rodar tarefa
            let respostaAprovador: Resposta = g.escolher([.aprovado, .recusado, .semResposta])
            let acaoGerada: Acao = g.escolher([
                .leitura(caminho: "src/a.swift"),
                .edicao(caminho: "src/a.swift"),
                .comando("swift test"),
                .comando("rm -rf /"),
                .comando("curl https://exemplo.com/x"),
                .comando("git push --force origin main"),
            ])
            let aprovacoesPrevias = g.inteiro(em: 0...4)
            let assinatura = "\(ev.repositorio)|\(acaoGerada.assinatura)"
            if aprovacoesPrevias > 0 {
                estadoInicial.confianca[assinatura] = aprovacoesPrevias
            }
            let permitidoPeloMotor = Mutex<Bool?>(nil)
            let motor = MotorFalso(acao: { autorizar in
                let ok = await autorizar(acaoGerada)
                permitidoPeloMotor.withLock { $0 = ok }
                return "feito"
            })

            let politica = PoliticaDeAutonomia(aprovacoesParaConfiar: 3)
            let agente = try Agente(
                fonte: FonteFalsa([ev]),
                triador: TriadorMutavel(resultado: triagemEsperada),
                motor: motor,
                oficina: OficinaFalsa(arquivos: []),
                aprovador: AprovadorFixo(resposta: respostaAprovador),
                memoria: MemoriaFalsa(estadoInicial),
                politica: politica,
                limites: limites,
                agora: { agora },
                anotador: anotador
            )
            try await agente.ciclo()

            // Verifica modelo de referência da triagem
            let passosTriagem = anotador.passos.filter { $0.tipo == .decisao && $0.campos["ponto"] == PontoDeDecisao.triagem.rawValue }
            #expect(passosTriagem.count == 1)
            let pTri = passosTriagem[0]

            let travaEsperada: String
            let decisaoEsperada: Decisao
            if !ev.autorConfiavel {
                travaEsperada = "autor de fora"
                decisaoEsperada = .avisar
            } else if jaNaFila {
                travaEsperada = "já na fila"
                decisaoEsperada = .ignorar
            } else if tentativasAntes >= limites.tentativasPorAssunto {
                travaEsperada = "tentativas esgotadas"
                decisaoEsperada = .avisar
            } else {
                switch triagemEsperada {
                case .success(let t):
                    travaEsperada = "Triador"
                    decisaoEsperada = t.decisao
                    #expect(pTri.campos["motivo"] == t.motivo)
                case .failure:
                    travaEsperada = "falha do Triador"
                    decisaoEsperada = .avisar
                }
            }
            #expect(pTri.campos["trava"] == travaEsperada)
            #expect(pTri.campos["resultado"] == decisaoEsperada.rawValue)

            // Verifica autonomia quando a tarefa rodou
            if let permitido = permitidoPeloMotor.withLock({ $0 }) {
                let passosAut = anotador.passos.filter { $0.tipo == .decisao && $0.campos["ponto"] == PontoDeDecisao.autonomia.rawValue }
                #expect(passosAut.count == 1)
                let pAut = passosAut[0]
                #expect(pAut.campos["resultado"] == (permitido ? "permitida" : "negada"))
                #expect(pAut.campos["aprovacoes"] == "\(aprovacoesPrevias)")
                if pAut.campos["veredito"] == "perguntar" {
                    let respEsp: String = switch respostaAprovador {
                    case .aprovado: "aprovado"
                    case .recusado: "recusado"
                    case .semResposta: "semResposta"
                    }
                    #expect(pAut.campos["resposta"] == respEsp)
                }
            }
        }
    }
}
