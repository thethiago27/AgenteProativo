import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

private let ambiente = ProcessInfo.processInfo.environment
private let adaptador = ambiente["AGENTE_ADAPTADOR"]
private let node = ambiente["AGENTE_NODE"] ?? "/usr/local/bin/node"

/// O chat inteiro, do `Atendente` ao Claude Code real, contra um modelo falso. Roda em `scripts/testar-adaptador.sh`.
/// Cada teste tem a sua porta e a sua pasta, então rodam juntos.
@Suite(.enabled(if: adaptador != nil, "Defina AGENTE_ADAPTADOR"))
struct ConversaACPTests {
    private final class Buscador_: Buscador {
        func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] {
            let pessoal = filtro.tipos == TipoDeTrecho.pessoais
            return [Achado(trecho: Trecho(
                tipo: pessoal ? .email : .memoria, titulo: "Deploy", texto: pessoal ? "consulta às 15h" : "use o wrangler", escopo: "dono/site",
                etiquetas: [], data: Date(timeIntervalSince1970: 0), origem: "/notas/deploy.md"
            ), pontuacao: 1, posicaoPorSentido: 1, posicaoPorPalavra: 1)]
        }
    }

    private struct SemRevisor: Revisor {
        func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado { .perguntar("sem revisor") }
        func inspecionar(_ texto: String) async throws -> Bool { true }
    }

    /// O que só o assistente tem.
    private struct DoAssistente {
        let caderno: Caderno
        let personalidade: Personalidade
        let mac: AcessoAoMac
        let navegador: Navegador
        let agendador: Agendador
    }

    private final class Cena {
        let casa: URL
        let motor: MotorACP
        let atendente: Atendente
        let consultas: Consultas
        private let servidor = Process()

        init(_ roteiro: [Any], assistente: (URL) throws -> DoAssistente?) async throws {
            casa = URL(fileURLWithPath: ambiente["AGENTE_TESTES"] ?? NSHomeDirectory()).appendingPathComponent(".agente-teste-\(UUID().uuidString.prefix(6))")
            let pasta = casa.appendingPathComponent("chat")
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            let porta = Int.random(in: 20_000..<60_000)
            servidor.executableURL = URL(fileURLWithPath: node)
            servidor.arguments = [
                URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("servidor-falso.mjs").path, "\(porta)",
                String(decoding: try JSONSerialization.data(withJSONObject: roteiro), as: UTF8.self), casa.path + "/diario.jsonl",
            ]
            try servidor.run()
            try await Task.sleep(for: .seconds(1))
            motor = MotorACP(.init(
                executavel: URL(fileURLWithPath: node), argumentos: [adaptador!],
                ambiente: [
                    "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin", "HOME": casa.path,
                    "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(porta)", "ANTHROPIC_API_KEY": "teste",
                ],
                modelo: "claude-haiku-5-5", exigirAssinatura: false, tolerancia: .seconds(2)
            ))
            let consultas = Consultas(buscador: Buscador_(), estadoDoAgente: { Estado() })
            self.consultas = consultas
            let tarefas = Tarefas()
            self.caixa = tarefas
            let assistente = try assistente(casa)
            let acervo = AcervoEmArquivo(pasta: casa.appendingPathComponent("app"))
            let simulador = Simulador(
                porteiro: nil, sandbox: nil, casa: casa.path, agenda: nil, piloto: nil, livro: nil, agendador: nil,
                estadoDoAgente: { Estado() }, limites: Limites(), repositorios: [Repositorio("dono/site")!], projetos: nil
            )
            atendente = Atendente(
                motor: motor, consultas: consultas, arquivo: ChatsEmArquivo(pasta: casa.appendingPathComponent("chats")),
                repositorios: [Repositorio("dono/site")!], pasta: pasta,
                criarTarefa: { evento in tarefas.lista.withLock { $0.append(evento) } },
                caderno: assistente?.caderno, personalidade: assistente?.personalidade, mac: assistente?.mac,
                navegador: assistente?.navegador, agendador: assistente?.agendador,
                investigador: Investigador(acervo: acervo, consultas: consultas),
                hipoteses: CadernoDeHipoteses(arquivo: HipotesesEmArquivo(arquivo: casa.appendingPathComponent("hipoteses.json"))),
                simulador: simulador, prazo: .seconds(60)
            )
        }

        final class Tarefas: Sendable { let lista = Mutex<[Evento]>([]) }
        let caixa: Tarefas

        var diario: [JSON] {
            let linhas = (try? String(contentsOf: casa.appendingPathComponent("diario.jsonl"), encoding: .utf8)) ?? ""
            return linhas.split(separator: "\n").compactMap { try? JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
                .filter { $0["ferramentas"].comoLista.contains("mcp__chat__buscar_memoria") }
        }

        func chat(_ id: Chat.ID) throws -> Chat {
            try #require(try ChatsEmArquivo(pasta: casa.appendingPathComponent("chats")).listar().chats.first { $0.id == id })
        }

        func encerrar() async {
            await atendente.encerrar()
            servidor.terminate()
            // O Claude Code ainda grava um log depois de encerrado e recria a pasta.
            for _ in 0..<5 {
                try? FileManager.default.removeItem(at: casa)
                try? await Task.sleep(for: .milliseconds(300))
            }
            try? FileManager.default.removeItem(at: casa)
        }
    }

    private func comCena(
        _ roteiro: [Any], assistente: (URL) throws -> DoAssistente? = { _ in nil }, _ corpo: (Cena) async throws -> Void
    ) async throws {
        let cena = try await Cena(roteiro, assistente: assistente)
        do { try await corpo(cena) } catch { await cena.encerrar(); throw error }
        await cena.encerrar()
    }

    private static let deRaciocinio = Set(
        ArgumentosDaInvestigacao.nomes.union(["registrar_hipotese", "simular_acao"]).map { "mcp__chat__\($0)" }
    )

    @Test func asFerramentasDeRaciocinioRodamNaConversa() async throws {
        let busca = "select:mcp__chat__registrar_hipotese,mcp__chat__consultar_decisoes,mcp__chat__simular_acao"
        try await comCena([
            ["ToolSearch", ["query": busca, "max_results": 5]],
            ["mcp__chat__registrar_hipotese", ["texto": "o deploy falha sem o wrangler"]],
            ["mcp__chat__consultar_decisoes", [:]],
            ["mcp__chat__simular_acao", ["tipo": "tarefa", "repositorio": "dono/site", "titulo": "Arrumar o deploy"]],
            // Esta conversa não tem o Mac: a Simulação de um comando é recusada (Req 16.6).
            ["mcp__chat__simular_acao", ["tipo": "comando", "comando": "git reset --hard"]],
            "Anotei.",
        ]) { cena in
            let id = UUID()
            await cena.atendente.enviar("o que já decidimos sobre o deploy?", em: id)

            let chat = try cena.chat(id)
            #expect(chat.mensagens.compactMap(\.aviso) == [])
            #expect(chat.mensagens.last?.hipoteses?.count == 1)
            let devolvidos = cena.diario.last?["devolvidos"].comoTexto ?? ""
            #expect(devolvidos.contains("<investigacao>"), "\(devolvidos)")
            #expect(devolvidos.contains("tool_reference"), "\(devolvidos)")
            #expect(devolvidos.contains("Simulação: nada foi feito.") && devolvidos.contains("Arrumar o deploy"), "\(devolvidos)")
            #expect(devolvidos.contains("Esta conversa não faz essa ação."), "\(devolvidos)")
            #expect(!devolvidos.contains("No such tool available"), "\(devolvidos)")
        }
    }

    @Test func aConversaContinuaComAsQuatroFerramentasENadaMais() async throws {
        try await comCena([
            ["mcp__chat__buscar_memoria", ["pergunta": "deploy"]], "Use o wrangler [1].",
            ["Bash", ["command": "echo x > /tmp/x", "description": "t"]], "Não deu.",
        ]) { cena in
            let id = UUID()
            await cena.atendente.enviar("como publico o site?", em: id)
            await cena.atendente.enviar("tem certeza?", em: id)

            let chat = try cena.chat(id)
            #expect(chat.mensagens.map(\.texto) == ["como publico o site?", "Use o wrangler [1].", "tem certeza?", "Não deu."])
            #expect(chat.mensagens.compactMap(\.aviso) == [])
            #expect(chat.mensagens[1].fontes.map(\.origem) == ["/notas/deploy.md"])

            let diario = cena.diario
            #expect(diario.count == 4)
            for pedido in diario {
                let adiadas = Set(pedido["adiadas"].comoLista.compactMap(\.comoTexto))
                let aVista = Set(pedido["ferramentas"].comoLista.compactMap(\.comoTexto)).subtracting(adiadas)
                #expect(aVista == ServidorDoChat.ferramentas.union([
                    "mcp__chat__buscar_pessoal", "mcp__chat__ver_agente", "mcp__chat__propor_tarefa", "mcp__chat__ver_assunto", "ToolSearch",
                ]))
                // As de raciocínio ficam atrás da busca (Req 19.7). O marcador é do Claude Code: só reserva o lugar dela.
                #expect(adiadas.subtracting(["DeferredToolPlaceholder"]).isSubset(of: Self.deRaciocinio), "\(adiadas)")
                #expect(pedido["sistema"].comoTexto?.contains("Você é o assistente do Agente Proativo") == true)
            }
            #expect(diario[1]["devolvidos"].comoTexto?.contains("use o wrangler") == true)
            #expect(diario[2]["mensagens"].comoTexto?.contains("como publico o site?") == true)
            #expect(diario[2]["mensagens"].comoTexto?.contains("Use o wrangler [1].") == true)
            #expect(diario[3]["devolvidos"].comoTexto?.contains("No such tool available") == true)

            // Nada da conversa fica no Claude Code.
            let copias = FileManager.default.enumerator(at: cena.casa.appendingPathComponent(".claude"), includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" } ?? []
            let vazaram = copias.filter { ((try? String(contentsOf: $0, encoding: .utf8)) ?? "").contains("publico") }
            #expect(vazaram.isEmpty, "\(vazaram)")
        }
    }

    /// Uma rotina, do executor à conversa em que o aviso aparece.
    @Test func aRotinaSoTemAsFerramentasDelaEOAvisoChegaNaConversa() async throws {
        try await comCena([
            ["Bash", ["command": "echo x > /tmp/x", "description": "t"]], ["mcp__chat__buscar_memoria", ["pergunta": "deploy"]],
            ["mcp__chat__avisar", ["titulo": "Saiu o Swift 7", "mensagem": "Use o wrangler [1]."]], "Avisei.",
        ]) { cena in
            let executor = ExecutorDeRotina(preparador: Preparador(
                motor: cena.motor, consultas: cena.consultas, navegador: Navegador(busca: nil, leitor: LeitorHTTP(), revisor: SemRevisor()),
                porteiro: Porteiro(politica: PoliticaDoAssistente(casa: cena.casa.path, protegidas: []), aprovador: nil),
                pasta: cena.casa.appendingPathComponent("chat"), prazo: .seconds(60)
            ))
            let rotina = try Rotina(
                tipo: .alerta, titulo: "Swift 7", objetivo: "Conferir se saiu", cron: ExpressaoCron("0 9 * * *"), umaVez: false,
                pedido: "me avise quando sair", origem: .pedido, criada: .now
            )
            guard case .aviso(let aviso) = try await executor.rodar(rotina) else { Issue.record("devia avisar"); return }
            let chat = try cena.chat(try await cena.atendente.avisar(aviso, de: rotina))
            #expect(chat.titulo == "Rotina: Swift 7" && chat.mensagens.map(\.texto) == ["**Saiu o Swift 7**\n\nUse o wrangler [1]."])
            #expect(chat.mensagens.first?.fontes.map(\.origem) == ["/notas/deploy.md"])

            let esperadas = Set(["buscar_memoria", "buscar_pessoal", "ver_agente", "abrir_pagina", "avisar", "nada_novo"].map { "mcp__chat__\($0)" })
            #expect(!cena.diario.isEmpty)
            for pedido in cena.diario {
                #expect(Set(pedido["ferramentas"].comoLista.compactMap(\.comoTexto)).subtracting(["DeferredToolPlaceholder"]) == esperadas)
                #expect(pedido["sistema"].comoTexto?.contains("está rodando uma rotina que a pessoa agendou") == true)
            }
            #expect(cena.diario.last?["devolvidos"].comoTexto?.contains("No such tool available") == true)
        }
    }

    /// A iniciativa inteira: o panorama entra, a chamada sai numa conversa trancada, e a rotina sugerida é só um cartão.
    @Test func aIniciativaChamaComUmCartaoENadaMais() async throws {
        try await comCena([
            ["mcp__chat__criar_rotina", ["tipo": "pesquisa", "titulo": "Notícias da Acme", "texto": "O que saiu", "cron": "0 8 * * 1", "repete": true]],
            ["mcp__chat__propor_tarefa", ["repositorio": "dono/site", "titulo": "t", "instrucoes": "i"]],
            ["mcp__chat__avisar", ["titulo": "Preparei um resumo para a reunião", "mensagem": "A pauta está em [1]."]], "Chamei.",
        ]) { cena in
            let pasta = cena.casa.appendingPathComponent("app")
            let rotinas = RotinasEmArquivo(arquivo: pasta.appendingPathComponent("rotinas.json"))
            let arquivo = IniciativaEmArquivo(arquivo: pasta.appendingPathComponent("iniciativa.json"))
            var ligada = MemoriaDaIniciativa()
            ligada.ligada = true
            try arquivo.salvar(ligada)
            let email = Trecho(
                tipo: .email, titulo: "Pauta da Acme", texto: "Falar do contrato", escopo: Escopo.pessoal, etiquetas: ["e-mail"], data: .now, origem: "gmail:1"
            )
            let iniciativa = Iniciativa(
                arquivo: arquivo, ajustes: try AjustesDaIniciativa(de: "00:00", ate: "24:00"),
                fontes: FontesDoPanorama(
                    agenda: { [Compromisso(titulo: "Reunião com a Acme", inicio: $0.start.addingTimeInterval(7_200), fim: $0.start.addingTimeInterval(10_800))] },
                    emails: { _ in [email] }, estado: { Estado() }, arquivos: { _ in [] }, rotinas: { [] }
                ),
                preparador: Preparador(
                    motor: cena.motor, consultas: cena.consultas, navegador: nil,
                    porteiro: Porteiro(politica: PoliticaDoAssistente(casa: cena.casa.path, protegidas: []), aprovador: nil),
                    pasta: cena.casa.appendingPathComponent("chat"), prazo: .seconds(60)
                ),
                agendador: Agendador(arquivo: rotinas, notificar: { _, _ in true })
            )
            await iniciativa.passar { [atendente = cena.atendente] in (try await atendente.chamar($0), true) }

            let memoria = try arquivo.carregar()
            #expect(memoria.falha == nil, "\(memoria.falha ?? "")")
            let chat = try cena.chat(try #require(memoria.chamadas.first).conversa)
            #expect(chat.titulo == "Preparei um resumo para a reunião" && chat.leuPessoal)
            #expect(chat.mensagens.first?.fontes.map(\.titulo) == ["Pauta da Acme"] && chat.mensagens.first?.rotinas?.map(\.situacao) == [.aguardando])
            #expect(try rotinas.carregar().isEmpty)

            let esperadas = Set(["buscar_memoria", "buscar_pessoal", "ver_agente", "criar_rotina", "avisar", "nada_novo"].map { "mcp__chat__\($0)" })
            for pedido in cena.diario {
                #expect(Set(pedido["ferramentas"].comoLista.compactMap(\.comoTexto)).subtracting(["DeferredToolPlaceholder"]) == esperadas)
                #expect(pedido["sistema"].comoTexto?.contains("como posso ajudar agora?") == true)
            }
            #expect(cena.diario.first?["mensagens"].comoTexto?.contains("Reunião com a Acme") == true)
            #expect(cena.diario.count > 2 && cena.diario[2]["devolvidos"].comoTexto?.contains("No such tool available") == true)
        }
    }

    private final class Previsao: BuscaNaWeb, LeitorDePaginas {
        let consultas = Mutex<[String]>([])
        func buscar(_ consulta: String) async throws -> AchadosNaWeb {
            consultas.withLock { $0.append(consulta) }
            return .lista([ResultadoDaBusca(titulo: "Tempo em Gramado", endereco: "https://tempo.example/gramado", trecho: "Sexta fria")])
        }
        func ler(_ endereco: URL, conferir: @escaping @Sendable (URL) throws -> URL) async throws -> (pagina: Pagina, endereco: URL) {
            (Pagina(titulo: "Gramado", texto: "Sexta: 6 graus e chuva."), endereco)
        }
    }

    /// Acha tudo seguro, e guarda o que recebeu.
    private final class RevisorTranquilo: Revisor {
        let vistas = Mutex<[Revisao]>([])
        func avaliar(_ revisao: Revisao) async throws -> Revisao.Resultado {
            vistas.withLock { $0.append(revisao) }
            return .seguro
        }
        func inspecionar(_ texto: String) async throws -> Bool { false }
    }

    private final class Recusa: Aprovador {
        let cartoes = Mutex<[Pedido]>([])
        func pedir(_ pedido: Pedido) async -> Resposta {
            cartoes.withLock { $0.append(pedido) }
            return .recusado
        }
    }

    private struct SemLixeira: Lixeira {
        func mover(_ arquivo: URL) throws {}
    }

    /// O assistente inteiro numa conversa só: o perfil, a internet, o Mac e uma rotina, com as travas de verdade.
    @Test func umaConversaUsaOPerfilAInternetOMacEUmaRotina() async throws {
        let (web, revisor, voce) = (Previsao(), RevisorTranquilo(), Recusa())
        try await comCena([
            ["mcp__chat__pesquisar", ["consulta": "previsão do tempo Gramado sexta"]],
            ["mcp__chat__abrir_pagina", ["endereco": "https://tempo.example/gramado"]],
            ["Bash", ["command": #"mkdir "$HOME/Viagem""#, "description": "t"]],
            ["mcp__chat__criar_rotina", ["titulo": "Fazer a mala", "texto": "Leve casaco", "cron": "0 20 * * 4", "repete": false]],
            "Vai fazer 6 graus. Criei a pasta e o lembrete.",
        ], assistente: { casa in
            let app = casa.appendingPathComponent("app")
            let memoria = MemoriaEmMarkdown(pasta: app)
            let alma = AlmaEmArquivo(pasta: app)
            try memoria.salvar(DocumentoMarkdown("## Gostos\n- Sente muito frio\n"))
            try alma.salvar(DocumentoMarkdown("## Jeito de falar\n- Tom calmo e breve\n"))
            let politica = PoliticaDoAssistente(casa: casa.path, protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
            return DoAssistente(
                caderno: Caderno(arquivo: memoria),
                personalidade: Personalidade(arquivo: alma),
                mac: AcessoAoMac(
                    porteiro: Porteiro(politica: politica, aprovador: voce, revisor: revisor), nativas: Configuracao.ferramentasDoMac,
                    sandbox: SandboxDaSessao(gravaveis: ["~"], semEscrita: PastasProtegidas.semEscrita, dominios: [], podeSair: true),
                    casa: casa.path, lixeira: SemLixeira()
                ),
                navegador: Navegador(busca: web, leitor: web, revisor: revisor),
                agendador: Agendador(arquivo: RotinasEmArquivo(arquivo: app.appendingPathComponent("rotinas.json")), notificar: { _, _ in true })
            )
        }) { cena in
            let id = UUID()
            let pedido = "vou a Gramado na sexta: vê o tempo, cria a pasta Viagem e me lembra de fazer a mala quinta às 20h"
            await cena.atendente.enviar(pedido, em: id)

            let chat = try cena.chat(id)
            #expect(chat.mensagens.compactMap(\.aviso) == [])
            #expect(chat.mensagens.last?.texto == "Vai fazer 6 graus. Criei a pasta e o lembrete.")
            // A memória e a alma chegam ao Claude, e não à busca nem ao revisor.
            let sistema = cena.diario.first?["sistema"].comoTexto ?? ""
            #expect(sistema.contains("Sente muito frio") && sistema.contains("Tom calmo e breve"))
            #expect(web.consultas.withLock { $0 } == ["previsão do tempo Gramado sexta"])
            #expect(cena.diario.last?["devolvidos"].comoTexto?.contains("6 graus e chuva") == true)
            var ehPasta: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: cena.casa.path + "/Viagem", isDirectory: &ehPasta) && ehPasta.boolValue)
            let rotinas = try RotinasEmArquivo(arquivo: cena.casa.appendingPathComponent("app/rotinas.json")).carregar()
            #expect(rotinas.map(\.titulo) == ["Fazer a mala"])
            #expect(chat.mensagens.last?.rotinas?.count == 1)
            // A página, a pasta e a rotina passaram pelo revisor, que só recebeu as suas palavras. Nada chegou a perguntar.
            #expect(voce.cartoes.withLock { $0.isEmpty })
            let vistas = revisor.vistas.withLock { $0 }
            #expect(vistas.count == 3)
            #expect(vistas.allSatisfy { $0.intencao == [pedido] }, "\(vistas.map(\.intencao))")
        }
    }

    /// Ler a agenda não tira o cartão de tarefa: quem cria é você, no cartão.
    @Test func depoisDoEmailAindaHaCartaoDeTarefa() async throws {
        let proposta = ["repositorio": "dono/site", "titulo": "Corrige o rodapé", "instrucoes": "arrume"]
        try await comCena([
            ["mcp__chat__propor_tarefa", proposta], "Propus.",
            ["mcp__chat__buscar_pessoal", ["pergunta": "agenda"]], ["mcp__chat__propor_tarefa", proposta], "Consulta às 15h [1].",
        ]) { cena in
            let id = UUID()
            await cena.atendente.enviar("arruma o rodapé", em: id)
            await cena.atendente.enviar("e o que tenho hoje?", em: id)

            let chat = try cena.chat(id)
            #expect(chat.leuPessoal)
            #expect(chat.mensagens.flatMap(\.propostas).map(\.titulo) == ["Corrige o rodapé", "Corrige o rodapé"])
            #expect(chat.mensagens.flatMap(\.propostas).allSatisfy { $0.situacao == .aguardando })
            #expect(cena.caixa.lista.withLock { $0.isEmpty })
        }
    }

    @Test func oTextoChegaAosPoucosEPararNaoMataAConversa() async throws {
        let longa = (1...200).map { "p\($0)" }.joined(separator: " ")
        try await comCena(["Oi.", ["texto": longa, "pausa": 50] as [String: Any], "Continuo aqui."]) { cena in
            let id = UUID()
            await cena.atendente.enviar("oi", em: id)

            let resposta = Task { [atendente = cena.atendente] in await atendente.enviar("conte", em: id) }
            var parciais: Set<String> = []
            for await retrato in cena.atendente.mudancas {
                guard retrato.respondendo == id, let texto = retrato.chats.first?.mensagens.last?.texto, texto.hasPrefix("p1") else { continue }
                parciais.insert(texto)
                if parciais.count == 5 { break }
            }
            resposta.cancel()
            await resposta.value
            let parada = try #require(try cena.chat(id).mensagens.last)
            #expect(parada.aviso == "Interrompida.")
            #expect(parada.texto.hasPrefix("p1 p2") && !parada.texto.contains("p200"))

            // O motor derruba quem não obedece dentro da tolerância. Esta obedeceu e tem de continuar viva depois dela.
            try await Task.sleep(for: .seconds(4))
            await cena.atendente.enviar("e agora?", em: id)
            #expect(try cena.chat(id).mensagens.last?.texto == "Continuo aqui.")
            let ultimo = cena.diario.last?["mensagens"].comoTexto
            #expect(ultimo?.contains("conte") == true)
            // A sessão é a mesma: nada foi recontado.
            #expect(ultimo?.contains("<conversa>") == false)
        }
    }

    @Test func retomaDepoisDeSoltarOProcesso() async throws {
        try await comCena([["mcp__chat__buscar_memoria", ["pergunta": "a"]], "Um [1].", ["mcp__chat__buscar_memoria", ["pergunta": "b"]], "Dois [1][2]."]) { cena in
            let id = UUID()
            await cena.atendente.enviar("primeira", em: id)
            await cena.atendente.descansar()
            await cena.atendente.enviar("segunda", em: id)

            #expect(try cena.chat(id).mensagens.last?.fontes.map(\.numero) == [1, 2])
            let ultimo = try #require(cena.diario.last)
            #expect(ultimo["mensagens"].comoTexto?.contains("Pessoa: primeira") == true)
            #expect(ultimo["devolvidos"].comoTexto?.contains("[2] memoria") == true)
        }
    }

    /// Se o limite de voltas contasse pela conversa toda, ela morreria no meio.
    @Test func oLimiteDeVoltasEhPorMensagem() async throws {
        let quantas = 85
        try await comCena((1...quantas).map { "r\($0)" }) { cena in
            let id = UUID()
            for numero in 1...quantas { await cena.atendente.enviar("m\(numero)", em: id) }
            let chat = try cena.chat(id)
            #expect(chat.mensagens.compactMap(\.aviso) == [])
            #expect(chat.mensagens.last?.texto == "r\(quantas)")
            #expect(cena.diario.last?["mensagens"].comoTexto?.contains("<conversa>") == false)
        }
    }

    /// Req 7.1: o `MotorACP` guarda o `used` do `usage_update` que o adaptador manda.
    @Test func oMotorGuardaOContextoDoUsageUpdate() async throws {
        struct FerramentasSimples: FerramentasDoChat {
            func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "nada" }
            func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "nada" }
            func verAgente() async throws -> String { "ok" }
        }
        try await comCena([["texto": "Oi.", "uso": 12_345] as [String: Any]]) { cena in
            let sessao = try await cena.motor.abrir(
                instrucoes: "Você ajuda.", pasta: cena.casa.appendingPathComponent("chat"),
                ferramentas: FerramentasSimples(), alcance: nil
            )
            try await cena.motor.dizer("olá", em: sessao) { _ in }
            let contexto = try #require(await cena.motor.contexto(sessao))
            #expect(contexto.usados >= 12_345)
        }
    }
}
