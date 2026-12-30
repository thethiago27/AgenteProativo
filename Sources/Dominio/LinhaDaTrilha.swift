import Foundation

public enum LinhaDaTrilha {
    private struct RegistroJSON: Codable {
        var id: UUID
        var quando: String
        var ordem: Int
        var tipo: TipoDePasso
        var categoria: CategoriaDoPasso?
        var rastro: Rastro
        var descricao: String
        var campos: [String: String]?
        var duracao: Double?
        var falhou: Bool
        var conteudo: [String: String]?
        var cortados: [String: Int]?
    }

    private static let formatoData = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// JSON com chaves em ordem, datas ISO 8601 em UTC com milissegundos, `categoria` derivada, e "\n" no fim.
    public static func codificar(_ passo: PassoDaTrilha) -> Data {
        let quandoArredondado = PassoDaTrilha.arredondarMilissegundos(passo.quando)
        let registro = RegistroJSON(
            id: passo.id,
            quando: formatarDataUTC(quandoArredondado),
            ordem: passo.ordem,
            tipo: passo.tipo,
            categoria: passo.tipo.categoria,
            rastro: passo.rastro,
            descricao: passo.descricao,
            campos: passo.campos.isEmpty ? nil : passo.campos,
            duracao: passo.duracao,
            falhou: passo.falhou,
            conteudo: passo.conteudo.isEmpty ? nil : passo.conteudo,
            cortados: passo.cortados.isEmpty ? nil : passo.cortados
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var dados = (try? encoder.encode(registro)) ?? Data("{}".utf8)
        dados.append(0x0A)
        return dados
    }

    /// Nulo para linha vazia, incompleta ou que não é um Passo.
    public static func decodificar(_ linha: Data) -> PassoDaTrilha? {
        guard !linha.isEmpty else { return nil }
        guard let registro = try? JSONDecoder().decode(RegistroJSON.self, from: linha),
              let data = lerDataUTC(registro.quando)
        else { return nil }
        return PassoDaTrilha(
            id: registro.id,
            quando: data,
            ordem: registro.ordem,
            tipo: registro.tipo,
            rastro: registro.rastro,
            descricao: registro.descricao,
            campos: registro.campos ?? [:],
            duracao: registro.duracao,
            falhou: registro.falhou,
            conteudo: registro.conteudo ?? [:],
            cortados: registro.cortados ?? [:]
        )
    }

    /// "AAAA-MM-DD" no fuso dado.
    public static func dia(de quando: Date, fuso: TimeZone) -> String {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = fuso
        let comp = calendario.dateComponents([.year, .month, .day], from: quando)
        return String(format: "%04d-%02d-%02d", comp.year ?? 1970, comp.month ?? 1, comp.day ?? 1)
    }

    /// O Assunto sem decodificar a linha inteira: procura o texto do UUID antes de decodificar.
    public static func temAssunto(_ id: UUID, em linha: Data) -> Bool {
        let maiusculo = Data(id.uuidString.utf8)
        let minusculo = Data(id.uuidString.lowercased().utf8)
        guard linha.range(of: maiusculo) != nil || linha.range(of: minusculo) != nil else { return false }
        return decodificar(linha)?.rastro.conversa == id
    }

    public static func formatarDataUTC(_ data: Date) -> String {
        let totalMs = Int64((data.timeIntervalSince1970 * 1_000.0).rounded())
        let segundos = totalMs >= 0 ? totalMs / 1_000 : (totalMs - 999) / 1_000
        let ms = Int(totalMs - segundos * 1_000)
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(secondsFromGMT: 0)!
        let comp = calendario.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date(timeIntervalSince1970: Double(segundos)))
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
            comp.year ?? 1970, comp.month ?? 1, comp.day ?? 1,
            comp.hour ?? 0, comp.minute ?? 0, comp.second ?? 0, ms
        )
    }

    private static func lerDataUTC(_ texto: String) -> Date? {
        if let data = try? formatoData.parse(texto) {
            return PassoDaTrilha.arredondarMilissegundos(data)
        }
        if let data = try? Date.ISO8601FormatStyle().parse(texto) {
            return PassoDaTrilha.arredondarMilissegundos(data)
        }
        return nil
    }
}
