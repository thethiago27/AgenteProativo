import Foundation

/// Um ponto, uma medida ou um giro no Espaço. Em metros ou em graus: x vai para a direita, y para cima e z para perto de quem olha.
public struct Vetor: Codable, Hashable, Sendable {
    public static let zero = Vetor(0, 0, 0)
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) { (self.x, self.y, self.z) = (x, y, z) }

    var finito: Bool { x.isFinite && y.isFinite && z.isFinite }

    /// Gira em z, depois em x e depois em y. A tela usa a mesma ordem: senão, o que cabe na conta não caberia no desenho.
    func girado(_ graus: Vetor) -> Vetor {
        func par(_ graus: Double) -> (sen: Double, cos: Double) { (sin(graus * .pi / 180), cos(graus * .pi / 180)) }
        let (gx, gy, gz) = (par(graus.x), par(graus.y), par(graus.z))
        let a = Vetor(x * gz.cos - y * gz.sen, x * gz.sen + y * gz.cos, z)
        let b = Vetor(a.x, a.y * gx.cos - a.z * gx.sen, a.y * gx.sen + a.z * gx.cos)
        return Vetor(b.x * gy.cos + b.z * gy.sen, b.y, -b.x * gy.sen + b.z * gy.cos)
    }
}

/// Um lugar no chão do Mundo. A Praça fica em (0, 0).
public struct Lugar: Codable, Hashable, Sendable {
    public var x: Double
    public var z: Double
    public init(x: Double, z: Double) { (self.x, self.z) = (x, z) }

    public func distancia(ate outro: Lugar) -> Double { hypot(x - outro.x, z - outro.z) }
}

/// Uma cor em `#RRGGBB`.
public struct Cor: Codable, Hashable, Sendable {
    public let texto: String

    public init?(_ texto: String) {
        let texto = texto.trimmingCharacters(in: .whitespaces).uppercased()
        guard texto.utf8.count == 7, texto.first == "#", texto.dropFirst().allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        self.texto = texto
    }

    public init(from decoder: any Decoder) throws {
        let caixa = try decoder.singleValueContainer()
        let lido = try caixa.decode(String.self)
        guard let cor = Cor(lido) else { throw DecodingError.dataCorruptedError(in: caixa, debugDescription: "Use #RRGGBB, recebi \(lido)") }
        self = cor
    }

    public func encode(to encoder: any Encoder) throws {
        var caixa = encoder.singleValueContainer()
        try caixa.encode(texto)
    }

    /// Vermelho, verde e azul, de 0 a 1.
    public var partes: (Double, Double, Double) {
        let numero = Int(texto.dropFirst(), radix: 16) ?? 0
        return (Double(numero >> 16 & 0xFF) / 255, Double(numero >> 8 & 0xFF) / 255, Double(numero & 0xFF) / 255)
    }
}

public enum Forma: String, Codable, CaseIterable, Sendable { case caixa, esfera, cilindro, cone, piramide, anel }

/// `luz` brilha no escuro.
public enum MaterialDaPeca: String, Codable, CaseIterable, Sendable { case fosco, metal, vidro, luz }

public enum Movimento: String, Codable, CaseIterable, Sendable { case parado, girar, flutuar, pulsar, passear }

/// Uma forma simples. É só dado: nada do que o Assistente escreve aqui roda no App.
public struct Peca: Codable, Hashable, Sendable {
    public var forma: Forma
    public var cor: Cor
    /// Largura, altura e profundidade.
    public var tamanho: Vetor
    /// O centro da Peça. Com y igual à metade da altura, ela encosta no chão.
    public var posicao: Vetor
    /// Em graus.
    public var giro: Vetor
    public var material: MaterialDaPeca

    public init(
        _ forma: Forma, cor: Cor, tamanho: Vetor, posicao: Vetor, giro: Vetor = .zero, material: MaterialDaPeca = .fosco
    ) {
        self.forma = forma
        self.cor = cor
        self.tamanho = tamanho
        self.posicao = posicao
        self.giro = giro
        self.material = material
    }

    /// Os cantos da caixa que contém a Peça, já girados e no lugar.
    var cantos: [Vetor] {
        var cantos: [Vetor] = []
        for x in [-0.5, 0.5] {
            for y in [-0.5, 0.5] {
                for z in [-0.5, 0.5] {
                    let canto = Vetor(x * tamanho.x, y * tamanho.y, z * tamanho.z).girado(giro)
                    cantos.append(Vetor(canto.x + posicao.x, canto.y + posicao.y, canto.z + posicao.z))
                }
            }
        }
        return cantos
    }
}

/// Uma coisa que existe no Mundo.
public struct Criacao: Codable, Hashable, Identifiable, Sendable {
    public enum Autor: String, Codable, Sendable { case assistente, app }

    /// Quanto uma Criação que passeia se afasta do lugar dela.
    public static let passeio = 2.5

    public let id: UUID
    /// O número do código (`C1`). Não se repete, nem depois de a Criação sair.
    public let numero: Int
    public var nome: String
    /// O que é, numa frase.
    public var frase: String
    public var pecas: [Peca]
    public var lugar: Lugar
    /// Em graus, em volta do próprio eixo.
    public var giro: Double
    public var movimento: Movimento
    /// `dono/nome`, quando ela é a Casa de um projeto.
    public let projeto: String?
    /// Quem a desenhou como está agora.
    public var autor: Autor
    public let criada: Date
    public var mudada: Date?
    /// Quando a pessoa viu como ela está agora.
    public var vista: Date?

    public init(
        id: UUID = UUID(), numero: Int, nome: String, frase: String, pecas: [Peca], lugar: Lugar, giro: Double = 0,
        movimento: Movimento = .parado, projeto: String? = nil, autor: Autor = .assistente, criada: Date, mudada: Date? = nil, vista: Date? = nil
    ) {
        self.id = id
        self.numero = numero
        self.nome = nome
        self.frase = frase
        self.pecas = pecas
        self.lugar = lugar
        self.giro = giro
        self.movimento = movimento
        self.projeto = projeto
        self.autor = autor
        self.criada = criada
        self.mudada = mudada
        self.vista = vista
    }

    public var codigo: String { "C\(numero)" }
    public var nova: Bool { vista == nil }

    /// Quanto chão ela ocupa em volta do lugar dela, em qualquer giro, contando o passeio.
    public var raio: Double { Self.raio(pecas, movimento) }
    /// O ponto mais alto.
    public var altura: Double { pecas.flatMap(\.cantos).map(\.y).max() ?? 0 }

    static func raio(_ pecas: [Peca], _ movimento: Movimento) -> Double {
        max(0.3, pecas.flatMap(\.cantos).map { hypot($0.x, $0.z) }.max() ?? 0) + (movimento == .passear ? passeio : 0)
    }
}
