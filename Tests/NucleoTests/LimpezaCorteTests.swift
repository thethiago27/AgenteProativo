import Dominio
import Foundation
import Testing

@Suite("Limpeza e corte da Trilha")
struct LimpezaCorteTests {
    private func referencia(_ original: String, limite: Int, umaLinha: Bool) -> (String, Int) {
        let pre = 4 * limite
        let pedaco = original.count > pre ? String(original.prefix(pre)) : original
        let cortadoPre = max(0, original.count - pre)
        var oculto = Segredos.ocultar(pedaco)
        if umaLinha {
            oculto = oculto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let final = oculto.count > limite ? String(oculto.prefix(limite)) : oculto
        let cortadoPos = max(0, oculto.count - limite)
        return (final, cortadoPre + cortadoPos)
    }

    @Test("Property 3: o corte cabe e conta o que tirou")
    func corteCabeEConta() {
        verificarPropriedade("o corte cabe e conta o que tirou", iteracoes: 100) { g in
            let isProtocolo = g.logico(chance: 0.15)
            let tipo: TipoDePasso = isProtocolo ? .protocolo : g.escolher(TipoDePasso.allCases.filter { $0 != .protocolo })
            let limites = LimpezaDaTrilha.limites(para: tipo)

            // Escolhe tamanhos que cobrem vazio, pequeno, perto do limite e acima de 4x o limite (até 5x).
            func textoGerado(limite: Int, maxFator: Int = 5) -> String {
                let modo = g.inteiro(em: 0...4)
                let tam: Int
                switch modo {
                case 0: tam = 0
                case 1: tam = g.inteiro(em: 1...min(50, limite))
                case 2: tam = g.inteiro(em: max(1, limite - 5)...(limite + 25))
                case 3: tam = g.inteiro(em: (limite + 1)...(2 * limite))
                default: tam = g.inteiro(em: (4 * limite)...(maxFator * limite))
                }
                let unidade = g.escolher(["a", "é", "🇧🇷", "👨‍👩‍👧‍👦", "x\n  \ty"])
                let repeticoes = max(0, tam / max(1, unidade.count))
                return String(repeating: unidade, count: repeticoes)
            }

            let desc = textoGerado(limite: limites.descricao)
            let campo = textoGerado(limite: limites.campo)
            // Para protocolo, manter o teste rápido usando tamanhos representativos + um caso dedicado a 5x
            let cont: String
            if isProtocolo {
                cont = g.logico(chance: 0.2) ? String(repeating: "p", count: limites.texto + 500) : textoGerado(limite: 2_000, maxFator: 5)
            } else {
                cont = textoGerado(limite: limites.texto)
            }

            let passo = PassoDaTrilha(
                tipo: tipo,
                rastro: .app,
                descricao: desc,
                campos: ["campo1": campo],
                conteudo: ["texto1": cont]
            )
            let limpo = LimpezaDaTrilha.preparar(passo)

            let (refDesc, cortDesc) = referencia(desc, limite: limites.descricao, umaLinha: true)
            let (refCampo, cortCampo) = referencia(campo, limite: limites.campo, umaLinha: false)
            let (refCont, cortCont) = referencia(cont, limite: limites.texto, umaLinha: false)

            #expect(limpo.descricao == refDesc)
            #expect(limpo.descricao.count <= PassoDaTrilha.maximoDaDescricao)
            #expect(!limpo.descricao.contains("\n"))
            #expect(!limpo.descricao.contains("\r"))
            #expect(!limpo.descricao.contains("  "))

            #expect(limpo.campos["campo1"] == refCampo)
            #expect((limpo.campos["campo1"]?.count ?? 0) <= PassoDaTrilha.maximoDoCampo)

            #expect(limpo.conteudo["texto1"] == refCont)
            #expect((limpo.conteudo["texto1"]?.count ?? 0) <= limites.texto)

            #expect(limpo.cortados["descricao"] == (cortDesc > 0 ? cortDesc : nil))
            #expect(limpo.cortados["campo1"] == (cortCampo > 0 ? cortCampo : nil))
            #expect(limpo.cortados["texto1"] == (cortCont > 0 ? cortCont : nil))
            #expect(limpo.cortados.values.allSatisfy { $0 > 0 })
        }
    }

    @Test("Protocolo corta em 1.000.000 e pré-corta em 4x")
    func corteDeProtocoloGrande() {
        let limite = PassoDaTrilha.maximoDoProtocolo
        let grande = String(repeating: "a", count: 4 * limite + 123)
        let passo = PassoDaTrilha(tipo: .protocolo, descricao: "proto", conteudo: ["linha": grande])
        let limpo = LimpezaDaTrilha.preparar(passo)
        #expect(limpo.conteudo["linha"]?.count == limite)
        #expect(limpo.cortados["linha"] == 3 * limite + 123)
    }
}
