import Foundation

/// Reconhece um Tema escrito de jeitos diferentes: "Corrida", "corrida " e "CORRIDA" são o mesmo.
public enum ChavesDoTema {
    /// Sem maiúsculas, sem acentos e com espaços simples.
    public static func de(_ tema: String) -> String { Preparacoes.serie(tema) }

    public static func chaves(_ temas: [String]) -> Set<String> { Set(temas.map(de)).subtracting([""]) }
}

/// O que o Feed aprendeu com o que a pessoa fez de cada Item. É uma conta pura, feita no Mac, e cada regra tem um motivo que a
/// aba Feed mostra. Espelha as `Preferencias` da Iniciativa.
public struct InteressesDoFeed: Hashable, Sendable {
    public static let janelaEmDias = 90
    public static let meiaVidaEmDias = 30.0
    public static let diasDoSilencio = 30
    public static let recusasParaSilenciar = 3
    /// Passou disto depois de aparecer na tela, sem a pessoa fazer nada, o Item foi Ignorado.
    public static let diasParaIgnorar = 3
    public static let alto = 0.7
    public static let baixo = 0.3

    /// Um Tema como apareceu no Item mais novo que o tem.
    private struct Conta: Hashable, Sendable {
        var nome: String
        var positivo = 0.0
        var negativo = 0.0
        var sinais: [SinalDoFeed: Int] = [:]
        /// Entre 0 e 1. Sem nenhum Sinal é 0,5: não se sabe.
        var interesse: Double { (positivo + 1) / (positivo + negativo + 2) }

        mutating func somar(_ sinal: SinalDoFeed, _ peso: Double) {
            if sinal.ehPositivo { positivo += peso } else { negativo += peso }
            sinais[sinal, default: 0] += 1
        }
    }

    private let temas: [String: Conta]
    private let tipos: [TipoDeItem: Conta]
    /// Chave de cada Tema silenciado, e até quando.
    public let silenciados: [String: Date]
    /// Com a grafia do Item mais novo, do maior interesse para o menor.
    public let temasEmAlta: [String]
    /// Do menor interesse para o maior.
    public let temasComPoucoInteresse: [String]
    public let tiposEmAlta: [TipoDeItem]
    public let tiposBaixos: [TipoDeItem]
    /// O que aprendeu e por quê, em português, uma frase por linha da aba Feed.
    public let motivos: [String]
    /// O mesmo, como vai no pedido da Curadoria. Vazio quando não aprendeu nada.
    public let paraOPrompt: String

    /// Só contam os Itens que chegaram nos últimos 90 dias e depois de `desde`, a hora do último Esquecer o que aprendeu.
    public static func calcular(_ itens: [ItemDoFeed], desde: Date?, agora: Date, fuso: TimeZone = .current) -> InteressesDoFeed {
        InteressesDoFeed(itens.filter { item in
            item.chegou <= agora && dias(desde: item.chegou, ate: agora) <= Double(janelaEmDias) && (desde.map { item.chegou > $0 } ?? true)
        }, agora: agora, fuso: fuso)
    }

    private init(_ itens: [ItemDoFeed], agora: Date, fuso: TimeZone) {
        var temas: [String: Conta] = [:]
        var tipos: [TipoDeItem: Conta] = [:]
        // Do mais antigo para o mais novo: a última grafia de um Tema é a que fica.
        for item in itens.sorted(by: { $0.chegou < $1.chegou }) {
            guard let sinal = Self.sinal(de: item, em: agora) else { continue }
            let peso = abs(sinal.peso) * pow(0.5, Self.dias(desde: item.chegou, ate: agora) / Self.meiaVidaEmDias)
            tipos[item.tipo, default: Conta(nome: item.tipo.titulo)].somar(sinal, peso)
            // Um Item com o mesmo Tema duas vezes ensina uma vez só.
            var contados: Set<String> = []
            for tema in item.temas {
                let chave = ChavesDoTema.de(tema)
                guard !chave.isEmpty, contados.insert(chave).inserted else { continue }
                temas[chave, default: Conta(nome: tema)].somar(sinal, peso)
                temas[chave]?.nome = tema
            }
        }
        self.temas = temas
        self.tipos = tipos

        var silenciados: [String: Date] = [:]
        let recentes = itens.filter { Self.dias(desde: $0.chegou, ate: agora) <= Double(Self.diasDoSilencio) }
        for chave in temas.keys {
            let doTema = recentes.filter { ChavesDoTema.chaves($0.temas).contains(chave) }
            let recusas = doTema.filter { $0.reacao == .naoInteressa }
            guard recusas.count >= Self.recusasParaSilenciar, !doTema.contains(where: { Self.sinal(de: $0, em: agora)?.ehPositivo == true }),
                let ultima = recusas.map({ $0.reagiuEm ?? $0.chegou }).max()
            else { continue }
            let ate = ultima.addingTimeInterval(Double(Self.diasDoSilencio) * 86_400)
            if agora < ate { silenciados[chave] = ate }
        }
        self.silenciados = silenciados

        // Um Tema silenciado já está de fora: não aparece também como de pouco interesse.
        let falados = temas.filter { silenciados[$0.key] == nil }
        let emAlta = falados.filter { $0.value.interesse >= Self.alto }
            .sorted { ($1.value.interesse, $0.key) < ($0.value.interesse, $1.key) }.map(\.value)
        let poucos = falados.filter { $0.value.interesse <= Self.baixo }
            .sorted { ($0.value.interesse, $0.key) < ($1.value.interesse, $1.key) }.map(\.value)
        temasEmAlta = emAlta.map(\.nome)
        temasComPoucoInteresse = poucos.map(\.nome)
        tiposEmAlta = TipoDeItem.allCases.filter { (tipos[$0]?.interesse ?? 0.5) >= Self.alto }
        tiposBaixos = TipoDeItem.allCases.filter { (tipos[$0]?.interesse ?? 0.5) <= Self.baixo }

        let calados = silenciados.sorted { ($0.value, $0.key) < ($1.value, $1.key) }
            .map { (nome: temas[$0.key]?.nome ?? $0.key, ate: Self.data($0.value, fuso), sinais: temas[$0.key].map(Self.contar) ?? "") }
        motivos = emAlta.map { "Mais de \"\($0.nome)\": \(Self.contar($0))." }
            + poucos.map { "Menos de \"\($0.nome)\": \(Self.contar($0))." }
            + calados.map { "Nada de \"\($0.nome)\" até \($0.ate): \($0.sinais), e nada a favor nos últimos \(Self.diasDoSilencio) dias." }
            + tiposEmAlta.map { "Mais itens do tipo \($0.titulo): \(Self.contar(tipos[$0]!))." }
            + tiposBaixos.map { "Menos itens do tipo \($0.titulo): \(Self.contar(tipos[$0]!))." }

        func lista(_ inicio: String, _ nomes: [String]) -> String? { nomes.isEmpty ? nil : "\(inicio): \(nomes.joined(separator: ", "))." }
        paraOPrompt = [
            lista("Temas em alta", temasEmAlta),
            lista("Temas com pouco interesse", temasComPoucoInteresse),
            lista("Temas silenciados, que não entram", calados.map { "\($0.nome) (até \($0.ate))" }),
            lista("Tipos em alta", tiposEmAlta.map(\.titulo)),
            lista("Tipos com pouco interesse", tiposBaixos.map(\.titulo)),
        ].compactMap(\.self).joined(separator: "\n")
    }

    public func interesse(tema: String) -> Double { temas[ChavesDoTema.de(tema)]?.interesse ?? 0.5 }
    public func interesse(tipo: TipoDeItem) -> Double { tipos[tipo]?.interesse ?? 0.5 }
    /// Até quando o Tema fica de fora. Nulo quando não está silenciado.
    public func silenciado(tema: String) -> Date? { silenciados[ChavesDoTema.de(tema)] }

    /// Só o Sinal mais forte do Item vale. Nulo enquanto ele não ensina nada: é Novo, ou apareceu há pouco.
    static func sinal(de item: ItemDoFeed, em agora: Date) -> SinalDoFeed? {
        switch item.reacao {
        case .interessa: return .interessa
        case .naoInteressa: return .naoInteressa
        case nil: break
        }
        if item.conversaEm != nil { return .conversou }
        if item.abertoEm != nil { return .abriu }
        if let visto = item.visto, dias(desde: visto, ate: agora) > Double(diasParaIgnorar) { return .ignorado }
        return nil
    }

    private static func dias(desde inicio: Date, ate fim: Date) -> Double { fim.timeIntervalSince(inicio) / 86_400 }

    /// "3 Me interessa e 1 aberto".
    private static func contar(_ conta: Conta) -> String {
        let partes = SinalDoFeed.allCases.compactMap { sinal -> String? in
            guard let vezes = conta.sinais[sinal], vezes > 0 else { return nil }
            switch sinal {
            case .interessa: return "\(vezes) Me interessa"
            case .naoInteressa: return "\(vezes) Não me interessa"
            case .conversou: return vezes == 1 ? "1 conversa" : "\(vezes) conversas"
            case .abriu: return vezes == 1 ? "1 aberto" : "\(vezes) abertos"
            case .ignorado: return vezes == 1 ? "1 ignorado" : "\(vezes) ignorados"
            }
        }
        guard partes.count > 1 else { return partes.first ?? "" }
        return partes.dropLast().joined(separator: ", ") + " e " + partes.last!
    }

    private static func data(_ data: Date, _ fuso: TimeZone) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let partes = calendario.dateComponents([.day, .month, .year], from: data)
        return String(format: "%02d/%02d/%04d", partes.day ?? 1, partes.month ?? 1, partes.year ?? 2026)
    }
}
