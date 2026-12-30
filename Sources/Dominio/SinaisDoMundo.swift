import Foundation

/// Como vai um projeto. Calculado em código com o que já está neste Mac: mostrar isto não gasta o plano.
public enum SinalDaCasa: Hashable, Sendable {
    case calmo
    case trabalhando(String)
    case problema(String)

    public static let diasDoCI = 7

    public var nome: String {
        switch self {
        case .calmo: "calmo"
        case .trabalhando: "trabalhando"
        case .problema: "com problema"
        }
    }

    public var motivo: String? {
        switch self {
        case .calmo: nil
        case .trabalhando(let motivo), .problema(let motivo): motivo
        }
    }

    /// `bloqueios` são quantas condições de bloqueio há nos PRs acompanhados do projeto.
    public static func de(_ projeto: Repositorio, estado: Estado, prs: [EstadoDePRDoAgente], bloqueios: Int, agora: Date) -> SinalDaCasa {
        let ultimoCI = estado.historico.filter { $0.evento.repositorio == projeto && $0.evento.tipo == .ciFalhou }.max { $0.quando < $1.quando }
        if let ultimoCI, agora.timeIntervalSince(ultimoCI.quando) <= Double(diasDoCI) * 86_400 {
            if ultimoCI.situacao == .falhou { return .problema("O CI falhou, e o agente não conseguiu corrigir.") }
            if ultimoCI.situacao == .avisado { return .problema("O CI falhou e espera por você.") }
        }
        if bloqueios > 0 { return .problema(bloqueios == 1 ? "Um PR acompanhado está bloqueado." : "Há \(bloqueios) bloqueios em PRs acompanhados.") }
        if estado.emAndamento?.repositorio == projeto { return .trabalhando("O agente está trabalhando aqui agora.") }
        let naFila = estado.fila.count { $0.repositorio == projeto }
        if naFila > 0 { return .trabalhando(naFila == 1 ? "Há uma tarefa na fila." : "Há \(naFila) tarefas na fila.") }
        let abertos = prs.count { $0.repositorio == projeto && $0.situacao == .aberto }
        if abertos > 0 { return .trabalhando(abertos == 1 ? "Há um PR do agente aberto." : "Há \(abertos) PRs do agente abertos.") }
        return .calmo
    }
}

/// Uma Pendência aberta, na Praça. Vive só na tela: nunca vai para o `mundo.json` nem para o Claude.
public struct Lanterna: Hashable, Identifiable, Sendable {
    public static let maximo = 12
    public let id: Pendencia.ID
    public let titulo: String
    public let atrasada: Bool

    /// As atrasadas primeiro, depois as de prazo mais perto. `sobra` é quantas não couberam.
    public static func acender(_ pendencias: [Pendencia], agora: Date, fuso: TimeZone = .current) -> (lanternas: [Lanterna], sobra: Int) {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let hoje = calendario.startOfDay(for: agora)
        let abertas = pendencias.filter { $0.situacao == .aberta && ($0.esperarAte ?? .distantPast) <= agora }
            .sorted { ($0.prazo ?? .distantFuture, $0.desde, $0.id.uuidString) < ($1.prazo ?? .distantFuture, $1.desde, $1.id.uuidString) }
        let lanternas = abertas.prefix(maximo).map { Lanterna(id: $0.id, titulo: $0.titulo, atrasada: $0.prazo.map { $0 < hoje } ?? false) }
        return (lanternas, abertas.count - lanternas.count)
    }
}

extension Mundo {
    /// Dá uma Casa a cada projeto que não tem e tira a dos que o App não conhece mais, se ela ainda é a padrão. O lugar de cada uma
    /// é escolhido uma vez só e fica gravado.
    public mutating func assentar(_ projetos: [String], agora: Date) {
        let conhecidos = Set(projetos)
        criacoes.removeAll { criacao in criacao.projeto.map { !conhecidos.contains($0) && criacao.autor == .app } ?? false }
        for projeto in conhecidos.sorted() where casa(de: projeto) == nil {
            let pecas = CasaPadrao.pecas(de: projeto)
            // Em volta da Praça, a um ângulo que espalha bem qualquer quantidade.
            let angulo = Double(criacoes.count { $0.projeto != nil }) * 2.399_963 - .pi / 2
            let perto = Lugar(x: (16 * cos(angulo) * 10).rounded() / 10, z: (16 * sin(angulo) * 10).rounded() / 10)
            guard let vaga = vaga(raio: Criacao.raio(pecas, .parado), perto: perto) else { continue }
            let nome = projeto.split(separator: "/").last.map(String.init) ?? projeto
            criacoes.append(Criacao(
                numero: proximoNumero, nome: String(nome.prefix(Self.maximoDoNome)), frase: "A casa do projeto \(projeto).", pecas: pecas, lugar: vaga,
                // De frente para a Praça.
                giro: (atan2(-vaga.x, -vaga.z) * 180 / .pi).rounded(), projeto: projeto, autor: .app, criada: agora, vista: agora
            ))
            proximoNumero += 1
        }
    }
}

/// A Casa que o App desenha enquanto o Assistente não imagina outra. As cores e os andares saem do nome do projeto.
enum CasaPadrao {
    private static let paredes = ["#E8D5B7", "#D9E4DD", "#F3C9B5", "#CFD8E8", "#EADCF0", "#F1E3A9"].map { Cor($0)! }
    private static let telhados = ["#B5533C", "#3F6C7A", "#7A4E7E", "#5B7F4B", "#C27C2C", "#4A5A8A"].map { Cor($0)! }
    private static let pedra = Cor("#9A948C")!, madeira = Cor("#6B4A32")!, janela = Cor("#FFD98A")!

    static func pecas(de projeto: String) -> [Peca] {
        // FNV-1a: o `Hasher` muda a cada vez que o App abre.
        let sorte = projeto.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let parede = paredes[Int(sorte % 6)], telhado = telhados[Int(sorte / 6 % 6)]
        let andares = 1 + Int(sorte / 36 % 3)
        let corpo = Double(andares) * 1.9 + 0.5
        var pecas = [
            Peca(.caixa, cor: pedra, tamanho: Vetor(4.4, 0.3, 4.4), posicao: Vetor(0, 0.15, 0)),
            Peca(.caixa, cor: parede, tamanho: Vetor(3.4, corpo, 3.4), posicao: Vetor(0, 0.3 + corpo / 2, 0)),
            Peca(.piramide, cor: telhado, tamanho: Vetor(4.6, 1.9, 4.6), posicao: Vetor(0, 0.3 + corpo + 0.95, 0)),
            Peca(.caixa, cor: madeira, tamanho: Vetor(0.9, 1.5, 0.12), posicao: Vetor(0, 1.05, 1.72)),
            Peca(.cilindro, cor: pedra, tamanho: Vetor(0.45, 1.6, 0.45), posicao: Vetor(1.1, 0.3 + corpo + 0.9, -0.7)),
        ]
        for andar in 0..<andares {
            let altura = 1.5 + Double(andar) * 1.9
            // Na frente, dos lados da porta. Atrás e nas laterais também: a câmera dá a volta.
            for lado in [-1.05, 1.05] {
                pecas.append(Peca(.caixa, cor: janela, tamanho: Vetor(0.6, 0.7, 0.1), posicao: Vetor(lado, altura, 1.72), material: .luz))
                pecas.append(Peca(.caixa, cor: janela, tamanho: Vetor(0.6, 0.7, 0.1), posicao: Vetor(lado, altura, -1.72), material: .luz))
            }
            for lado in [-1.72, 1.72] {
                pecas.append(Peca(.caixa, cor: janela, tamanho: Vetor(0.1, 0.7, 0.6), posicao: Vetor(lado, altura, 0), material: .luz))
            }
        }
        return pecas
    }
}
