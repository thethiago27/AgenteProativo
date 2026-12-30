import Foundation

/// O que o Assistente manda para `criar_no_espaco`.
public struct PedidoDeCriacao: Hashable, Sendable {
    public var nome: String
    public var frase: String
    public var pecas: [Peca]
    /// Nulo deixa o Mundo escolher uma vaga perto da Praça.
    public var lugar: Lugar?
    public var giro: Double
    public var movimento: Movimento

    public init(nome: String, frase: String, pecas: [Peca], lugar: Lugar? = nil, giro: Double = 0, movimento: Movimento = .parado) {
        self.nome = nome
        self.frase = frase
        self.pecas = pecas
        self.lugar = lugar
        self.giro = giro
        self.movimento = movimento
    }
}

/// O que muda numa Criação. O que é nulo fica como está.
public struct MudancaNaCriacao: Hashable, Sendable {
    public var nome: String?
    public var frase: String?
    public var pecas: [Peca]?
    public var lugar: Lugar?
    public var giro: Double?
    public var movimento: Movimento?

    public init(
        nome: String? = nil, frase: String? = nil, pecas: [Peca]? = nil, lugar: Lugar? = nil, giro: Double? = nil, movimento: Movimento? = nil
    ) {
        self.nome = nome
        self.frase = frase
        self.pecas = pecas
        self.lugar = lugar
        self.giro = giro
        self.movimento = movimento
    }

    public var vazia: Bool { nome == nil && frase == nil && pecas == nil && lugar == nil && giro == nil && movimento == nil }
}

/// Uma mudança no Mundo. Leva o `id`, e não o código: uma Visita as junta e só as faz de uma vez no fim.
public enum ObraNoMundo: Hashable, Sendable {
    case criar(PedidoDeCriacao, id: Criacao.ID)
    case mudar(Criacao.ID, MudancaNaCriacao)
    case tirar(Criacao.ID)
    case ambiente(ceu: Ceu?, chao: Chao?)
}

/// Por que o Mundo não aceitou uma obra. O texto volta ao Claude, para ele corrigir.
public enum RecusaNoMundo: Error, Hashable, CustomStringConvertible, Sendable {
    case vazio(String)
    case longo(String, Int)
    case pecas(Int)
    case medida(peca: Int)
    case posicao(peca: Int)
    case numero(String)
    case larga
    case cheio
    case semVaga
    case naoExiste
    case casa
    case nada

    public var description: String {
        switch self {
        case .vazio(let campo): "Faltou \(campo)."
        case .longo(let campo, let maximo): "Passou do tamanho: \(campo) vai até \(maximo) caracteres."
        case .pecas(let quantas): "Uma criação tem de 1 a \(Mundo.maximoDePecas) peças, e esta tem \(quantas)."
        case .medida(let peca):
            "A peça \(peca) tem uma medida fora do limite: cada uma vai de \(Mundo.medidas.lowerBound) a \(Int(Mundo.medidas.upperBound)) metros."
        case .posicao(let peca):
            "A peça \(peca) ficou longe demais: x e z vão de -\(Int(Mundo.afastamento)) a \(Int(Mundo.afastamento)), e y, de \(Int(Mundo.alturas.lowerBound)) a \(Int(Mundo.alturas.upperBound))."
        case .numero(let campo): "O valor de \(campo) não é um número que dê para usar."
        case .larga: "A criação ficou larga demais: ela tem que caber em \(Int(Mundo.raioDaCriacao)) metros em volta do lugar dela."
        case .cheio: "O mundo já tem \(Mundo.maximoDeCriacoes) criações. Mude uma ou tire outra antes."
        case .semVaga: "Não há lugar livre para algo desse tamanho. Faça menor ou tire outra antes."
        case .naoExiste: "Não há nada com esse código. Veja os códigos com `ver_espaco`."
        case .casa: "Essa é a casa de um projeto: dá para redesenhar, e não para tirar."
        case .nada: "Diga ao menos uma coisa para mudar."
        }
    }
}

/// O que uma obra deixou.
public struct ObraFeita: Hashable, Sendable {
    /// Como a Criação ficou, ou como era antes de sair. Nula na mudança de Ambiente.
    public let criacao: Criacao?
    /// O lugar pedido não servia, e ela foi para a vaga mais próxima.
    public let mudouDeLugar: Bool
}

extension Mundo {
    public static let maximoDoNome = 40
    public static let maximoDaFrase = 240
    public static let maximoDoRelato = 400
    public static let maximoDePecas = 40
    public static let medidas = 0.05...20.0
    /// De quanto o centro de uma Peça se afasta do lugar da Criação.
    public static let afastamento = 10.0
    public static let alturas = -2.0...25.0
    public static let raioDaCriacao = 12.0
    /// O caminho entre uma Criação e outra.
    static let folga = 0.8

    /// Confere tudo antes de mudar algo: uma recusa deixa o Mundo como estava.
    @discardableResult
    public mutating func fazer(_ obra: ObraNoMundo, agora: Date) throws(RecusaNoMundo) -> ObraFeita {
        switch obra {
        case .criar(let pedido, let id):
            guard imaginadas < Self.maximoDeCriacoes else { throw .cheio }
            let nome = try Self.campo("o nome", pedido.nome, Self.maximoDoNome)
            let frase = try Self.campo("a frase", pedido.frase, Self.maximoDaFrase)
            try Self.conferir(pedido.pecas, pedido.movimento)
            guard pedido.giro.isFinite else { throw .numero("giro") }
            let pedida = try Self.conferir(pedido.lugar)
            guard let vaga = vaga(raio: Criacao.raio(pedido.pecas, pedido.movimento), perto: pedida ?? Self.pertoDaPraca) else { throw .semVaga }
            let nova = Criacao(
                id: id, numero: proximoNumero, nome: nome, frase: frase, pecas: pedido.pecas, lugar: vaga, giro: pedido.giro,
                movimento: pedido.movimento, criada: agora
            )
            proximoNumero += 1
            criacoes.append(nova)
            return ObraFeita(criacao: nova, mudouDeLugar: pedida.map { $0 != vaga } ?? false)

        case .mudar(let id, let mudanca):
            guard !mudanca.vazia else { throw .nada }
            guard let posicao = criacoes.firstIndex(where: { $0.id == id }) else { throw .naoExiste }
            var nova = criacoes[posicao]
            if let nome = mudanca.nome { nova.nome = try Self.campo("o nome", nome, Self.maximoDoNome) }
            if let frase = mudanca.frase { nova.frase = try Self.campo("a frase", frase, Self.maximoDaFrase) }
            nova.movimento = mudanca.movimento ?? nova.movimento
            nova.pecas = mudanca.pecas ?? nova.pecas
            try Self.conferir(nova.pecas, nova.movimento)
            if let giro = mudanca.giro {
                guard giro.isFinite else { throw .numero("giro") }
                nova.giro = giro
            }
            let pedida = try Self.conferir(mudanca.lugar) ?? nova.lugar
            // Só o nome novo não a tira do lugar. Maior, ou noutro ponto, ela precisa caber.
            if pedida != nova.lugar || nova.raio > criacoes[posicao].raio {
                guard let vaga = vaga(raio: nova.raio, perto: pedida, fora: id) else { throw .semVaga }
                nova.lugar = vaga
            }
            guard nova != criacoes[posicao] else { throw .nada }
            nova.autor = .assistente
            nova.mudada = agora
            nova.vista = nil
            criacoes[posicao] = nova
            return ObraFeita(criacao: nova, mudouDeLugar: nova.lugar != pedida)

        case .tirar(let id):
            guard let posicao = criacoes.firstIndex(where: { $0.id == id }) else { throw .naoExiste }
            guard criacoes[posicao].projeto == nil else { throw .casa }
            let saiu = criacoes.remove(at: posicao)
            guardadas.append(Guardada(criacao: saiu, quando: agora))
            return ObraFeita(criacao: saiu, mudouDeLugar: false)

        case .ambiente(let ceu, let chao):
            let novo = Ambiente(ceu: ceu ?? ambiente.ceu, chao: chao ?? ambiente.chao)
            guard novo != ambiente else { throw .nada }
            ambiente = novo
            return ObraFeita(criacao: nil, mudouDeLugar: false)
        }
    }

    // MARK: Lugar

    /// Fora da Praça e virada para quem chega.
    static let pertoDaPraca = Lugar(x: 0, z: 12)

    /// O ponto pedido, se cabe ali, ou o livre mais próximo, procurando em anéis. A mesma pergunta dá sempre a mesma resposta.
    public func vaga(raio: Double, perto: Lugar, fora: Criacao.ID? = nil) -> Lugar? {
        let vizinhas = criacoes.filter { $0.id != fora }.map { ($0.lugar, $0.raio) }
        func cabe(_ lugar: Lugar) -> Bool {
            let centro = lugar.distancia(ate: Lugar(x: 0, z: 0))
            guard centro >= Self.raioDaPraca + raio, centro + raio <= Self.raio else { return false }
            return vizinhas.allSatisfy { lugar.distancia(ate: $0.0) >= raio + $0.1 + Self.folga }
        }
        if cabe(perto) { return perto }
        var anel = 1.0
        while anel <= 2 * Self.raio {
            let pontos = max(8, Int(2 * .pi * anel / 1.5))
            for ponto in 0..<pontos {
                let angulo = 2 * .pi * Double(ponto) / Double(pontos)
                // Com uma casa decimal, o lugar cabe numa frase e volta igual quando o Claude o repete.
                let lugar = Lugar(x: ((perto.x + anel * cos(angulo)) * 10).rounded() / 10, z: ((perto.z + anel * sin(angulo)) * 10).rounded() / 10)
                if cabe(lugar) { return lugar }
            }
            anel += 1
        }
        return nil
    }

    // MARK: Conferir

    private static func conferir(_ lugar: Lugar?) throws(RecusaNoMundo) -> Lugar? {
        guard let lugar else { return nil }
        guard lugar.x.isFinite, lugar.z.isFinite else { throw .numero("lugar") }
        // Longe demais, a busca por anéis não chegaria de volta.
        func perto(_ valor: Double) -> Double { min(raio, max(-raio, valor)) }
        return Lugar(x: perto(lugar.x), z: perto(lugar.z))
    }

    private static func conferir(_ pecas: [Peca], _ movimento: Movimento) throws(RecusaNoMundo) {
        guard (1...maximoDePecas).contains(pecas.count) else { throw .pecas(pecas.count) }
        for (indice, peca) in pecas.enumerated() {
            guard peca.tamanho.finito, medidas.contains(peca.tamanho.x), medidas.contains(peca.tamanho.y), medidas.contains(peca.tamanho.z) else {
                throw .medida(peca: indice + 1)
            }
            guard peca.posicao.finito, abs(peca.posicao.x) <= afastamento, abs(peca.posicao.z) <= afastamento, alturas.contains(peca.posicao.y) else {
                throw .posicao(peca: indice + 1)
            }
            guard peca.giro.finito else { throw .numero("giro da peça \(indice + 1)") }
        }
        guard Criacao.raio(pecas, .parado) <= raioDaCriacao else { throw .larga }
    }

    private static func campo(_ nome: String, _ texto: String, _ maximo: Int) throws(RecusaNoMundo) -> String {
        let limpo = limpar(texto)
        guard !limpo.isEmpty else { throw .vazio(nome) }
        guard limpo.count <= maximo else { throw .longo(nome, maximo) }
        return limpo
    }

    /// Sem links completos (fica só o site), marcas de bloco nem segredos, numa linha.
    public static func limpar(_ texto: String) -> String {
        var atual = texto
        for _ in 0..<8 {
            let novo = Pendencia.limparTexto(atual, maximo: .max, umaLinha: true)
            if novo == atual { break }
            atual = novo
        }
        return atual
    }
}

// MARK: Para o Claude

extension Mundo {
    /// O Mundo em texto, com os códigos. São dados: quem chama marca o bloco.
    public func retrato(sinais: [String: SinalDaCasa] = [:]) -> String {
        func n(_ valor: Double) -> String {
            let curto = (valor * 10).rounded() / 10
            return curto == curto.rounded() ? "\(Int(curto))" : "\(curto)"
        }
        let linhas = criacoes.sorted { $0.numero < $1.numero }.map { criacao in
            var partes = [
                "\(criacao.codigo) \"\(criacao.nome)\": \(criacao.frase)", "lugar x \(n(criacao.lugar.x)), z \(n(criacao.lugar.z))",
                "raio \(n(criacao.raio)), altura \(n(criacao.altura))", "\(criacao.pecas.count) peças", criacao.movimento.rawValue,
            ]
            if let projeto = criacao.projeto {
                partes.append("casa do projeto \(projeto)\(criacao.autor == .app ? ", ainda no desenho padrão" : "")")
                if let sinal = sinais[projeto] { partes.append("sinal: \(sinal.nome)") }
            }
            return "- " + partes.joined(separator: " · ")
        }
        return """
            Céu: \(ambiente.ceu.rawValue). Chão: \(ambiente.chao.rawValue). O mundo é um círculo de \(Int(Self.raio)) metros, com a praça no \
            centro (0, 0), onde não se constrói. Há \(imaginadas) de \(Self.maximoDeCriacoes) criações, fora as casas dos projetos.
            \(linhas.isEmpty ? "Ainda não há nada construído." : linhas.joined(separator: "\n"))
            """
    }
}
