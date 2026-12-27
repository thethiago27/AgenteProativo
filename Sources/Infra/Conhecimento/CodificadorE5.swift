#if canImport(CoreML) && canImport(Tokenizers)
import Aplicacao
import CoreML
import Foundation
import Tokenizers

/// Vetores pelo multilingual-e5-small em Core ML, no aparelho (`scripts/instalar-modelo.sh`).
public actor CodificadorE5: Codificador {
    /// As formas que o modelo convertido aceita.
    private static let tamanhos = [64, 128, 256, 512]
    private static let enchimento: Int32 = 1

    /// Leva a revisão do modelo (`tools/e5/baixar.py`): trocou o modelo, reindexa.
    public nonisolated let nome = "e5-small-614241f6"
    private let pasta: URL
    /// Carregado no primeiro uso: uma indexação sem novidade não gasta os ~390 MB.
    private var carregado: (modelo: MLModel, tokenizador: any Tokenizer)?

    public static var pastaDoModelo: URL { Configuracao.pasta.appendingPathComponent("modelos/e5-small") }

    public static func instalado(em pasta: URL = pastaDoModelo) -> Bool {
        FileManager.default.fileExists(atPath: pasta.appendingPathComponent("e5.mlmodelc").path)
    }

    public init(pasta: URL = pastaDoModelo) { self.pasta = pasta }

    /// Devolve a memória. O próximo uso carrega de novo.
    public func descarregar() { carregado = nil }

    private func pronto() async throws -> (modelo: MLModel, tokenizador: any Tokenizer) {
        if let carregado { return carregado }
        let tokenizador = try await AutoTokenizer.from(modelFolder: pasta)
        // Outra chamada pode ter carregado enquanto esta esperava.
        if let carregado { return carregado }
        // Medido no M4: deixar o Core ML escolher (ele vai para o Neural Engine) é de 4 a 10 vezes mais lento.
        let ajustes = MLModelConfiguration()
        ajustes.computeUnits = .cpuAndGPU
        let modelo = try MLModel(contentsOf: pasta.appendingPathComponent("e5.mlmodelc"), configuration: ajustes)
        let novo = (modelo: modelo, tokenizador: tokenizador)
        carregado = novo
        return novo
    }

    // O e5 foi treinado com estes dois prefixos. Sem eles a busca piora.
    public func codificar(_ texto: String) async throws -> [Float] { try await vetor("passage: " + texto) }
    public func codificarPergunta(_ pergunta: String) async throws -> [Float] { try await vetor("query: " + pergunta) }

    func tokens(_ texto: String) async throws -> [Int] {
        Self.cortar(try await pronto().tokenizador.encode(text: texto))
    }

    private static func cortar(_ todos: [Int]) -> [Int] {
        let limite = tamanhos.last!
        // Cortar mantém o marcador de fim, que é sempre o último.
        return todos.count <= limite ? todos : todos.prefix(limite - 1) + [todos.last!]
    }

    /// A média dos tokens e a normalização já estão dentro do modelo.
    func vetor(_ texto: String) async throws -> [Float] {
        let (modelo, tokenizador) = try await pronto()
        return try Self.executar(modelo, Self.cortar(tokenizador.encode(text: texto)))
    }

    /// Fica numa função síncrona para o Core ML não escolher a versão assíncrona de `prediction`.
    private static func executar(_ modelo: MLModel, _ ids: [Int]) throws -> [Float] {
        let tamanho = tamanhos.first { $0 >= ids.count }!
        let sobra = tamanho - ids.count
        let entrada = MLShapedArray<Int32>(scalars: ids.map(Int32.init) + Array(repeating: enchimento, count: sobra), shape: [1, tamanho])
        let mascara = MLShapedArray<Int32>(scalars: Array(repeating: 1, count: ids.count) + Array(repeating: 0, count: sobra), shape: [1, tamanho])
        let saida = try modelo.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "input_ids": MLMultiArray(entrada), "attention_mask": MLMultiArray(mascara),
        ]))
        guard let vetor = saida.featureValue(for: "vetor")?.multiArrayValue else { throw SemVetor() }
        return MLShapedArray<Float>(converting: vetor).scalars
    }

    private struct SemVetor: Error, CustomStringConvertible {
        let description = "O modelo de busca não devolveu um vetor. Rode scripts/instalar-modelo.sh de novo."
    }
}
#endif
