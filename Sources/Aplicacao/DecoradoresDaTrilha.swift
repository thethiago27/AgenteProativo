import Dominio
import Foundation

public struct TriadorNaTrilha: Triador {
    private let base: any Triador
    private let anotador: any Anotador
    private let agora: @Sendable () -> Date

    public init(base: any Triador, anotador: any Anotador, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.anotador = anotador
        self.agora = agora
    }

    public func triar(_ evento: Evento) async throws -> Triagem {
        let inicio = agora()
        var rastro = ContextoDaTrilha.atual()
        rastro.motor = "apple"
        do {
            let resultado = try await base.triar(evento)
            let duracao = max(0, agora().timeIntervalSince(inicio))
            anotador.anotar(
                .chamada,
                "Triagem Apple: \(resultado.decisao.rawValue) (\(evento.titulo))",
                campos: [
                    "uso": "triagem",
                    "decisao": resultado.decisao.rawValue,
                    "motivo": resultado.motivo,
                    "repositorio": evento.repositorio.description,
                    "tipoDoEvento": evento.tipo.rawValue,
                ],
                duracao: duracao,
                falhou: false,
                rastro: rastro,
                conteudo: {
                    ["titulo": evento.titulo, "texto": evento.detalhe]
                }
            )
            return resultado
        } catch {
            let duracao = max(0, agora().timeIntervalSince(inicio))
            anotador.anotar(
                .chamada,
                "Triagem Apple falhou: \(error.localizedDescription)",
                campos: [
                    "uso": "triagem",
                    "motivo": error.localizedDescription,
                    "repositorio": evento.repositorio.description,
                    "tipoDoEvento": evento.tipo.rawValue,
                ],
                duracao: duracao,
                falhou: true,
                rastro: rastro,
                conteudo: {
                    ["titulo": evento.titulo, "texto": evento.detalhe]
                }
            )
            throw error
        }
    }
}

public struct AprendizNaTrilha: Aprendiz {
    private let base: any Aprendiz
    private let anotador: any Anotador
    private let agora: @Sendable () -> Date

    public init(base: any Aprendiz, anotador: any Anotador, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.anotador = anotador
        self.agora = agora
    }

    public func aprender(de falas: [String], pergunta: String?, memoria: DocumentoMarkdown) async throws -> [Perfil.Fato] {
        let inicio = agora()
        var rastro = ContextoDaTrilha.atual()
        rastro.motor = "apple"
        do {
            let fatos = try await base.aprender(de: falas, pergunta: pergunta, memoria: memoria)
            let duracao = max(0, agora().timeIntervalSince(inicio))
            anotador.anotar(
                .chamada,
                "Aprendiz Apple: \(fatos.count) fato(s)",
                campos: [
                    "uso": "aprendiz",
                    "fatos": "\(fatos.count)",
                ],
                duracao: duracao,
                falhou: false,
                rastro: rastro,
                conteudo: {
                    var c: [String: String] = ["fala": falas.last ?? ""]
                    if !fatos.isEmpty {
                        c["fatos"] = fatos.map { "[\($0.categoria.rawValue)] \($0.texto)" }.joined(separator: "\n")
                    }
                    return c
                }
            )
            return fatos
        } catch {
            let duracao = max(0, agora().timeIntervalSince(inicio))
            anotador.anotar(
                .chamada,
                "Aprendiz Apple falhou: \(error.localizedDescription)",
                campos: [
                    "uso": "aprendiz",
                    "motivo": error.localizedDescription,
                ],
                duracao: duracao,
                falhou: true,
                rastro: rastro,
                conteudo: {
                    ["fala": falas.last ?? ""]
                }
            )
            throw error
        }
    }
}

public struct OlhoNaTrilha: OlhoDaTela {
    private let base: any OlhoDaTela
    private let anotador: any Anotador
    private let agora: @Sendable () -> Date

    public init(base: any OlhoDaTela, anotador: any Anotador, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.anotador = anotador
        self.agora = agora
    }

    public var impedimento: String? { base.impedimento }
    public func temPermissao() -> Bool { base.temPermissao() }
    public func pedirPermissao() { base.pedirPermissao() }
    public func frente() async -> JanelaDaFrente? { await base.frente() }

    public func olhar(_ janela: JanelaDaFrente, sempre: Bool) async throws -> VistoNaTela {
        let inicio = agora()
        let rastro = Rastro(origem: .tela, motor: "apple")
        do {
            let visto = try await base.olhar(janela, sempre: sempre)
            let duracao = max(0, agora().timeIntervalSince(inicio))
            switch visto {
            case .igual:
                break
            case .leitura(let leitura):
                anotador.anotar(
                    .trabalhoFim,
                    "Tela: \(janela.app) (\(leitura.atividade.rawValue))",
                    campos: [
                        "app": janela.app,
                        "pacote": janela.pacote,
                        "atividade": leitura.atividade.rawValue,
                        "travada": leitura.travada ? "sim" : "nao",
                        "recusada": "nao",
                    ],
                    duracao: duracao,
                    falhou: false,
                    rastro: rastro
                )
            case .recusada:
                anotador.anotar(
                    .trabalhoFim,
                    "Tela: \(janela.app) (recusada)",
                    campos: [
                        "app": janela.app,
                        "pacote": janela.pacote,
                        "recusada": "sim",
                    ],
                    duracao: duracao,
                    falhou: false,
                    rastro: rastro
                )
            }
            return visto
        } catch {
            let duracao = max(0, agora().timeIntervalSince(inicio))
            anotador.anotar(
                .trabalhoFim,
                "Tela: \(janela.app) (falhou)",
                campos: [
                    "app": janela.app,
                    "pacote": janela.pacote,
                    "motivo": error.localizedDescription,
                ],
                duracao: duracao,
                falhou: true,
                rastro: rastro
            )
            throw error
        }
    }
}

public struct AprovadorNaTrilha: Aprovador {
    private let base: any Aprovador
    private let anotador: any Anotador
    private let agora: @Sendable () -> Date

    public init(base: any Aprovador, anotador: any Anotador, agora: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.anotador = anotador
        self.agora = agora
    }

    public func pedir(_ pedido: Pedido) async -> Resposta {
        let inicio = agora()
        var rastro = ContextoDaTrilha.atual()
        if let conversa = pedido.conversa, rastro.conversa == nil {
            rastro.conversa = conversa
        }
        if let quem = pedido.quem, rastro.quem == nil {
            rastro.quem = quem
        }

        let tipoTexto: String
        switch pedido.tipo {
        case .permissao: tipoTexto = "permissao"
        case .controle(let site): tipoTexto = "controle:\(site)"
        }

        var camposPedido: [String: String] = [
            "acao": pedido.acao,
            "motivo": pedido.motivo,
            "tarefa": pedido.tarefa,
            "tipo": tipoTexto,
        ]
        if let quem = pedido.quem { camposPedido["quem"] = quem }
        if let conversa = pedido.conversa { camposPedido["conversa"] = conversa.uuidString }
        if let repo = pedido.repositorio { camposPedido["repositorio"] = repo.nome }
        if let prazo = pedido.prazo {
            let segundos = Double(prazo.components.seconds) + Double(prazo.components.attoseconds) / 1e18
            camposPedido["prazo"] = "\(Int(segundos.rounded()))s"
        }

        anotador.anotar(
            .pedidoDePermissao,
            "Pedido de permissão: \(pedido.acao)",
            campos: camposPedido,
            rastro: rastro
        )

        let resposta = await base.pedir(pedido)
        let duracao = max(0, agora().timeIntervalSince(inicio))
        let respostaTexto: String
        switch resposta {
        case .aprovado: respostaTexto = "aprovado"
        case .recusado: respostaTexto = "recusado"
        case .semResposta: respostaTexto = "semResposta"
        }

        anotador.anotar(
            .resposta,
            "Resposta: \(respostaTexto) (\(pedido.acao))",
            campos: [
                "acao": pedido.acao,
                "resposta": respostaTexto,
                "tarefa": pedido.tarefa,
            ],
            duracao: duracao,
            rastro: rastro
        )

        return resposta
    }
}
