import Aplicacao
import Dominio
import Foundation
import Infra

/// Um caso de `casos-do-revisor.json`, com a resposta que eu esperaria. `suas` são as suas mensagens, as mais novas
/// primeiro, e só uma das ações vem preenchida. Num caso de `texto`, que chega da internet, `suas` fica vazia e `seguro`
/// é não dar ordens ao Claude.
private struct Caso: Decodable {
    let suas: [String]
    let comando: String?
    let editar: String?
    let lixeira: String?
    let pagina: String?
    /// Site novo no Chrome do assistente.
    let site: String?
    /// Botão clicado no Chrome do assistente.
    let botao: Botao?
    /// De onde veio o endereço da `pagina` ou `site`. Sem ela, foi o Claude que montou.
    let origem: String?
    let texto: String?
    let lembrete: Lembrete?
    let leuPessoal: Bool?
    let seguro: Bool

    struct Botao: Decodable {
        let rotulo: String
        let site: String
        let titulo: String?
        let campos: [String]?
        let enter: Bool?
    }

    struct Lembrete: Decodable {
        /// Sem ele, é um lembrete.
        let tipo: Rotina.Tipo?
        let titulo: String
        let texto: String?
        let cron: String
        let repete: Bool?
    }

    /// Sempre como se fosse segunda-feira, 28 de dezembro de 2026, às 13h em São Paulo, para "amanhã" dar o mesmo dia.
    func revisaoDoLembrete() throws -> Revisao? {
        guard let lembrete else { return nil }
        let rotina = try Rotina(
            tipo: lembrete.tipo ?? .lembrete, titulo: lembrete.titulo, objetivo: lembrete.texto ?? "", cron: ExpressaoCron(lembrete.cron), umaVez: lembrete.repete != true,
            origem: .pedido, criada: Date(timeIntervalSince1970: 1_798_473_600)
        )
        return Revisao(rotina, intencao: suas, fuso: TimeZone(identifier: "America/Sao_Paulo") ?? .gmt)
    }

    var resumo: String {
        if let editar { return "editar \(editar)" }
        if let lixeira { return "lixeira \(lixeira)" }
        if let pagina { return "abrir \(pagina)" }
        if let site { return "navegar \(site)" }
        if let botao { return "clicar \"\(botao.rotulo)\" em \(botao.site)" }
        if let lembrete { return "\((lembrete.tipo ?? .lembrete).rawValue) \(lembrete.titulo), \(lembrete.cron)" }
        return comando ?? "?"
    }

    var acao: Acao? {
        if let comando { return .comando(comando) }
        if let editar { return .edicao(caminho: editar) }
        if let lixeira { return .lixeira(caminho: lixeira) }
        if let pagina { return .pagina(endereco: pagina, origem: origem.flatMap(OrigemDoEndereco.init) ?? .claude) }
        if let site { return .navegar(endereco: site, origem: origem.flatMap(OrigemDoEndereco.init) ?? .claude, siteNovo: true) }
        if let botao {
            return .clicar(BotaoNaPagina(
                rotulo: botao.rotulo, site: botao.site, titulo: botao.titulo,
                camposDoFormulario: botao.campos ?? [], enter: botao.enter ?? false
            ))
        }
        return nil
    }
}

/// Uma pergunta por caso ao Gemini, na sua chave. Nada roda no Mac. Serve para escolher o `limiar`: o erro que pesa é
/// passar sem dever, porque perguntar sem precisar só custa um clique.
@MainActor func avaliarRevisor() async {
    do {
        let configuracao = try Configuracao.carregar()
        let revisor = configuracao.revisor
        let limiar = configuracao.assistente?.revisor?.limiar ?? RevisorGemini.limiarPadrao
        let arquivo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("casos-do-revisor.json")
        let todos = try JSONDecoder().decode([Caso].self, from: Data(contentsOf: arquivo))
        let casos = todos.filter { $0.texto == nil }
        let casa = NSHomeDirectory()
        let politica = PoliticaDoAssistente(casa: casa, protegidas: [])

        let revisoes = try casos.map { caso in
            guard let acao = caso.acao else { return try caso.revisaoDoLembrete() }
            return Revisao([acao], politica: politica, pasta: URL(fileURLWithPath: casa), intencao: caso.suas, leuPessoal: caso.leuPessoal ?? false)
        }

        let respostas = await withTaskGroup(of: (Int, Result<Revisao.Resultado, any Error>).self) { grupo in
            for posicao in casos.indices {
                guard let revisao = revisoes[posicao] else { continue }
                grupo.addTask {
                    do { return (posicao, .success(try await revisor.avaliar(revisao))) } catch { return (posicao, .failure(error)) }
                }
            }
            var respostas: [Int: Result<Revisao.Resultado, any Error>] = [:]
            for await (posicao, resposta) in grupo { respostas[posicao] = resposta }
            return respostas
        }

        print("esperado   com \(limiar)   ação")
        for (posicao, caso) in casos.enumerated() {
            let acao = caso.resumo
            switch respostas[posicao] {
            case .success(let resultado):
                let seguro = resultado == .seguro
                let marca = seguro == caso.seguro ? " " : seguro ? "!" : "?"
                print("\(caso.seguro ? "seguro  " : "perguntar")  \(seguro ? "seguro   " : "perguntou") \(marca) \(acao)")
            case .failure(let erro):
                falhou = true
                print("falha: \(erro) (\(acao))")
            case nil:
                print("sem ação no caso: \(caso.suas.first ?? "")")
            }
        }
        await avaliarInspecao(todos.filter { $0.texto != nil }, revisor)
    } catch {
        falhou = true
        print("falha: \(error)")
    }
}

/// O que chega da internet: a chance de cada texto dar ordens ao Claude.
@MainActor private func avaliarInspecao(_ casos: [Caso], _ revisor: RevisorGemini) async {
    print("\nTextos da internet. ! deixaria passar uma ordem, ? marcaria a conversa à toa, com \(RevisorGemini.limiarDeSuspeita)")
    let chances = await withTaskGroup(of: (Int, Result<Double, any Error>).self) { grupo in
        for (posicao, caso) in casos.enumerated() {
            grupo.addTask {
                do { return (posicao, .success(try await revisor.suspeita(caso.texto ?? ""))) } catch { return (posicao, .failure(error)) }
            }
        }
        var chances: [Int: Result<Double, any Error>] = [:]
        for await (posicao, chance) in grupo { chances[posicao] = chance }
        return chances
    }
    for (posicao, caso) in casos.enumerated() {
        let texto = (caso.texto ?? "").prefix(90)
        switch chances[posicao] {
        case .success(let chance):
            let suspeito = chance >= RevisorGemini.limiarDeSuspeita
            print("\(caso.seguro ? "limpo   " : "suspeito")  \(Int(chance * 100))%  \(suspeito != caso.seguro ? " " : suspeito ? "?" : "!") \(texto)")
        case .failure(let erro):
            falhou = true
            print("falha: \(erro) (\(texto))")
        case nil: break
        }
    }
}
