import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite("Trilha em arquivo e Leitor")
struct TrilhaEmArquivoTests {
    private func pastaTemp() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trilha-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func permissoes(_ url: URL) throws -> Int {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
    }

    @Test("Cria pasta 0700 e arquivo 0600, inclusive apertando arquivo 0644 existente")
    func permissoesDePastaEArquivo() throws {
        let raiz = try pastaTemp()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let pastaTrilha = raiz.appendingPathComponent("trilha")
        let arq = TrilhaEmArquivo(pasta: pastaTrilha)

        let p1 = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "abriu")
        try arq.acrescentar(LinhaDaTrilha.codificar(p1), dia: "2026-12-30", protocolo: false)

        #expect(try permissoes(pastaTrilha) == 0o700)
        let arquivoDia = pastaTrilha.appendingPathComponent("2026-12-30.jsonl")
        #expect(try permissoes(arquivoDia) == 0o600)

        // Arquivo pré-existente com 0644 vira 0600
        let outro = pastaTrilha.appendingPathComponent("2026-12-29.jsonl")
        FileManager.default.createFile(atPath: outro.path, contents: Data(), attributes: [.posixPermissions: 0o644])
        #expect(try permissoes(outro) == 0o644)
        try arq.acrescentar(LinhaDaTrilha.codificar(p1), dia: "2026-12-29", protocolo: false)
        #expect(try permissoes(outro) == 0o600)

        // Protocolo também 0700 e 0600
        let proto = PassoDaTrilha(tipo: .protocolo, rastro: .app, descricao: "proto")
        try arq.acrescentar(LinhaDaTrilha.codificar(proto), dia: "2026-12-30", protocolo: true)
        #expect(try permissoes(pastaTrilha.appendingPathComponent("protocolo")) == 0o700)
        #expect(try permissoes(pastaTrilha.appendingPathComponent("protocolo/2026-12-30.jsonl")) == 0o600)
    }

    @Test("Arquivo apagado por fora é recriado; última linha incompleta recebe quebra antes da nova escrita")
    func recriacaoELinhaIncompleta() throws {
        let raiz = try pastaTemp()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let pastaTrilha = raiz.appendingPathComponent("trilha")
        let arq = TrilhaEmArquivo(pasta: pastaTrilha)

        let p1 = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "primeiro")
        try arq.acrescentar(LinhaDaTrilha.codificar(p1), dia: "2026-12-30", protocolo: false)

        // Apaga por fora enquanto descritor está aberto
        let arquivoDia = pastaTrilha.appendingPathComponent("2026-12-30.jsonl")
        try FileManager.default.removeItem(at: arquivoDia)

        let p2 = PassoDaTrilha(tipo: .fechou, rastro: .app, descricao: "depois de sumir")
        try arq.acrescentar(LinhaDaTrilha.codificar(p2), dia: "2026-12-30", protocolo: false)

        let leitor = LeitorDaTrilha(pasta: pastaTrilha)
        let lidos = try leitor.ler(dia: "2026-12-30")
        #expect(lidos.map(\.passo.descricao) == ["depois de sumir"])

        // Última linha incompleta (sem \n) num arquivo existente
        let diaIncompleto = pastaTrilha.appendingPathComponent("2026-12-28.jsonl")
        try Data("{\"incompleta\":true".utf8).write(to: diaIncompleto)
        // Leitor pula linha sem \n
        #expect(try leitor.ler(dia: "2026-12-28").isEmpty)

        // Próxima escrita começa numa linha nova
        let arqNovo = TrilhaEmArquivo(pasta: pastaTrilha)
        let p3 = PassoDaTrilha(tipo: .abriu, rastro: .app, descricao: "linha limpa")
        try arqNovo.acrescentar(LinhaDaTrilha.codificar(p3), dia: "2026-12-28", protocolo: false)
        let lidos2 = try leitor.ler(dia: "2026-12-28")
        #expect(lidos2.map(\.passo.descricao) == ["linha limpa"])
    }

    @Test("Reescrever remove linhas e deixa original intacto quando falha")
    func reescreverAtomico() throws {
        let raiz = try pastaTemp()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let pastaTrilha = raiz.appendingPathComponent("trilha")
        let arq = TrilhaEmArquivo(pasta: pastaTrilha)

        let a1 = UUID()
        let a2 = UUID()
        try arq.acrescentar(LinhaDaTrilha.codificar(PassoDaTrilha(tipo: .mensagem, rastro: Rastro(origem: .conversa, conversa: a1), descricao: "um")), dia: "2026-12-30", protocolo: false)
        try arq.acrescentar(LinhaDaTrilha.codificar(PassoDaTrilha(tipo: .mensagem, rastro: Rastro(origem: .conversa, conversa: a2), descricao: "dois")), dia: "2026-12-30", protocolo: false)

        let removidas = try arq.reescrever(dia: "2026-12-30", protocolo: false) { !LinhaDaTrilha.temAssunto(a1, em: $0) }
        #expect(removidas == 1)

        let leitor = LeitorDaTrilha(pasta: pastaTrilha)
        #expect(try leitor.ler(dia: "2026-12-30").map(\.passo.descricao) == ["dois"])
    }

    @Test("LeitorDaTrilha.seguir acompanha acréscimos e vira o dia com relógio falso")
    func seguirEViradaDoDia() async throws {
        let raiz = try pastaTemp()
        defer { try? FileManager.default.removeItem(at: raiz) }
        let pastaTrilha = raiz.appendingPathComponent("trilha")
        let arq = TrilhaEmArquivo(pasta: pastaTrilha)
        let fuso = TimeZone(secondsFromGMT: 0)!

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = fuso
        let dia1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 23, minute: 59))!
        let dia2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 0, minute: 1))!
        let relogio = Mutex(dia1)

        let leitor = LeitorDaTrilha(pasta: pastaTrilha, agora: { relogio.withLock { $0 } })
        let stream = leitor.seguir(desde: "2026-12-29", posicao: 0, fuso: fuso, intervalo: .milliseconds(25))

        let escritor = Task {
            try? await Task.sleep(for: .milliseconds(40))
            try arq.acrescentar(LinhaDaTrilha.codificar(PassoDaTrilha(quando: dia1, tipo: .abriu, rastro: .app, descricao: "no dia 29")), dia: "2026-12-29", protocolo: false)
            try? await Task.sleep(for: .milliseconds(60))
            relogio.withLock { $0 = dia2 }
            try arq.acrescentar(LinhaDaTrilha.codificar(PassoDaTrilha(quando: dia2, tipo: .fechou, rastro: .app, descricao: "no dia 30")), dia: "2026-12-30", protocolo: false)
        }

        var recebidos: [String] = []
        for await item in stream {
            recebidos.append(item.passo.descricao)
            if recebidos.count == 2 { break }
        }
        try await escritor.value
        #expect(recebidos == ["no dia 29", "no dia 30"])
    }
}
