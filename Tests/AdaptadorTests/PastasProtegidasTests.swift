import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

/// O que o app guarda no Mac fica fora do alcance do assistente e das tarefas, e só você lê.
@Suite struct PastasProtegidasTests {
    private let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)

    private func negado(_ acao: Acao) -> Bool {
        if case .negar = politica.avaliar(acao, pasta: URL(fileURLWithPath: NSHomeDirectory())) { true } else { false }
    }

    /// `novo.json` não existe: um arquivo que o app ganhar amanhã já nasce protegido.
    @Test(arguments: [
        "config.json", "estado.json", "aprovacoes.json", "rotinas.json", "iniciativa.json", "chats/x.json", "conhecimento/indice.db",
        "conhecimento/MEMORIA.md", "conhecimento/SOUL.md", "conhecimento/historico/SOUL/v1.md", "conhecimento/consolidador.json",
        "conhecimento/pendencias.json", "conhecimento/diario.json", "conhecimento/projetos/dono/repo.md", "conhecimento/MEMORIA.procedencia.json",
        "conhecimento/feed.json", "codex/auth.json", "adaptador.log", "chat.log", "assistente.log", "personalidade.log", "codex.log", "adaptador/package.json",
        "modelos/e5-small/x", "bin/memoria", "novo.json", ".rotinas.json.123", "",
    ])
    func nadaDoAppEhLidoNemMudado(_ nome: String) {
        let caminho = PastasProtegidas.doApp + "/" + nome
        for acao in [Acao.leitura(caminho: caminho), .edicao(caminho: caminho), .lixeira(caminho: caminho), .comando("cat '\(caminho)'")] {
            #expect(negado(acao), "\(acao)")
        }
    }

    /// Req 3.1, 3.2: os quatro caminhos novos de alma, memória, histórico e consolidador estão explícitos nas listas de leitura protegida e escrita negada.
    @Test func almaEMemoriaEstaoExplicitamenteNasDuasListasProtegidas() {
        let esperados = [
            PastasProtegidas.doApp + "/conhecimento/MEMORIA.md",
            PastasProtegidas.doApp + "/conhecimento/SOUL.md",
            PastasProtegidas.doApp + "/conhecimento/historico",
            PastasProtegidas.doApp + "/conhecimento/consolidador.json",
        ]
        for caminho in esperados {
            #expect(PastasProtegidas.lista.contains(caminho), "faltou na lista protegida: \(caminho)")
            #expect(PastasProtegidas.semEscrita.contains(caminho), "faltou na lista semEscrita: \(caminho)")
        }
    }

    /// Req 17.1: os quatro caminhos novos de pendências, diário, memórias de projeto e procedência estão explícitos nas listas protegidas.
    @Test func memoriaQueEvoluiEstaExplicitamenteNasDuasListasProtegidas() {
        let esperados = [
            PastasProtegidas.doApp + "/conhecimento/pendencias.json",
            PastasProtegidas.doApp + "/conhecimento/diario.json",
            PastasProtegidas.doApp + "/conhecimento/projetos",
            PastasProtegidas.doApp + "/conhecimento/MEMORIA.procedencia.json",
        ]
        for caminho in esperados {
            #expect(PastasProtegidas.lista.contains(caminho), "faltou na lista protegida: \(caminho)")
            #expect(PastasProtegidas.semEscrita.contains(caminho), "faltou na lista semEscrita: \(caminho)")
        }
    }

    /// Feed, Req 7.8: o que você achou de cada Item não é lido nem mudado pelo assistente e pelas tarefas.
    @Test func oFeedEstaExplicitamenteNasDuasListasProtegidas() {
        let caminho = PastasProtegidas.doApp + "/conhecimento/feed.json"
        #expect(PastasProtegidas.lista.contains(caminho) && PastasProtegidas.semEscrita.contains(caminho))
        #expect(Configuracao().arquivoDoFeed.arquivo == ConhecimentoLocal.feed.arquivo)
        #expect(ConhecimentoLocal.feed.arquivo.path.hasSuffix("/conhecimento/feed.json"))
    }

    /// O que ele viu na sua tela não é lido nem mudado pelo assistente e pelas tarefas, e só você abre o arquivo.
    @Test func oDiarioDaTelaEstaProtegidoEVoltaIgual() throws {
        let caminho = PastasProtegidas.doApp + "/conhecimento/tela.json"
        #expect(PastasProtegidas.lista.contains(caminho) && PastasProtegidas.semEscrita.contains(caminho))
        #expect(ConhecimentoLocal.tela.arquivo.path.hasSuffix("/conhecimento/tela.json"))

        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("tela-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = TelaEmArquivo(arquivo: pasta.appendingPathComponent("tela.json"))
        #expect(try arquivo.carregar() == DiarioDaTela())
        var diario = DiarioDaTela()
        diario.ligar(true)
        let janela = JanelaDaFrente(id: 1, app: "Xcode", pacote: "com.apple.dt.Xcode", titulo: "Título que não fica")
        diario.anotar(LeituraDaTela(atividade: .programando, assunto: "App", resumo: "Escreve.", travada: true), em: janela, intervalo: 60, agora: Date(timeIntervalSince1970: 1_800_000_000))
        try arquivo.salvar(diario)
        #expect(try arquivo.carregar() == diario)
        #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)
        #expect(try !String(contentsOf: arquivo.arquivo, encoding: .utf8).contains("Título"))
        try Data("{estragado".utf8).write(to: arquivo.arquivo)
        #expect(throws: (any Error).self) { try arquivo.carregar() }
    }

    /// Onde o app grava e o que as listas fecham são o mesmo lugar.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AGENTE_PASTA"] == nil)) func aPastaDoAppEhADaLista() {
        #expect(Configuracao.pasta.path == NSHomeDirectory() + PastasProtegidas.doApp.dropFirst())
        #expect(ConhecimentoLocal.pasta.path.hasPrefix(Configuracao.pasta.path + "/"))
        #expect(PastasProtegidas.lista.contains(PastasProtegidas.doApp) && PastasProtegidas.semEscrita.contains(PastasProtegidas.doApp))
    }

    /// Quem troca o app troca as travas dele.
    @Test func oProprioAppNaoMuda() {
        let app = "/Applications/AgenteProativo.app"
        #expect(PastasProtegidas.pacote(URL(fileURLWithPath: app)) == [app])
        #expect(PastasProtegidas.pacote(URL(fileURLWithPath: "/usr/local/bin")).isEmpty)
        let politica = PoliticaDoAssistente(protegidas: [], semEscrita: PastasProtegidas.pacote(URL(fileURLWithPath: app)))
        guard case .negar = politica.avaliar(.edicao(caminho: app + "/Contents/Info.plist"), pasta: URL(fileURLWithPath: "/tmp")) else {
            Issue.record("o app devia ser intocável")
            return
        }
    }

    /// Um arquivo que uma versão antiga deixou aberto fecha na gravação seguinte.
    @Test func oQueElaGravaSoVoceLe() throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("so-seu-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let estado = pasta.appendingPathComponent("estado.json"), log = pasta.appendingPathComponent("chat.log")
        for antigo in [estado, log] {
            #expect(FileManager.default.createFile(atPath: antigo.path, contents: Data("antes".utf8), attributes: [.posixPermissions: 0o644]))
        }
        let chat = Chat(id: UUID(), criado: .now)
        try MemoriaEmArquivo(arquivo: estado).salvar(Estado())
        try ChatsEmArquivo(pasta: pasta.appendingPathComponent("chats")).salvar(chat)
        let saida = try #require(ConexaoJSONRPC.abrirLog(log))
        try saida.write(contentsOf: Data("depois".utf8))
        try saida.close()

        #expect(try String(contentsOf: log, encoding: .utf8) == "depois")
        for arquivo in [estado, log, pasta.appendingPathComponent("chats/\(chat.id.uuidString).json")] {
            #expect(try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int == 0o600, "\(arquivo.lastPathComponent)")
        }
    }

    /// O macOS não diz antes se uma pasta está liberada: só dá para saber olhando.
    @Test func dizQuePastasDaParaLer() throws {
        let casa = FileManager.default.temporaryDirectory.appendingPathComponent("casa-\(UUID().uuidString)")
        let mesa = casa.appendingPathComponent("Desktop")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mesa.path)
            try? FileManager.default.removeItem(at: casa)
        }
        for pasta in [mesa, casa.appendingPathComponent("Downloads")] { try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true) }
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: mesa.path)

        let pastas = PermissoesDoMac.pastas(casa: casa)
        #expect(pastas.map(\.nome) == ["Downloads", "Mesa", "Documentos"])
        #expect(pastas.map(\.situacao) == [.liberada, .negada, .ausente])
    }
}
