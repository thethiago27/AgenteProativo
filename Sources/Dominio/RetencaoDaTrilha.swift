import Foundation

public struct ArquivoDaTrilha: Hashable, Sendable {
    public let dia: String
    public let protocolo: Bool
    public let bytes: Int

    public init(dia: String, protocolo: Bool, bytes: Int) {
        self.dia = dia
        self.protocolo = protocolo
        self.bytes = bytes
    }
}

public enum RetencaoDaTrilha {
    public static let diasPadrao = 7
    public static let diasMinimo = 1
    public static let diasMaximo = 30

    public static let maximoEmMBPadrao = 500
    public static let maximoEmMBMinimo = 50
    public static let maximoEmMBMaximo = 5_000
    public static let bytesPorMB = 1_048_576

    public static func dias(_ pedido: Int?) -> Int {
        min(max(pedido ?? diasPadrao, diasMinimo), diasMaximo)
    }

    public static func maximoEmBytes(_ pedidoEmMB: Int?) -> Int {
        min(max(pedidoEmMB ?? maximoEmMBPadrao, maximoEmMBMinimo), maximoEmMBMaximo) * bytesPorMB
    }

    /// Os de dias fora do prazo e, enquanto a soma passar do máximo, os do dia mais antigo. Nunca os de `hoje`.
    public static func paraApagar(_ arquivos: [ArquivoDaTrilha], hoje: String, dias: Int, maximo: Int) -> [ArquivoDaTrilha] {
        let prazo = Self.dias(dias)
        let limite = diaLimite(hoje: hoje, dias: prazo)
        var apagados: [ArquivoDaTrilha] = []
        var porDia: [String: [ArquivoDaTrilha]] = [:]

        for arquivo in arquivos {
            if arquivo.dia != hoje, let limite, arquivo.dia < limite {
                apagados.append(arquivo)
            } else {
                porDia[arquivo.dia, default: []].append(arquivo)
            }
        }

        var somaRestante = porDia.values.reduce(0) { total, grupo in
            total + grupo.reduce(0) { $0 + $1.bytes }
        }

        let diasCandidatos = porDia.keys.filter { $0 != hoje }.sorted()
        for dia in diasCandidatos where somaRestante > maximo {
            if let grupo = porDia.removeValue(forKey: dia) {
                apagados.append(contentsOf: grupo)
                somaRestante -= grupo.reduce(0) { $0 + $1.bytes }
            }
        }

        return apagados
    }

    private static func diaLimite(hoje: String, dias: Int) -> String? {
        let partes = hoje.split(separator: "-")
        guard partes.count == 3,
              let ano = Int(partes[0]), let mes = Int(partes[1]), let dia = Int(partes[2])
        else { return nil }
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let dataHoje = calendario.date(from: DateComponents(year: ano, month: mes, day: dia)),
              let inicio = calendario.date(byAdding: .day, value: -(dias - 1), to: dataHoje)
        else { return nil }
        return LinhaDaTrilha.dia(de: inicio, fuso: TimeZone(secondsFromGMT: 0)!)
    }
}
