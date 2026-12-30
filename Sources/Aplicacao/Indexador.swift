import Dominio
import Foundation

/// Leva o que mudou nas fontes para o índice.
///
/// Todo texto passa por aqui, então é aqui que os segredos são apagados: nenhuma fonte
/// consegue esquecer de fazer isso.
public struct Indexador: Sendable {
    /// Aumente quando o fatiamento ou a ocultação de segredos mudarem, para reindexar tudo.
    static let versaoDoPreparo = 1

    public struct Balanco: Equatable, Sendable {
        public var atualizadas = 0
        public var inalteradas = 0
        public var removidas = 0
        /// Origens sem arquivo cujo conteúdo continua no índice.
        public var guardadas = 0
        /// Origens que ficaram para a próxima passada.
        public var adiadas = 0
        public var trechosNovos = 0
        public var falhas: [String] = []

        public init() {}
    }

    private let fontes: [any FonteDeConhecimento]
    private let indice: any Indice
    private let codificador: any Codificador
    private let pastasEsquecidas: [String]
    private let agora: @Sendable () -> Date
    private let anotador: (any Anotador)?

    public init(
        fontes: [any FonteDeConhecimento], indice: any Indice, codificador: any Codificador, pastasEsquecidas: [String] = [],
        agora: @escaping @Sendable () -> Date = { Date() },
        anotador: (any Anotador)? = nil
    ) {
        self.fontes = fontes
        self.indice = indice
        self.codificador = codificador
        self.pastasEsquecidas = pastasEsquecidas
        self.agora = agora
        self.anotador = anotador
    }

    /// Vai na frente de toda assinatura: mudou o modelo ou o preparo, tudo é refeito.
    private var versao: String { "\(codificador.nome)|\(Self.versaoDoPreparo)|" }

    public func indexar(aoAvancar: @Sendable (Balanco) -> Void = { _ in }) async throws -> Balanco {
        let inicio = agora()
        let rastro = Rastro(origem: .indice)
        let balanco = try await ContextoDaTrilha.$rastro.withValue(rastro) {
            try await indice.esquecer(pastas: pastasEsquecidas)
            var balanco = Balanco()
            for fonte in fontes { try await indexar(fonte, em: &balanco, aoAvancar: aoAvancar) }
            return balanco
        }
        let duracao = max(0, agora().timeIntervalSince(inicio))
        var campos: [String: String] = [
            "atualizadas": "\(balanco.atualizadas)",
            "inalteradas": "\(balanco.inalteradas)",
            "removidas": "\(balanco.removidas)",
            "adiadas": "\(balanco.adiadas)",
            "guardadas": "\(balanco.guardadas)",
            "trechosNovos": "\(balanco.trechosNovos)",
        ]
        if !balanco.falhas.isEmpty {
            campos["falhas"] = balanco.falhas.joined(separator: "; ")
        }
        anotador?.anotar(
            .trabalhoFim,
            "Indexador: \(balanco.atualizadas) atualizada(s), \(balanco.inalteradas) inalterada(s), \(balanco.removidas) removida(s)",
            campos: campos,
            duracao: duracao,
            falhou: !balanco.falhas.isEmpty,
            rastro: rastro
        )
        return balanco
    }

    private func indexar(
        _ fonte: any FonteDeConhecimento, em balanco: inout Balanco, aoAvancar: @Sendable (Balanco) -> Void
    ) async throws {
        let origens: [Origem]
        do {
            origens = try await fonte.origens()
        } catch {
            // Sem a lista não dá para saber o que sumiu, então nada é apagado.
            balanco.falhas.append("\(fonte.nome): \(error)")
            return
        }
        let gravadas = try await indice.assinaturas(fonte: fonte.nome)
        var lidas = 0

        for origem in origens {
            try Task.checkCancellation()
            let assinada = Origem(id: origem.id, assinatura: versao + origem.assinatura)
            if gravadas[origem.id] == assinada.assinatura {
                balanco.inalteradas += 1
                continue
            }
            if let maximo = fonte.porPassada, lidas >= maximo {
                balanco.adiadas += 1
                continue
            }
            lidas += 1
            do {
                let trechos = try await fonte.documentos(de: origem).flatMap { Self.trechos(de: $0, origem: origem.id) }
                balanco.trechosNovos += try await gravar(trechos, de: assinada, fonte: fonte.nome)
                balanco.atualizadas += 1
                aoAvancar(balanco)
            } catch is CancellationError {
                throw CancellationError()
            } catch let erro as FonteIndisponivel {
                balanco.falhas.append("\(fonte.nome): \(erro)")
                break
            } catch {
                balanco.falhas.append("\(origem.id): \(error)")
            }
        }

        let existentes = Set(origens.map(\.id))
        for (id, assinatura) in gravadas where !existentes.contains(id) {
            try Task.checkCancellation()
            guard fonte.guarda(id) else {
                try await indice.remover(origem: id, fonte: fonte.nome)
                balanco.removidas += 1
                continue
            }
            balanco.guardadas += 1
            guard !assinatura.hasPrefix(versao) else { continue }
            // Sem o arquivo, o que dá para refazer parte do próprio índice.
            let refeitos = try await indice.guardados(origem: id, fonte: fonte.nome).map(Self.ocultar)
            balanco.trechosNovos += try await gravar(refeitos, de: Origem(id: id, assinatura: versao), fonte: fonte.nome)
        }
    }

    /// Devolve quantos trechos precisaram de vetor novo.
    private func gravar(_ trechos: [Trecho], de origem: Origem, fonte: String) async throws -> Int {
        var conhecidos = try await indice.vetoresConhecidos(trechos.map(\.paraCodificar), modelo: codificador.nome)
        var codificados: [TrechoCodificado] = []
        var novos = 0
        for trecho in trechos {
            try Task.checkCancellation()
            let texto = trecho.paraCodificar
            let vetor: [Float]
            if let pronto = conhecidos[texto] {
                vetor = pronto
            } else {
                vetor = try await codificador.codificar(texto)
                conhecidos[texto] = vetor
                novos += 1
            }
            codificados.append(TrechoCodificado(trecho: trecho, vetor: vetor))
        }
        try await indice.substituir(origem, fonte: fonte, modelo: codificador.nome, por: codificados)
        return novos
    }

    static func trechos(de documento: Documento, origem: String) -> [Trecho] {
        let titulo = Segredos.ocultar(documento.titulo)
        let etiquetas = documento.etiquetas.map(Segredos.ocultar)
        // O segredo é apagado antes de fatiar: cortado ao meio, ele escaparia dos padrões.
        return Fatiador.fatiar(Segredos.ocultar(documento.texto)).map { parte in
            Trecho(
                tipo: documento.tipo,
                titulo: parte.secao.isEmpty || parte.secao == titulo ? titulo : "\(titulo) › \(parte.secao)",
                texto: parte.texto, escopo: documento.escopo, etiquetas: etiquetas, data: documento.data, origem: origem,
                pasta: documento.pasta
            )
        }
    }

    private static func ocultar(_ trecho: Trecho) -> Trecho {
        var limpo = trecho
        limpo.titulo = Segredos.ocultar(trecho.titulo)
        limpo.texto = Segredos.ocultar(trecho.texto)
        limpo.etiquetas = trecho.etiquetas.map(Segredos.ocultar)
        return limpo
    }
}
