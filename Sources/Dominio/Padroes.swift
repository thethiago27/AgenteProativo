import Foundation

/// A primeira mensagem de uma conversa da pessoa: o que ela pediu e quando.
public struct PedidoDaPessoa: Hashable, Sendable {
    public let texto: String
    public let quando: Date

    public init(texto: String, quando: Date) {
        self.texto = texto
        self.quando = quando
    }
}

/// Um pedido que a pessoa repete em dias diferentes, com o horário de uma rotina que o faria por ela.
public struct Padrao: Hashable, Sendable {
    /// Os `Termos` do primeiro pedido do grupo, com um espaço entre eles. Quem guarda o que já sugeriu guarda isto.
    public let chave: String
    /// O primeiro pedido do grupo, em uma linha, sem links completos nem segredos, com até 200 letras.
    public let exemplo: String
    /// Quantos pedidos parecidos, nos últimos 60 dias.
    public let vezes: Int
    /// Em quantos dias diferentes.
    public let dias: Int
    /// No começo da hora mais comum do grupo, no dia da semana mais comum dele ou de segunda a sexta.
    public let cron: ExpressaoCron

    public init(chave: String, exemplo: String, vezes: Int, dias: Int, cron: ExpressaoCron) {
        self.chave = chave
        self.exemplo = exemplo
        self.vezes = vezes
        self.dias = dias
        self.cron = cron
    }
}

/// Acha o que a pessoa pede sempre, só com regras em código: nada daqui usa o Claude.
public enum DetectorDePadroes {
    /// Só contam os pedidos de até 60 dias atrás.
    public static let janelaEmDias = 60
    public static let minimoDePedidos = 3
    public static let minimoDeDias = 3
    /// Dois pedidos são parecidos quando o Jaccard dos `Termos` deles chega a isto.
    public static let semelhancaMinima = 0.5
    public static let maximoDoExemplo = 200

    /// Ordena por data e texto antes de agrupar, então a ordem da entrada não importa.
    ///
    /// Do mais antigo para o mais novo, cada pedido entra no grupo cujo primeiro pedido mais se parece com ele, ou abre um grupo
    /// novo. O primeiro pedido dá a chave e o exemplo do Padrão. Um grupo é Padrão quando tem 3 pedidos em 3 dias diferentes e
    /// eles se concentram:
    /// - num mesmo dia da semana: esse dia reúne 3 dias ou mais e mais da metade dos dias do grupo. Quem pede todo dia útil tem
    ///   cada dia da semana com uma parte pequena dos dias, então esse hábito não vira "toda segunda";
    /// - ou nos dias úteis: de segunda a sexta, o grupo tem 3 dias ou mais e mais da metade dos dias dele.
    ///
    /// O cron é `0 <hora> * * <dia>` ou `0 <hora> * * 1-5`. A hora é a mais comum entre os pedidos do grupo e, em empate, a mais
    /// cedo, para a rotina chegar antes do pedido. Ficam de fora o Padrão parecido com uma chave de `jaSugeridos` e o parecido
    /// com uma rotina ativa. Os Padrões vêm do que tem mais pedidos para o que tem menos.
    public static func detectar(
        _ pedidos: [PedidoDaPessoa], rotinas: [Rotina], jaSugeridos: Set<String>, agora: Date, fuso: TimeZone
    ) -> [Padrao] {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let desde = agora.addingTimeInterval(-Double(janelaEmDias) * 86_400)
        let candidatos = pedidos
            .filter { (desde...agora).contains($0.quando) }
            .sorted { ($0.quando, $0.texto) < ($1.quando, $1.texto) }
            .compactMap(Candidato.init)

        let ativas = rotinas.filter(\.ativa)
        return agrupar(candidatos)
            .compactMap { reconhecer($0, calendario) }
            .filter { padrao in
                // Chave igual ou parecida: quando o pedido mais antigo sai da janela, o grupo ganha outro primeiro pedido.
                !jaSugeridos.contains(padrao.chave) && !jaSugeridos.contains { parecidos(padrao.chave, $0) }
                    && !ativas.contains { parecido(padrao, com: $0) }
            }
            .sorted {
                if $0.vezes != $1.vezes { return $0.vezes > $1.vezes }
                if $0.dias != $1.dias { return $0.dias > $1.dias }
                return $0.chave < $1.chave
            }
    }

    /// O Jaccard dos `Termos` dos dois textos chega a `semelhancaMinima`.
    static func parecidos(_ um: String, _ outro: String) -> Bool {
        jaccard(Set(Termos.de(um)), Set(Termos.de(outro))) >= semelhancaMinima
    }

    /// O primeiro pedido do Padrão se parece com o título, com o texto ou com o pedido da rotina.
    public static func parecido(_ padrao: Padrao, com rotina: Rotina) -> Bool {
        [rotina.titulo, rotina.objetivo, rotina.pedido].contains { parecidos(padrao.chave, $0) }
    }

    /// O que os dois têm em comum sobre o que têm ao todo. Zero quando falta um dos lados.
    private static func jaccard(_ um: Set<String>, _ outro: Set<String>) -> Double {
        let comuns = um.intersection(outro).count
        let aoTodo = um.count + outro.count - comuns
        return aoTodo == 0 ? 0 : Double(comuns) / Double(aoTodo)
    }

    // MARK: Grupos

    /// Um pedido já limpo, com os termos que vão para a comparação.
    private struct Candidato {
        let quando: Date
        let texto: String
        let termos: [String]
        let conjunto: Set<String>

        var chave: String { termos.joined(separator: " ") }

        /// Nulo quando o pedido não tem nenhuma palavra que valha comparar, como "?" ou um emoji.
        init?(_ pedido: PedidoDaPessoa) {
            let texto = DetectorDePadroes.limpar(pedido.texto)
            let termos = Termos.de(texto)
            guard !termos.isEmpty else { return nil }
            quando = pedido.quando
            self.texto = texto
            self.termos = termos
            conjunto = Set(termos)
        }
    }

    private struct Grupo {
        let lider: Candidato
        var membros: [Candidato]
    }

    /// Em uma linha, sem links completos nem segredos: o texto vai para o Material e a chave vai para o disco.
    private static func limpar(_ texto: String) -> String {
        Segredos.ocultar(Links.soSite(texto)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Do pedido mais antigo para o mais novo, cada um entra no grupo do líder a que mais se parece. Em empate, no que começou antes.
    private static func agrupar(_ candidatos: [Candidato]) -> [Grupo] {
        var grupos: [Grupo] = []
        for candidato in candidatos {
            var melhor: (posicao: Int, nota: Double)?
            for (posicao, grupo) in grupos.enumerated() {
                let nota = jaccard(candidato.conjunto, grupo.lider.conjunto)
                if nota >= semelhancaMinima, nota > (melhor?.nota ?? 0) { melhor = (posicao, nota) }
            }
            if let melhor {
                grupos[melhor.posicao].membros.append(candidato)
            } else {
                grupos.append(Grupo(lider: candidato, membros: [candidato]))
            }
        }
        return grupos
    }

    // MARK: Horário

    /// Nulo quando o grupo não se repete o bastante, nem num dia da semana nem nos dias úteis.
    private static func reconhecer(_ grupo: Grupo, _ calendario: Calendar) -> Padrao? {
        guard grupo.membros.count >= minimoDePedidos else { return nil }
        let dias = Set(grupo.membros.map { calendario.startOfDay(for: $0.quando) })
        guard dias.count >= minimoDeDias else { return nil }

        // Como no cron: de 0, domingo, a 6.
        func diaDaSemana(_ data: Date) -> Int { calendario.component(.weekday, from: data) - 1 }
        var diasPorDiaDaSemana: [Int: Int] = [:]
        for dia in dias { diasPorDiaDaSemana[diaDaSemana(dia), default: 0] += 1 }
        let diasUteis = (1...5).reduce(0) { $0 + (diasPorDiaDaSemana[$1] ?? 0) }
        // Em empate, o dia que vem antes na semana. Só vale quando passa da metade, e então não há empate.
        guard let (maisComum, nele) = diasPorDiaDaSemana.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }) else { return nil }

        let campo: String
        if nele >= minimoDeDias, nele * 2 > dias.count {
            campo = String(maisComum)
        } else if diasUteis >= minimoDeDias, diasUteis * 2 > dias.count {
            campo = "1-5"
        } else {
            return nil
        }

        var pedidosPorHora: [Int: Int] = [:]
        for membro in grupo.membros { pedidosPorHora[calendario.component(.hour, from: membro.quando), default: 0] += 1 }
        // Em empate, a hora mais cedo.
        guard let hora = pedidosPorHora.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key,
              let cron = try? ExpressaoCron("0 \(hora) * * \(campo)")
        else { return nil }

        let exemplo = grupo.lider.texto
        return Padrao(
            chave: grupo.lider.chave,
            exemplo: exemplo.count > maximoDoExemplo ? String(exemplo.prefix(maximoDoExemplo)) + "…" : exemplo,
            vezes: grupo.membros.count, dias: dias.count, cron: cron
        )
    }
}
