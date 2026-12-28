import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct IniciativaInfraTests {
    private func pastaNova() throws -> URL {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("iniciativa-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta
    }

    @Test func guardaSoParaVoceEUmArquivoEstragadoNaoViraMemoriaVazia() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = IniciativaEmArquivo(arquivo: pasta.appendingPathComponent("iniciativa.json"))
        #expect(try arquivo.carregar() == MemoriaDaIniciativa())
        var memoria = MemoriaDaIniciativa()
        memoria.ligada = true
        memoria.conhecidas = ["agenda:1"]
        memoria.chamou(Chamada(conversa: UUID(), titulo: "Preparei", resumo: "r", quando: Date(timeIntervalSince1970: 1_800_000_000)))
        try arquivo.salvar(memoria)
        #expect(try arquivo.carregar() == memoria)
        #expect(try FileManager.default.attributesOfItem(atPath: arquivo.arquivo.path)[.posixPermissions] as? Int == 0o600)
        try Data("{".utf8).write(to: arquivo.arquivo)
        #expect(throws: (any Error).self) { try arquivo.carregar() }
    }

    @Test func oAssistenteNaoAlcancaOArquivo() {
        let caminho = "~/Library/Application Support/AgenteProativo/iniciativa.json"
        let politica = PoliticaDoAssistente(protegidas: PastasProtegidas.lista, semEscrita: PastasProtegidas.semEscrita)
        for acao in [Acao.leitura(caminho: caminho), .edicao(caminho: caminho), .comando("cat '\(caminho)'"), .lixeira(caminho: caminho)] {
            guard case .negar = politica.avaliar(acao, pasta: URL(fileURLWithPath: NSHomeDirectory())) else { Issue.record("\(acao) devia ser negado"); continue }
        }
    }

    @Test func soListaOQueChegouHaPouco() throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        let novos = ArquivosNovos(casa: casa)
        // Sem nenhuma das pastas, é uma falha, e não um "nada chegou".
        #expect(throws: (any Error).self) { try novos.desde(.distantPast) }
        let downloads = casa.appendingPathComponent("Downloads"), mesa = casa.appendingPathComponent("Desktop")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let antes = Date.now.addingTimeInterval(-60)
        for nome in ["boleto.pdf", ".escondido", "filme.mp4.crdownload", "outro.PART"] { try Data().write(to: downloads.appendingPathComponent(nome)) }
        #expect(try novos.desde(antes) == [ArquivoNovo(nome: "boleto.pdf", pasta: "Downloads")])
        #expect(try novos.desde(.now.addingTimeInterval(60)).isEmpty)

        // O que importa é quando ele chegou, e não quando foi feito. Dentro de uma pasta nova, ninguém olha.
        try FileManager.default.createDirectory(at: mesa.appendingPathComponent("projeto"), withIntermediateDirectories: true)
        try Data().write(to: mesa.appendingPathComponent("projeto/dentro.txt"))
        let antigo = casa.appendingPathComponent("foto.jpg")
        try Data().write(to: antigo)
        try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: 0), .modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: antigo.path)
        try FileManager.default.moveItem(at: antigo, to: mesa.appendingPathComponent("foto.jpg"))
        #expect(try Set(novos.desde(antes).filter { $0.pasta == "Mesa" }.map(\.nome)) == ["projeto", "foto.jpg"])
    }
}
