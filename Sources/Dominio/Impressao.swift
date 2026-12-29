import Foundation
import CryptoKit

public enum FormaCanonica {
    private struct Documento: Encodable {
        let versao: Int
        let fatos: FatosDaLeitura
    }

    /// O discriminador de FatosDaLeitura faz parte do JSON. As coleções
    /// já vêm ordenadas do domínio, exceto sequências como linhas de texto.
    public static func json(_ fatos: FatosDaLeitura, versao: Int) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "+Inf", negativeInfinity: "-Inf", nan: "NaN"
        )
        do {
            return String(decoding: try encoder.encode(Documento(versao: versao, fatos: fatos)), as: UTF8.self)
        } catch {
            preconditionFailure("Fatos não representáveis em JSON: \(error)")
        }
    }
}

public enum Impressao {
    public static func de(_ fatos: FatosDaLeitura, versao: Int) -> String {
        hash(FormaCanonica.json(fatos, versao: versao))
    }

    public static func hash(_ texto: String) -> String {
        SHA256.hash(data: Data(texto.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
