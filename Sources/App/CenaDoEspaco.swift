#if os(macOS)
import AppKit
import Dominio
import RealityKit

/// O Mundo desenhado. Só traduz dados em formas: quem decide o que existe é o `Mundo`.
@MainActor
final class CenaDoEspaco {
    /// O que a pessoa pode tocar.
    enum Alvo: Hashable { case chao, criacao(Criacao.ID), lanterna(Lanterna.ID) }
    struct Tocavel: Component { let alvo: Alvo }

    /// Tudo o que aparece, com a câmera e as luzes.
    let raiz = Entity()
    let camera = PerspectiveCamera()
    /// Com o macOS pedindo menos movimento, nada se mexe sozinho e a câmera chega na hora.
    var parada = false

    private let sol = DirectionalLight()
    private let cupula = Entity()
    private let terreno = Entity()
    private let caminhos = Entity()
    private let praca = Entity()
    private let fogueira = PointLight()
    private var criacoes: [Criacao.ID: Desenho] = [:]
    private var lanternas: [Lanterna] = []
    private var luzes: [Entity] = []
    private var chao: Chao?
    private var ceu: Ceu?
    private var tempo = 0.0
    private let oficina = OficinaDeFormas()

    private struct Desenho {
        var criacao: Criacao
        var sinal: SinalDaCasa?
        let ancora: Entity
        let corpo: Entity
        let enfeites: Entity
    }

    init() {
        Tocavel.registerComponent()
        camera.camera.fieldOfViewInDegrees = 42
        camera.camera.near = 0.2
        camera.camera.far = 900
        for parte in [camera, sol, cupula, terreno, caminhos, praca] { raiz.addChild(parte) }
        posicionarCamera()
    }

    /// O que foi tocado. O toque chega na Peça, e quem sabe de quem ela é está mais acima.
    static func alvo(de entidade: Entity) -> Alvo? {
        var atual: Entity? = entidade
        while let essa = atual {
            if let tocavel = essa.components[Tocavel.self] { return tocavel.alvo }
            atual = essa.parent
        }
        return nil
    }

    // MARK: Mostrar

    /// Redesenha só o que mudou. Devolve verdadeiro quando o céu é outro, e a tela precisa trocar o fundo.
    @discardableResult
    func mostrar(_ mundo: Mundo, sinais: [String: SinalDaCasa], lanternas: [Lanterna], agora: Date) -> Bool {
        if mundo.ambiente.chao != chao { desenharTerreno(mundo.ambiente.chao) }
        let novoCeu = mundo.ambiente.ceu.agora(agora)
        let mudouOCeu = novoCeu != ceu
        if mudouOCeu {
            ceu = novoCeu
            let luz = Paleta.de(novoCeu)
            sol.light.color = luz.sol
            sol.light.intensity = luz.forca
            sol.shadow = .init(maximumDistance: 130, depthBias: 3)
            sol.look(at: .zero, from: luz.direcao * 60, relativeTo: nil)
        }
        var mudouAlgo = false
        let ficam = Set(mundo.criacoes.map(\.id))
        for (id, desenho) in criacoes where !ficam.contains(id) {
            desenho.ancora.removeFromParent()
            criacoes[id] = nil
            mudouAlgo = true
        }
        for criacao in mundo.criacoes {
            let sinal = criacao.projeto.flatMap { sinais[$0] }
            if let antes = criacoes[criacao.id], antes.criacao == criacao, antes.sinal == sinal { continue }
            criacoes[criacao.id]?.ancora.removeFromParent()
            let desenho = desenhar(criacao, sinal)
            raiz.addChild(desenho.ancora)
            criacoes[criacao.id] = desenho
            mudouAlgo = true
        }
        if mudouAlgo { desenharCaminhos(mundo) }
        if lanternas != self.lanternas || praca.children.isEmpty { desenharPraca(lanternas) }
        if mudouAlgo || mudouOCeu { acenderLuzes(mundo) }
        return mudouOCeu
    }

    /// Pinta a cúpula e devolve a luz que vem dela. Sem isto, o fundo fica preto.
    func pintarOCeu() async -> EnvironmentResource? {
        let pintado = ceu ?? .dia
        guard let imagem = Paleta.de(pintado).imagem(largura: 4_096), let pequena = Paleta.de(pintado).imagem(largura: 512) else { return nil }
        if let textura = try? await TextureResource(image: imagem, options: .init(semantic: .color)), pintado == ceu {
            var tinta = UnlitMaterial(applyPostProcessToneMap: false)
            tinta.color = .init(tint: .white, texture: .init(textura))
            cupula.components.set(ModelComponent(mesh: .generateSphere(radius: 420), materials: [tinta]))
            // Do avesso, para ser vista de dentro.
            cupula.scale = [-1, 1, 1]
        }
        return try? await EnvironmentResource(equirectangular: pequena)
    }

    private func desenhar(_ criacao: Criacao, _ sinal: SinalDaCasa?) -> Desenho {
        let ancora = Entity(), corpo = Entity(), enfeites = Entity()
        ancora.position = [Float(criacao.lugar.x), 0, Float(criacao.lugar.z)]
        corpo.orientation = Self.giro(Vetor(0, criacao.giro, 0))
        for peca in criacao.pecas { corpo.addChild(oficina.entidade(peca)) }
        ancora.addChild(corpo)
        ancora.addChild(enfeites)

        let limites = corpo.visualBounds(relativeTo: ancora)
        // Um pouco maior que o desenho: as coisas pequenas também precisam ser fáceis de tocar.
        let forma = ShapeResource.generateBox(size: simd_max(limites.extents, [1, 1, 1])).offsetBy(translation: limites.center)
        corpo.components.set(CollisionComponent(shapes: [forma]))
        corpo.components.set(InputTargetComponent())
        corpo.components.set(Tocavel(alvo: .criacao(criacao.id)))

        let topo = limites.max.y
        if criacao.nova {
            let marca = Entity()
            marca.name = "marca"
            let ouro = Cor("#FFC83D")!
            marca.addChild(oficina.entidade(Peca(.piramide, cor: ouro, tamanho: Vetor(0.7, 0.55, 0.7), posicao: Vetor(0, 0.27, 0), material: .luz)))
            marca.addChild(oficina.entidade(Peca(
                .piramide, cor: ouro, tamanho: Vetor(0.7, 0.55, 0.7), posicao: Vetor(0, -0.27, 0), giro: Vetor(180, 0, 0), material: .luz
            )))
            marca.position.y = topo + 1.4
            enfeites.addChild(marca)
        }
        switch sinal {
        case .problema:
            let farol = Entity()
            farol.name = "farol"
            let vermelho = Cor("#FF3B30")!
            farol.addChild(oficina.entidade(Peca(.cone, cor: vermelho, tamanho: Vetor(0.75, 1.5, 0.75), posicao: Vetor(0, 1.25, 0), giro: Vetor(180, 0, 0), material: .luz)))
            farol.addChild(oficina.entidade(Peca(.esfera, cor: vermelho, tamanho: Vetor(0.5, 0.5, 0.5), posicao: Vetor(0, 0.2, 0), material: .luz)))
            farol.position.y = topo + (criacao.nova ? 2.6 : 0.5)
            enfeites.addChild(farol)
        case .trabalhando:
            for numero in 0..<4 {
                let nuvem = oficina.entidade(Peca(.esfera, cor: Cor("#F4F1EA")!, tamanho: Vetor(0.7, 0.7, 0.7), posicao: .zero))
                nuvem.name = "fumaca\(numero)"
                nuvem.position.y = topo
                enfeites.addChild(nuvem)
            }
        case .calmo, nil: break
        }
        return Desenho(criacao: criacao, sinal: sinal, ancora: ancora, corpo: corpo, enfeites: enfeites)
    }

    // MARK: O chão

    private func desenharTerreno(_ novo: Chao) {
        chao = novo
        terreno.children.removeAll()
        let tons = Paleta.chao(novo)
        let raio = Mundo.raio + 4
        func disco(_ raio: Double, _ altura: Double, _ y: Double, _ cor: Cor) -> Entity {
            oficina.entidade(Peca(.cilindro, cor: cor, tamanho: Vetor(raio * 2, altura, raio * 2), posicao: Vetor(0, y, 0)))
        }
        let topo = disco(raio, 1.2, -0.6, tons.topo)
        // A malha do disco é esticada, e o toque precisa das medidas de verdade: por isso ele fica numa entidade só dele.
        let toque = Entity()
        toque.components.set(CollisionComponent(shapes: [.generateBox(size: [Float(raio * 2), 0.1, Float(raio * 2)])]))
        toque.components.set(InputTargetComponent())
        toque.components.set(Tocavel(alvo: .chao))
        toque.position.y = -0.05
        terreno.addChild(topo)
        terreno.addChild(toque)
        // A ilha flutua: terra, e pedra que afina para baixo.
        terreno.addChild(disco(raio - 0.6, 3, -2.6, tons.terra))
        let pedra = oficina.entidade(Peca(
            .cone, cor: tons.pedra, tamanho: Vetor(raio * 1.9, 46, raio * 1.9), posicao: Vetor(0, -27, 0), giro: Vetor(180, 0, 0)
        ))
        terreno.addChild(pedra)

        // Manchas, tufos e pedrinhas, sempre nos mesmos lugares.
        var sorte = Sorteio(semente: 7)
        for indice in 0..<26 {
            let angulo = sorte.proximo() * 2 * .pi, longe = 12 + (raio - 24) * sorte.proximo().squareRoot(), largura = 6 + sorte.proximo() * 9
            let mancha = disco(largura / 2, 0.02, 0.002 + Double(indice) * 0.0012, indice % 2 == 0 ? tons.manchaClara : tons.manchaEscura)
            mancha.position.x = Float(longe * cos(angulo))
            mancha.position.z = Float(longe * sin(angulo))
            terreno.addChild(mancha)
        }
        for indice in 0..<420 {
            let angulo = sorte.proximo() * 2 * .pi, longe = 7.5 + (raio - 9) * sorte.proximo().squareRoot(), tamanho = 0.12 + sorte.proximo() * 0.3
            let lugar = Vetor(longe * cos(angulo), 0, longe * sin(angulo))
            let enfeite: Peca = indice % 4 == 0
                ? Peca(.esfera, cor: tons.pedrinha, tamanho: Vetor(tamanho * 1.6, tamanho, tamanho * 1.3), posicao: Vetor(lugar.x, tamanho * 0.25, lugar.z))
                : Peca(
                    .cone, cor: indice % 9 == 1 ? tons.flor : tons.tufo, tamanho: Vetor(tamanho * 0.7, tamanho * 2, tamanho * 0.7),
                    posicao: Vetor(lugar.x, tamanho, lugar.z), giro: Vetor(sorte.proximo() * 16 - 8, 0, sorte.proximo() * 16 - 8)
                )
            terreno.addChild(oficina.entidade(enfeite))
        }
    }

    /// Lajes da Praça até cada Casa, sem passar por cima de nada.
    private func desenharCaminhos(_ mundo: Mundo) {
        caminhos.children.removeAll()
        let cor = Cor("#C9BFAF")!
        for casa in mundo.criacoes where casa.projeto != nil {
            let longe = casa.lugar.distancia(ate: Lugar(x: 0, z: 0))
            var passo = Mundo.raioDaPraca + 0.6
            while passo < longe - 2.6 {
                let lugar = Lugar(x: casa.lugar.x * passo / longe, z: casa.lugar.z * passo / longe)
                let livre = mundo.criacoes.allSatisfy { $0.id == casa.id || $0.lugar.distancia(ate: lugar) > $0.raio + 0.4 }
                if livre {
                    caminhos.addChild(oficina.entidade(Peca(
                        .caixa, cor: cor, tamanho: Vetor(1.3, 0.1, 0.8), posicao: Vetor(lugar.x, 0.02, lugar.z),
                        giro: Vetor(0, atan2(casa.lugar.x, casa.lugar.z) * 180 / .pi + (Int(passo * 10) % 3 == 0 ? 7 : -5), 0)
                    )))
                }
                passo += 1.15
            }
        }
    }

    private func desenharPraca(_ novas: [Lanterna]) {
        lanternas = novas
        praca.children.removeAll()
        let pedra = Cor("#CFC6B8")!, borda = Cor("#A89D8C")!, madeira = Cor("#5E4330")!
        var pecas = [
            Peca(.cilindro, cor: pedra, tamanho: Vetor(11, 0.16, 11), posicao: Vetor(0, 0.06, 0)),
            Peca(.anel, cor: borda, tamanho: Vetor(11.4, 0.34, 11.4), posicao: Vetor(0, 0.1, 0)),
            Peca(.anel, cor: borda, tamanho: Vetor(2.4, 0.4, 2.4), posicao: Vetor(0, 0.25, 0)),
            Peca(.cone, cor: Cor("#FF8A2B")!, tamanho: Vetor(1, 1.5, 1), posicao: Vetor(0, 0.95, 0), material: .luz),
            Peca(.cone, cor: Cor("#FFD34D")!, tamanho: Vetor(0.6, 1, 0.6), posicao: Vetor(0.1, 0.8, 0.25), material: .luz),
        ]
        for angulo in stride(from: 0.0, to: 180, by: 60) {
            pecas.append(Peca(.cilindro, cor: madeira, tamanho: Vetor(0.22, 1.7, 0.22), posicao: Vetor(0, 0.3, 0), giro: Vetor(0, angulo, 82)))
        }
        for peca in pecas { praca.addChild(oficina.entidade(peca)) }
        fogueira.light.color = NSColor(red: 1, green: 0.66, blue: 0.32, alpha: 1)
        fogueira.light.attenuationRadius = 22
        fogueira.position = [0, 2.2, 0]
        praca.addChild(fogueira)

        for (indice, lanterna) in novas.enumerated() {
            let angulo = 2 * .pi * Double(indice) / Double(Lanterna.maximo) + .pi / 2
            let poste = Entity()
            poste.position = [Float(4.5 * cos(angulo)), 0, Float(4.5 * sin(angulo))]
            let cor = Cor(lanterna.atrasada ? "#FF5A3C" : "#FFCF70")!
            for peca in [
                Peca(.cilindro, cor: madeira, tamanho: Vetor(0.12, 1.7, 0.12), posicao: Vetor(0, 0.9, 0)),
                Peca(.esfera, cor: cor, tamanho: Vetor(0.62, 0.74, 0.62), posicao: Vetor(0, 2.05, 0), material: .luz),
                Peca(.cilindro, cor: madeira, tamanho: Vetor(0.36, 0.08, 0.36), posicao: Vetor(0, 2.42, 0)),
            ] { poste.addChild(oficina.entidade(peca)) }
            poste.components.set(CollisionComponent(shapes: [.generateBox(size: [0.9, 2.6, 0.9]).offsetBy(translation: [0, 1.3, 0])]))
            poste.components.set(InputTargetComponent())
            poste.components.set(Tocavel(alvo: .lanterna(lanterna.id)))
            praca.addChild(poste)
        }
    }

    /// Cada luz a mais custa em todo o Mundo. Só as Criações com mais peças de `luz` iluminam o que está em volta.
    private func acenderLuzes(_ mundo: Mundo) {
        for luz in luzes { luz.removeFromParent() }
        luzes = []
        let paleta = Paleta.de(ceu ?? .dia)
        fogueira.light.intensity = paleta.escuro ? 90_000 : 12_000
        guard paleta.escuro else { return }
        let brilhantes = mundo.criacoes.map { ($0, $0.pecas.filter { $0.material == .luz }) }.filter { !$0.1.isEmpty }
            .sorted { ($0.1.count, $1.0.numero) > ($1.1.count, $0.0.numero) }.prefix(7)
        for (criacao, pecas) in brilhantes {
            guard let desenho = criacoes[criacao.id] else { continue }
            let luz = PointLight()
            let meio = pecas.map(\.posicao).reduce(Vetor.zero) { Vetor($0.x + $1.x, $0.y + $1.y, $0.z + $1.z) }
            let n = Double(pecas.count)
            luz.light.color = OficinaDeFormas.cor(pecas[0].cor)
            luz.light.intensity = 45_000
            luz.light.attenuationRadius = Float(criacao.raio * 2 + 8)
            luz.position = [Float(meio.x / n), Float(meio.y / n) + 0.6, Float(meio.z / n) + 1]
            desenho.corpo.addChild(luz)
            luzes.append(luz)
        }
    }

    // MARK: Movimento

    /// A cada quadro.
    func passar(_ segundos: Double) {
        moverCamera(segundos)
        guard !parada else { return }
        tempo += segundos
        for desenho in criacoes.values { mover(desenho) }
        fogueira.position.x = Float(0.12 * sin(tempo * 9))
    }

    private func mover(_ desenho: Desenho) {
        let criacao = desenho.criacao
        // Cada uma no seu compasso: juntas, pareceriam uma máquina.
        let fase = Double(criacao.numero) * 1.7
        let base = Self.giro(Vetor(0, criacao.giro, 0))
        switch criacao.movimento {
        case .parado: break
        case .girar: desenho.corpo.orientation = simd_quatf(angle: Float(tempo * 0.35), axis: [0, 1, 0]) * base
        case .flutuar:
            desenho.corpo.position.y = Float(0.35 * sin(tempo * 0.8 + fase))
            desenho.corpo.orientation = simd_quatf(angle: Float(0.04 * sin(tempo * 0.55 + fase)), axis: [0, 0, 1]) * base
        case .pulsar: desenho.corpo.scale = .one * Float(1 + 0.04 * sin(tempo * 1.8 + fase))
        case .passear:
            let angulo = tempo * 0.28 + fase
            desenho.corpo.position = [Float(Criacao.passeio * cos(angulo)), Float(0.08 * abs(sin(tempo * 4))), Float(Criacao.passeio * sin(angulo))]
            desenho.corpo.orientation = simd_quatf(angle: Float(-angulo), axis: [0, 1, 0]) * base
        }
        for enfeite in desenho.enfeites.children {
            switch enfeite.name {
            case "marca":
                enfeite.orientation = simd_quatf(angle: Float(tempo * 1.2), axis: [0, 1, 0])
            case "farol":
                enfeite.scale = .one * Float(1 + 0.16 * sin(tempo * 3.4))
            case let nome where nome.hasPrefix("fumaca"):
                let numero = Double(nome.last?.wholeNumberValue ?? 0)
                let vida = (tempo * 0.22 + numero / 4).truncatingRemainder(dividingBy: 1)
                let topo = Float(criacao.altura)
                enfeite.position = [Float(0.4 * sin(vida * 5 + numero)), topo - 0.3 + Float(vida * 3.2), Float(0.3 * vida)]
                enfeite.scale = .one * Float(sin(vida * .pi) * 0.9 + 0.01)
            default: break
            }
        }
    }

    // MARK: Câmera

    /// Para onde ela vai e onde está. Uma persegue a outra.
    struct Mira {
        var alvo: SIMD3<Float> = [0, 2, 0]
        var distancia: Float = 46
        var azimute: Float = 0.5
        var elevacao: Float = 0.42
    }

    private var destino = Mira()
    private var atual = Mira()

    var mira: Mira { destino }

    /// Chega na hora, sem viagem.
    func mirar(_ mira: Mira) { (destino, atual) = (mira, mira) }

    func girar(horizontal: Double, vertical: Double) {
        destino.azimute -= Float(horizontal)
        destino.elevacao = min(1.45, max(0.06, destino.elevacao + Float(vertical)))
    }

    /// Maior que 1 aproxima.
    func aproximar(_ fator: Double) {
        guard fator.isFinite, fator > 0 else { return }
        destino.distancia = min(130, max(4, destino.distancia / Float(fator)))
    }

    func irPara(_ criacao: Criacao) {
        let altura = Float(criacao.altura)
        destino.alvo = [Float(criacao.lugar.x), max(0.8, altura * 0.5), Float(criacao.lugar.z)]
        destino.distancia = min(48, max(8, Float(criacao.raio) * 2.6 + altura * 1.15 + 3))
        destino.elevacao = 0.3
        // Do lado da Praça: é para ela que as Casas olham.
        let frente = atan2(Float(criacao.lugar.x), Float(criacao.lugar.z)) + .pi + 0.35
        destino.azimute = Self.maisPerto(frente, de: destino.azimute)
    }

    func irPara(_ lugar: SIMD3<Float>) {
        let limite = Float(Mundo.raio)
        destino.alvo = [min(limite, max(-limite, lugar.x)), 1.2, min(limite, max(-limite, lugar.z))]
    }

    func irParaAPraca() { destino.alvo = [0, 1.2, 0]; destino.distancia = 17; destino.elevacao = 0.36 }

    /// Enquadra o que existe, e não a ilha inteira: no começo ela é quase toda vazia.
    func verTudo() {
        let longe = criacoes.values.map { hypot($0.criacao.lugar.x, $0.criacao.lugar.z) + $0.criacao.raio }.max() ?? 0
        destino = Mira(distancia: min(130, max(44, Float(longe) * 1.95)), azimute: destino.azimute, elevacao: 0.5)
    }

    private static func maisPerto(_ angulo: Float, de outro: Float) -> Float {
        outro + remainder(angulo - outro, 2 * .pi)
    }

    private func moverCamera(_ segundos: Double) {
        let quanto = parada ? 1 : Float(1 - exp(-segundos * 4.5))
        atual.alvo += (destino.alvo - atual.alvo) * quanto
        atual.distancia += (destino.distancia - atual.distancia) * quanto
        atual.azimute += (destino.azimute - atual.azimute) * quanto
        atual.elevacao += (destino.elevacao - atual.elevacao) * quanto
        posicionarCamera()
    }

    private func posicionarCamera() {
        let lado = cos(atual.elevacao) * atual.distancia
        let de = atual.alvo + [sin(atual.azimute) * lado, sin(atual.elevacao) * atual.distancia, cos(atual.azimute) * lado]
        camera.look(at: atual.alvo, from: [de.x, max(0.6, de.y), de.z], relativeTo: nil)
    }

    /// A mesma ordem do `Vetor.girado`: z, depois x, depois y.
    static func giro(_ graus: Vetor) -> simd_quatf {
        func q(_ graus: Double, _ eixo: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: Float(graus * .pi / 180), axis: eixo) }
        return q(graus.y, [0, 1, 0]) * q(graus.x, [1, 0, 0]) * q(graus.z, [0, 0, 1])
    }
}

/// Faz as formas e as guarda: Peças iguais usam a mesma malha e o mesmo material.
@MainActor
final class OficinaDeFormas {
    private struct Tinta: Hashable { let cor: Cor, material: MaterialDaPeca }
    private struct Medida: Hashable { let forma: Forma, tamanho: Vetor }
    private var tintas: [Tinta: any Material] = [:]
    private var malhas: [Medida: MeshResource] = [:]

    func entidade(_ peca: Peca) -> Entity {
        let entidade = Entity()
        let (malha, escala) = malha(peca)
        entidade.components.set(ModelComponent(mesh: malha, materials: [tinta(peca)]))
        entidade.scale = escala
        entidade.position = [Float(peca.posicao.x), Float(peca.posicao.y), Float(peca.posicao.z)]
        entidade.orientation = CenaDoEspaco.giro(peca.giro)
        return entidade
    }

    private func malha(_ peca: Peca) -> (MeshResource, SIMD3<Float>) {
        let t = peca.tamanho
        let medida = SIMD3<Float>(Float(t.x), Float(t.y), Float(t.z))
        func guardada(_ chave: Medida, _ fazer: () -> MeshResource) -> MeshResource {
            if let pronta = malhas[chave] { return pronta }
            let nova = fazer()
            malhas[chave] = nova
            return nova
        }
        let unidade = Medida(forma: peca.forma, tamanho: Vetor(1, 1, 1))
        switch peca.forma {
        case .esfera: return (guardada(unidade) { .generateSphere(radius: 0.5) }, medida)
        case .cilindro: return (guardada(unidade) { .generateCylinder(height: 1, radius: 0.5) }, medida)
        case .cone: return (guardada(unidade) { .generateCone(height: 1, radius: 0.5) }, medida)
        case .piramide: return (guardada(unidade) { Self.piramide() }, medida)
        // Estes dois são feitos no tamanho: esticar deformaria os cantos e a grossura.
        case .caixa:
            return (guardada(Medida(forma: .caixa, tamanho: t)) { .generateBox(size: medida, cornerRadius: min(0.12, medida.min() * 0.18)) }, .one)
        case .anel: return (guardada(Medida(forma: .anel, tamanho: t)) { Self.anel(medida) }, .one)
        }
    }

    private func tinta(_ peca: Peca) -> any Material {
        let chave = Tinta(cor: peca.cor, material: peca.material)
        if let pronta = tintas[chave] { return pronta }
        let cor = Self.cor(peca.cor)
        var nova = PhysicallyBasedMaterial()
        nova.baseColor = .init(tint: cor)
        switch peca.material {
        case .fosco: nova.roughness = 0.82; nova.metallic = 0.0
        case .metal: nova.roughness = 0.24; nova.metallic = 1.0
        case .vidro:
            nova.roughness = 0.06; nova.metallic = 0.0
            nova.blending = .transparent(opacity: 0.42)
        case .luz:
            nova.roughness = 0.5
            nova.emissiveColor = .init(color: cor)
            nova.emissiveIntensity = 1.6
        }
        tintas[chave] = nova
        return nova
    }

    static func cor(_ cor: Cor) -> NSColor {
        let (r, g, b) = cor.partes
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func malha(_ nome: String, _ pontos: [SIMD3<Float>], _ normais: [SIMD3<Float>], _ faces: [UInt32]) -> MeshResource {
        var descricao = MeshDescriptor(name: nome)
        descricao.positions = .init(pontos)
        descricao.normals = .init(normais)
        descricao.primitives = .triangles(faces)
        // As malhas são fixas ou têm medidas já conferidas. Se uma falhar, uma caixa é melhor que fechar o App.
        return (try? .generate(from: [descricao])) ?? .generateBox(size: 1)
    }

    private static func piramide() -> MeshResource {
        let ponta: SIMD3<Float> = [0, 0.5, 0]
        let base: [SIMD3<Float>] = [[-0.5, -0.5, 0.5], [0.5, -0.5, 0.5], [0.5, -0.5, -0.5], [-0.5, -0.5, -0.5]]
        var pontos: [SIMD3<Float>] = [], normais: [SIMD3<Float>] = [], faces: [UInt32] = []
        func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            let inicio = UInt32(pontos.count)
            pontos += [a, b, c]
            normais += Array(repeating: simd_normalize(simd_cross(b - a, c - a)), count: 3)
            faces += [inicio, inicio + 1, inicio + 2]
        }
        for lado in 0..<4 { face(base[lado], base[(lado + 1) % 4], ponta) }
        face(base[0], base[3], base[2])
        face(base[0], base[2], base[1])
        return malha("piramide", pontos, normais, faces)
    }

    /// Deitado no chão. A altura é a grossura.
    private static func anel(_ medida: SIMD3<Float>) -> MeshResource {
        let voltas = 48, lados = 14
        let grossura = min(medida.y, medida.x * 0.9, medida.z * 0.9) / 2
        let raioX = medida.x / 2 - grossura, raioZ = medida.z / 2 - grossura
        var pontos: [SIMD3<Float>] = [], normais: [SIMD3<Float>] = [], faces: [UInt32] = []
        for volta in 0...voltas {
            let a = Float(volta) / Float(voltas) * 2 * .pi
            for lado in 0...lados {
                let b = Float(lado) / Float(lados) * 2 * .pi
                let normal: SIMD3<Float> = [cos(a) * cos(b), sin(b), sin(a) * cos(b)]
                pontos.append([cos(a) * raioX, 0, sin(a) * raioZ] + normal * grossura)
                normais.append(normal)
            }
        }
        let fila = UInt32(lados + 1)
        for volta in 0..<UInt32(voltas) {
            for lado in 0..<UInt32(lados) {
                let i = volta * fila + lado
                faces += [i, i + 1, i + fila, i + 1, i + fila + 1, i + fila]
            }
        }
        return malha("anel", pontos, normais, faces)
    }
}

/// Números que parecem ao acaso e saem sempre iguais.
private struct Sorteio {
    private var estado: UInt64
    init(semente: UInt64) { estado = semente &* 0x9E37_79B9_7F4A_7C15 | 1 }
    /// De 0 a 1.
    mutating func proximo() -> Double {
        estado ^= estado << 13
        estado ^= estado >> 7
        estado ^= estado << 17
        return Double(estado >> 11) / Double(1 << 53)
    }
}

/// As cores de cada céu e de cada chão.
@MainActor
private struct Paleta {
    let alto: NSColor
    let meio: NSColor
    let horizonte: NSColor
    let baixo: NSColor
    let sol: NSColor
    let forca: Float
    let direcao: SIMD3<Float>
    var escuro = false
    var estrelas = 0
    var aurora = false

    private static func c(_ hexa: String) -> NSColor { OficinaDeFormas.cor(Cor(hexa)!) }

    static func de(_ ceu: Ceu) -> Paleta {
        switch ceu {
        case .amanhecer:
            Paleta(
                alto: c("#7FA6D9"), meio: c("#F2C6C0"), horizonte: c("#FFE0B8"), baixo: c("#E9C9C4"), sol: c("#FFD2A1"), forca: 2_600,
                direcao: simd_normalize([0.85, 0.42, 0.45])
            )
        case .relogio, .dia:
            Paleta(
                alto: c("#3F86D6"), meio: c("#8EC3EE"), horizonte: c("#DDF0FA"), baixo: c("#BFDDF0"), sol: c("#FFF1D6"), forca: 2_700,
                direcao: simd_normalize([0.5, 0.95, 0.55])
            )
        case .entardecer:
            Paleta(
                alto: c("#3B3F86"), meio: c("#C76B86"), horizonte: c("#FFB067"), baixo: c("#8A5A86"), sol: c("#FF9E5E"), forca: 3_800,
                direcao: simd_normalize([-0.9, 0.38, 0.4])
            )
        case .noite:
            Paleta(
                alto: c("#070B22"), meio: c("#111B45"), horizonte: c("#2B3A72"), baixo: c("#0D1436"), sol: c("#A9C1FF"), forca: 1_300,
                direcao: simd_normalize([-0.4, 0.8, 0.5]), escuro: true, estrelas: 900
            )
        case .aurora:
            Paleta(
                alto: c("#050A1E"), meio: c("#0C2440"), horizonte: c("#1E5560"), baixo: c("#081A2C"), sol: c("#B9F5EA"), forca: 1_300,
                direcao: simd_normalize([0.3, 0.85, -0.5]), escuro: true, estrelas: 700, aurora: true
            )
        }
    }

    static func chao(_ chao: Chao) -> (topo: Cor, terra: Cor, pedra: Cor, tufo: Cor, flor: Cor, pedrinha: Cor, manchaClara: Cor, manchaEscura: Cor) {
        func t(
            _ a: String, _ b: String, _ c: String, _ d: String, _ e: String, _ f: String, _ g: String, _ h: String
        ) -> (Cor, Cor, Cor, Cor, Cor, Cor, Cor, Cor) {
            (Cor(a)!, Cor(b)!, Cor(c)!, Cor(d)!, Cor(e)!, Cor(f)!, Cor(g)!, Cor(h)!)
        }
        return switch chao {
        case .grama: t("#6FA64C", "#8A6242", "#7C7470", "#4E8A3A", "#F4A6C0", "#B9B2A6", "#78AF54", "#669C46")
        case .areia: t("#E8CF9A", "#C9A46A", "#A5835C", "#B7A65E", "#F0825A", "#D8C3A0", "#EDD7A6", "#E1C68E")
        case .neve: t("#EEF4FA", "#B9C7D6", "#7F8CA0", "#C9DCEB", "#9CC7F0", "#D5DEE8", "#F5F9FD", "#E3ECF5")
        case .pedra: t("#A9A59E", "#7F7A74", "#5E5A57", "#7E8F6A", "#D8B25A", "#8B867F", "#B2AEA7", "#9F9B94")
        case .lua: t("#B8B6C4", "#7C7A8C", "#55536A", "#8F8DA3", "#8FE3FF", "#9A98AA", "#C2C0CD", "#AAA8B8")
        }
    }

    /// O céu em volta de tudo: 360 graus de largura e 180 de altura.
    func imagem(largura: Int) -> CGImage? {
        let altura = largura / 2
        guard let espaco = CGColorSpace(name: CGColorSpace.sRGB), let tela = CGContext(
            data: nil, width: largura, height: altura, bitsPerComponent: 8, bytesPerRow: 0, space: espaco,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let cores = [baixo, baixo, horizonte, meio, alto, alto].map(\.cgColor) as CFArray
        guard let faixa = CGGradient(colorsSpace: espaco, colors: cores, locations: [0, 0.36, 0.5, 0.66, 0.9, 1]) else { return nil }
        tela.drawLinearGradient(faixa, start: .zero, end: CGPoint(x: 0, y: altura), options: [])
        var sorte = Sorteio(semente: 42)
        for _ in 0..<estrelas {
            let x = sorte.proximo() * Double(largura), y = Double(altura) * (0.53 + 0.45 * sorte.proximo()), t = Double(largura) / 4_096 * (1.4 + sorte.proximo() * 2.4)
            tela.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0.95, alpha: 0.35 + 0.65 * sorte.proximo()))
            tela.fillEllipse(in: CGRect(x: x, y: y, width: t, height: t))
        }
        if aurora {
            for (indice, hexa) in ["#4DFFB0", "#38D6C8", "#9A6BFF"].enumerated() {
                let (r, g, b) = Cor(hexa)!.partes
                for coluna in stride(from: 0, to: largura, by: 2) {
                    let a = Double(coluna) / Double(largura) * 2 * .pi
                    let base = Double(altura) * (0.535 + 0.035 * Double(indice) + 0.02 * sin(a * 2 + Double(indice)) + 0.012 * sin(a * 7))
                    let alto = Double(altura) * (0.13 + 0.06 * sin(a * 3 + Double(indice) * 2))
                    guard let brilho = CGGradient(
                        colorsSpace: espaco,
                        colors: [CGColor(srgbRed: r, green: g, blue: b, alpha: 0), CGColor(srgbRed: r, green: g, blue: b, alpha: 0.55), CGColor(srgbRed: r, green: g, blue: b, alpha: 0)] as CFArray,
                        locations: [0, 0.2, 1]
                    ) else { continue }
                    tela.saveGState()
                    tela.clip(to: CGRect(x: coluna, y: Int(base), width: 2, height: Int(alto) + 1))
                    tela.drawLinearGradient(brilho, start: CGPoint(x: 0, y: base), end: CGPoint(x: 0, y: base + alto), options: [])
                    tela.restoreGState()
                }
            }
        }
        return tela.makeImage()
    }
}
#endif
