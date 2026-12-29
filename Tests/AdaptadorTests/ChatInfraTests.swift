import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct ChatInfraTests {
    private final class Ferramentas: FerramentasDoChat {
        let chamadas = Mutex<[String]>([])
        let entregues = Mutex<[Int]>([])
        private func anotar(_ chamada: String) -> String {
            chamadas.withLock { $0.append(chamada) }
            return "ok"
        }
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String {
            anotar("memoria \(pergunta) \(projeto ?? "-") \(limite.map(String.init) ?? "-")")
        }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String {
            anotar("pessoal \(pergunta) \(periodo == nil ? "-" : "com periodo")")
        }
        func verAgente() async throws -> String { anotar("agente") }
        func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String {
            anotar("tarefa \(repositorio) \(titulo) \(instrucoes)")
        }
        let capacidades: Set<CapacidadeDoChat>
        init(_ capacidades: Set<CapacidadeDoChat> = [.pessoal, .agente, .tarefas]) { self.capacidades = capacidades }
        func pesquisar(_ consulta: String) async throws -> String { anotar("pesquisa \(consulta)") }
        func abrirPagina(_ endereco: String) async throws -> String { anotar("pagina \(endereco)") }
        func criarRotina(_ pedido: PedidoDeRotina) async throws -> String {
            anotar("\(pedido.tipo.rawValue) \(pedido.titulo)|\(pedido.objetivo)|\(pedido.cron)|\(pedido.umaVez)|\(pedido.fim.map { Rotina.quando($0, agora: $0.addingTimeInterval(-1), fuso: .gmt) } ?? "-")")
        }
        func avisar(_ titulo: String, _ mensagem: String) async throws -> String { anotar("aviso \(titulo)|\(mensagem)") }
        func avisar(_ titulo: String, _ mensagem: String, assunto: String?) async throws -> String {
            anotar("aviso \(titulo)|\(mensagem)|\(assunto ?? "-")")
        }
        func verPendencias(pessoais: Bool) async throws -> String { anotar("ver_pendencias \(pessoais)") }
        func mudarPendencia(_ pedido: PedidoDePendencia) async throws -> String {
            anotar("mudar \(pedido.acao.rawValue)|\(pedido.id ?? "-")|\(pedido.tipo?.rawValue ?? "-")|\(pedido.titulo ?? "-")|\(pedido.pessoas.joined(separator: ","))|\(pedido.prazo == nil ? "-" : "prazo")|\(pedido.ate == nil ? "-" : "ate")")
        }
        func nadaNovo(_ motivo: String) async throws -> String { anotar("nada \(motivo)") }
        func verAssunto(_ codigo: String) async throws -> String { anotar("ver_assunto \(codigo)") }
        func entregou(_ caracteres: Int) async { entregues.withLock { $0.append(caracteres) } }
    }

    private func comPasta(_ corpo: (URL) throws -> Void) throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("chats-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try corpo(pasta)
    }

    @Test func aConversaVoltaIgualESohVoceAbreAPasta() throws {
        try comPasta { pasta in
            let arquivo = ChatsEmArquivo(pasta: pasta)
            #expect(try arquivo.listar().chats.isEmpty)

            var chat = Chat(id: UUID(), criado: Date(timeIntervalSince1970: 1_000))
            chat.marcarPessoal()
            try arquivo.salvar(chat)

            let lido = try #require(try arquivo.listar().chats.first)
            #expect(lido == chat)
            #expect(lido.leuPessoal)
            let modo = try FileManager.default.attributesOfItem(atPath: pasta.path)[.posixPermissions] as? Int
            #expect(modo == 0o700)

            try arquivo.apagar(chat.id)
            try arquivo.apagar(chat.id)
            #expect(try arquivo.listar().chats.isEmpty)
        }
    }

    @Test func umArquivoEstragadoNaoEscondeAsOutrasConversas() throws {
        try comPasta { pasta in
            let arquivo = ChatsEmArquivo(pasta: pasta)
            let chat = Chat(id: UUID(), criado: .now)
            try arquivo.salvar(chat)
            try Data("{".utf8).write(to: pasta.appendingPathComponent("ruim.json"))

            let lista = try arquivo.listar()
            #expect(lista.chats.map(\.id) == [chat.id])
            #expect(lista.ilegiveis == ["ruim.json"])
        }
    }

    @Test func traduzOsPedidosDoClaude() async {
        let ferramentas = Ferramentas()
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        func erro(_ nome: String, _ argumentos: JSON) async -> Bool {
            let resposta = await servidor.responder("tools/call", ["name": .texto(nome), "arguments": argumentos])
            return resposta["result"]["isError"] == .logico(true) || resposta["error"]["code"].comoNumero != nil
        }

        // Um número absurdo não pode encerrar o app.
        #expect(await !erro("buscar_memoria", ["pergunta": " deploy ", "projeto": "", "limite": .numero(1e300)]))
        #expect(await !erro("buscar_pessoal", ["pergunta": "dentista", "de": "2026-12-01", "ate": "2026-12-31"]))
        #expect(await !erro("propor_tarefa", ["repositorio": "dono/site", "titulo": "Rodapé", "instrucoes": "Troque o ano"]))
        #expect(await erro("buscar_memoria", ["pergunta": "  "]))
        #expect(await erro("buscar_pessoal", ["pergunta": "dentista", "de": "ontem"]))
        #expect(await erro("Bash", ["command": "ls"]))
        #expect(ferramentas.chamadas.withLock { $0 } == ["memoria deploy - 10", "pessoal dentista com periodo", "tarefa dono/site Rodapé Troque o ano"])
    }

    @Test func aInternetSoApareceComACapacidade() async {
        func nomes(_ capacidades: Set<CapacidadeDoChat>) -> Set<String> {
            Set(ServidorDoChat(ferramentas: Ferramentas(capacidades)).oferecidas.compactMap { $0["name"].comoTexto }).intersection(["pesquisar", "abrir_pagina", "mover_para_lixeira"])
        }
        #expect(nomes([]) == [])
        #expect(nomes([.mac, .paginas]) == ["mover_para_lixeira", "abrir_pagina"])
        #expect(nomes([.mac, .paginas, .pesquisa]) == ["mover_para_lixeira", "abrir_pagina", "pesquisar"])

        let ferramentas = Ferramentas([.paginas, .pesquisa])
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        func erro(_ nome: String, _ argumentos: JSON) async -> Bool {
            await servidor.responder("tools/call", ["name": .texto(nome), "arguments": argumentos])["result"]["isError"] == .logico(true)
        }
        #expect(await !erro("pesquisar", ["consulta": " swift 7 "]))
        #expect(await !erro("abrir_pagina", ["endereco": "swift.org"]))
        #expect(await erro("pesquisar", ["consulta": " "]))
        #expect(await erro("abrir_pagina", [:]))
        #expect(ferramentas.chamadas.withLock { $0 } == ["pesquisa swift 7", "pagina swift.org"])
        // Sem a capacidade, chamar pelo nome também não funciona.
        let sem = Ferramentas()
        _ = await ServidorDoChat(ferramentas: sem).chamar("pesquisar", ["consulta": "x"])
        #expect(sem.chamadas.withLock { $0.isEmpty })
    }

    @Test func traduzOLembrete() async {
        let ferramentas = Ferramentas([.rotinas])
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = .gmt
        let servidor = ServidorDoChat(ferramentas: ferramentas, calendario: calendario)
        func erro(_ argumentos: JSON) async -> Bool {
            await servidor.responder("tools/call", ["name": "criar_rotina", "arguments": argumentos])["result"]["isError"] == .logico(true)
        }
        #expect(await !erro(["titulo": " Boleto ", "cron": "0 9 5 3 *"]))
        // O último dia vale inteiro: acaba na virada para o seguinte.
        #expect(await !erro(["titulo": "Água", "texto": "Um copo", "cron": "0 * * * *", "repete": true, "ate": "2027-03-05"]))
        #expect(await erro(["titulo": "Água", "cron": "0 * * * *", "repete": true, "ate": "sexta"]))
        #expect(await !erro(["tipo": "alerta", "titulo": "Swift 7", "texto": "Conferir", "cron": "0 9,18 * * *", "repete": true]))
        #expect(await erro(["tipo": "tarefa", "titulo": "x", "cron": "0 9 * * *"]))
        #expect(ferramentas.chamadas.withLock { $0 } == [
            "lembrete Boleto||0 9 5 3 *|true|-", "lembrete Água|Um copo|0 * * * *|false|amanhã às 0h", "alerta Swift 7|Conferir|0 9,18 * * *|false|-",
        ])

        let sem = Ferramentas([.mac, .paginas])
        _ = await ServidorDoChat(ferramentas: sem).chamar("criar_rotina", ["titulo": "x", "cron": "0 9 * * *"])
        #expect(sem.chamadas.withLock { $0.isEmpty })
    }

    @Test func umaRotinaSoTemAsFerramentasDela() async {
        let ferramentas = Ferramentas([.pessoal, .agente, .avisos, .paginas, .pesquisa])
        let servidor = ServidorDoChat(ferramentas: ferramentas)
        #expect(Set(servidor.oferecidas.compactMap { $0["name"].comoTexto }) == [
            "buscar_memoria", "buscar_pessoal", "ver_agente", "pesquisar", "abrir_pagina", "avisar", "nada_novo",
        ])
        _ = await servidor.chamar("propor_tarefa", ["repositorio": "dono/site", "titulo": "t", "instrucoes": "i"])
        _ = await servidor.chamar("avisar", ["titulo": " Saiu ", "mensagem": "Saiu."])
        _ = await servidor.chamar("nada_novo", ["motivo": "nada"])
        #expect(ferramentas.chamadas.withLock { $0 } == ["aviso Saiu|Saiu.|-", "nada nada"])
        // Numa conversa, as duas não existem.
        #expect(Set(ServidorDoChat(ferramentas: Ferramentas()).oferecidas.compactMap { $0["name"].comoTexto }).isDisjoint(with: ["avisar", "nada_novo"]))
    }

    @Test func oPedidoDeSairDoSandboxViraOutraAcao() {
        func bash(_ entrada: JSON) -> Acao { MotorACP.acao(de: ["_meta": ["claudeCode": ["toolName": "Bash"]], "rawInput": entrada]) }
        #expect(bash(["command": "ls"]) == .comando("ls"))
        #expect(bash(["command": "ls", "dangerouslyDisableSandbox": false]) == .comando("ls"))
        #expect(bash(["command": "ls", "dangerouslyDisableSandbox": true]) == .comandoForaDoSandbox("ls"))
        #expect(bash(["dangerouslyDisableSandbox": true]) == .outra(ferramenta: "Bash sem comando"))
        #expect(MotorACP.acao(de: ["_meta": ["claudeCode": ["toolName": "SandboxNetworkAccess"]], "rawInput": ["host": "example.com"]]) == .rede(host: "example.com"))
    }

    @Test func traduzPendenciasEAssuntoNoAvisar() async {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = .gmt
        let ferramentas = Ferramentas([.pendencias, .mudarPendencias, .avisos])
        let servidor = ServidorDoChat(ferramentas: ferramentas, calendario: calendario)
        let nomes = Set(servidor.oferecidas.compactMap { $0["name"].comoTexto })
        #expect(nomes.contains("ver_pendencias") && nomes.contains("mudar_pendencia"))
        let avisoDecl = servidor.oferecidas.first { $0["name"].comoTexto == "avisar" }
        let assuntos = avisoDecl?["inputSchema"]["properties"]["assunto"]["enum"].comoLista.compactMap(\.comoTexto) ?? []
        #expect(assuntos == Assunto.allCases.map(\.rawValue))

        func erro(_ nome: String, _ args: JSON) async -> Bool {
            await servidor.responder("tools/call", ["name": .texto(nome), "arguments": args])["result"]["isError"] == .logico(true)
        }
        #expect(await !erro("ver_pendencias", ["pessoais": true]))
        #expect(await !erro("mudar_pendencia", [
            "acao": "abrir", "tipo": "meDevem", "titulo": "Orçamento", "pessoas": ["Ana"], "prazo": "2027-01-10",
        ]))
        #expect(await !erro("mudar_pendencia", ["acao": "adiar", "id": "P1", "ate": "2027-01-15"]))
        #expect(await erro("mudar_pendencia", ["acao": "inventar"]))
        #expect(await erro("mudar_pendencia", ["acao": "abrir", "tipo": "outro"]))
        #expect(await erro("mudar_pendencia", ["acao": "abrir", "prazo": "amanha"]))
        #expect(await !erro("avisar", ["titulo": "Oi", "mensagem": "Corpo", "assunto": "pendencia"]))

        #expect(ferramentas.chamadas.withLock { $0 } == [
            "ver_pendencias true",
            "mudar abrir|-|meDevem|Orçamento|Ana|prazo|-",
            "mudar adiar|P1|-|-||-|ate",
            "aviso Oi|Corpo|pendencia",
        ])

        // Sem `.mudarPendencias`, o servidor recusa `mudar_pendencia` (como no Preparo).
        let soLeitura = Ferramentas([.pendencias])
        let resp = await ServidorDoChat(ferramentas: soLeitura).responder("tools/call", ["name": "mudar_pendencia", "arguments": ["acao": "abrir", "titulo": "x"]])
        let falhou = resp["result"]["isError"] == .logico(true) || resp["error"]["code"].comoNumero != nil
        #expect(falhou && soLeitura.chamadas.withLock { $0.isEmpty })
    }

    @Test func verAssuntoSoApareceComAssuntosEEntregouContaOTexto() async {
        let sem = Ferramentas([.pessoal, .agente, .tarefas])
        let servidorSem = ServidorDoChat(ferramentas: sem)
        #expect(!servidorSem.oferecidas.compactMap { $0["name"].comoTexto }.contains("ver_assunto"))
        let desconhecida = await servidorSem.chamar("ver_assunto", ["codigo": "A1"])
        #expect(desconhecida["error"]["code"].comoNumero == -32602)
        #expect(sem.chamadas.withLock { $0.isEmpty } && sem.entregues.withLock { $0.isEmpty })

        let com = Ferramentas([.assuntos])
        let servidorCom = ServidorDoChat(ferramentas: com)
        let decl = servidorCom.oferecidas.first { $0["name"].comoTexto == "ver_assunto" }
        #expect(decl != nil)
        #expect(decl?["inputSchema"]["required"].comoLista.compactMap(\.comoTexto) == ["codigo"])

        let vazio = await servidorCom.responder("tools/call", ["name": "ver_assunto", "arguments": ["codigo": "  "]])
        #expect(vazio["result"]["isError"] == .logico(true))
        let ok = await servidorCom.responder("tools/call", ["name": "ver_assunto", "arguments": ["codigo": " A2 "]])
        #expect(ok["result"]["isError"] == .logico(false))
        #expect(com.chamadas.withLock { $0 } == ["ver_assunto A2"])
        // `entregou` foi chamado com o tamanho de cada resposta de ferramenta.
        #expect(com.entregues.withLock { $0.last } == "ok".count)
        #expect(com.entregues.withLock { $0.count } == 2)
    }

    @Test func usageUpdateGuardaUsadosETamanhoEIgnoraSemNumero() {
        #expect(MotorACP.uso(de: ["used": 42_000, "size": 200_000]) == UsoDoContexto(usados: 42_000, tamanho: 200_000))
        #expect(MotorACP.uso(de: ["used": 1_500]) == UsoDoContexto(usados: 1_500, tamanho: nil))
        #expect(MotorACP.uso(de: ["size": 200_000]) == nil)
        #expect(MotorACP.uso(de: ["used": "muitos"]) == nil)
        #expect(MotorACP.uso(de: ["used": -10]) == nil)
    }

    @Test func atendenteAbreConversasGuardadasSemRegravarOsBytes() async throws {
        struct MotorInerte: MotorDeConversa {
            func abrir(instrucoes: String, pasta: URL, ferramentas: any FerramentasDoChat, alcance: Alcance?) async throws -> String { "s" }
            func dizer(_ texto: String, em sessao: String, aoReceber: @escaping @Sendable (Novidade) -> Void) async throws {}
            func fechar(_ sessao: String) async {}
            func encerrar() async {}
        }
        struct BuscadorInerte: Buscador {
            func buscar(_ pergunta: String, filtro: Filtro, limite: Int) async throws -> [Achado] { [] }
        }

        try await comPastaAsync { pasta in
            let arquivo = ChatsEmArquivo(pasta: pasta)
            var c1 = Chat(id: UUID(), criado: Date(timeIntervalSince1970: 1_000))
            c1.mensagens = [Mensagem(autor: .voce, texto: "Conversa antiga 1", quando: Date(timeIntervalSince1970: 1_000))]
            var c2 = Chat(id: UUID(), criado: Date(timeIntervalSince1970: 2_000))
            c2.nome = "Resumo antigo"
            c2.marcarPessoal()
            c2.mensagens = [Mensagem(autor: .claude, texto: "Aviso antigo", quando: Date(timeIntervalSince1970: 2_000))]
            try arquivo.salvar(c1)
            try arquivo.salvar(c2)

            let caminho1 = pasta.appendingPathComponent("\(c1.id.uuidString).json")
            let caminho2 = pasta.appendingPathComponent("\(c2.id.uuidString).json")
            let bytesAntes1 = try Data(contentsOf: caminho1)
            let bytesAntes2 = try Data(contentsOf: caminho2)

            let atendente = Atendente(
                motor: MotorInerte(),
                consultas: Consultas(buscador: BuscadorInerte(), estadoDoAgente: { Estado() }),
                arquivo: arquivo,
                repositorios: [],
                pasta: pasta,
                criarTarefa: { _ in }
            )
            let abertas = await atendente.conversas()
            #expect(Set(abertas.map(\.id)) == [c1.id, c2.id])
            #expect(try Data(contentsOf: caminho1) == bytesAntes1)
            #expect(try Data(contentsOf: caminho2) == bytesAntes2)
        }
    }

    private func comPastaAsync(_ corpo: (URL) async throws -> Void) async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("chats-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try await corpo(pasta)
    }
}
