import Aplicacao
import Dominio
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Leva os Episódios do Diário (`diario.json`) para o índice.
///
/// Episódios pessoais entram como `.episodioPessoal` no escopo `pessoal`, e os outros como `.episodio`.
/// Um Episódio apagado sai do índice na passada seguinte (`guarda` é falso por padrão).
public struct FonteDoDiario: FonteDeConhecimento {
    public let nome = "diario"
    private let arquivo: DiarioEmArquivo

    public init(arquivo: DiarioEmArquivo) { self.arquivo = arquivo }

    public func origens() async throws -> [Origem] {
        let episodios = try arquivo.carregar()
        return episodios.itens.map { episodio in
            Origem(id: Self.id(de: episodio), assinatura: Self.assinatura(de: episodio))
        }
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        let episodios = try arquivo.carregar()
        guard let episodio = episodios.itens.first(where: { Self.id(de: $0) == origem.id }) else { return [] }
        return [episodio.documento]
    }

    static func id(de episodio: Episodio) -> String { "diario:\(episodio.id.uuidString)" }

    private static func assinatura(de episodio: Episodio) -> String {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.sortedKeys]
        let dados = (try? codificador.encode(episodio)) ?? Data(episodio.titulo.utf8)
        #if canImport(CryptoKit)
        return SHA256.hash(data: dados).map { String(format: "%02x", $0) }.joined()
        #else
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in dados {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(format: "%016llx-%d", hash, dados.count)
        #endif
    }
}
