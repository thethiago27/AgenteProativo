import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct PerfilInfraTests {
    private func pastaNova() throws -> URL {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("perfil-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta.resolvingSymlinksInPath()
    }

    private func permissao(_ arquivo: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int
    }

    @Test func trazOPerfilAceitoUmaVezEGuardaSoParaVoce() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let arquivo = PerfilEmArquivo(pasta: pasta)
        #expect(try arquivo.carregar().itens.isEmpty)

        try "# Perfil de trabalho\n\n- Usa Swift Testing [1]\n- Commits em português\n\n## Fontes\n\n[1] /Users/eu/CLAUDE.md\n"
            .write(to: arquivo.antigo, atomically: true, encoding: .utf8)
        let trazido = try arquivo.carregar()
        #expect(trazido.itens.map(\.texto) == ["Usa Swift Testing", "Commits em português"])
        #expect(trazido.itens.allSatisfy { $0.categoria == .trabalho && $0.origem == .destilado })
        #expect(try permissao(arquivo.arquivo) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: arquivo.antigo.path))
        #expect(FileManager.default.fileExists(atPath: arquivo.importado.path))

        // Um `perfil.md` que apareça depois não passa por cima do que você já tem.
        try "- outro".write(to: arquivo.antigo, atomically: true, encoding: .utf8)
        var perfil = try arquivo.carregar()
        #expect(perfil.itens.map(\.texto) == ["Usa Swift Testing", "Commits em português"])

        perfil.itens.append(Perfil.Item(categoria: .gostos, texto: "Café", origem: .voce, criado: .now))
        try arquivo.salvar(perfil)
        #expect(try arquivo.carregar() == perfil)
        #expect(try permissao(arquivo.arquivo) == 0o600)
        // Nenhum temporário fica para trás.
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path).sorted() == ["perfil.importado.md", "perfil.json", "perfil.md"])

        try arquivo.apagar()
        #expect(try FileManager.default.contentsOfDirectory(atPath: pasta.path).isEmpty)
        #expect(try arquivo.carregar().itens.isEmpty)
    }

    @Test func soOTrabalhoEntraNoIndice() async throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        let arquivo = PerfilEmArquivo(pasta: casa.appendingPathComponent("conhecimento"))
        try arquivo.salvar(Perfil(itens: [
            Perfil.Item(categoria: .pessoas, texto: "A Ana é a sócia", origem: .voce, criado: .now),
            Perfil.Item(categoria: .trabalho, texto: "Prefere mudanças pequenas", origem: .voce, criado: .now),
        ]))

        let fonte = FonteDeNotas(projetos: ProjetosLocais(casa: casa, ignorarTemporarios: false), perfil: arquivo)
        var documentos: [Documento] = []
        for origem in try await fonte.origens() { documentos += try await fonte.documentos(de: origem) }
        #expect(documentos.map(\.titulo) == ["Perfil de trabalho"])
        #expect(documentos.first?.tipo == .estilo)
        #expect(documentos.first?.texto == "- Prefere mudanças pequenas")

        // Sem nada de trabalho, o perfil some do índice.
        try arquivo.salvar(Perfil(itens: [Perfil.Item(categoria: .pessoas, texto: "Bia", origem: .voce, criado: .now)]))
        var depois: [Documento] = []
        for origem in try await fonte.origens() { depois += try await fonte.documentos(de: origem) }
        #expect(depois.isEmpty)
    }
}
