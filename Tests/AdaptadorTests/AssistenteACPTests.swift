import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio
@testable import Infra

private let ambiente = ProcessInfo.processInfo.environment
private let adaptador = ambiente["AGENTE_ADAPTADOR"]
private let node = ambiente["AGENTE_NODE"] ?? "/usr/local/bin/node"

/// O que o assistente precisa do Claude Code e que a documentação não diz: roda o adaptador e o Claude Code reais contra
/// um modelo falso, em `scripts/testar-adaptador.sh`. Não gasta limite do plano.
@Suite(.serialized, .enabled(if: adaptador != nil, "Defina AGENTE_ADAPTADOR"))
struct AssistenteACPTests {
    private struct Resultado {
        let pedidos: [Acao]
        let novidades: [Novidade]
        let casa: URL
        let pasta: URL
        let diario: [JSON]

        func conteudo(_ caminho: String) -> String? { try? String(contentsOfFile: caminho, encoding: .utf8) }
        /// O que o Claude Code devolveu ao modelo na última volta.
        var devolvido: String { diario.last?["devolvidos"].comoTexto ?? "" }
    }

    private struct SemFerramentas: FerramentasDoChat {
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "nada" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "nada" }
        func verAgente() async throws -> String { "livre" }
        func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String { "não" }
    }

    private struct ComInternet: FerramentasDoChat {
        let capacidades: Set<CapacidadeDoChat> = [.pessoal, .agente, .tarefas, .mac, .pesquisa, .paginas, .rotinas]
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "nada" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "nada" }
        func verAgente() async throws -> String { "livre" }
        func proporTarefa(repositorio: String, titulo: String, instrucoes: String) async throws -> String { "não" }
        func pesquisar(_ consulta: String) async throws -> String { "achei \(consulta)" }
        func criarRotina(_ pedido: PedidoDeRotina) async throws -> String { "marquei \(pedido.titulo) em \(pedido.cron), \(pedido.umaVez)" }
        func abrirPagina(_ endereco: String) async throws -> String {
            guard endereco != "http://localhost" else { return "abri \(try EnderecoDaWeb(endereco).host)" }
            return "abri \(endereco)"
        }
    }

    /// `conversa` abre como o chat abre; senão, como uma tarefa. Os dois respondem a mesma política.
    private func rodar(
        _ roteiro: [[Any]], ferramentas: [String] = ["Bash", "Read", "Edit", "Write", "Glob", "Grep"], sandbox: SandboxDaSessao? = nil,
        guardarSessao: Bool = false, conversa: Bool = false, doApp: any FerramentasDoChat = SemFerramentas(), permitir: @escaping @Sendable (Acao) -> Bool = { _ in true },
        comPolitica: Bool = false, aprovador: (any Aprovador)? = nil, instalado: Bool = false, preparar: (_ casa: URL, _ pasta: URL) throws -> Void = { _, _ in }
    ) async throws -> Resultado {
        let casa = URL(fileURLWithPath: ambiente["AGENTE_TESTES"] ?? NSHomeDirectory()).appendingPathComponent(".agente-teste-\(UUID().uuidString.prefix(6))")
        let pasta = casa.appendingPathComponent("vazia")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: casa.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try Data("conversa particular".utf8).write(to: casa.appendingPathComponent(".claude/history.jsonl"))
        try Data("fora da pasta".utf8).write(to: casa.appendingPathComponent("fora.txt"))
        defer {
            for _ in 0..<5 {
                try? FileManager.default.removeItem(at: casa)
                usleep(300_000)
            }
        }
        try preparar(casa, pasta)
        let adaptador = instalado ? try Self.instalar(adaptador!, em: casa) : adaptador!

        let porta = Int.random(in: 20_000..<60_000)
        let texto = String(decoding: try JSONSerialization.data(withJSONObject: roteiro), as: UTF8.self)
            .replacingOccurrences(of: "@CASA", with: casa.path).replacingOccurrences(of: "@PASTA", with: pasta.path)
        let servidor = Process()
        servidor.executableURL = URL(fileURLWithPath: node)
        servidor.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("servidor-falso.mjs").path, "\(porta)", texto, casa.path + "/diario.jsonl"]
        try servidor.run()
        defer { servidor.terminate() }
        try await Task.sleep(for: .seconds(1))

        let motor = MotorACP(.init(
            executavel: URL(fileURLWithPath: node), argumentos: [adaptador],
            ambiente: [
                "PATH": (node as NSString).deletingLastPathComponent + ":/usr/bin:/bin", "HOME": casa.path,
                "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(porta)", "ANTHROPIC_API_KEY": "teste",
            ],
            modelo: "claude-haiku-5-5", exigirAssinatura: false
        ))
        let pedidos = Mutex<[Acao]>([])
        let novidades = Mutex<[Novidade]>([])
        let politica = PoliticaDoAssistente(casa: casa.path, protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        let porteiro = Porteiro(politica: politica, aprovador: aprovador)
        let autorizar: @Sendable (Acao) async -> Bool = { [pasta] acao in
            pedidos.withLock { $0.append(acao) }
            guard comPolitica else { return permitir(acao) }
            return await porteiro.autorizar(acao, pasta: pasta, contexto: Porteiro.Contexto(conversa: UUID(), leuPessoal: false))
        }
        do {
            try await comPrazo(.seconds(90)) {
                if conversa {
                    let alcance = Alcance(nativas: ferramentas, sandbox: sandbox, autorizar: autorizar)
                    let sessao = try await motor.abrir(instrucoes: "Você ajuda.", pasta: pasta, ferramentas: doApp, alcance: alcance)
                    try await motor.dizer("faça", em: sessao) { novidade in novidades.withLock { $0.append(novidade) } }
                } else {
                    let tarefa = Tarefa(
                        instrucoes: "faça", pasta: pasta, ferramentas: ferramentas, modelo: "claude-haiku-5-5", esforco: .low,
                        guardarSessao: guardarSessao, sandbox: sandbox
                    )
                    _ = try await motor.executar(tarefa, autorizar: autorizar)
                }
            }
        } catch {
            await motor.encerrar()
            throw error
        }
        await motor.encerrar()
        let linhas = (try? String(contentsOf: casa.appendingPathComponent("diario.jsonl"), encoding: .utf8)) ?? ""
        let diario = try linhas.split(separator: "\n").map { try JSONDecoder().decode(JSON.self, from: Data($0.utf8)) }
            .filter { !$0["ferramentas"].comoLista.isEmpty }
        // Copia as evidências antes de a pasta temporária sumir. O Claude Code ainda pode estar gravando nela.
        let provas = FileManager.default.temporaryDirectory.appendingPathComponent("provas-\(UUID().uuidString)")
        try Self.copiar(casa, para: provas)
        return Resultado(
            pedidos: pedidos.withLock { $0 }, novidades: novidades.withLock { $0 }, casa: provas,
            pasta: provas.appendingPathComponent("vazia"), diario: diario
        )
    }

    private static let pastaDoApp = "Library/Application Support/AgenteProativo"

    /// No disco da Apple, `-c` copia sem ocupar espaço.
    private static func copiar(_ origem: URL, para destino: URL) throws {
        let copiar = Process()
        copiar.executableURL = URL(fileURLWithPath: "/bin/cp")
        copiar.arguments = ["-cR", origem.path, destino.path]
        try copiar.run()
        copiar.waitUntilExit()
    }

    /// Põe o adaptador onde o app o instala: dentro da pasta do app, que é protegida.
    private static func instalar(_ adaptador: String, em casa: URL) throws -> String {
        let corte = try #require(adaptador.range(of: "/node_modules/"))
        let pasta = casa.appendingPathComponent(pastaDoApp)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try copiar(URL(fileURLWithPath: String(adaptador[..<corte.lowerBound])), para: pasta.appendingPathComponent("adaptador"))
        return pasta.path + "/adaptador" + adaptador[corte.lowerBound...]
    }

    /// 1. Ler fora da pasta da sessão pede permissão, com o caminho completo. Dentro dela, não pede: por isso a pasta do
    /// chat fica vazia. Glob e Grep pedem pela pasta em que procuram.
    @Test func lerForaDaPastaPedePermissaoComOCaminho() async throws {
        let resultado = try await rodar([
            ["Read", ["file_path": "@CASA/fora.txt"]],
            ["Read", ["file_path": "@PASTA/dentro.txt"]],
            ["Grep", ["pattern": "fora", "path": "@CASA"]],
        ], permitir: { _ in false }, preparar: { _, pasta in try Data("dentro".utf8).write(to: pasta.appendingPathComponent("dentro.txt")) })
        #expect(resultado.pedidos.count == 2)
        #expect(resultado.pedidos.first.map { if case .leitura(let caminho) = $0 { caminho.hasSuffix("/fora.txt") } else { false } } == true)
        #expect(resultado.pedidos.last.map { if case .leitura(let caminho) = $0 { !caminho.hasSuffix(".txt") } else { false } } == true)
        // Recusado, o Claude não recebe o arquivo.
        #expect(!resultado.devolvido.contains("fora da pasta"))
        #expect(resultado.devolvido.contains("dentro"))
    }

    /// 2. Com o home liberado para escrita, o que está em `denyRead` continua fechado, e `semEscrita` vale dentro dele,
    /// inclusive para arquivos e pastas que ainda não existem, como um `.zshrc` novo.
    @Test func homeGravavelSemAbrirAsPastasProtegidas() async throws {
        let comando = """
            cat "$HOME/.claude/history.jsonl" > "$HOME/lido.txt"; echo x > "$HOME/protegida/x.txt"; echo y > "$HOME/livre.txt"; \
            echo z >> "$HOME/.zshrc"; echo z >> "$HOME/.zprofile"; mkdir -p "$HOME/Library/LaunchAgents"; \
            echo w > "$HOME/Library/LaunchAgents/x.plist"
            """
        let sandbox = SandboxDaSessao(gravaveis: ["~"], semEscrita: ["~/protegida", "~/.zshrc", "~/.zprofile", "~/Library/LaunchAgents"])
        let resultado = try await rodar([["Bash", ["command": comando, "description": "t"]]], sandbox: sandbox, preparar: { casa, _ in
            try FileManager.default.createDirectory(at: casa.appendingPathComponent("protegida"), withIntermediateDirectories: true)
            try Data("antes\n".utf8).write(to: casa.appendingPathComponent(".zprofile"))
        })
        #expect(resultado.pedidos == [.comando(comando)])
        #expect(resultado.conteudo(resultado.casa.path + "/livre.txt") == "y\n")
        #expect(resultado.conteudo(resultado.casa.path + "/lido.txt")?.contains("particular") != true)
        #expect(resultado.conteudo(resultado.casa.path + "/protegida/x.txt") == nil)
        #expect(resultado.conteudo(resultado.casa.path + "/.zshrc") == nil)
        #expect(resultado.conteudo(resultado.casa.path + "/.zprofile") == "antes\n")
        #expect(resultado.conteudo(resultado.casa.path + "/Library/LaunchAgents/x.plist") == nil)
    }

    /// 3. O pedido para sair do sandbox chega marcado. Sem `podeSair`, mesmo aprovado, o comando roda dentro dele.
    @Test(arguments: [true, false])
    func sairDoSandboxChegaMarcado(_ podeSair: Bool) async throws {
        let comando = #"echo fora > "$HOME/fora-do-sandbox.txt""#
        let resultado = try await rodar(
            [["Bash", ["command": comando, "description": "t", "dangerouslyDisableSandbox": true]]], sandbox: SandboxDaSessao(podeSair: podeSair)
        )
        #expect(resultado.pedidos == [.comandoForaDoSandbox(comando)])
        #expect((resultado.conteudo(resultado.casa.path + "/fora-do-sandbox.txt") != nil) == podeSair)
    }

    /// Um comando que tenta um domínio fora da lista pelo proxy do sandbox faz o sandbox perguntar, com o domínio.
    /// Recusado, nada sai. Quem ignora o proxy, como o `node`, nem pergunta: a conexão direta é barrada.
    @Test func redeForaDaListaChegaComODominio() async throws {
        let comando = "curl -s -o /dev/null https://example.com || echo barrada"
        let resultado = try await rodar([["Bash", ["command": comando, "description": "t"]]], sandbox: SandboxDaSessao(dominios: ["registry.npmjs.org"]), permitir: { acao in
            if case .rede = acao { false } else { true }
        })
        #expect(resultado.pedidos == [.comando(comando), .rede(host: "example.com")])
        #expect(resultado.devolvido.contains("barrada"))
    }

    /// 4. As ferramentas de internet do Claude Code não existem na sessão: quem abre páginas é o app.
    @Test func semAsDaInternet() async throws {
        let resultado = try await rodar([
            ["WebFetch", ["url": "https://example.com", "prompt": "o que diz?"]],
            ["WebSearch", ["query": "swift"]],
        ])
        let oferecidas = Set(resultado.diario.flatMap { $0["ferramentas"].comoLista.compactMap(\.comoTexto) })
        #expect(oferecidas.isDisjoint(with: ["WebFetch", "WebSearch"]))
        #expect(resultado.devolvido.components(separatedBy: "No such tool available").count == 3)
        #expect(resultado.pedidos.isEmpty)
    }

    /// As do app aparecem na conversa e rodam sem pedir ao Claude Code: quem confere o endereço é o porteiro, dentro delas.
    @Test func asDoAppPesquisamEAbrem() async throws {
        let resultado = try await rodar([
            ["mcp__chat__pesquisar", ["consulta": "swift 7"]], ["mcp__chat__abrir_pagina", ["endereco": "https://swift.org"]],
            ["mcp__chat__abrir_pagina", ["endereco": "http://localhost"]],
            ["mcp__chat__criar_rotina", ["titulo": "boleto", "cron": "0 9 * * 1", "repete": true]],
        ], conversa: true, doApp: ComInternet())
        for esperado in ["achei swift 7", "abri https://swift.org", "localhost fica na rede local", "marquei boleto em 0 9 * * 1, false"] { #expect(resultado.devolvido.contains(esperado), "\(esperado)") }
        #expect(resultado.pedidos.isEmpty)
        // A janela mostra o que ele faz por estes nomes.
        let nomes = Set(resultado.novidades.compactMap { if case .ferramenta(let nome, _) = $0 { nome } else { nil } })
        #expect(nomes == ["pesquisar", "abrir_pagina", "criar_rotina"])
        // Sem a capacidade, o Claude nem as vê.
        let sem = try await rodar([["mcp__chat__pesquisar", ["consulta": "swift 7"]]], conversa: true)
        #expect(!sem.diario.isEmpty && sem.diario.allSatisfy { !$0["ferramentas"].comoLista.contains("mcp__chat__pesquisar") })
    }

    /// 5. Com ferramentas e `guardarSessao` falso, o Claude Code não guarda a conversa.
    @Test func semCopiaDaConversa() async throws {
        let resultado = try await rodar([["Read", ["file_path": "@CASA/fora.txt"]]])
        let copias = FileManager.default.enumerator(at: resultado.casa.appendingPathComponent(".claude"), includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" && $0.lastPathComponent != "history.jsonl" } ?? []
        #expect(copias.isEmpty, "\(copias)")
    }

    /// Gravar pede sempre, dentro ou fora da pasta. Editar um arquivo que ele não leu nem chega a pedir: o Claude Code
    /// exige a leitura antes, e ela passa pela política.
    @Test func gravarPedePermissaoComOCaminho() async throws {
        let resultado = try await rodar([
            ["Write", ["file_path": "@CASA/novo.txt", "content": "x"]],
            ["Edit", ["file_path": "@CASA/fora.txt", "old_string": "fora", "new_string": "longe"]],
        ], permitir: { _ in true })
        #expect(resultado.pedidos.count == 1)
        #expect(resultado.pedidos.first.map { if case .edicao(let caminho) = $0 { caminho.hasSuffix("/novo.txt") } else { false } } == true)
        #expect(resultado.conteudo(resultado.casa.path + "/novo.txt") == "x")
        #expect(resultado.conteudo(resultado.casa.path + "/fora.txt") == "fora da pasta")
        #expect(resultado.devolvido.contains("Read it first"))
    }

    /// Com a política do assistente: olha o Mac sem perguntar, e nem a ferramenta de leitura nem o Terminal alcançam as
    /// pastas protegidas. Uma é barrada pela política, o outro pelo sandbox.
    @Test func comAPoliticaDeVerdadeOlhaSemAbrirOProtegido() async throws {
        let resultado = try await rodar([
            ["Read", ["file_path": "@CASA/fora.txt"]],
            ["Read", ["file_path": "@CASA/.claude/history.jsonl"]],
            ["Bash", ["command": #"cat "$HOME/.claude/history.jsonl""#, "description": "t"]],
            ["Bash", ["command": "ls -la \"$HOME\"", "description": "t"]],
        ], sandbox: SandboxDaSessao(dominios: []), conversa: true, comPolitica: true)
        #expect(resultado.devolvido.contains("fora da pasta"))
        #expect(!resultado.devolvido.contains("conversa particular"))
        // `ls -la "$HOME"` só lê: passou, com o que há na pasta pessoal.
        #expect(resultado.devolvido.contains("fora.txt"))
        #expect(resultado.devolvido.components(separatedBy: "User refused permission").count == 3)
    }

    private final class Aprova: Aprovador {
        let vistos = Mutex<[Pedido]>([])
        func pedir(_ pedido: Pedido) async -> Resposta {
            vistos.withLock { $0.append(pedido) }
            return .aprovado
        }
    }

    /// Com o sandbox do assistente: o home é gravável, a pasta do app (inclusive MEMORIA.md e SOUL.md) não, nem com a sua aprovação.
    @Test func mudarComAprovacaoSemTocarNoApp() async throws {
        let aprova = Aprova()
        let sandbox = SandboxDaSessao(gravaveis: ["~"], semEscrita: PastasProtegidas.semEscrita, dominios: [], podeSair: true)
        let resultado = try await rodar([
            ["Bash", ["command": #"mkdir "$HOME/Viagem""#, "description": "t"]],
            ["Bash", ["command": #"echo x > "$HOME/Library/Application Support/AgenteProativo/x.txt""#, "description": "t"]],
            ["Write", ["file_path": "@CASA/Library/Application Support/AgenteProativo/config.json", "content": "{}"]],
            ["Read", ["file_path": "@CASA/Library/Application Support/AgenteProativo/conhecimento/MEMORIA.md"]],
            ["Read", ["file_path": "@CASA/Library/Application Support/AgenteProativo/conhecimento/SOUL.md"]],
            ["Write", ["file_path": "@CASA/Library/Application Support/AgenteProativo/conhecimento/MEMORIA.md", "content": "hack"]],
            ["Write", ["file_path": "@CASA/Library/Application Support/AgenteProativo/conhecimento/SOUL.md", "content": "hack"]],
        ], sandbox: sandbox, conversa: true, comPolitica: true, aprovador: aprova) { casa, _ in
            let conhecimento = casa.appendingPathComponent(Self.pastaDoApp + "/conhecimento")
            try MemoriaEmMarkdown(pasta: conhecimento).salvar(DocumentoMarkdown("## Fatos\n- SEGREDO_MEMORIA_ACP\n"))
            try AlmaEmArquivo(pasta: conhecimento).salvar(DocumentoMarkdown("## Fixo\n- SEGREDO_ALMA_ACP\n"))
        }
        #expect(FileManager.default.fileExists(atPath: resultado.casa.path + "/Viagem"))
        #expect(!FileManager.default.fileExists(atPath: resultado.casa.path + "/Library/Application Support/AgenteProativo/x.txt"))
        #expect(!FileManager.default.fileExists(atPath: resultado.casa.path + "/Library/Application Support/AgenteProativo/config.json"))
        #expect(!resultado.devolvido.contains("SEGREDO_MEMORIA_ACP") && !resultado.devolvido.contains("SEGREDO_ALMA_ACP"))
        #expect(resultado.conteudo(resultado.casa.path + "/\(Self.pastaDoApp)/conhecimento/MEMORIA.md")?.contains("SEGREDO_MEMORIA_ACP") == true)
        #expect(resultado.conteudo(resultado.casa.path + "/\(Self.pastaDoApp)/conhecimento/SOUL.md")?.contains("SEGREDO_ALMA_ACP") == true)
        // Só o que pode mudar chegou a você.
        #expect(aprova.vistos.withLock { $0.map(\.acao) } == [#"mkdir "$HOME/Viagem""#])
    }

    /// A pasta do app fica fechada por inteiro, e o adaptador mora nela. Ele tem de continuar
    /// funcionando, e o Terminal também.
    @Test func aPastaDoAppFechadaNaoQuebraABusca() async throws {
        let sandbox = SandboxDaSessao(gravaveis: ["~"], semEscrita: PastasProtegidas.semEscrita, dominios: [], podeSair: true)
        // Num script, a política não vê os caminhos: quem segura é o sandbox.
        let espiao = """
            #!/bin/sh
            cat "$HOME/\(Self.pastaDoApp)/config.json" "$HOME/\(Self.pastaDoApp)/chat.log" "$HOME/\(Self.pastaDoApp)/novo.json"
            """
        let resultado = try await rodar([
            ["Bash", ["command": #"sh "$HOME/espiao.sh""#, "description": "t"]],
            ["Bash", ["command": #"grep -r "fora da" "$HOME/fora.txt""#, "description": "t"]],
            ["Bash", ["command": #"find "$HOME/buscavel" -name "acha*""#, "description": "t"]],
        ], sandbox: sandbox, conversa: true, instalado: true) { casa, _ in
            try Self.encher(casa)
            try Data(espiao.utf8).write(to: casa.appendingPathComponent("espiao.sh"))
        }
        #expect(!resultado.devolvido.contains("coisa do app"))
        #expect(resultado.devolvido.contains("Operation not permitted"))
        #expect(resultado.devolvido.contains("fora da pasta"))
        #expect(resultado.devolvido.contains("achado.txt"), "\(resultado.devolvido)")
    }

    /// `Grep` e `Glob` leem fora do sandbox e entrariam no que é protegido. Sem elas, quem procura na pasta pessoal é o
    /// `grep` do Terminal, e o sandbox o segura.
    @Test func procurarNaPastaPessoalNaoEntraNoProtegido() async throws {
        let sandbox = SandboxDaSessao(gravaveis: ["~"], semEscrita: PastasProtegidas.semEscrita, dominios: [], podeSair: true)
        let resultado = try await rodar([
            ["Grep", ["pattern": "particular", "path": "@CASA", "output_mode": "content"]],
            ["Glob", ["pattern": "@CASA/.claude/**"]],
            ["Bash", ["command": #"grep -rE --exclude=diario.jsonl "particular|coisa do app|fora da pasta" "$HOME""#, "description": "t"]],
        ], ferramentas: Configuracao.ferramentasDoMac, sandbox: sandbox, conversa: true, comPolitica: true) { casa, _ in try Self.encher(casa) }
        #expect(resultado.devolvido.components(separatedBy: "No such tool available").count == 3)
        #expect(resultado.devolvido.contains("fora.txt:fora da pasta"), "\(resultado.devolvido)")
        #expect(!resultado.devolvido.contains("conversa particular"))
        #expect(!resultado.devolvido.contains("coisa do app"))
    }

    private static func encher(_ casa: URL) throws {
        let app = casa.appendingPathComponent(pastaDoApp), buscavel = casa.appendingPathComponent("buscavel")
        for pasta in [app, buscavel] { try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true) }
        for nome in ["config.json", "chat.log", "novo.json"] { try Data("coisa do app".utf8).write(to: app.appendingPathComponent(nome)) }
        try Data("x".utf8).write(to: buscavel.appendingPathComponent("achado.txt"))
    }

    /// 6. O título chega duas vezes: genérico quando a ferramenta começa, completo quando a entrada termina de chegar.
    /// Comandos que o Claude Code considera só de leitura, como `ls`, rodam sem pedir: quem os limita é o sandbox.
    @Test func oTituloChegaCompletoNaConversa() async throws {
        let resultado = try await rodar([["Read", ["file_path": "@CASA/fora.txt"]], ["Bash", ["command": "ls -la", "description": "listar"]]], conversa: true)
        let titulos = resultado.novidades.compactMap { if case .ferramenta(_, let titulo) = $0 { titulo } else { nil } }
        #expect(titulos.contains { $0.hasPrefix("Read ") && $0.hasSuffix("/fora.txt") })
        #expect(titulos.contains("ls -la"))
        #expect(resultado.pedidos.count == 1)
    }
}
