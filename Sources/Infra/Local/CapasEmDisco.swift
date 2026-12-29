import Aplicacao
import Dominio
import Foundation
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

/// `conhecimento/capas-do-feed`: um `.jpg` por Item, ou um `.sem` vazio quando a página não tem capa.
///
/// A imagem que veio do site nunca vai para o disco: ela é desenhada de novo, menor e sem os metadados.
public struct CapasEmDisco: ArquivoDeCapas {
    /// A largura do cartão numa tela Retina.
    static let lado = 1_456
    /// Menor que isto é um ícone ou um pixel de rastreio.
    static let larguraMinima = 300
    static let alturaMinima = 150
    /// Um arquivo pequeno pode se abrir numa imagem enorme.
    static let maximoDePixels = 60_000_000

    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public func ler() -> [ItemDoFeed.ID: CapaDoFeed] {
        let arquivos = (try? FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)) ?? []
        return arquivos.reduce(into: [:]) { capas, arquivo in
            guard let id = UUID(uuidString: arquivo.deletingPathExtension().lastPathComponent) else { return }
            switch arquivo.pathExtension {
            case "jpg": capas[id] = .arquivo(self.arquivo(id, "jpg"))
            case "sem": if capas[id] == nil { capas[id] = .nenhuma }
            default: break
            }
        }
    }

    public func guardar(_ imagem: Data?, de id: ItemDoFeed.ID) throws -> CapaDoFeed {
        guard let capa = imagem.flatMap(Self.redesenhar) else {
            try ArquivoSoSeu.gravar(Data(), em: arquivo(id, "sem"))
            return .nenhuma
        }
        let destino = arquivo(id, "jpg")
        try ArquivoSoSeu.gravar(capa, em: destino)
        return .arquivo(destino)
    }

    public func apagar(_ id: ItemDoFeed.ID) {
        for tipo in ["jpg", "sem"] { try? FileManager.default.removeItem(at: arquivo(id, tipo)) }
    }

    private func arquivo(_ id: ItemDoFeed.ID, _ tipo: String) -> URL { pasta.appendingPathComponent("\(id.uuidString).\(tipo)") }

    /// Nulo quando não é uma imagem que sirva de capa.
    static func redesenhar(_ dados: Data) -> Data? {
        #if canImport(ImageIO)
        guard let fonte = CGImageSourceCreateWithData(dados as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let medidas = CGImageSourceCopyPropertiesAtIndex(fonte, 0, nil) as? [CFString: Any],
              let largura = medidas[kCGImagePropertyPixelWidth] as? Int, let altura = medidas[kCGImagePropertyPixelHeight] as? Int,
              largura >= larguraMinima, altura >= alturaMinima, largura <= maximoDePixels / altura,
              let menor = CGImageSourceCreateThumbnailAtIndex(fonte, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: lado,
              ] as CFDictionary),
              let espaco = CGColorSpace(name: CGColorSpace.sRGB),
              let folha = CGContext(
                  data: nil, width: menor.width, height: menor.height, bitsPerComponent: 8, bytesPerRow: 0, space: espaco,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        // Um JPEG não tem transparência, e sem isto o fundo sairia preto.
        let inteira = CGRect(x: 0, y: 0, width: menor.width, height: menor.height)
        folha.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        folha.fill(inteira)
        folha.draw(menor, in: inteira)
        let saida = NSMutableData()
        guard let pronta = folha.makeImage(), let destino = CGImageDestinationCreateWithData(saida, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destino, pronta, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(destino) ? saida as Data : nil
        #else
        return nil
        #endif
    }
}
