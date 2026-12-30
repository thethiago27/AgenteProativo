import Foundation

public enum ChaveDoFio: Hashable, Sendable {
    case assunto(UUID)
    case tarefa(String)
    case plano(UUID)
    case rotina(UUID)
    case origem(OrigemNaTrilha)

    /// Assunto > tarefa > Plano > Rotina > Origem
    public init(_ rastro: Rastro) {
        if let conversa = rastro.conversa {
            self = .assunto(conversa)
        } else if let tarefa = rastro.tarefa {
            self = .tarefa(tarefa)
        } else if let plano = rastro.plano {
            self = .plano(plano)
        } else if let rotina = rastro.rotina {
            self = .rotina(rotina)
        } else {
            self = .origem(rastro.origem)
        }
    }

    var ordenacao: String {
        switch self {
        case .assunto(let id): "0:\(id.uuidString)"
        case .tarefa(let id): "1:\(id)"
        case .plano(let id): "2:\(id.uuidString)"
        case .rotina(let id): "3:\(id.uuidString)"
        case .origem(let o): "4:\(o.rawValue)"
        }
    }
}

public struct Fio: Hashable, Identifiable, Sendable {
    public var id: ChaveDoFio { chave }
    public let chave: ChaveDoFio
    public let origem: OrigemNaTrilha
    public var quantos: Int
    public var ultimo: Date
    /// O `campos["titulo"]` mais recente do Fio, quando algum Passo trouxe.
    public var titulo: String?

    public init(chave: ChaveDoFio, origem: OrigemNaTrilha, quantos: Int, ultimo: Date, titulo: String? = nil) {
        self.chave = chave
        self.origem = origem
        self.quantos = quantos
        self.ultimo = ultimo
        self.titulo = titulo
    }
}

public struct FiltroDaTrilha: Hashable, Sendable {
    public var categorias: Set<CategoriaDoPasso>
    public var origens: Set<OrigemNaTrilha>
    public var soFalhas: Bool
    /// Sem caixa e sem acento, na Descrição, nos Campos e no Conteúdo.
    public var busca: String
    public var fio: ChaveDoFio?
    /// Começo do Tipo do Passo (Comando trilha).
    public var tipo: String?
    /// Começo de um id do Rastro, com 8 ou mais caracteres (Comando trilha).
    public var identificador: String?

    public init(
        categorias: Set<CategoriaDoPasso> = [],
        origens: Set<OrigemNaTrilha> = [],
        soFalhas: Bool = false,
        busca: String = "",
        fio: ChaveDoFio? = nil,
        tipo: String? = nil,
        identificador: String? = nil
    ) {
        self.categorias = categorias
        self.origens = origens
        self.soFalhas = soFalhas
        self.busca = busca
        self.fio = fio
        self.tipo = tipo
        self.identificador = identificador
    }

    public func aceita(_ passo: PassoDaTrilha) -> Bool {
        if !categorias.isEmpty, !categorias.contains(passo.categoria) { return false }
        if !origens.isEmpty, !origens.contains(passo.rastro.origem) { return false }
        if soFalhas, !passo.falhou { return false }
        if let fio, ChaveDoFio(passo.rastro) != fio { return false }
        if let tipo, !tipo.isEmpty, !passo.tipo.rawValue.hasPrefix(tipo) { return false }
        if let identificador, !identificador.isEmpty, !correspondeIdentificador(identificador, em: passo.rastro) { return false }

        let termo = Self.normalizar(busca.trimmingCharacters(in: .whitespacesAndNewlines))
        if !termo.isEmpty {
            let achou = Self.normalizar(passo.descricao).contains(termo)
                || passo.campos.contains { Self.normalizar($0.key).contains(termo) || Self.normalizar($0.value).contains(termo) }
                || passo.conteudo.contains { Self.normalizar($0.key).contains(termo) || Self.normalizar($0.value).contains(termo) }
            if !achou { return false }
        }
        return true
    }

    private func correspondeIdentificador(_ prefixo: String, em rastro: Rastro) -> Bool {
        let alvo = prefixo.lowercased()
        let candidatos: [String?] = [
            rastro.conversa?.uuidString,
            rastro.tarefa,
            rastro.plano?.uuidString,
            rastro.rotina?.uuidString,
            rastro.sessao,
            rastro.turno?.uuidString,
            rastro.chamada,
        ]
        return candidatos.contains { candidato in
            guard let candidato else { return false }
            return candidato.lowercased().hasPrefix(alvo)
        }
    }

    private static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

public enum Fios {
    /// Um Fio por chave, do que tem o Passo mais recente para o que tem o mais antigo.
    public static func agrupar(_ passos: [PassoDaTrilha]) -> [Fio] {
        struct Acumulador {
            var origem: OrigemNaTrilha
            var quantos: Int
            var ultimo: Date
            var titulo: String?
            var dataDoTitulo: Date?
        }
        var mapa: [ChaveDoFio: Acumulador] = [:]
        for passo in passos {
            let chave = ChaveDoFio(passo.rastro)
            let tituloDoPasso = passo.campos["titulo"].flatMap { $0.isEmpty ? nil : $0 }
            if var atual = mapa[chave] {
                atual.quantos += 1
                if passo.quando >= atual.ultimo {
                    atual.ultimo = passo.quando
                }
                if let tituloDoPasso, atual.dataDoTitulo == nil || passo.quando >= atual.dataDoTitulo! {
                    atual.titulo = tituloDoPasso
                    atual.dataDoTitulo = passo.quando
                }
                mapa[chave] = atual
            } else {
                mapa[chave] = Acumulador(
                    origem: passo.rastro.origem,
                    quantos: 1,
                    ultimo: passo.quando,
                    titulo: tituloDoPasso,
                    dataDoTitulo: tituloDoPasso != nil ? passo.quando : nil
                )
            }
        }
        return mapa.map { chave, acc in
            Fio(chave: chave, origem: acc.origem, quantos: acc.quantos, ultimo: acc.ultimo, titulo: acc.titulo)
        }.sorted { a, b in
            if a.ultimo != b.ultimo { return a.ultimo > b.ultimo }
            return a.chave.ordenacao < b.chave.ordenacao
        }
    }
}

public enum PaginaDaTrilha {
    public static let porPagina = 500

    /// Os `paginas × porPagina` últimos, na ordem do arquivo, e se sobrou algum antes.
    public static func mostrar(_ filtrados: [PassoDaTrilha], paginas: Int) -> (passos: ArraySlice<PassoDaTrilha>, temMais: Bool) {
        let quantidade = max(1, paginas) * porPagina
        let inicio = max(0, filtrados.count - quantidade)
        return (filtrados[inicio...], inicio > 0)
    }
}

public enum TextoDoPasso {
    /// "14:03:22.118  tarefa  ferramenta.fim  Bash: npm test, concluída (12,3 s)"
    public static func linha(_ passo: PassoDaTrilha, fuso: TimeZone) -> String {
        let hora = formatarHora(passo.quando, fuso: fuso)
        var partes = "\(hora)  \(passo.rastro.origem.rawValue)  \(passo.tipo.rawValue)  \(passo.descricao)"
        if let d = passo.duracao {
            partes += " (\(duracao(d)))"
        }
        if passo.falhou {
            partes += " [falha]"
        }
        return partes
    }

    /// Campos e Conteúdo, recuados, para `--completa` e `ver`.
    public static func detalhe(_ passo: PassoDaTrilha) -> String {
        var linhas: [String] = []
        for chave in passo.campos.keys.sorted() {
            if let valor = passo.campos[chave] {
                var linhaCampo = "  \(chave): \(valor)"
                if let cortado = passo.cortados[chave], passo.conteudo[chave] == nil {
                    linhaCampo += " (+\(cortado) cortados)"
                }
                linhas.append(linhaCampo)
            }
        }
        for chave in passo.conteudo.keys.sorted() {
            if let valor = passo.conteudo[chave] {
                var cabecalho = "  [\(chave)]"
                if let cortado = passo.cortados[chave] {
                    cabecalho += " (+\(cortado) cortados)"
                }
                linhas.append(cabecalho)
                for linhaTexto in valor.split(separator: "\n", omittingEmptySubsequences: false) {
                    linhas.append("    \(linhaTexto)")
                }
            }
        }
        return linhas.joined(separator: "\n")
    }

    public static func duracao(_ segundos: Double) -> String {
        if segundos < 1.0 {
            let ms = Int((segundos * 1_000.0).rounded())
            return "\(ms) ms"
        }
        if segundos < 60.0 {
            let texto = String(format: "%.1f", segundos).replacingOccurrences(of: ".", with: ",")
            return "\(texto) s"
        }
        let totalSegundos = Int(segundos.rounded())
        let minutos = totalSegundos / 60
        let resto = totalSegundos % 60
        return resto == 0 ? "\(minutos)m" : "\(minutos)m \(resto)s"
    }

    public static func formatarHora(_ data: Date, fuso: TimeZone) -> String {
        let totalMs = Int64((data.timeIntervalSince1970 * 1_000.0).rounded())
        let segundos = totalMs >= 0 ? totalMs / 1_000 : (totalMs - 999) / 1_000
        let ms = Int(totalMs - segundos * 1_000)
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let comp = calendario.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSince1970: Double(segundos)))
        return String(format: "%02d:%02d:%02d.%03d", comp.hour ?? 0, comp.minute ?? 0, comp.second ?? 0, ms)
    }
}

/// O estado da Janela da Trilha, sem SwiftUI: o que ela mostra sai daqui, e os testes alcançam.
public struct VisaoDaTrilha: Hashable, Sendable {
    public enum Vazia: Hashable, Sendable {
        case diaSemPassos
        case filtrosEsconderam
    }

    public var dia: String
    public var filtro: FiltroDaTrilha
    public var paginas: Int
    public private(set) var todos: [PassoDaTrilha]

    public init(dia: String, filtro: FiltroDaTrilha = .init(), paginas: Int = 1, todos: [PassoDaTrilha] = []) {
        self.dia = dia
        self.filtro = filtro
        self.paginas = max(1, paginas)
        self.todos = todos
    }

    public var fios: [Fio] {
        Fios.agrupar(todos)
    }

    public var filtrados: [PassoDaTrilha] {
        todos.filter { filtro.aceita($0) }
    }

    public var mostrados: ArraySlice<PassoDaTrilha> {
        PaginaDaTrilha.mostrar(filtrados, paginas: paginas).passos
    }

    public var temMais: Bool {
        PaginaDaTrilha.mostrar(filtrados, paginas: paginas).temMais
    }

    public var vazia: Vazia? {
        if todos.isEmpty { return .diaSemPassos }
        if filtrados.isEmpty { return .filtrosEsconderam }
        return nil
    }

    public mutating func carregar(_ passos: [PassoDaTrilha], dia: String) {
        self.dia = dia
        self.todos = passos
        self.paginas = 1
    }

    /// Ao vivo: acrescenta no fim, só quando o dia é o mostrado.
    public mutating func receber(_ passo: PassoDaTrilha, hoje: String) {
        guard dia == hoje else { return }
        todos.append(passo)
    }

    public mutating func mostrarAnteriores() {
        paginas += 1
    }
}

/// Os argumentos do Comando trilha, já conferidos.
public enum PedidoDoComando: Hashable, Sendable {
    case seguir(FiltroDaTrilha, completa: Bool, protocolo: Bool)
    case ver(String, protocolo: Bool)
    case dias

    public enum Erro: Error, Hashable, Sendable {
        case uso(String)
        case identificadorCurto
    }

    public static let uso = """
    uso: scripts/trilha.sh seguir [--origem ORIGEM] [--tipo PREFIXO] [--falhas] [--completa] [--protocolo]
         scripts/trilha.sh ver IDENTIFICADOR [--protocolo]
         scripts/trilha.sh dias
    """

    public static func ler(_ argumentos: [String]) -> Result<PedidoDoComando, Erro> {
        guard let comando = argumentos.first else { return .failure(.uso(uso)) }
        let resto = Array(argumentos.dropFirst())
        switch comando {
        case "seguir":
            var filtro = FiltroDaTrilha()
            var completa = false
            var protocolo = false
            var i = 0
            while i < resto.count {
                switch resto[i] {
                case "--origem":
                    guard i + 1 < resto.count, let origem = OrigemNaTrilha(rawValue: resto[i + 1]) else {
                        return .failure(.uso(uso))
                    }
                    filtro.origens.insert(origem)
                    i += 2
                case "--tipo":
                    guard i + 1 < resto.count, !resto[i + 1].isEmpty else {
                        return .failure(.uso(uso))
                    }
                    filtro.tipo = resto[i + 1]
                    i += 2
                case "--falhas":
                    filtro.soFalhas = true
                    i += 1
                case "--completa":
                    completa = true
                    i += 1
                case "--protocolo":
                    protocolo = true
                    i += 1
                default:
                    return .failure(.uso(uso))
                }
            }
            return .success(.seguir(filtro, completa: completa, protocolo: protocolo))

        case "ver":
            var identificador: String?
            var protocolo = false
            for arg in resto {
                if arg == "--protocolo" {
                    protocolo = true
                } else if arg.hasPrefix("-") {
                    return .failure(.uso(uso))
                } else if identificador == nil {
                    identificador = arg
                } else {
                    return .failure(.uso(uso))
                }
            }
            guard let id = identificador else { return .failure(.uso(uso)) }
            guard id.count >= 8 else { return .failure(.identificadorCurto) }
            return .success(.ver(id, protocolo: protocolo))

        case "dias":
            guard resto.isEmpty else { return .failure(.uso(uso)) }
            return .success(.dias)

        default:
            return .failure(.uso(uso))
        }
    }
}
