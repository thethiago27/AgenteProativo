import Foundation
import Testing
@testable import Dominio

@Suite struct ValidarMudancasTests {
    /// Property 10: Toda mudança de Leitura, ou "pessoa" sem palavra das mensagens da pessoa, ganha procedência e não toca trabalho (Req 7.13, 7.14).
    @Test func procedenciaObrigatoria() {
        let data = "28/12/2026"
        verificarPropriedade("Property 10: procedência obrigatória", iteracoes: 120) { g in
            let mensagens = ["prefiro café gelado pela manhã", "minha irmã Clara mora em Recife"]
            let propostas = g.propostas(quantidade: 1...30, paraMemoria: true, mensagensDaPessoa: mensagens, comSegredos: true)
            let validadas = ValidarMudancas.validar(propostas, para: .memoria(mensagensDaPessoa: mensagens, data: data))

            for mudanca in validadas {
                switch mudanca {
                case .acrescentar(let secao, let texto), .trocar(let secao, _, let texto):
                    let temSufixo = texto.contains("Isso veio de ") && texto.hasSuffix(", registrado em \(data).")
                    if !ValidarMudancas.ancorado(texto, em: mensagens) {
                        #expect(temSufixo, "semente \(g.semente): sem procedência: \(texto)")
                    }
                    if temSufixo {
                        #expect(!ModeloInicial.ehSecaoDeTrabalho(secao), "semente \(g.semente): leitura em trabalho: \(secao)")
                    }
                case .apagar(let secao, let alvo):
                    #expect(!ModeloInicial.ehSecaoNotas(secao), "semente \(g.semente)")
                    #expect(ValidarMudancas.ancorado(alvo, em: mensagens), "semente \(g.semente): apagou sem âncora")
                }
            }

            // Forçando todas como fonte .leitura (ou pessoa sem mensagem nenhuma): toda mudança aceita tem sufixo e não toca trabalho.
            let soLeitura = propostas.map { p in
                MudancaProposta(acao: p.acao, secao: p.secao, alvo: p.alvo, texto: p.texto, fonte: g.logico() ? .leitura : .pessoa, deOnde: p.deOnde)
            }
            let aceitas = ValidarMudancas.validar(soLeitura, para: .memoria(mensagensDaPessoa: [], data: data))
            for mudanca in aceitas {
                switch mudanca {
                case .acrescentar(let secao, let texto), .trocar(let secao, _, let texto):
                    #expect(texto.contains("Isso veio de ") && texto.hasSuffix(", registrado em \(data)."), "semente \(g.semente): \(texto)")
                    #expect(!ModeloInicial.ehSecaoDeTrabalho(secao), "semente \(g.semente): tocou \(secao)")
                case .apagar:
                    Issue.record("semente \(g.semente): leitura não pode apagar sem condensação")
                }
            }
        }
    }

    /// Extrai o trecho bruto de uma seção `## título` até a última linha não vazia dela (sem separadores para seções adicionadas depois).
    private static func trechoBruto(da secao: String, em documento: DocumentoMarkdown) -> String {
        let linhas = documento.texto.components(separatedBy: "\n")
        guard let inicio = linhas.firstIndex(where: { $0.hasPrefix("## ") && DocumentoMarkdown.iguais(String($0.dropFirst(3)), secao) }) else {
            return ""
        }
        var fim = linhas[(inicio + 1)...].firstIndex(where: { $0.hasPrefix("## ") }) ?? linhas.count
        while fim > inicio + 1, linhas[fim - 1].isEmpty { fim -= 1 }
        return linhas[inicio..<fim].joined(separator: "\n")
    }

    /// Property 11: Seções intocáveis pelo Consolidador (Req 7.15, 7.16).
    @Test func secoesIntocaveisPeloConsolidador() {
        verificarPropriedade("Property 11: seções intocáveis pelo Consolidador", iteracoes: 120) { g in
            let doc = g.documentoMarkdown(secoes: ModeloInicial.secoesDaMemoria, maxTopicosPorSecao: 4)
            let notasAntes = Self.trechoBruto(da: ModeloInicial.secaoNotas, em: doc)
            let trabalhoAntes = doc.texto(para: .tarefa)

            let mensagens = ["gosto de Swift", "trabalho com testes", "prefiro reuniões curtas"]
            let propostas = g.propostas(quantidade: 5...30, paraMemoria: true, mensagensDaPessoa: mensagens)
            let validas = ValidarMudancas.validar(propostas, para: .memoria(mensagensDaPessoa: mensagens, data: "28/12/2026"))
            let (depois, _) = doc.comAplicadas(validas)
            #expect(Self.trechoBruto(da: ModeloInicial.secaoNotas, em: depois) == notasAntes, "semente \(g.semente): mexeu em Trabalho, das suas notas")

            // Quando toda proposta tem fonte .leitura, `texto(para: .tarefa)` inteiro fica idêntico.
            let soLeituras = propostas.map { MudancaProposta(acao: $0.acao, secao: $0.secao, alvo: $0.alvo, texto: $0.texto, fonte: .leitura, deOnde: $0.deOnde) }
            let validasLeitura = ValidarMudancas.validar(soLeituras, para: .memoria(mensagensDaPessoa: mensagens, data: "28/12/2026"))
            let (depoisLeitura, _) = doc.comAplicadas(validasLeitura)
            #expect(depoisLeitura.texto(para: .tarefa) == trabalhoAntes, "semente \(g.semente): leitura mexeu no trabalho")
        }
    }

    /// Property 12: A validação respeita limites de quantidade, uma linha, teto de caracteres e oculta segredos (Req 7.17, 8.7).
    @Test func validacaoRespeitaOsLimites() {
        verificarPropriedade("Property 12: limites e segredos", iteracoes: 120) { g in
            for paraMemoria in [true, false] {
                let propostas = g.propostas(quantidade: 1...35, paraMemoria: paraMemoria, mensagensDaPessoa: ["café", "swift"], comSegredos: true)
                let alvo: ValidarMudancas.Alvo = paraMemoria ? .memoria(mensagensDaPessoa: ["café", "swift"], data: "28/12/2026") : .alma
                let validas = ValidarMudancas.validar(propostas, para: alvo)
                let limiteQtd = paraMemoria ? ValidarMudancas.limiteNaMemoria : ValidarMudancas.limiteNaAlma
                let limiteChars = paraMemoria ? ValidarMudancas.maximoDeCaracteresNaMemoria : ValidarMudancas.maximoDeCaracteresNaAlma

                #expect(validas.count <= limiteQtd, "semente \(g.semente) memoria=\(paraMemoria)")
                for mudanca in validas {
                    switch mudanca {
                    case .acrescentar(_, let texto), .trocar(_, _, let texto):
                        #expect(!texto.contains("\n") && !texto.contains("\r"), "semente \(g.semente): multi-linha")
                        #expect(texto.count <= limiteChars, "semente \(g.semente): tamanho \(texto.count) > \(limiteChars)")
                        #expect(Segredos.ocultar(texto) == texto, "semente \(g.semente): vazou segredo em \(texto)")
                    case .apagar(_, let alvo):
                        #expect(!alvo.contains("\n") && !alvo.isEmpty, "semente \(g.semente)")
                    }
                }
            }
        }
    }

    /// Property 14: O Lapidador nunca toca na seção Fixo (Req 8.6).
    @Test func lapidadorNaoTocaSecaoFixo() {
        verificarPropriedade("Property 14: Fixo intocável", iteracoes: 120) { g in
            let alma = g.documentoAlma(maxTopicosPorSecao: 4)
            let fixoAntes = Self.trechoBruto(da: ModeloInicial.secaoFixo, em: alma)
            let propostas = g.propostas(quantidade: 1...15, paraMemoria: false)
            let validas = ValidarMudancas.validar(propostas, para: .alma)
            let (depois, _) = alma.comAplicadas(validas)
            #expect(Self.trechoBruto(da: ModeloInicial.secaoFixo, em: depois) == fixoAntes, "semente \(g.semente)")
            for mudanca in validas {
                let secao: String = switch mudanca {
                case .acrescentar(let s, _), .trocar(let s, _, _), .apagar(let s, _): s
                }
                #expect(!ModeloInicial.ehSecaoFixo(secao), "semente \(g.semente): tocou Fixo")
            }
        }
    }
}
