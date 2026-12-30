import Dominio
import Foundation

/// Um arquivo que apareceu na Mesa ou em Downloads. Só o nome: o conteúdo não é lido.
public struct ArquivoNovo: Hashable, Sendable {
    public let nome: String
    public let pasta: String

    public init(nome: String, pasta: String) {
        self.nome = nome
        self.pasta = pasta
    }
}

/// De onde sai o panorama e os Materiais dos Momentos. Uma parte que falha fica de fora, sem derrubar as outras.
public struct FontesDoPanorama: Sendable {
    public var agenda: @Sendable (DateInterval) async throws -> [Compromisso]
    /// Do mais novo para o mais antigo.
    public var emails: @Sendable (_ desde: Date) async throws -> [Trecho]
    public var estado: @Sendable () async throws -> Estado
    public var arquivos: @Sendable (_ desde: Date) async throws -> [ArquivoNovo]
    public var rotinas: @Sendable () async throws -> [Rotina]
    public var pendencias: (@Sendable () async throws -> Pendencias)?
    public var episodios: @Sendable () async throws -> Episodios
    public var objetivos: @Sendable () async throws -> [Objetivo]
    public var pedidos: @Sendable () async throws -> [PedidoDaPessoa]
    public var itensParaRevisar: @Sendable () async throws -> Int
    public var projetosConhecidos: @Sendable () async -> [Repositorio]
    public var guardarEpisodio: @Sendable (Episodio) async -> Void
    /// O que ela fez na tela hoje, já resumido neste Mac. Nulo com o Observador desligado.
    public var tela: @Sendable () async throws -> ResumoDaTela?

    public init(
        agenda: @escaping @Sendable (DateInterval) async throws -> [Compromisso],
        emails: @escaping @Sendable (_ desde: Date) async throws -> [Trecho],
        estado: @escaping @Sendable () async throws -> Estado,
        arquivos: @escaping @Sendable (_ desde: Date) async throws -> [ArquivoNovo],
        rotinas: @escaping @Sendable () async throws -> [Rotina],
        pendencias: (@Sendable () async throws -> Pendencias)? = nil,
        episodios: @escaping @Sendable () async throws -> Episodios = { Episodios() },
        objetivos: @escaping @Sendable () async throws -> [Objetivo] = { [] },
        pedidos: @escaping @Sendable () async throws -> [PedidoDaPessoa] = { [] },
        itensParaRevisar: @escaping @Sendable () async throws -> Int = { 0 },
        projetosConhecidos: @escaping @Sendable () async -> [Repositorio] = { [] },
        guardarEpisodio: @escaping @Sendable (Episodio) async -> Void = { _ in },
        tela: @escaping @Sendable () async throws -> ResumoDaTela? = { nil }
    ) {
        self.agenda = agenda
        self.emails = emails
        self.estado = estado
        self.arquivos = arquivos
        self.rotinas = rotinas
        self.pendencias = pendencias
        self.episodios = episodios
        self.objetivos = objetivos
        self.pedidos = pedidos
        self.itensParaRevisar = itensParaRevisar
        self.projetosConhecidos = projetosConhecidos
        self.guardarEpisodio = guardarEpisodio
        self.tela = tela
    }
}

/// O que está acontecendo agora, montado em código e sem usar o Claude.
struct Panorama: Sendable {
    static let horasDeAgenda = 12.0
    /// Um compromisso conta de novo quando chega a esta distância: cedo demais, não havia o que preparar.
    static let perto: TimeInterval = 2 * 3_600
    static let maximoDeEmails = 15
    /// De cada e-mail vai só o começo. O resto ele acha com `buscar_pessoal`.
    static let maximoDoEmail = 800
    static let maximoDeArquivos = 30

    private enum Parte: String { case agenda, email, agente, arquivo, pendencia, seguimento, tela }

    var compromissos: [Compromisso] = []
    /// Só os que ele ainda não viu, como as listas seguintes.
    var emails: [Trecho] = []
    var registros: [Registro] = []
    var arquivos: [ArquivoNovo] = []
    var rotinas: [Rotina] = []
    var pendenciasNovas: [Pendencia] = []
    var seguimentos: [(pendencia: Pendencia, dias: Int)] = []
    var colecaoDePendencias = Pendencias()
    var tela: ResumoDaTela?
    /// Os que não couberam.
    var emailsAMais = 0
    /// Tudo o que ele tem, para a próxima vez saber o que mudou.
    private(set) var marcas: Set<String> = []
    private(set) var temNovidade = false

    /// Vai como dado pessoal: a conversa que sair daqui nasce marcada.
    var pessoal: Bool {
        !compromissos.isEmpty || !emails.isEmpty || tela != nil
            || pendenciasNovas.contains(where: \.pessoal)
            || seguimentos.contains { $0.pendencia.pessoal }
    }

    static func olhar(
        _ fontes: FontesDoPanorama, conhecidas: Set<String>, ultima: Date?, agora: Date,
        seguimentoEmDias: Int = 3, fuso: TimeZone = .autoupdatingCurrent
    ) async -> Panorama {
        var panorama = Panorama()
        // Um e-mail pode chegar ao índice bem depois da data dele, então a janela cobre sempre um dia. As marcas evitam repetir.
        let desde = max(min(ultima ?? agora, agora.addingTimeInterval(-86_400)), agora.addingTimeInterval(-3 * 86_400))

        func marcar(_ parte: Parte, _ texto: String) -> Bool {
            let marca = "\(parte.rawValue):\(texto)"
            panorama.marcas.insert(marca)
            if conhecidas.contains(marca) { return false }
            panorama.temNovidade = true
            return true
        }
        // Sem ler uma parte, vale o que se sabia dela. Senão, quando ela voltasse, tudo pareceria novo.
        func manter(_ parte: Parte) { panorama.marcas.formUnion(conhecidas.filter { $0.hasPrefix("\(parte.rawValue):") }) }

        do {
            let ate = agora.addingTimeInterval(horasDeAgenda * 3_600)
            panorama.compromissos = try await fontes.agenda(DateInterval(start: agora, end: ate)).filter { $0.fim > agora && $0.inicio < ate }
                .sorted { ($0.inicio, $0.titulo) < ($1.inicio, $1.titulo) }
            for compromisso in panorama.compromissos {
                let chave = "\(Int(compromisso.inicio.timeIntervalSince1970)) \(compromisso.titulo)"
                _ = marcar(.agenda, chave)
                let falta = compromisso.inicio.timeIntervalSince(agora)
                if !compromisso.diaInteiro, falta > 0, falta <= perto { _ = marcar(.agenda, "perto \(chave)") }
            }
        } catch { manter(.agenda) }

        do {
            var vistos: Set<String> = []
            // Um e-mail longo vira vários trechos. O primeiro basta. O que você mesmo enviou não é novidade.
            let novos = try await fontes.emails(desde).filter { trecho in
                let chave = "\(Int(trecho.data.timeIntervalSince1970)) \(trecho.origem)"
                return !trecho.etiquetas.contains("e-mail enviado") && vistos.insert(chave).inserted && marcar(.email, chave)
            }
            panorama.emails = novos.prefix(maximoDeEmails).map { trecho in
                var trecho = trecho
                trecho.texto = String(trecho.texto.prefix(maximoDoEmail))
                return trecho
            }
            panorama.emailsAMais = novos.count - panorama.emails.count
        } catch { manter(.email) }

        do {
            panorama.registros = try await fontes.estado().historico.filter {
                $0.quando >= desde && $0.situacao != .ignorado && marcar(.agente, $0.id.uuidString)
            }
        } catch { manter(.agente) }

        do {
            panorama.arquivos = Array(try await fontes.arquivos(desde).filter { marcar(.arquivo, "\($0.pasta)/\($0.nome)") }.prefix(maximoDeArquivos))
        } catch { manter(.arquivo) }

        if let lerPendencias = fontes.pendencias {
            do {
                let colecao = try await lerPendencias()
                panorama.colecaoDePendencias = colecao
                let visiveis = colecao.visiveis(em: agora)
                for item in visiveis {
                    if case .vigia = item.procedencia.origem {
                        if marcar(.pendencia, item.id.uuidString) { panorama.pendenciasNovas.append(item) }
                    }
                    if item.tipo == .meDevem {
                        let dias = colecao.diasDeEspera(item, em: agora, fuso: fuso)
                        if dias > seguimentoEmDias, marcar(.seguimento, item.id.uuidString) {
                            panorama.seguimentos.append((item, dias))
                        }
                    }
                }
            } catch {
                manter(.pendencia)
                manter(.seguimento)
            }
        }

        do {
            if let tela = try await fontes.tela() {
                panorama.tela = tela
                // O uso de sempre vai junto, mas não abre o Claude: só um problema que não sai da tela e um hábito novo contam.
                if tela.travada(em: agora) != nil, let atual = tela.atual { _ = marcar(.tela, "travada \(atual.id.uuidString)") }
                // Pelo app: um editor que oscila entre "programando" e misturado pareceria um hábito novo a cada troca.
                for habito in tela.habitos { _ = marcar(.tela, "habito \(habito.noApp)") }
            } else { manter(.tela) }
        } catch { manter(.tela) }

        // Só para ele não propor o que já existe: quem mexe nas rotinas é você, e isso não é novidade.
        panorama.rotinas = ((try? await fontes.rotinas()) ?? []).filter(\.ativa)
        return panorama
    }

    /// Os e-mails como fontes que ele pode citar, a partir da 1.
    var trechos: [Achado] {
        emails.map { Achado(trecho: $0, pontuacao: 1, posicaoPorSentido: nil, posicaoPorPalavra: nil) }
    }

    /// Menos os e-mails, que vão numerados.
    func texto(em agora: Date, fuso: TimeZone) -> String {
        func lista(_ titulo: String, _ linhas: [String]) -> String { "\(titulo): " + (linhas.isEmpty ? "nada" : "\n" + linhas.map { "- \($0)" }.joined(separator: "\n")) }
        var blocos = [
            lista("Agenda das próximas \(Int(Self.horasDeAgenda)) horas", compromissos.map { compromisso in
                var partes = [compromisso.diaInteiro ? "Dia inteiro" : "\(Rotina.quando(compromisso.inicio, agora: agora, fuso: fuso)), por \(Int(compromisso.fim.timeIntervalSince(compromisso.inicio) / 60)) minutos"]
                partes[0] += ": \(Self.emUmaLinha(compromisso.titulo, 200))"
                if !compromisso.local.isEmpty { partes.append("Local: \(Self.emUmaLinha(compromisso.local, 200))") }
                if !compromisso.participantes.isEmpty { partes.append("Com: \(compromisso.participantes.prefix(12).map { Self.emUmaLinha($0, 80) }.joined(separator: ", "))") }
                if !compromisso.notas.isEmpty { partes.append("Notas: \(Self.emUmaLinha(compromisso.notas, 500))") }
                return partes.joined(separator: ". ")
            }),
            lista("O que o agente dos repositórios fez", registros.prefix(15).map(Consultas.apresentar)),
            lista("Arquivos novos, só os nomes", arquivos.map { "\($0.pasta): \(Self.emUmaLinha($0.nome, 200))" }),
            lista("Rotinas que já existem", rotinas.map { "\($0.tipo.rawValue) \"\($0.titulo)\", \($0.horario(agora: agora, fuso: fuso))" }),
        ]
        if !pendenciasNovas.isEmpty {
            blocos.append(lista("Pendências novas percebidas pelo Vigia", pendenciasNovas.map {
                Materiais.apresentar($0, em: colecaoDePendencias, agora: agora, fuso: fuso)
            }))
        }
        if !seguimentos.isEmpty {
            blocos.append(lista("Seguimentos aguardando resposta", seguimentos.map { item in
                Materiais.apresentar(item.pendencia, em: colecaoDePendencias, agora: agora, fuso: fuso)
            }))
        }
        if let tela { blocos.append(lista("Na tela dela hoje, em resumos feitos neste Mac", Self.linhas(tela, em: agora))) }
        return blocos.joined(separator: "\n\n")
    }

    private static func linhas(_ tela: ResumoDaTela, em agora: Date) -> [String] {
        var linhas = tela.hoje.map { "\(ResumoDaTela.tempo($0.minutos)) \($0.descricao)" }
        if let atual = tela.atual { linhas.append("Agora: \(atual.descricao). \(atual.resumo)") }
        if let minutos = tela.travada(em: agora) { linhas.append("O mesmo problema parece estar na tela há \(ResumoDaTela.tempo(minutos))") }
        return linhas + tela.habitos.map { "Hábito percebido em \($0.vezes) dias: \($0.texto)" }
    }

    private static func emUmaLinha(_ texto: String, _ maximo: Int) -> String {
        String(texto.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maximo))
    }

    /// O que dele não pode sair num endereço.
    func guardar(em vestigios: inout Vestigios) {
        for compromisso in compromissos { for texto in [compromisso.titulo, compromisso.local, compromisso.notas] + compromisso.participantes { vestigios.guardar(texto) } }
        for email in emails { for texto in [email.titulo, email.texto] { vestigios.guardar(texto) } }
        for pendencia in pendenciasNovas where pendencia.pessoal {
            vestigios.guardar(pendencia.titulo)
            vestigios.guardar(pendencia.detalhe)
        }
        for item in seguimentos where item.pendencia.pessoal {
            vestigios.guardar(item.pendencia.titulo)
            vestigios.guardar(item.pendencia.detalhe)
        }
        if let tela {
            for uso in tela.hoje { vestigios.guardar(uso.descricao) }
            if let atual = tela.atual { vestigios.guardar(atual.resumo) }
        }
    }
}
