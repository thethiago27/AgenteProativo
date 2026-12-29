import Foundation

/// O motivo, escrito em código, por que dois Itens viram um par. A ordem dos casos é a da preferência.
public enum RegraDePar: String, Hashable, Sendable, CaseIterable {
    case sugestaoGuardada, funcionouEFalhou, decisoesDiferentes, hipotesesOpostas, parecidos

    public var rotulo: String {
        switch self {
        case .sugestaoGuardada: "Sugestão guardada contra o Tópico que ela queria mudar"
        case .funcionouEFalhou: "Funcionou contra Falhou"
        case .decisoesDiferentes: "decisões diferentes sobre o mesmo assunto"
        case .hipotesesOpostas: "Hipótese confirmada contra refutada"
        case .parecidos: "parecidos: podem repetir ou contradizer"
        }
    }
}

public struct LadoDoPar: Hashable, Sendable {
    public let referencia: ReferenciaDeItem
    public let texto: String
    public let procedencia: Procedencia?
}

/// Um par para conferir. Quem diz se há contradição é o Claude, com a pessoa.
public struct CandidatoAContradicao: Hashable, Sendable {
    public let regra: RegraDePar
    public let a: LadoDoPar
    public let b: LadoDoPar
    /// Nulo quando os dois têm a mesma data ou nenhuma.
    public let maisNovo: ReferenciaDeItem?
    public let ondeResolver: String
}

public enum Contradicoes {
    public static let maximoPorGrupo = 500

    static let revisar = "Ajustes › Memória › Revisar"
    static let projetos = "Ajustes › Memória › Projetos"
    static let diario = "Ajustes › Memória › Diário"
    static let hipoteses = "Ajustes › Memória › Hipóteses"

    /// Um Item que entra em algum par, com o que a comparação precisa calculado uma vez só.
    private struct Membro {
        let lado: LadoDoPar
        /// O mesmo número para o mesmo `id`: é o que deixa de fora o par repetido sem comparar textos longos.
        let chave: UInt32
        let data: Date
        let noProjeto: Bool
    }

    /// Um par achado, só com as posições dos dois lados. Os Candidatos completos saem no fim, para os que cabem.
    private struct Par {
        let regra: RegraDePar
        let a: Int
        let b: Int
        let recente: Date
        let onde: String
    }

    private struct Busca {
        let projeto: Repositorio?
        let limite: Int
        var membros: [Membro] = []
        var total = 0
        /// Os `limite` primeiros, já na ordem.
        var primeiros: [Par] = []
        private var chaves: [String: UInt32] = [:]
        private var vistos: Set<UInt64> = []
        private let consulta: Set<String>?
        /// Se o lado é Ligado ao tema. Calculado só para quem entra num par.
        private var noTema: [Int: Bool] = [:]

        init(projeto: Repositorio?, tema: String?, limite: Int) {
            self.projeto = projeto
            self.limite = max(0, limite)
            consulta = tema.map(Ligacao.termos)
        }

        mutating func entrar(_ lado: LadoDoPar) -> Int {
            let chave = chaves[lado.referencia.id] ?? UInt32(chaves.count)
            chaves[lado.referencia.id] = chave
            membros.append(Membro(
                lado: lado, chave: chave, data: lado.referencia.data ?? .distantPast,
                noProjeto: projeto == nil || lado.referencia.projeto == projeto
            ))
            return membros.count - 1
        }

        private mutating func ligadoAoTema(_ posicao: Int, _ consulta: Set<String>) -> Bool {
            if let sabido = noTema[posicao] { return sabido }
            let ligado = Ligacao.ligado(Ligacao.termos(membros[posicao].lado.texto), a: consulta)
            noTema[posicao] = ligado
            return ligado
        }

        mutating func juntar(_ regra: RegraDePar, _ a: Int, _ b: Int, _ onde: String) {
            let (um, outro) = (membros[a], membros[b])
            guard um.chave != outro.chave else { return }
            let par = UInt64(min(um.chave, outro.chave)) << 32 | UInt64(max(um.chave, outro.chave))
            guard vistos.insert(par).inserted, um.noProjeto || outro.noProjeto else { return }
            if let consulta {
                guard ligadoAoTema(a, consulta) || ligadoAoTema(b, consulta) else { return }
            }
            total += 1

            let achado = Par(regra: regra, a: a, b: b, recente: max(um.data, outro.data), onde: onde)
            if primeiros.count == limite, let ultimo = primeiros.last, !vemAntes(achado, ultimo) { return }
            let posicao = primeiros.firstIndex { vemAntes(achado, $0) } ?? primeiros.count
            primeiros.insert(achado, at: posicao)
            if primeiros.count > limite { primeiros.removeLast() }
        }

        private func vemAntes(_ um: Par, _ outro: Par) -> Bool {
            let (sugestaoEmUm, sugestaoNoOutro) = (um.regra == .sugestaoGuardada, outro.regra == .sugestaoGuardada)
            if sugestaoEmUm != sugestaoNoOutro { return sugestaoEmUm }
            if um.recente != outro.recente { return um.recente > outro.recente }
            let (idDeUm, idDoOutro) = (membros[um.a].lado.referencia.id, membros[outro.a].lado.referencia.id)
            return idDeUm != idDoOutro ? idDeUm < idDoOutro : membros[um.b].lado.referencia.id < membros[outro.b].lado.referencia.id
        }

        func candidatos() -> [CandidatoAContradicao] {
            primeiros.map { par in
                let (a, b) = (membros[par.a], membros[par.b])
                let maisNovo = a.data == b.data ? nil : a.data > b.data ? a.lado.referencia : b.lado.referencia
                return CandidatoAContradicao(regra: par.regra, a: a.lado, b: b.lado, maisNovo: maisNovo, ondeResolver: par.onde)
            }
        }
    }

    /// Os pares do Retrato, as Sugestões guardadas primeiro e depois pelo lado mais novo, até `limite`.
    public static func detectar(
        em retrato: RetratoDaMemoria, projeto: Repositorio?, tema: String?, limite: Int
    ) -> (candidatos: [CandidatoAContradicao], total: Int) {
        var busca = Busca(projeto: projeto, tema: tema, limite: limite)

        // Sugestões guardadas: sem comparar, cada uma com o seu Tópico.
        for topico in retrato.topicos where !topico.sugestoes.isEmpty {
            let doTopico = busca.entrar(LadoDoPar(referencia: topico.referencia, texto: topico.texto, procedencia: topico.procedencia))
            for sugestao in topico.sugestoes {
                let daSugestao = busca.entrar(LadoDoPar(
                    referencia: topico.referencia(da: sugestao), texto: sugestao.texto ?? "apagar: \(topico.texto)", procedencia: nil
                ))
                busca.juntar(.sugestaoGuardada, doTopico, daSugestao, revisar)
            }
        }

        func lado(_ topico: TopicoDoAcervo) -> LadoDoPar {
            LadoDoPar(referencia: topico.referencia, texto: topico.texto, procedencia: topico.procedencia)
        }

        // Funcionou contra Falhou, dentro de cada Memória de projeto.
        let (funcionou, falhou) = (ModeloInicial.secoesOperacionais[0], ModeloInicial.secoesOperacionais[1])
        let operacionais = retrato.topicos.filter { $0.projeto != nil && ($0.secao == funcionou || $0.secao == falhou) }
        for (_, topicos) in Dictionary(grouping: operacionais, by: \.projeto) {
            let grupo = maisNovos(topicos, \.referencia)
            let posicoes = grupo.map { busca.entrar(lado($0)) }
            for (um, outro) in pares(grupo.map { Ligacao.termos($0.texto) }) {
                if grupo[um].secao == funcionou, grupo[outro].secao == falhou {
                    busca.juntar(.funcionouEFalhou, posicoes[um], posicoes[outro], projetos)
                } else if grupo[um].secao == falhou, grupo[outro].secao == funcionou {
                    busca.juntar(.funcionouEFalhou, posicoes[outro], posicoes[um], projetos)
                }
            }
        }

        // Decisões diferentes, por projeto e no grupo sem projeto.
        let decisoes = Decisoes.encontrar(em: retrato, pergunta: nil, projeto: nil, periodo: nil, limite: .max).decisoes
        let calendario = retrato.calendario
        for (_, doProjeto) in Dictionary(grouping: decisoes, by: \.referencia.projeto) {
            let grupo = maisNovos(doProjeto, \.referencia)
            let posicoes = grupo.map {
                busca.entrar(LadoDoPar(referencia: $0.referencia, texto: $0.texto, procedencia: $0.procedencia))
            }
            let textos = grupo.map { DocumentoMarkdown.chaveDeComparacao($0.texto) }
            let dias = grupo.map { $0.referencia.data.map { calendario.startOfDay(for: $0) } }
            // O grupo vem do mais novo para o mais antigo: o primeiro do par é o mais novo.
            for (um, outro) in pares(grupo.map { Ligacao.termos($0.texto) }) {
                guard textos[um] != textos[outro], let diaDeUm = dias[um], let diaDoOutro = dias[outro], diaDeUm != diaDoOutro
                else { continue }
                let soTopicos = grupo[um].origem == .memoriaDoProjeto && grupo[outro].origem == .memoriaDoProjeto
                busca.juntar(.decisoesDiferentes, posicoes[um], posicoes[outro], soTopicos ? projetos : diario)
            }
        }

        // Uma confirmada contra uma refutada.
        let doCaderno = maisNovos(retrato.hipoteses, \.referencia)
        let posicoesDoCaderno = doCaderno.map {
            busca.entrar(LadoDoPar(referencia: $0.referencia, texto: $0.texto, procedencia: $0.procedencia))
        }
        for (um, outro) in pares(doCaderno.map { Ligacao.termos($0.textoParaLigar) }) {
            if doCaderno[um].situacao == .confirmada, doCaderno[outro].situacao == .refutada {
                busca.juntar(.hipotesesOpostas, posicoesDoCaderno[um], posicoesDoCaderno[outro], hipoteses)
            } else if doCaderno[um].situacao == .refutada, doCaderno[outro].situacao == .confirmada {
                busca.juntar(.hipotesesOpostas, posicoesDoCaderno[outro], posicoesDoCaderno[um], hipoteses)
            }
        }

        // Parecidos, na mesma seção do mesmo documento.
        for (_, topicos) in Dictionary(grouping: retrato.topicos, by: { [$0.projeto?.description ?? "", $0.secao] }) {
            let grupo = maisNovos(topicos, \.referencia)
            let posicoes = grupo.map { busca.entrar(lado($0)) }
            let onde = grupo.first?.projeto == nil ? revisar : projetos
            for (um, outro) in pares(grupo.map { Ligacao.termos($0.texto) }) {
                busca.juntar(.parecidos, posicoes[um], posicoes[outro], onde)
            }
        }

        return (busca.candidatos(), busca.total)
    }

    private static func maisNovos<T>(_ itens: [T], _ referencia: (T) -> ReferenciaDeItem) -> [T] {
        itens.map { (item: $0, referencia: referencia($0)) }
            .sorted { ReferenciaDeItem.antes($0.referencia, $1.referencia) }
            .prefix(maximoPorGrupo)
            .map(\.item)
    }

    /// As posições dos pares Ligados do grupo, a menor primeiro. Um índice invertido `termo → posições` só soma quem
    /// divide algum Termo.
    private static func pares(_ termos: [Set<String>]) -> [(Int, Int)] {
        var indice: [String: [Int]] = [:]
        var pares: [(Int, Int)] = []
        var comuns = [Int](repeating: 0, count: termos.count)
        for (posicao, doItem) in termos.enumerated() {
            for termo in doItem {
                for anterior in indice[termo, default: []] { comuns[anterior] += 1 }
                indice[termo, default: []].append(posicao)
            }
            for anterior in 0..<posicao {
                if comuns[anterior] >= 2 { pares.append((anterior, posicao)) }
                comuns[anterior] = 0
            }
        }
        return pares
    }
}
