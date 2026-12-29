import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Aplicacao
@testable import Dominio
@testable import Infra

@Suite struct CapasEmDiscoTests {
    private func comPasta(_ corpo: (CapasEmDisco) throws -> Void) throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("capas-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        try corpo(CapasEmDisco(pasta: pasta))
    }

    /// Uma imagem de uma cor só, com um lugar nos metadados. Sem `cor`, é transparente.
    private static func imagem(_ largura: Int, _ altura: Int, _ tipo: UTType = .png, cor: CGColor? = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)) throws -> Data {
        let folha = try #require(CGContext(
            data: nil, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        if let cor {
            folha.setFillColor(cor)
            folha.fill(CGRect(x: 0, y: 0, width: largura, height: altura))
        }
        let saida = NSMutableData()
        let destino = try #require(CGImageDestinationCreateWithData(saida, tipo.identifier as CFString, 1, nil))
        let lugar = [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 23.5, kCGImagePropertyGPSLatitudeRef: "S"]] as CFDictionary
        CGImageDestinationAddImage(destino, try #require(folha.makeImage()), lugar)
        #expect(CGImageDestinationFinalize(destino))
        return saida as Data
    }

    private static func medidas(_ dados: Data) throws -> [CFString: Any] {
        let fonte = try #require(CGImageSourceCreateWithData(dados as CFData, nil))
        #expect(CGImageSourceGetType(fonte) as String? == UTType.jpeg.identifier)
        return try #require(CGImageSourceCopyPropertiesAtIndex(fonte, 0, nil) as? [CFString: Any])
    }

    @Test func aCapaFicaMenorSemMetadadosESoVoceLe() throws {
        try comPasta { disco in
            let id = UUID()
            let original = try Self.imagem(2_560, 1_280, .jpeg)
            #expect(try Self.medidas(original)[kCGImagePropertyGPSDictionary] != nil)
            guard case .arquivo(let arquivo) = try disco.guardar(original, de: id) else { Issue.record("sem capa"); return }
            let medidas = try Self.medidas(Data(contentsOf: arquivo))
            #expect(medidas[kCGImagePropertyPixelWidth] as? Int == 1_456 && medidas[kCGImagePropertyPixelHeight] as? Int == 728)
            #expect(medidas[kCGImagePropertyGPSDictionary] == nil)
            #expect(try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int == 0o600)
            // Igual a quem abre o app depois.
            #expect(CapasEmDisco(pasta: disco.pasta).ler() == [id: .arquivo(arquivo)])
            disco.apagar(id)
            #expect(disco.ler().isEmpty && !FileManager.default.fileExists(atPath: arquivo.path))
        }
    }

    @Test func umaPequenaNaoCresceEOTransparenteFicaBranco() throws {
        let capa = try #require(CapasEmDisco.redesenhar(Self.imagem(600, 315, cor: nil)))
        let fonte = try #require(CGImageSourceCreateWithData(capa as CFData, nil))
        let imagem = try #require(CGImageSourceCreateImageAtIndex(fonte, 0, nil))
        #expect(imagem.width == 600 && imagem.height == 315)
        var ponto = [UInt8](repeating: 0, count: 4)
        let folha = CGContext(
            data: &ponto, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
        folha?.draw(imagem, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(ponto[0] > 250 && ponto[1] > 250 && ponto[2] > 250)
    }

    @Test func oQueNaoServeDeCapaFicaMarcadoParaNaoProcurarDeNovo() throws {
        // Um PNG que diz ter 30.000 × 30.000 pontos: abrir de verdade tomaria gigabytes.
        var gigante = try Self.imagem(400, 400)
        gigante.replaceSubrange(16..<24, with: [0, 0, 0x75, 0x30, 0, 0, 0x75, 0x30])
        let casos: [Data?] = try [
            nil, Data(), Data("<html>não é imagem</html>".utf8), Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="900" height="600"/>"#.utf8),
            Self.imagem(1, 1), Self.imagem(299, 299), Self.imagem(1_200, 90), gigante,
        ]
        try comPasta { disco in
            for (posicao, caso) in casos.enumerated() {
                let id = UUID()
                let capa = try disco.guardar(caso, de: id)
                #expect(capa == .nenhuma, "caso \(posicao)")
                #expect(disco.ler()[id] == .nenhuma, "caso \(posicao)")
            }
        }
    }

    /// Com a internet de verdade, do endereço de um Item até o arquivo. Rode com `AGENTE_REDE=1`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["AGENTE_REDE"] != nil, "Defina AGENTE_REDE"))
    func buscaUmaCapaDeVerdade() async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("capas-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }
        let item = ItemDoFeed(
            tipo: .achado, titulo: "Swift", resumo: "x", porque: "x", temas: ["Swift"], link: "https://github.com/swiftlang/swift", chegou: .now, curadoria: UUID()
        )
        let capas = Capas(leitor: LeitorHTTP(), arquivo: CapasEmDisco(pasta: pasta))
        await capas.acompanhar(Feed(ligado: true, itens: [item]))
        await capas.terminar()
        guard case .arquivo(let arquivo) = CapasEmDisco(pasta: pasta).ler()[item.id] else { Issue.record("sem capa"); return }
        #expect(try Self.medidas(Data(contentsOf: arquivo))[kCGImagePropertyPixelWidth] as? Int ?? 0 >= CapasEmDisco.larguraMinima)
    }

    @Test func outrosArquivosDaPastaNaoViramCapa() throws {
        try comPasta { disco in
            #expect(disco.ler().isEmpty)
            try FileManager.default.createDirectory(at: disco.pasta, withIntermediateDirectories: true)
            for nome in [".DS_Store", "foto.jpg", "\(UUID().uuidString).png"] { try Data([1]).write(to: disco.pasta.appendingPathComponent(nome)) }
            #expect(disco.ler().isEmpty)
        }
    }
}
