#if canImport(CoreML) && canImport(Tokenizers)
import Foundation
import Testing
@testable import Infra

/// Só roda com o modelo instalado (`scripts/instalar-modelo.sh`).
@Suite(.enabled(if: CodificadorE5.instalado(), "Modelo de busca não instalado"))
struct CodificadorE5Tests {
    private struct Referencia: Decodable {
        let texto: String
        let tokens: [Int]
        let vetor: [Float]
    }

    /// O tokenizador em Swift e o modelo convertido têm de dar o mesmo que o original em Python.
    @Test func bateComOOriginal() async throws {
        let arquivo = CodificadorE5.pastaDoModelo.appendingPathComponent("referencia.json")
        let referencias = try JSONDecoder().decode([Referencia].self, from: Data(contentsOf: arquivo))
        let codificador = CodificadorE5()
        for referencia in referencias {
            #expect(try await codificador.tokens(referencia.texto) == referencia.tokens, "\(referencia.texto)")
            let vetor = try await codificador.vetor(referencia.texto)
            #expect(vetor.count == referencia.vetor.count)
            let cosseno = zip(vetor, referencia.vetor).reduce(0) { $0 + $1.0 * $1.1 }
            #expect(cosseno > 0.999, "\(referencia.texto): \(cosseno)")
        }
    }

    @Test func textoLongoECortadoNoLimite() async throws {
        let codificador = CodificadorE5()
        let longo = String(repeating: "palavra ", count: 2000)
        let tokens = try await codificador.tokens(longo)
        #expect(tokens.count == 512)
        #expect(tokens.last == 2)
        #expect(try await codificador.codificar(longo).count == 384)

        // Depois de devolver a memória, o próximo uso carrega de novo.
        await codificador.descarregar()
        #expect(try await codificador.codificar("de novo").count == 384)
    }
}
#endif
