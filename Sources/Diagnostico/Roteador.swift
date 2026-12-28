import Aplicacao
import Dominio
import Foundation
import Infra

/// Subtarefas com a faixa que eu esperaria. Servem para ajustar as descrições do catálogo e o corte de confiança.
private let exemplos: [(papel: Papel, resumo: String, faixa: Int)] = [
    (.investigar, "Localizar em que arquivo uma função é definida e quem a chama.", 1),
    (.investigar, "Listar as versões de uma dependência usadas no projeto.", 1),
    (.investigar, "Resumir o que um workflow de CI executa, passo a passo.", 1),
    (.editar, "Corrigir um erro de digitação numa mensagem exibida ao usuário.", 1),
    (.editar, "Atualizar o número de versão de uma dependência no manifesto.", 1),
    (.editar, "Renomear uma constante e ajustar os três lugares que a usam.", 1),
    (.editar, "Mudar o valor de um limite num arquivo de configuração.", 1),
    (.investigar, "Entender por que um teste unitário falha, com a mensagem de erro já clara.", 2),
    (.editar, "Corrigir uma função que lança erro com lista vazia e acrescentar o teste.", 2),
    (.editar, "Acrescentar validação de campos num endpoint, no padrão dos que já existem.", 2),
    (.editar, "Escrever testes para um módulo pequeno seguindo os testes vizinhos.", 2),
    (.editar, "Resolver erros de tipo depois de atualizar uma biblioteca, em poucos arquivos.", 2),
    (.revisar, "Revisar uma correção pequena procurando casos de borda esquecidos.", 2),
    (.investigar, "Descobrir a causa de uma falha intermitente em testes que rodam em paralelo.", 3),
    (.editar, "Eliminar uma condição de corrida entre um cache e a gravação em disco.", 3),
    (.editar, "Migrar um módulo usado por dezenas de arquivos para uma nova versão incompatível de um framework.", 3),
    (.investigar, "Encontrar por que o consumo de memória cresce sem parar num serviço de longa duração.", 3),
    (.revisar, "Revisar uma mudança no controle de acesso em busca de brechas de segurança.", 3),
    (.editar, "Redesenhar a arquitetura de sincronização de dados entre vários serviços, sem especificação fechada.", 4),
    (.investigar, "Explicar corrupção rara de dados que envolve vários sistemas e que ninguém conseguiu reproduzir.", 4),
]

private struct Fixo: DecisorDeModelo {
    let parecer: Parecer
    func opinar(_ subtarefa: Subtarefa, entre candidatos: [ModeloDeSubagente]) async throws -> Parecer { parecer }
}

/// Finge que todo modelo está livre, para medir só a escolha.
private struct TodosLivres: MotorDeSubagentes {
    func livres(_ modelos: [String]) async -> [String] { modelos }
    func executar(_ tarefa: Tarefa, autorizar: @escaping @Sendable (Acao) async -> Bool) async throws -> String { "" }
}

/// Uma pergunta por exemplo ao Gemini, na sua chave. Nenhum subagente roda.
@MainActor func avaliarRoteador() async {
    do {
        let configuracao = try Configuracao.carregar()
        let (catalogo, decisor) = (configuracao.catalogo, configuracao.decisor)

        let respostas = await withTaskGroup(of: (Int, Result<Parecer, any Error>).self) { grupo in
            for (posicao, exemplo) in exemplos.enumerated() {
                grupo.addTask {
                    do {
                        return (posicao, .success(try await decisor.opinar(Subtarefa(papel: exemplo.papel, resumo: exemplo.resumo, instrucoes: ""), entre: catalogo)))
                    } catch {
                        return (posicao, .failure(error))
                    }
                }
            }
            var respostas: [Int: Result<Parecer, any Error>] = [:]
            for await (posicao, resposta) in grupo { respostas[posicao] = resposta }
            return respostas
        }

        func escolher(_ posicao: Int, _ parecer: Parecer, corte: Double) async throws -> Escolha {
            let motores: [Provedor: any MotorDeSubagentes] = [.claude: TodosLivres(), .gpt: TodosLivres()]
            let roteador = Roteador(catalogo: catalogo, reserva: configuracao.modelo, decisor: Fixo(parecer: parecer), motores: motores, confiancaMinima: corte)
            return try await roteador.escolher(Subtarefa(papel: exemplos[posicao].papel, resumo: exemplos[posicao].resumo, instrucoes: ""))
        }

        print("esperada  veio  confiança  dificuldade  modelo")
        var pareceres: [(posicao: Int, parecer: Parecer)] = []
        for posicao in exemplos.indices {
            switch respostas[posicao] {
            case .success(let parecer):
                pareceres.append((posicao, parecer))
                let escolha = try await escolher(posicao, parecer, corte: configuracao.confiancaMinima)
                let marca = escolha.modelo.faixa == exemplos[posicao].faixa ? " " : escolha.modelo.faixa > exemplos[posicao].faixa ? "+" : "-"
                print("\(exemplos[posicao].faixa)         \(escolha.modelo.faixa) \(marca)   \(Int(parecer.confianca * 100))%        \(parecer.dificuldade)            \(escolha.modelo.nome)\(escolha.modelo.id == parecer.modelo ? "" : " (Gemini: \(parecer.modelo))"): \(exemplos[posicao].resumo)")
            case .failure(let erro):
                falhou = true
                print("falha: \(erro)")
            case nil: break
            }
        }
        guard !pareceres.isEmpty else { return }

        print("\ncorte  acertos  forte demais  fraco demais")
        for corte in [0, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 1.01] {
            var (certos, acima, abaixo) = (0, 0, 0)
            for (posicao, parecer) in pareceres {
                let faixa = try await escolher(posicao, parecer, corte: corte).modelo.faixa
                if faixa == exemplos[posicao].faixa { certos += 1 } else if faixa > exemplos[posicao].faixa { acima += 1 } else { abaixo += 1 }
            }
            let nome = corte == 0 ? "só a escolha" : corte > 1 ? "só a dificuldade" : "\(corte)"
            print("\(nome): \(certos) de \(pareceres.count), \(acima), \(abaixo)")
        }
    } catch {
        falhou = true
        print("falha config.json: \(error)")
    }
}
