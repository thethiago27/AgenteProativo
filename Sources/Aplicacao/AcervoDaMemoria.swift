import Dominio
import Foundation

/// De onde as Ferramentas de investigação leem tudo que o App guarda.
public protocol AcervoDaMemoria: Sendable {
    /// Nunca lança: uma fonte que falha vira uma `FalhaDaFonte` e as outras seguem.
    func retrato(agora: Date, fuso: TimeZone) async -> RetratoDaMemoria
}

/// O Acervo sobre os componentes do app. Só lê: nada é gravado, reconciliado em disco nem criado.
public struct AcervoDoApp: AcervoDaMemoria {
    private let diario: Diario?
    private let livro: Livro?
    private let caderno: Caderno?
    private let projetos: CadernoDeProjetos?
    private let condutor: Condutor?
    private let estado: @Sendable () async -> Estado?
    private let agendador: Agendador?
    private let acompanhador: Acompanhador?
    private let hipoteses: CadernoDeHipoteses?

    public init(
        diario: Diario?, livro: Livro?, caderno: Caderno?, projetos: CadernoDeProjetos?, condutor: Condutor?,
        estado: @escaping @Sendable () async -> Estado?, agendador: Agendador?, acompanhador: Acompanhador?,
        hipoteses: CadernoDeHipoteses?
    ) {
        self.diario = diario
        self.livro = livro
        self.caderno = caderno
        self.projetos = projetos
        self.condutor = condutor
        self.estado = estado
        self.agendador = agendador
        self.acompanhador = acompanhador
        self.hipoteses = hipoteses
    }

    public func retrato(agora: Date, fuso: TimeZone) async -> RetratoDaMemoria {
        var retrato = RetratoDaMemoria(agora: agora, fuso: fuso)
        await retrato.ler("Diário") { $0.episodios = try await diario?.ler().itens ?? [] }
        await retrato.ler("Pendências") {
            guard let livro else { return }
            let pendencias = try await livro.ler()
            $0.pendencias = pendencias.itens
            $0.prsDoAgente = pendencias.prsDoAgente ?? []
        }
        await retrato.ler("Memória") {
            guard let caderno else { return }
            let (documento, fichas) = try await caderno.lerSemGravar()
            $0.topicos += TopicoDoAcervo.topicos(de: documento, fichas: fichas, em: .memoria)
        }
        for repositorio in await projetos?.conhecidos() ?? [] {
            await retrato.ler("Memória do projeto \(repositorio.description)") {
                guard let projetos else { return }
                let (documento, fichas) = try await projetos.lerSemGravar(repositorio)
                $0.topicos += TopicoDoAcervo.topicos(de: documento, fichas: fichas, em: .projeto(repositorio))
            }
        }
        await retrato.ler("Planos") { $0.planos = try await condutor?.listar() ?? [] }
        if let estado = await estado() { retrato.guardar(estado) }
        if let acompanhador {
            var rotinas: [Rotina] = []
            do {
                rotinas = try await agendador?.ler() ?? []
            } catch {
                retrato.falhas.append(FalhaDaFonte(fonte: "Rotinas", motivo: "\(error)"))
            }
            retrato.acompanhamentos = ResumoDoAcompanhamento.resumos(await acompanhador.todosOsAcompanhamentos(), rotinas: rotinas)
        }
        await retrato.ler("Hipóteses") { $0.hipoteses = try await hipoteses?.ler().itens ?? [] }
        return retrato
    }
}

extension RetratoDaMemoria {
    /// Uma fonte que falha fica de fora, com o motivo, e as outras seguem.
    public mutating func ler(_ fonte: String, _ leitura: (inout RetratoDaMemoria) async throws -> Void) async {
        do {
            try await leitura(&self)
        } catch {
            falhas.append(FalhaDaFonte(fonte: fonte, motivo: "\(error)"))
        }
    }

    /// Os Registros do histórico e a situação do Agente.
    public mutating func guardar(_ estado: Estado) {
        registros = estado.historico
        agente = SituacaoDoAgente(
            pausa: estado.pausa, adiadoAte: estado.adiadoAte, emAndamento: estado.emAndamento, fila: estado.fila,
            inicios: estado.inicios
        )
    }
}

extension TopicoDoAcervo {
    /// Os Tópicos com texto, cada um com a Procedência e as Sugestões da sua ficha.
    public static func topicos(de documento: DocumentoMarkdown, fichas: [FichaDeTopico], em onde: Documento) -> [TopicoDoAcervo] {
        let porTopico = Dictionary(fichas.map { ("\($0.secao)\u{1F}\($0.texto)", $0) }, uniquingKeysWith: { primeira, _ in primeira })
        return documento.todosOsTopicos.filter { !$0.texto.isEmpty }.map { topico in
            let ficha = porTopico["\(topico.secao)\u{1F}\(topico.texto)"]
            return TopicoDoAcervo(
                documento: onde, secao: topico.secao, texto: topico.texto, procedencia: ficha?.procedencia,
                sugestoes: ficha?.sugestoes ?? []
            )
        }
    }
}

extension ResumoDoAcompanhamento {
    /// O título é o da Rotina. O de e-mail e o de reunião são pessoais.
    public static func resumos(_ monitores: [Rotina.ID: Acompanhamento], rotinas: [Rotina]) -> [ResumoDoAcompanhamento] {
        let titulos = Dictionary(rotinas.map { ($0.id, $0.titulo) }, uniquingKeysWith: { primeiro, _ in primeiro })
        return monitores.sorted { $0.key.uuidString < $1.key.uuidString }.map { id, monitor in
            let (tipo, projeto, pessoal): (String, Repositorio?, Bool) = switch monitor.alvo {
            case .pr(let repositorio, _): ("pr", repositorio, false)
            case .release(let repositorio): ("release", repositorio, false)
            case .rss: ("rss", nil, false)
            case .pagina: ("pagina", nil, false)
            case .preco: ("preco", nil, false)
            case .email: ("email", nil, true)
            case .reuniao: ("reuniao", nil, true)
            }
            return ResumoDoAcompanhamento(
                id: id, titulo: titulos[id] ?? "Acompanhamento de \(tipo)", tipo: tipo, projeto: projeto, estado: monitor.estado,
                pessoal: pessoal
            )
        }
    }
}
