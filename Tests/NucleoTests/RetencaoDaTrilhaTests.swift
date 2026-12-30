import Dominio
import Foundation
import Testing

@Suite("Retenção da Trilha")
struct RetencaoDaTrilhaTests {
    @Test("Property 6: a limpeza respeita prazo, limite e hoje")
    func limpezaRespeitaPrazoLimiteEHoje() {
        verificarPropriedade("a limpeza respeita prazo, limite e hoje", iteracoes: 150) { g in
            let (arquivos, hoje) = g.arquivosDaTrilha()
            let dias = g.inteiro(em: 1...30)
            let maximo = g.inteiro(em: 500...200_000)

            let paraApagar = RetencaoDaTrilha.paraApagar(arquivos, hoje: hoje, dias: dias, maximo: maximo)
            let conjuntoApagado = Set(paraApagar)
            let ficaram = arquivos.filter { !conjuntoApagado.contains($0) }

            // Nunca apaga arquivo de hoje
            let apagouHoje = paraApagar.contains { $0.dia == hoje }
            #expect(!apagouHoje)

            // Calcula o limite de data de referência
            var cal = Calendar(identifier: .gregorian)
            let utc = TimeZone(secondsFromGMT: 0)!
            cal.timeZone = utc
            let dataHoje = cal.date(from: DateComponents(year: 2026, month: 12, day: 30))!
            let limiteData = cal.date(byAdding: .day, value: -(dias - 1), to: dataHoje)!
            let diaLimite = LinhaDaTrilha.dia(de: limiteData, fuso: utc)

            // Todo dia fora do prazo (exceto hoje) é apagado
            for arq in arquivos where arq.dia != hoje && arq.dia < diaLimite {
                #expect(conjuntoApagado.contains(arq), "Dia fora do prazo não foi apagado: \(arq.dia) < \(diaLimite)")
            }

            // Depois de apagar, a soma cabe ou só sobra hoje
            let somaFicou = ficaram.reduce(0) { $0 + $1.bytes }
            let soSobrouHoje = ficaram.allSatisfy { $0.dia == hoje }
            #expect(somaFicou <= maximo || soSobrouHoje)

            // Dias apagados por limite (dentro do prazo) são mais antigos que os que ficaram (exceto hoje)
            let apagadosPorLimite = Set(paraApagar.filter { $0.dia >= diaLimite }.map(\.dia))
            let ficaramSemHoje = Set(ficaram.filter { $0.dia != hoje }.map(\.dia))
            for dApagado in apagadosPorLimite {
                for dFicou in ficaramSemHoje {
                    #expect(dApagado < dFicou, "Dia apagado por limite \(dApagado) não é mais antigo que \(dFicou)")
                }
            }

            // Nenhum dia dentro do prazo é apagado quando a soma dentro do prazo já cabe
            let dentroDoPrazo = arquivos.filter { $0.dia == hoje || $0.dia >= diaLimite }
            if dentroDoPrazo.reduce(0, { $0 + $1.bytes }) <= maximo {
                #expect(apagadosPorLimite.isEmpty)
            }

            // Os dois arquivos (Trilha e protocolo) de um mesmo dia saem juntos
            let diasApagados = Set(paraApagar.map(\.dia))
            let diasFicaram = Set(ficaram.map(\.dia))
            #expect(diasApagados.isDisjoint(with: diasFicaram))
        }
    }

    @Test("Faixas de dias e maximoEmBytes")
    func faixasDosAjustes() {
        #expect(RetencaoDaTrilha.dias(nil) == 7)
        #expect(RetencaoDaTrilha.dias(0) == 1)
        #expect(RetencaoDaTrilha.dias(-5) == 1)
        #expect(RetencaoDaTrilha.dias(1) == 1)
        #expect(RetencaoDaTrilha.dias(30) == 30)
        #expect(RetencaoDaTrilha.dias(31) == 30)

        let mb = 1_048_576
        #expect(RetencaoDaTrilha.maximoEmBytes(nil) == 500 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(0) == 50 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(-10) == 50 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(49) == 50 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(50) == 50 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(5_000) == 5_000 * mb)
        #expect(RetencaoDaTrilha.maximoEmBytes(5_001) == 5_000 * mb)
    }
}
