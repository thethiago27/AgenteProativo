import Aplicacao
import Dominio
import Foundation
import Testing
@testable import Infra

@Suite struct PerfilInfraTests {
    private func pastaNova() throws -> URL {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("memoria-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta.resolvingSymlinksInPath()
    }

    private func permissao(_ arquivo: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int
    }

    /// Req 1.1, 1.2, 2.1, 2.6: cria SOUL.md e MEMORIA.md a partir do ModeloInicial com 0600.
    @Test func criaDoModeloInicialComPermissao0600() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }

        let memoria = MemoriaEmMarkdown(pasta: pasta)
        let alma = AlmaEmArquivo(pasta: pasta)

        let docMemoria = try memoria.carregar()
        let docAlma = try alma.carregar()
        #expect(docMemoria.texto == ModeloInicial.memoria)
        #expect(docAlma.texto == ModeloInicial.alma)
        #expect(try permissao(memoria.arquivo) == 0o600)
        #expect(try permissao(alma.arquivo) == 0o600)
    }

    /// Req 2.2, 2.3, 2.4: migra perfil.json (destilado -> "Trabalho, das suas notas") e renomeia para perfil.importado.json.
    @Test func migraPerfilJSONERenomeia() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }

        let legado = Perfil(itens: [
            Perfil.Item(categoria: .gostos, texto: "Café sem açúcar", origem: .voce, criado: .now),
            Perfil.Item(categoria: .trabalho, texto: "Escreve testes primeiro", origem: .voce, criado: .now),
            Perfil.Item(categoria: .trabalho, texto: "Usa Swift Testing", origem: .destilado, criado: .now),
        ])
        let arquivo = MemoriaEmMarkdown(pasta: pasta)
        try JSONEncoder().encode(legado).write(to: arquivo.legadoJSON)

        let carregado = try arquivo.carregar()
        #expect(carregado.topicos(da: "Gostos").map(\.texto) == ["Café sem açúcar"])
        #expect(carregado.topicos(da: ModeloInicial.secaoTrabalho).map(\.texto) == ["Escreve testes primeiro"])
        #expect(carregado.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Usa Swift Testing"])
        #expect(try permissao(arquivo.arquivo) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: arquivo.legadoJSON.path))
        #expect(FileManager.default.fileExists(atPath: arquivo.importadoJSON.path))
    }

    /// Req 2.5: migra perfil.md antigo para "Trabalho, das suas notas" e renomeia para perfil.importado.md.
    @Test func migraPerfilMDAntigoERenomeia() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }

        let arquivo = MemoriaEmMarkdown(pasta: pasta)
        try "# Perfil de trabalho\n\n- Usa Swift Testing [1]\n- Commits em português\n\n## Fontes\n\n[1] /Users/eu/CLAUDE.md\n"
            .write(to: arquivo.legadoMD, atomically: true, encoding: .utf8)

        let trazido = try arquivo.carregar()
        #expect(trazido.topicos(da: ModeloInicial.secaoNotas).map(\.texto) == ["Usa Swift Testing", "Commits em português"])
        #expect(try permissao(arquivo.arquivo) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: arquivo.legadoMD.path))
        #expect(FileManager.default.fileExists(atPath: arquivo.importadoMD.path))
    }

    /// Req 5.2, 5.3: salvar(_:seAindaFor:) grava quando disco igual e recusa (ConflitoDeArquivo) quando disco mudou.
    @Test func recusaSalvarQuandoDiscoMudou() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }

        for armazenamento in [MemoriaEmMarkdown(pasta: pasta) as any ArquivoDeDocumento, AlmaEmArquivo(pasta: pasta)] {
            let inicial = try armazenamento.carregar()
            let editado = DocumentoMarkdown(inicial.texto + "\n- Linha nova\n")
            try armazenamento.salvar(editado, seAindaFor: inicial.texto)
            #expect(try armazenamento.carregar() == editado)

            // Tenta salvar usando a versão antiga como `esperado`: deve lançar conflito sem sobrescrever.
            let conflitante = DocumentoMarkdown(inicial.texto + "\n- Conflito\n")
            #expect(throws: ConflitoDeArquivo.self) {
                try armazenamento.salvar(conflitante, seAindaFor: inicial.texto)
            }
            #expect(try armazenamento.carregar() == editado)
        }
    }

    /// Req 10.4: FonteDeNotas indexa só os tópicos das Seções de trabalho com tipo `.estilo` e título "Perfil de trabalho".
    @Test func soOTrabalhoEntraNoIndice() async throws {
        let casa = try pastaNova()
        defer { try? FileManager.default.removeItem(at: casa) }
        let memoria = MemoriaEmMarkdown(pasta: casa.appendingPathComponent("conhecimento"))
        try memoria.salvar(DocumentoMarkdown("""
            ## Fatos
            - Mora em Cuiabá

            ## Pessoas importantes
            - A Ana é a sócia

            ## Trabalho
            - Prefere mudanças pequenas

            ## Trabalho, das suas notas
            - Usa Swift Testing
            """))
        // SOUL.md na mesma pasta não entra no índice.
        _ = try AlmaEmArquivo(pasta: casa.appendingPathComponent("conhecimento")).carregar()

        let fonte = FonteDeNotas(projetos: ProjetosLocais(casa: casa, ignorarTemporarios: false), memoria: memoria)
        var documentos: [Documento] = []
        let origens = try await fonte.origens()
        for origem in origens { documentos += try await fonte.documentos(de: origem) }
        // Com outro teto, quem já estava no índice entra de novo.
        #expect(origens.map(\.assinatura).allSatisfy { $0.hasSuffix("-\(DocumentoMarkdown.maximoParaTarefa)") })
        #expect(documentos.map(\.titulo) == ["Perfil de trabalho"])
        #expect(documentos.first?.tipo == .estilo)
        #expect(documentos.first?.texto == "- Prefere mudanças pequenas\n- Usa Swift Testing")
        #expect(documentos.first?.texto.contains("Ana") == false && documentos.first?.texto.contains("Cuiabá") == false)

        // Sem nada de trabalho, some do índice.
        try memoria.salvar(DocumentoMarkdown("## Pessoas importantes\n- Bia\n"))
        var depois: [Documento] = []
        for origem in try await fonte.origens() { depois += try await fonte.documentos(de: origem) }
        #expect(depois.isEmpty)
    }
}
