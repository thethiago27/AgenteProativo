#if canImport(Network) && canImport(CryptoKit)
import Aplicacao
import CryptoKit
import Dominio
import Foundation

/// O que se sabe de cada conversa sem abri-la. Fica em disco para não listar a caixa inteira a cada passada.
struct ListaDoGmail: Codable, Equatable, Sendable {
    struct Conversa: Codable, Equatable, Sendable {
        /// Vazia enquanto a conversa não mudou desde que foi listada pela primeira vez.
        var assinatura = ""
        /// O lugar na caixa, da mais nova para a mais antiga.
        var posicao: Int
    }

    /// Mudou o que se busca, a lista guardada não serve mais.
    var consulta: String
    /// O ponto de partida: só entra o que chegou daqui em diante. Fixo depois da primeira lista, para o que
    /// chegar depois ficar no índice sem prazo. Nulo nas listas gravadas antes de existir.
    var desde: Date?
    var completaEm: Date
    /// Até quando se sabe o que mudou.
    var conferidaEm: Date
    var conversas: [String: Conversa]

    static func ler(_ arquivo: URL) -> ListaDoGmail? {
        (try? Data(contentsOf: arquivo)).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
    }

    func gravar(_ arquivo: URL) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: arquivo, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: arquivo.path)
    }
}

/// Uma conta do Gmail: uma origem por conversa, um documento por mensagem.
public struct FonteGmail: FonteDeConhecimento {
    private static let exclusoes = "-category:promotions -category:social -category:forums -in:spam -in:trash"
    /// Na primeira lista, entra a semana anterior. Depois, tudo o que chegar.
    static let diasParaTras = 7
    private static let validadeDaLista: TimeInterval = 24 * 3600
    /// 20 mil conversas. O limite do Google é de 5.000 pedidos por dia.
    private static let maximoDePaginas = 400
    private static let esperas: [Duration] = [.seconds(15), .seconds(30), .seconds(60)]

    public let nome: String
    /// A primeira carga vai aos poucos, para não passar do limite por minuto nem segurar as outras fontes.
    public let porPassada: Int? = 150

    private let conta: String
    private let cliente: ClienteMCPGmail
    private let arquivo: URL
    private let agora: @Sendable () -> Date
    private let dormir: @Sendable (Duration) async throws -> Void

    init(
        conta: String, cliente: ClienteMCPGmail, arquivo: URL, agora: @escaping @Sendable () -> Date = { .now },
        dormir: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.conta = conta
        self.cliente = cliente
        self.arquivo = arquivo
        self.agora = agora
        self.dormir = dormir
        nome = Self.nome(conta)
    }

    static func nome(_ conta: String) -> String { "gmail:\(conta)" }

    /// O e-mail não vai no nome do arquivo.
    static func arquivo(_ conta: String, em pasta: URL) -> URL {
        let resumo = SHA256.hash(data: Data(conta.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return pasta.appendingPathComponent("gmail-\(resumo).json")
    }

    public func origens() async throws -> [Origem] {
        let lista = try await atualizada()
        // O ponto de partida vai na assinatura: quando ele muda, as conversas que ficam são relidas sem as
        // mensagens de antes dele.
        let marca = lista.desde.map { "\(Int($0.timeIntervalSince1970))/" } ?? ""
        // As mais novas primeiro: na primeira carga, são as que mais interessam.
        return lista.conversas.sorted { ($0.value.posicao, $0.key) < ($1.value.posicao, $1.key) }
            .map { Origem(id: "\(nome)/\($0.key)", assinatura: marca + $0.value.assinatura) }
    }

    public func documentos(de origem: Origem) async throws -> [Documento] {
        let mensagens: [Mensagem]
        do {
            try await dormir(.milliseconds(200))
            mensagens = try await cliente.conversa(String(origem.id.dropFirst(nome.count + 1)))
        } catch ErroDoGmail.naoExiste {
            // Apagada depois da última lista completa. A próxima a tira do índice.
            return []
        } catch let erro as ErroDoGmail {
            if case .limite = erro { throw FonteIndisponivel("\(erro)") }
            throw erro
        }
        // Uma resposta nova traz a conversa inteira: as mensagens de antes do ponto de partida ficam de fora.
        // Mensagem sem data (o Gmail sempre manda, mas vai que não) fica: some calada seria pior.
        let desde = ListaDoGmail.ler(arquivo)?.desde ?? .distantPast
        return mensagens
            .filter { $0.marcadores.isDisjoint(with: ["DRAFT", "SPAM", "TRASH"]) && ($0.data >= desde || $0.data == .distantPast) }
            .map(documento)
    }

    // MARK: Texto

    private func documento(_ mensagem: Mensagem) -> Documento {
        let assunto = LimpezaDeEmail.assunto(mensagem.assunto)
        var cabecalho = ["De: \(mensagem.de)"]
        if !mensagem.para.isEmpty {
            let resto = mensagem.para.count - 6
            cabecalho.append("Para: " + mensagem.para.prefix(6).joined(separator: ", ") + (resto > 0 ? " e mais \(resto)" : ""))
        }
        return Documento(
            tipo: .email, titulo: assunto.isEmpty ? "E-mail sem assunto" : assunto,
            texto: cabecalho.joined(separator: "\n") + "\n\n" + LimpezaDeEmail.corpo(mensagem.corpo, assunto: mensagem.assunto),
            escopo: Escopo.pessoal, etiquetas: [mensagem.marcadores.contains("SENT") ? "e-mail enviado" : "e-mail"], data: mensagem.data
        )
    }

    // MARK: Lista

    /// Uma vez por dia, tudo desde o ponto de partida: é o que revela o que foi apagado. Em toda passada, o que
    /// chegou desde a última.
    private func atualizada() async throws -> ListaDoGmail {
        let inicio = agora()
        let lida = ListaDoGmail.ler(arquivo)
        let desde = lida?.desde ?? inicio.addingTimeInterval(-Double(Self.diasParaTras) * 86400)
        let tudo = Self.tudo(desde: desde)
        let guardada = lida.flatMap { $0.consulta == tudo && $0.conferidaEm <= inicio ? $0 : nil }
        var lista = guardada ?? ListaDoGmail(consulta: tudo, desde: desde, completaEm: .distantPast, conferidaEm: inicio, conversas: [:])

        if inicio.timeIntervalSince(lista.completaEm) >= Self.validadeDaLista {
            let achadas = try await listar(tudo, comResumo: false)
            // Uma caixa cheia não esvazia de uma hora para outra. Apagar tudo por uma resposta vazia seria pior.
            if achadas.isEmpty, !lista.conversas.isEmpty { throw FonteIndisponivel("o Gmail devolveu uma lista vazia") }
            var novas: [String: ListaDoGmail.Conversa] = [:]
            for (posicao, conversa) in achadas.enumerated() where novas[conversa.id] == nil {
                novas[conversa.id] = .init(assinatura: lista.conversas[conversa.id]?.assinatura ?? "", posicao: posicao)
            }
            lista.conversas = novas
            lista.completaEm = inicio
        }

        // Com o app fechado por uma semana, "os últimos dois dias" perderiam respostas em conversas antigas.
        let dias = min(365, Int((inicio.timeIntervalSince(lista.conferidaEm) / 86400).rounded(.up)) + 1)
        for conversa in try await listar(Self.recentes(dias), comResumo: true) {
            lista.conversas[conversa.id] = .init(assinatura: conversa.assinatura ?? "", posicao: lista.conversas[conversa.id]?.posicao ?? -1)
        }
        lista.conferidaEm = inicio
        try lista.gravar(arquivo)
        return lista
    }

    static func recentes(_ dias: Int) -> String { "newer_than:\(max(2, dias))d \(exclusoes)" }

    /// `after:` com segundos desde 1970 é exato, sem depender do fuso da conta.
    static func tudo(desde: Date) -> String { "after:\(Int(desde.timeIntervalSince1970)) \(exclusoes)" }

    private func listar(_ consulta: String, comResumo: Bool) async throws -> [ConversaListada] {
        var conversas: [ConversaListada] = []
        var pagina: String?
        for numero in 0..<Self.maximoDePaginas {
            if numero > 0 { try await dormir(.milliseconds(200)) }
            let (achadas, proxima) = try await comPaciencia { [pagina] in try await cliente.buscar(consulta, pagina: pagina, comResumo: comResumo) }
            conversas += achadas
            guard let proxima else { break }
            pagina = proxima
        }
        return conversas
    }

    /// Desistir no meio jogaria fora as páginas já lidas, então o limite por minuto é esperado aqui.
    private func comPaciencia<T: Sendable>(_ operacao: @Sendable () async throws -> T) async throws -> T {
        for espera in Self.esperas {
            do { return try await operacao() } catch ErroDoGmail.limite { try await dormir(espera) }
        }
        do { return try await operacao() } catch let erro as ErroDoGmail { throw FonteIndisponivel("\(erro)") }
    }
}
#endif
