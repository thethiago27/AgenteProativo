import Foundation
import Testing
@testable import Dominio

struct ResultadosTests {
    /// A tabela do design.
    private func tabela(_ registro: Registro, _ posteriores: Int, _ estado: SituacaoDoPR?) -> VereditoDoResultado {
        if [.falhou, .semMudanca, .desfeito].contains(registro.situacao) || posteriores > 0 { return .naoResolvido }
        return switch estado {
        case .integrado: .resolvido
        case .fechado: .naoResolvido
        case .aberto: .pendente
        case nil: .semEvidencia
        }
    }

    private func tabela(_ etapa: VereditoDaEtapa?) -> VereditoDoResultado {
        switch etapa {
        case .aprovado: .resolvido
        case .reprovado: .naoResolvido
        case .pendente, nil: .pendente
        case .semEvidencia: .semEvidencia
        }
    }

    /// Property 14: o Veredito do resultado segue a tabela.
    @Test func propriedade14OVereditoDoResultadoSegueATabela() {
        var vereditosVistos: Set<VereditoDoResultado> = []
        verificarPropriedade("Property 14: o Veredito do resultado segue a tabela") { g in
            let retrato = g.retratoDaMemoria()
            let repositorio = g.logico(chance: 0.6) ? g.repositorioDoAcervo() : nil
            let pergunta: String? = g.logico(chance: 0.5) || repositorio == nil ? g.escolher(Gerador.vocabulario) : nil
            let semente: Comment = "semente \(g.semente)"
            guard case .avaliacoes(let avaliacoes) = Resultados.avaliar(
                pr: nil, repositorio: repositorio, pergunta: pergunta, em: retrato
            ) else {
                Issue.record("sem pr não há PR não encontrado")
                return
            }

            func serve(_ projeto: Repositorio, _ texto: String) -> Bool {
                if let repositorio, projeto != repositorio { return false }
                guard let pergunta else { return true }
                let consulta = Set(Termos.de(pergunta, maximo: .max))
                return !consulta.isEmpty && consulta.intersection(Termos.de(texto, maximo: .max)).count >= min(consulta.count, 2)
            }
            var acoes: [ReferenciaDeItem] = []
            for registro in retrato.registros where registro.situacao != .ignorado && registro.situacao != .avisado {
                let texto = registro.evento.autorConfiavel ? "\(registro.evento.titulo) \(registro.detalhe.prefix(400))" : ""
                if serve(registro.evento.repositorio, texto) { acoes.append(registro.referencia) }
            }
            for plano in retrato.planos {
                for etapa in plano.etapas
                where etapa.tentativas > 0 || etapa.pr != nil || etapa.veredito != nil || !etapa.evidencias.isEmpty {
                    if serve(etapa.repositorio, "\(etapa.resultadoEsperado) \(etapa.motivo ?? "")") { acoes.append(plano.referencia(da: etapa)) }
                }
            }
            acoes.sort(by: ReferenciaDeItem.antes)
            #expect(avaliacoes.count == min(3, acoes.count), semente)

            let ids = avaliacoes.map { avaliacao in
                switch avaliacao.acao {
                case .registro(let registro): registro.id.uuidString
                case .etapa(_, let etapa): etapa.id.uuidString
                }
            }
            #expect(ids == acoes.prefix(3).map(\.id), semente)

            for avaliacao in avaliacoes {
                vereditosVistos.insert(avaliacao.veredito)
                #expect(!avaliacao.regra.isEmpty, semente)
                switch avaliacao.acao {
                case .registro(let registro):
                    #expect(registro.situacao != .ignorado && registro.situacao != .avisado, semente)
                    let posteriores = retrato.registros.filter {
                        $0.evento.assunto == registro.evento.assunto && $0.id != registro.id && $0.quando > registro.quando
                    }
                    let estado = retrato.prsDoAgente
                        .filter { $0.repositorio == registro.evento.repositorio && $0.numero == registro.pullRequest?.numero }
                        .max { $0.atualizadoEm < $1.atualizadoEm }
                    #expect(Set(avaliacao.posteriores.map(\.id)) == Set(posteriores.map(\.id)), semente)
                    #expect(avaliacao.veredito == tabela(registro, posteriores.count, estado?.situacao), semente)
                    let velho = registro.quando < retrato.agora.addingTimeInterval(-30 * 86_400)
                    #expect(avaliacao.foraDoVigia == (registro.situacao == .publicado && estado == nil && velho), semente)
                case .etapa(_, let etapa):
                    #expect(avaliacao.veredito == tabela(etapa.veredito), semente)
                }
            }
        }
        #expect(vereditosVistos == [.resolvido, .naoResolvido, .pendente, .semEvidencia])
    }

    @Test func peloPRAchaORegistroMaisNovoEAEtapaEOForaDoHistoricoNaoEhEncontrado() throws {
        var retrato = RetratoDaMemoria(agora: Date(timeIntervalSince1970: 1_800_000_000), fuso: .gmt)
        let repo = Repositorio("thiago/agente")!
        let pr = PullRequest(numero: 7, url: "https://github.com/thiago/agente/pull/7", branch: "agente/7")
        func registro(_ horas: Int) -> Registro {
            let evento = Evento(
                id: "e\(horas)", assunto: "thiago/agente/ci/main/1", repositorio: repo, tipo: .ciFalhou, titulo: "CI quebrou",
                detalhe: "", url: "", autorConfiavel: true
            )
            return Registro(
                id: UUID(), quando: retrato.agora.addingTimeInterval(TimeInterval(-horas * 3_600)), evento: evento,
                situacao: .publicado, detalhe: "consertei", pullRequest: pr
            )
        }
        let (velho, novo) = (registro(50), registro(2))
        retrato.registros = [velho, novo]
        retrato.prsDoAgente = [EstadoDePRDoAgente(
            repositorio: repo, numero: 7, url: pr.url, branch: pr.branch, rascunho: false, situacao: .integrado, atualizadoEm: retrato.agora
        )]
        guard case .avaliacoes(let avaliacoes) = Resultados.avaliar(pr: (repo, 7), repositorio: nil, pergunta: nil, em: retrato) else {
            Issue.record("o PR está no histórico")
            return
        }
        #expect(avaliacoes.count == 1)
        #expect(avaliacoes.first?.acao == .registro(novo))
        #expect(avaliacoes.first?.veredito == .resolvido)
        #expect(Resultados.avaliar(pr: (repo, 8), repositorio: nil, pergunta: nil, em: retrato) == .prNaoEncontrado)
    }
}
