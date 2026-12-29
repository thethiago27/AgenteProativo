import Aplicacao
import Dominio
import Foundation

/// Implementação completa de `FontesDeAcompanhamento` que une o Leitor de PR, releases do GitHub,
/// `LeitorDePaginasWeb` (RSS/Atom, Trecho, preço) e as mesmas fontes de e-mail e agenda do Vigia (Req 4.1, 17.21).
public struct FontesDeAcompanhamentoCompletas: FontesDeAcompanhamento {
    private let github: ClienteGitHub
    private let leitorDePR: LeitorDePR
    private let leitorDePaginas: LeitorDePaginasWeb
    private let emails: @Sendable (_ desde: Date) async throws -> [Trecho]
    private let agenda: @Sendable (DateInterval) async throws -> [Compromisso]

    public init(
        github: ClienteGitHub,
        leitorDePR: LeitorDePR? = nil,
        leitorDePaginas: LeitorDePaginasWeb = LeitorDePaginasWeb(),
        emails: @escaping @Sendable (_ desde: Date) async throws -> [Trecho] = { _ in [] },
        agenda: @escaping @Sendable (DateInterval) async throws -> [Compromisso] = { _ in [] }
    ) {
        self.github = github
        self.leitorDePR = leitorDePR ?? LeitorDePR(github: github)
        self.leitorDePaginas = leitorDePaginas
        self.emails = emails
        self.agenda = agenda
    }

    public func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try await leitorDePR.ler(repo, numero: numero, cache: &cache)
    }

    public func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        struct ReleaseDTO: Decodable {
            let tag_name: String
            let draft: Bool?
            let prerelease: Bool?
        }
        let caminho = "repos/\(repo)/releases/latest"
        let conta = (try? await leitorDePR.contaAtual()) ?? "publico"
        let guardado = cache.obter(conta: conta, url: caminho, parametros: [:], formato: LeitorDePR.formato)
        let resp: RespostaCondicionalGitHub
        do {
            resp = try await github.obterCondicional(caminho, [:], etag: guardado?.etag)
        } catch let erro as ErroGitHub {
            throw Self.mapearErroGitHub(erro)
        } catch let erro as URLError where Self.ehOffline(erro) {
            throw ErroDeFonteDeAcompanhamento.semInternet("Sem conexão com a internet.")
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("\(error)")
        }

        let dados: Data
        let respostas304: Int
        if resp.status == 304, let guardado {
            dados = guardado.dados
            respostas304 = 1
        } else {
            dados = resp.dados
            respostas304 = 0
            if let etag = resp.etag {
                cache.guardar(
                    EntradaDeCacheHTTP(etag: etag, dados: resp.dados, status: resp.status, linkProxima: resp.linkProxima),
                    conta: conta, url: caminho, parametros: [:], formato: LeitorDePR.formato
                )
            }
        }

        guard let dto = try? JSONDecoder().decode(ReleaseDTO.self, from: dados),
              dto.draft != true, dto.prerelease != true, !dto.tag_name.isEmpty
        else {
            return ResultadoDaFonte(
                leitura: Acompanhamento.Leitura(
                    conta: conta,
                    facetas: [.principal: .incompleta(motivo: "Nenhuma versão estável encontrada")],
                    campos: .release(FatosDeRelease(repo: repo, tag: ""))
                ),
                pedidos: 1, respostas304: respostas304
            )
        }

        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: conta,
                facetas: [.principal: .completa],
                campos: .release(FatosDeRelease(repo: repo, tag: dto.tag_name))
            ),
            pedidos: 1, respostas304: respostas304
        )
    }

    public func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> ResultadoDaFonte {
        try await leitorDePaginas.lerRSS(url: url)
    }

    public func lerPagina(url: String, titulo: String) async throws -> ResultadoDaFonte {
        try await leitorDePaginas.lerPagina(url: url, titulo: titulo)
    }

    public func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> ResultadoDaFonte {
        try await leitorDePaginas.lerPreco(url: url, produto: produto, variante: variante, moeda: moeda)
    }

    public func lerEmail(conta: String, conversa: String, desde: Date) async throws -> ResultadoDaFonte {
        let trechos: [Trecho]
        do {
            trechos = try await emails(desde.addingTimeInterval(-86_400))
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de e-mail indisponível: \(error)")
        }

        let conversas = ConversaDeEmail.agrupar(trechos)
        let alvoNorm = Self.normalizar(conversa)
        let escolhida = conversas.first { item in
            item.origem == conversa
                || Self.normalizar(item.origem) == alvoNorm
                || item.mensagens.contains { Self.normalizar($0.assunto) == alvoNorm }
        }

        // Mantém somente metadados mínimos (sem corpo de e-mail — Req 10.3) e ignora mensagens da própria pessoa (Req 17.14).
        let mensagens: [MensagemDeEmail] = (escolhida?.mensagens ?? []).compactMap { msg in
            guard !msg.daPessoa else { return nil }
            let id = "\(Int(msg.data.timeIntervalSince1970))|\(msg.de)"
            return MensagemDeEmail(id: id, autor: msg.de, endereco: msg.endereco, data: msg.data)
        }
        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: conta,
                facetas: [.principal: .completa],
                campos: .email(FatosDeEmail(conversa: conversa, mensagens: mensagens))
            ),
            pedidos: 1, respostas304: 0
        )
    }

    public func lerReuniao(
        calendario: String, evento: String, ocorrencia: Date, anterior: FatosDeReuniao? = nil
    ) async throws -> ResultadoDaFonte {
        let marcada = anterior?.inicio ?? ocorrencia
        let porPerto = try await compromissos(de: marcada, dias: 7, ate: 7)
        var achada: Compromisso?
        if let identidade = anterior?.identidade {
            achada = porPerto.first { $0.identidade == identidade }
            if achada == nil { achada = try await compromissos(de: marcada, dias: 30, ate: 365).first { $0.identidade == identidade } }
        }
        if achada == nil {
            // Pelo nome, ela pode ter mudado em até dois dias. Quem já tem identidade só aceita outra no mesmo horário ou quase: mudar
            // "esta e as seguintes" cria uma série nova.
            let folga: TimeInterval = anterior?.identidade == nil ? 2 * 86_400 : 43_200
            let (calNorm, evNorm) = (Self.normalizar(calendario), Self.normalizar(evento))
            achada = porPerto.filter { c in
                Self.normalizar(c.calendario) == calNorm
                    && (Self.normalizar(c.titulo) == evNorm || Self.normalizar(Pendencias.chaveDaAgenda(c)) == evNorm)
                    && abs(c.inicio.timeIntervalSince(marcada)) <= folga && !Self.outraDaSerie(c, anterior)
            }.min { abs($0.inicio.timeIntervalSince(marcada)) < abs($1.inicio.timeIntervalSince(marcada)) }
        }
        return ResultadoDaFonte(
            leitura: Acompanhamento.Leitura(
                conta: calendario,
                facetas: [.principal: .completa],
                campos: .reuniao(FatosDeReuniao(
                    calendario: calendario, evento: evento, ocorrencia: ocorrencia, inicio: achada?.inicio ?? marcada,
                    cancelada: achada == nil, identidade: achada.map(\.identidade) ?? anterior?.identidade
                ))
            ),
            pedidos: 1, respostas304: 0
        )
    }

    private func compromissos(de data: Date, dias antes: Double, ate depois: Double) async throws -> [Compromisso] {
        do {
            return try await agenda(DateInterval(
                start: data.addingTimeInterval(-antes * 86_400), end: data.addingTimeInterval(depois * 86_400)
            ))
        } catch let erro as ErroDeFonteDeAcompanhamento {
            throw erro
        } catch {
            throw ErroDeFonteDeAcompanhamento.erroPassageiro("Fonte de agenda indisponível: \(error)")
        }
    }

    /// Req 17.15–17.18: só vale a ocorrência acompanhada, e não a de outro dia da mesma série.
    private static func outraDaSerie(_ compromisso: Compromisso, _ anterior: FatosDeReuniao?) -> Bool {
        guard let id = compromisso.identificador, let identidade = anterior?.identidade else { return false }
        return identidade.hasPrefix(id + "|") && compromisso.identidade != identidade
    }

    public func conta(de alvo: AlvoDeAcompanhamento) async throws -> String {
        switch alvo {
        case .pr:
            return try await leitorDePR.contaAtual()
        case .release:
            return (try? await leitorDePR.contaAtual()) ?? "publico"
        case .rss, .pagina, .preco:
            return "publico"
        case let .email(conta, _, _):
            return conta
        case let .reuniao(calendario, _, _):
            return calendario
        }
    }

    private static func normalizar(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private static func mapearErroGitHub(_ erro: ErroGitHub) -> ErroDeFonteDeAcompanhamento {
        if erro.limiteAtingido {
            return .esperarFonte(ate: erro.esperaAte ?? Date().addingTimeInterval(60), motivo: erro.description)
        }
        if [401, 403, 404].contains(erro.status) {
            return .semAcesso("Sem acesso ao GitHub (\(erro.status)): \(erro.mensagem)")
        }
        return .erroPassageiro(erro.description)
    }

    private static func ehOffline(_ erro: URLError) -> Bool {
        [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff].contains(erro.code)
    }
}
