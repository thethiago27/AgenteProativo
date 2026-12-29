import Dominio
import Foundation

/// O que o app junta em código antes de abrir o Claude para um Momento.
public struct Material: Hashable, Sendable {
    public let momento: Momento
    public let texto: String
    public let vazio: Bool
    public let motivoSeVazio: String?
    /// Verdadeiro quando o Material tem compromisso, e-mail, Pendência Pessoal ou Episódio Pessoal.
    public let pessoal: Bool
    /// Textos pessoais que entram nos `vestigios` para impedir vazamento em endereços.
    public let textosPessoais: [String]
    /// Chaves de Padrões incluídos na revisão da semana, para não voltarem nas próximas.
    public let padroesIncluidos: [String]
    /// Padrões completos detectados na revisão da semana, para preencher justificativa nos cartões de rotina (Req 22.1).
    public let padroes: [Padrao]
    /// Série da reunião, quando é preparação de reunião.
    public let serieDaReuniao: String?

    public init(
        momento: Momento, texto: String, vazio: Bool, motivoSeVazio: String? = nil,
        pessoal: Bool = false, textosPessoais: [String] = [], padroesIncluidos: [String] = [],
        padroes: [Padrao] = [], serieDaReuniao: String? = nil
    ) {
        self.momento = momento
        self.texto = texto
        self.vazio = vazio
        self.motivoSeVazio = motivoSeVazio
        self.pessoal = pessoal
        self.textosPessoais = textosPessoais
        self.padroesIncluidos = padroesIncluidos
        self.padroes = padroes
        self.serieDaReuniao = serieDaReuniao
    }

    func guardar(em vestigios: inout Vestigios) {
        for texto in textosPessoais { vestigios.guardar(texto) }
    }
}

/// Montadores puros dos Materiais dos Momentos (sem chamar o Claude).
public enum Materiais {
    // MARK: Resumo da manhã

    public static func manha(
        compromissos: [Compromisso], pendencias: Pendencias, registros: [Registro],
        desde: Date?, avisosDeFalha: [String] = [], agora: Date, fuso: TimeZone
    ) -> Material {
        let cal = calendario(fuso)
        let inicioHoje = cal.startOfDay(for: agora)
        let inicioAmanha = cal.date(byAdding: .day, value: 1, to: inicioHoje) ?? inicioHoje.addingTimeInterval(86_400)

        let deHoje = compromissos
            .filter { $0.fim > inicioHoje && $0.inicio < inicioAmanha }
            .sorted { ($0.inicio, $0.titulo) < ($1.inicio, $1.titulo) }

        let visiveis = pendencias.visiveis(em: agora)
        let atrasadas = visiveis.filter { $0.prazo.map { $0 < inicioHoje } == true }
        let vencemHoje = visiveis.filter { $0.prazo.map { $0 >= inicioHoje && $0 < inicioAmanha } == true }
        let seguimentos = visiveis.filter { $0.tipo == .meDevem }
        let revisoes = visiveis.filter { $0.tipo == .revisao }
        let referencia = desde ?? inicioHoje.addingTimeInterval(-86_400)
        let entregasAgente = registros.filter { $0.quando >= referencia && $0.situacao != .ignorado }

        if deHoje.isEmpty && atrasadas.isEmpty && vencemHoje.isEmpty && seguimentos.isEmpty && revisoes.isEmpty && entregasAgente.isEmpty {
            return Material(momento: .manha, texto: "", vazio: true, motivoSeVazio: "Nada na agenda, nas pendências nem no agente para resumir hoje.")
        }

        let numReunioes = deHoje.count { !$0.diaInteiro }
        let numPRs = revisoes.count
        let numEntregas = vencemHoje.count

        var secoes: [String] = [
            "Contagens exatas (mantenha exatamente estes números na frase de abertura): \(numReunioes) \(plural(numReunioes, "reunião", "reuniões")), \(numPRs) \(plural(numPRs, "PR pendente", "PRs pendentes")) e \(numEntregas) \(plural(numEntregas, "entrega hoje", "entregas hoje"))"
                + (atrasadas.isEmpty ? "." : " (além de \(atrasadas.count) \(plural(atrasadas.count, "pendência atrasada", "pendências atrasadas")))."),
        ]
        secoes.append(lista("Agenda de hoje", deHoje.map { apresentar($0, agora: agora, fuso: fuso) }))
        secoes.append(lista("Pendências atrasadas", atrasadas.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("Pendências para hoje", vencemHoje.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("Seguimentos (esperando resposta)", seguimentos.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("PRs esperando revisão", revisoes.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("O que o agente fez desde o resumo anterior", entregasAgente.prefix(15).map(Consultas.apresentar)))
        if !avisosDeFalha.isEmpty { secoes.append("Avisos de leitura: " + avisosDeFalha.joined(separator: "; ")) }

        let pendenciasUsadas = atrasadas + vencemHoje + seguimentos + revisoes
        let pessoal = !deHoje.isEmpty || pendenciasUsadas.contains(where: \.pessoal)
        let textosPessoais = extrairTextos(compromissos: deHoje, pendencias: pendenciasUsadas, episodios: [])
        return Material(momento: .manha, texto: secoes.joined(separator: "\n\n"), vazio: false, pessoal: pessoal, textosPessoais: textosPessoais)
    }

    // MARK: Preparação de reunião

    public static func reuniao(
        _ compromisso: Compromisso, episodios: Episodios, pendencias: Pendencias,
        projetosConhecidos: [Repositorio], avisosDeFalha: [String] = [], agora: Date, fuso: TimeZone
    ) -> Material {
        let projeto = projetoCitado(em: compromisso.titulo, conhecidos: projetosConhecidos)
        let epLigados = episodios.ligados(pessoas: compromisso.participantes, titulo: compromisso.titulo, projeto: projeto?.description)
            .sorted { $0.quando > $1.quando }
        let visiveis = pendencias.visiveis(em: agora)
        let pessoasBusca = Set(compromisso.participantes.map(normalizar).filter { !$0.isEmpty })
        let pendLigadas = visiveis.filter { p in
            if !pessoasBusca.isEmpty, !pessoasBusca.isDisjoint(with: Set(p.pessoas.map(normalizar))) { return true }
            if DocumentoMarkdown.iguais(p.titulo, compromisso.titulo) || Acompanhamento.ligados(p.titulo, compromisso.titulo) { return true }
            if let proj = projeto?.description, let pProj = p.projeto, DocumentoMarkdown.iguais(proj, pProj) { return true }
            return false
        }

        var secoes: [String] = [
            "Reunião que vai começar: \(apresentar(compromisso, agora: agora, fuso: fuso))",
            lista("Episódios e decisões anteriores relacionados", epLigados.prefix(15).map { apresentar($0, fuso: fuso) }),
            lista("Pendências relacionadas", pendLigadas.prefix(15).map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }),
        ]
        if let projeto { secoes.append("Projeto relacionado: \(projeto.description)") }
        if !avisosDeFalha.isEmpty { secoes.append("Avisos de leitura: " + avisosDeFalha.joined(separator: "; ")) }

        let textosPessoais = extrairTextos(compromissos: [compromisso], pendencias: pendLigadas, episodios: epLigados)
        return Material(
            momento: .reuniao, texto: secoes.joined(separator: "\n\n"), vazio: false,
            pessoal: true, textosPessoais: textosPessoais, serieDaReuniao: Preparacoes.serie(compromisso.titulo)
        )
    }

    // MARK: Fechamento do dia

    public static func fimDoDia(
        compromissos: [Compromisso], registros: [Registro], pendencias: Pendencias,
        episodios: [Episodio], avisosDeFalha: [String] = [], agora: Date, fuso: TimeZone
    ) -> Material {
        let cal = calendario(fuso)
        let inicioHoje = cal.startOfDay(for: agora)
        let inicioAmanha = cal.date(byAdding: .day, value: 1, to: inicioHoje) ?? inicioHoje.addingTimeInterval(86_400)
        let fimAmanha = cal.date(byAdding: .day, value: 1, to: inicioAmanha) ?? inicioAmanha.addingTimeInterval(86_400)

        let deHoje = compromissos
            .filter { $0.fim > inicioHoje && $0.inicio < inicioAmanha }
            .sorted { ($0.inicio, $0.titulo) < ($1.inicio, $1.titulo) }
        let entregasHoje = registros.filter { $0.quando >= inicioHoje && $0.quando <= agora && $0.situacao != .ignorado }
        let feitasHoje = pendencias.itens.filter { p in
            p.situacao == .feita && p.concluida.map { $0 >= inicioHoje && $0 < inicioAmanha } == true
        }
        let visiveis = pendencias.visiveis(em: agora)
        let paraAmanha = visiveis.filter { $0.prazo.map { $0 >= inicioAmanha && $0 < fimAmanha } == true }
        let atrasadas = visiveis.filter { $0.prazo.map { $0 < inicioAmanha } == true }
        let seguimentos = visiveis.filter { $0.tipo == .meDevem }
        let episodiosHoje = episodios.filter { $0.quando >= inicioHoje && $0.quando < inicioAmanha }

        if deHoje.isEmpty && entregasHoje.isEmpty && feitasHoje.isEmpty && paraAmanha.isEmpty && atrasadas.isEmpty && seguimentos.isEmpty && episodiosHoje.isEmpty {
            return Material(momento: .fimDoDia, texto: "", vazio: true, motivoSeVazio: "Nada registrado hoje para fechar o dia.")
        }

        var secoes: [String] = [
            lista("Compromissos de hoje", deHoje.map { apresentar($0, agora: agora, fuso: fuso) }),
            lista("O que o agente fez hoje", entregasHoje.prefix(15).map(Consultas.apresentar)),
            lista("Pendências concluídas hoje", feitasHoje.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }),
            lista("Pendências para amanhã", paraAmanha.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }),
            lista("Pendências atrasadas ou vencendo hoje", atrasadas.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }),
            lista("Seguimentos (esperando resposta)", seguimentos.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }),
            lista("Episódios de hoje", episodiosHoje.map { apresentar($0, fuso: fuso) }),
        ]
        if !avisosDeFalha.isEmpty { secoes.append("Avisos de leitura: " + avisosDeFalha.joined(separator: "; ")) }

        let pendenciasUsadas = feitasHoje + paraAmanha + atrasadas + seguimentos
        let pessoal = !deHoje.isEmpty || pendenciasUsadas.contains(where: \.pessoal) || episodiosHoje.contains(where: \.pessoal)
        let textosPessoais = extrairTextos(compromissos: deHoje, pendencias: pendenciasUsadas, episodios: episodiosHoje)
        return Material(momento: .fimDoDia, texto: secoes.joined(separator: "\n\n"), vazio: false, pessoal: pessoal, textosPessoais: textosPessoais)
    }

    // MARK: Revisão da semana

    public static func semana(
        objetivos: [Objetivo], pendencias: Pendencias, episodios: [Episodio], registros: [Registro],
        compromissos: [Compromisso], pedidos: [PedidoDaPessoa], rotinas: [Rotina], jaSugeridos: Set<String>,
        itensParaRevisar: Int, avisosDeFalha: [String] = [], agora: Date, fuso: TimeZone
    ) -> Material {
        let cal = calendario(fuso)
        let inicioHoje = cal.startOfDay(for: agora)
        let semanaIntervalo = DateInterval(start: agora.addingTimeInterval(-7 * 86_400), end: agora)

        let acompanhados = Acompanhamento.acompanhar(objetivos, pendencias: pendencias.itens, episodios: episodios, registros: registros, agora: agora)
        let horas = Acompanhamento.horasPorTitulo(compromissos, semana: semanaIntervalo)

        let abertas = pendencias.visiveis(em: agora)
        let feitasNaSemana = pendencias.itens.filter { p in
            p.situacao == .feita && p.concluida.map { $0 >= semanaIntervalo.start && $0 <= agora } == true
        }
        let atrasadas = abertas.filter { $0.prazo.map { $0 < inicioHoje } == true }
        let padroes = Array(DetectorDePadroes.detectar(pedidos, rotinas: rotinas, jaSugeridos: jaSugeridos, agora: agora, fuso: fuso).prefix(3))

        if objetivos.isEmpty && padroes.isEmpty && abertas.isEmpty && feitasNaSemana.isEmpty && atrasadas.isEmpty {
            return Material(momento: .semana, texto: "", vazio: true, motivoSeVazio: "Sem objetivos, pendências nem padrões para revisar esta semana.")
        }

        var secoes: [String] = []
        secoes.append(lista("Objetivos acompanhados", acompanhados.map { item in
            let onde = item.objetivo.projeto.map { " [\($0)]" } ?? " [pessoal]"
            let status = item.parado ? "PARADO há 14+ dias" : "ativo"
            let proc = item.objetivo.procedencia.map { " (confiança: \($0.confianca.rawValue))" } ?? ""
            return "\(item.objetivo.texto)\(onde)\(proc) — \(status); \(item.pendencias.count) pendências ligadas, \(item.episodios.count) episódios, \(item.tarefas) tarefas."
        }))
        secoes.append(lista("Horas na semana por compromisso", horas.prefix(15).map { item in
            String(format: "%@: %.1fh", item.titulo, item.horas)
        }))
        secoes.append(lista("Pendências atrasadas", atrasadas.map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("Pendências abertas", abertas.prefix(20).map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("Pendências feitas na semana", feitasNaSemana.prefix(20).map { apresentar($0, em: pendencias, agora: agora, fuso: fuso) }))
        secoes.append(lista("Padrões repetidos (sugira rotinas em cartão se fizer sentido)", padroes.map { padrao in
            "\"\(padrao.exemplo)\" (\(padrao.vezes) vezes em \(padrao.dias) dias; sugestão de cron: `\(padrao.cron.texto)` — \(padrao.cron.descricao))"
        }))
        secoes.append("Memória: \(itensParaRevisar) \(plural(itensParaRevisar, "item para revisar", "itens para revisar")) em Ajustes › Memória › Revisar.")
        if !avisosDeFalha.isEmpty { secoes.append("Avisos de leitura: " + avisosDeFalha.joined(separator: "; ")) }

        let pendenciasUsadas = abertas + feitasNaSemana + atrasadas
        let pessoal = !compromissos.isEmpty || pendenciasUsadas.contains(where: \.pessoal) || episodios.contains(where: \.pessoal)
        let textosPessoais = extrairTextos(compromissos: compromissos, pendencias: pendenciasUsadas, episodios: episodios)
        return Material(
            momento: .semana, texto: secoes.joined(separator: "\n\n"), vazio: false,
            pessoal: pessoal, textosPessoais: textosPessoais, padroesIncluidos: padroes.map(\.chave),
            padroes: padroes
        )
    }

    // MARK: Apoio

    private static func calendario(_ fuso: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = fuso
        return cal
    }

    private static func plural(_ n: Int, _ singular: String, _ plural: String) -> String { n == 1 ? singular : plural }

    private static func lista(_ titulo: String, _ linhas: [String]) -> String {
        "\(titulo): " + (linhas.isEmpty ? "nada" : "\n" + linhas.map { "- \($0)" }.joined(separator: "\n"))
    }

    private static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func projetoCitado(em titulo: String, conhecidos: [Repositorio]) -> Repositorio? {
        let lower = titulo.lowercased()
        let termos = Set(lower.split { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "_" && $0 != "." }.map(String.init))
        return conhecidos.first { repo in
            lower.contains(repo.description.lowercased()) || (repo.nome.count >= 2 && termos.contains(repo.nome.lowercased()))
        }
    }

    private static func apresentar(_ compromisso: Compromisso, agora: Date, fuso: TimeZone) -> String {
        var partes = [compromisso.diaInteiro
            ? "Dia inteiro"
            : "\(Rotina.quando(compromisso.inicio, agora: agora, fuso: fuso)), por \(max(1, Int(compromisso.fim.timeIntervalSince(compromisso.inicio) / 60))) minutos"]
        partes[0] += ": \(emUmaLinha(compromisso.titulo, 200))"
        if !compromisso.local.isEmpty { partes.append("Local: \(emUmaLinha(compromisso.local, 200))") }
        if !compromisso.participantes.isEmpty { partes.append("Com: \(compromisso.participantes.prefix(10).map { emUmaLinha($0, 80) }.joined(separator: ", "))") }
        if !compromisso.notas.isEmpty { partes.append("Notas: \(emUmaLinha(compromisso.notas, 400))") }
        return partes.joined(separator: ". ")
    }

    static func apresentar(_ pendencia: Pendencia, em colecao: Pendencias, agora: Date, fuso: TimeZone) -> String {
        var partes = ["[\(pendencia.tipo.titulo)] \(pendencia.titulo)"]
        if !pendencia.pessoas.isEmpty { partes.append("com \(pendencia.pessoas.joined(separator: ", "))") }
        if let prazo = pendencia.prazo { partes.append("prazo \(JSONDoClaude.dataCurta(prazo, fuso: fuso))") }
        if pendencia.tipo == .meDevem {
            let dias = colecao.diasDeEspera(pendencia, em: agora, fuso: fuso)
            partes.append("esperando há \(dias) \(plural(dias, "dia", "dias"))")
        }
        if let projeto = pendencia.projeto { partes.append("projeto \(projeto)") }
        if !pendencia.detalhe.isEmpty { partes.append(emUmaLinha(pendencia.detalhe, 250)) }
        return partes.joined(separator: " · ")
    }

    private static func apresentar(_ episodio: Episodio, fuso: TimeZone) -> String {
        let data = JSONDoClaude.dataCurta(episodio.quando, fuso: fuso)
        var linha = "[\(episodio.tipo.titulo) · \(data)] \(episodio.titulo): \(emUmaLinha(episodio.resumo, 350))"
        if !episodio.decisoes.isEmpty { linha += " Decisões: \(episodio.decisoes.joined(separator: "; "))" }
        return linha
    }

    private static func emUmaLinha(_ texto: String, _ maximo: Int) -> String {
        String(texto.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maximo))
    }

    private static func extrairTextos(compromissos: [Compromisso], pendencias: [Pendencia], episodios: [Episodio]) -> [String] {
        var textos: [String] = []
        for c in compromissos { textos += [c.titulo, c.local, c.notas] + c.participantes }
        for p in pendencias where p.pessoal { textos += [p.titulo, p.detalhe] + p.pessoas }
        for e in episodios where e.pessoal { textos += [e.titulo, e.resumo] + e.decisoes }
        return textos.filter { !$0.isEmpty }
    }
}
