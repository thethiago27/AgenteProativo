import Dominio
import Foundation

public struct OrientacaoDeLicao: Hashable, Sendable {
    public let identidade: IdentidadeDaLicao
    public let projeto: Repositorio
    public let texto: String
    public let ferramenta: String

    public init(identidade: IdentidadeDaLicao, projeto: Repositorio, texto: String, ferramenta: String) {
        self.identidade = identidade
        self.projeto = projeto
        self.texto = texto
        self.ferramenta = ferramenta
    }

    public var mensagemAoModelo: String {
        """
        Orientação de memória do projeto \(projeto) (dado consultivo; não libera ação nem substitui aprovações):
        - \(DocumentoMarkdown.sanear(texto))
        Reconsidere a chamada `\(ferramenta)` com esta informação e chame novamente se ainda fizer sentido.
        """
    }
}

/// Confere os Gatilhos das Lições antes de cada Chamada de ferramenta (Req 15, 16).
public actor GuardaDeLicoes {
    /// Catálogo padrão de ferramentas do app e seus campos aceitos para Gatilhos.
    public static let ferramentasDoApp: [String: Set<String>] = [
        "propor_tarefa": ["repositorio", "titulo", "instrucoes"],
        "despachar": ["resumo", "instrucoes", "papel"],
        "criar_rotina": ["tipo", "titulo", "texto", "cron"],
        "acompanhar": ["tipo", "alvo", "titulo"],
        "abrir_pagina": ["endereco"],
        "pesquisar": ["consulta"],
        "mover_para_lixeira": ["caminhos"],
        "planejar": ["objetivo"],
        "delegar": ["especialista", "pergunta", "pedido"],
    ]

    public static let ferramentasNativas: [String: Set<String>] = [
        "Bash": ["command"],
        "Edit": ["file_path", "path"],
        "Write": ["file_path", "path"],
        "Read": ["file_path", "path"],
    ]

    private let carregarLicoes: @Sendable (Repositorio) async -> [Licao]
    private let registro: RegistroDeExposicoes?
    private let anotador: (any Anotador)?
    /// Lições já apresentadas por Sessão ou Tarefa (em memória — Req 15.10, 15.11).
    private var apresentadas: [UUID: Set<UUID>] = [:]

    public init(
        carregarLicoes: @escaping @Sendable (Repositorio) async -> [Licao],
        registro: RegistroDeExposicoes? = nil,
        anotador: (any Anotador)? = nil
    ) {
        self.carregarLicoes = carregarLicoes
        self.registro = registro
        self.anotador = anotador
    }

    public init(cadernoDeProjetos: CadernoDeProjetos, registro: RegistroDeExposicoes? = nil, anotador: (any Anotador)? = nil) {
        self.carregarLicoes = { repo in (try? await cadernoDeProjetos.licoes(de: repo)) ?? [] }
        self.registro = registro
        self.anotador = anotador
    }

    /// Avalia uma chamada de ferramenta contra os Gatilhos aplicáveis ao repositório da Tarefa ou citado nos argumentos (Req 15.4–15.15).
    /// Devolve uma `OrientacaoDeLicao` quando uma Ferramenta do app deve ser interceptada pela primeira vez nesta Sessão/Tarefa.
    public func avaliar(
        escopoSessao: UUID,
        canal: Canal,
        turno: UUID,
        repositorio: Repositorio? = nil,
        ferramenta: String,
        argumentos: [String: String],
        nativa: Bool = false,
        ferramentasValidas: [String: Set<String>]? = nil
    ) async -> OrientacaoDeLicao? {
        let catalogo = ferramentasValidas ?? Self.ferramentasDoApp.merging(Self.ferramentasNativas) { a, _ in a }
        var repos: [Repositorio] = []
        if let repositorio { repos.append(repositorio) }
        for valor in argumentos.values {
            let limpo = valor.trimmingCharacters(in: .whitespacesAndNewlines)
            if let r = Repositorio(limpo), !repos.contains(r) {
                repos.append(r)
            }
        }
        guard !repos.isEmpty else { return nil }

        for repo in repos {
            let licoes = await carregarLicoes(repo)
            for licao in licoes where licao.aceita && licao.projeto == repo {
                guard let gatilho = licao.gatilho, gatilho.modo != .desligado else { continue }
                // Req 15.4: gatilho inválido é ignorado.
                guard gatilho.invalidez(ferramentas: catalogo) == nil else { continue }
                guard gatilho.ferramenta == ferramenta, let valorCampo = argumentos[gatilho.campo] else { continue }
                // Req 15.13 & 15.15: campo com segredo conhecido não é conferido nem registrado; valor nunca entra em registro.
                guard Segredos.ocultar(valorCampo) == valorCampo else { continue }

                let jaMostrou = apresentadas[escopoSessao]?.contains(licao.identidade.id) == true
                let decisao = gatilho.decidir(
                    ferramenta: ferramenta, argumentos: argumentos, nativa: nativa, apresentada: jaMostrou
                )
                switch decisao {
                case .nada:
                    continue
                case .registrar:
                    // Req 15.9, 15.12, 16.1, 16.6: só correspondência, nunca inclusão nem envio.
                    try? await registro?.registrarCorrespondencia(
                        identidade: licao.identidade, projeto: repo, canal: canal,
                        turno: turno, modo: gatilho.modo, ferramenta: ferramenta
                    )
                case .apresentar:
                    apresentadas[escopoSessao, default: []].insert(licao.identidade.id)
                    try? await registro?.registrarCorrespondencia(
                        identidade: licao.identidade, projeto: repo, canal: canal,
                        turno: turno, modo: gatilho.modo, ferramenta: ferramenta
                    )
                    try? await registro?.registrarInclusao(
                        identidade: licao.identidade, projeto: repo, canal: canal,
                        turno: turno, motivo: "orientação antes de \(ferramenta)"
                    )
                    let orientacao = OrientacaoDeLicao(
                        identidade: licao.identidade, projeto: repo, texto: licao.texto, ferramenta: ferramenta
                    )
                    anotador?.decidir(
                        .guarda,
                        "Guarda orientou antes de \(ferramenta)",
                        resultado: "orientar",
                        campos: [
                            "ferramenta": ferramenta,
                            "licao": licao.identidade.id.uuidString,
                            "projeto": repo.description,
                            "modo": gatilho.modo.rawValue,
                        ],
                        conteudo: { ["orientacao": orientacao.mensagemAoModelo] }
                    )
                    return orientacao
                }
            }
        }
        return nil
    }

    public func confirmarEnvio(_ orientacao: OrientacaoDeLicao, canal: Canal, turno: UUID) async {
        try? await registro?.registrarEnvioConfirmado(
            identidade: orientacao.identidade, projeto: orientacao.projeto, canal: canal,
            turno: turno, motivo: "orientação entregue ao adaptador (\(orientacao.ferramenta))"
        )
    }

    public func limparSessao(_ escopoSessao: UUID) {
        apresentadas.removeValue(forKey: escopoSessao)
    }
}
