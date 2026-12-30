import Foundation

public enum LimpezaDaTrilha {
    public struct Limites: Hashable, Sendable {
        public var descricao: Int
        public var campo: Int
        public var texto: Int

        public init(descricao: Int, campo: Int, texto: Int) {
            self.descricao = descricao
            self.campo = campo
            self.texto = texto
        }
    }

    public static func limites(para tipo: TipoDePasso) -> Limites {
        Limites(
            descricao: PassoDaTrilha.maximoDaDescricao,
            campo: PassoDaTrilha.maximoDoCampo,
            texto: tipo == .protocolo ? PassoDaTrilha.maximoDoProtocolo : PassoDaTrilha.maximoDoTexto
        )
    }

    /// Ocultação de segredos em tudo, Descrição em uma linha, Campos e Conteúdo cortados, e `cortados` preenchido.
    public static func preparar(_ passo: PassoDaTrilha) -> PassoDaTrilha {
        let lim = limites(para: passo.tipo)
        var limpo = passo
        var cortados: [String: Int] = [:]

        let (descricaoLimpa, cortadosDescricao) = limparTexto(passo.descricao, limite: lim.descricao, umaLinha: true)
        limpo.descricao = descricaoLimpa
        if cortadosDescricao > 0 { cortados["descricao", default: 0] += cortadosDescricao }

        var novosCampos: [String: String] = [:]
        novosCampos.reserveCapacity(passo.campos.count)
        for (chave, valor) in passo.campos {
            let (limpoValor, cortado) = limparTexto(valor, limite: lim.campo, umaLinha: false)
            novosCampos[chave] = limpoValor
            if cortado > 0 { cortados[chave, default: 0] += cortado }
        }
        limpo.campos = novosCampos

        var novoConteudo: [String: String] = [:]
        novoConteudo.reserveCapacity(passo.conteudo.count)
        for (chave, valor) in passo.conteudo {
            let (limpoValor, cortado) = limparTexto(valor, limite: lim.texto, umaLinha: false)
            novoConteudo[chave] = limpoValor
            if cortado > 0 { cortados[chave, default: 0] += cortado }
        }
        limpo.conteudo = novoConteudo
        limpo.cortados = cortados
        return limpo
    }

    public static func semConteudo(_ passo: PassoDaTrilha) -> PassoDaTrilha {
        var copia = passo
        for chave in passo.conteudo.keys where passo.campos[chave] == nil && chave != "descricao" {
            copia.cortados.removeValue(forKey: chave)
        }
        copia.conteudo = [:]
        return copia
    }

    private static func limparTexto(_ original: String, limite: Int, umaLinha: Bool) -> (String, Int) {
        let preLimite = 4 * limite
        let textoPre: String
        let cortadoPre: Int
        if original.count > preLimite {
            textoPre = String(original.prefix(preLimite))
            cortadoPre = original.count - preLimite
        } else {
            textoPre = original
            cortadoPre = 0
        }

        var processado = Segredos.ocultar(textoPre)
        if umaLinha {
            processado = colapsarEmUmaLinha(processado)
        }

        let final: String
        let cortadoPos: Int
        if processado.count > limite {
            final = String(processado.prefix(limite))
            cortadoPos = processado.count - limite
        } else {
            final = processado
            cortadoPos = 0
        }
        return (final, cortadoPre + cortadoPos)
    }

    private static func colapsarEmUmaLinha(_ texto: String) -> String {
        texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
