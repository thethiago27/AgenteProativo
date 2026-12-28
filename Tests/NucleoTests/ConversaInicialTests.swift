import Foundation
import Synchronization
import Testing
@testable import Aplicacao
@testable import Dominio

private final class AprendizDaApresentacao: Aprendiz {
    let resposta: @Sendable (String, String?) throws -> [Perfil.Fato]
    let registro = Mutex<[(falas: [String], pergunta: String?)]>([])
    init(_ resposta: @escaping @Sendable (String, String?) throws -> [Perfil.Fato]) { self.resposta = resposta }
    func aprender(de falas: [String], pergunta: String?, memoria: DocumentoMarkdown) async throws -> [Perfil.Fato] {
        registro.withLock { $0.append((falas, pergunta)) }
        return try resposta(falas.last ?? "", pergunta)
    }
}

@Suite struct ConversaInicialTests {
    private let arquivo = DocumentoFalso(ModeloInicial.memoria)
    private var caderno: Caderno { Caderno(arquivo: arquivo) }
    private let pessoas = ConversaInicial.perguntas[2]

    @Test func semAprendizARespostaValeComoVoceEscreveu() async throws {
        let inicial = ConversaInicial(caderno: caderno, aprendiz: nil)
        let anotadas = try await inicial.responder(pessoas, com: "  A Ana, minha sócia ")
        #expect(anotadas.map(\.texto) == ["A Ana, minha sócia"])
        #expect(arquivo.documento.topicos(da: "Pessoas importantes").map(\.texto) == ["A Ana, minha sócia"])
        // Em branco é pular.
        #expect(try await inicial.responder(pessoas, com: " \n").isEmpty)
    }

    @Test func comAprendizEleEntendeAPerguntaEAFalhaNaoPerdeAResposta() async throws {
        let aprendiz = AprendizDaApresentacao { resposta, _ in
            if resposta.contains("quebra") { throw ErroDoMotor.falhou("sem modelo") }
            return resposta.contains("Bia") ? [Perfil.Fato(categoria: .pessoas, texto: "A filha se chama Bia")] : []
        }
        let inicial = ConversaInicial(caderno: caderno, aprendiz: aprendiz)

        _ = try await inicial.responder(pessoas, com: "minha filha Bia")
        #expect(aprendiz.registro.withLock { $0.first?.pergunta } == pessoas.texto)
        #expect(aprendiz.registro.withLock { $0.first?.falas } == ["minha filha Bia"])
        _ = try await inicial.responder(ConversaInicial.perguntas[4], com: "fila quebra meu dia")
        // Quando ele não acha nada, vale a resposta, na categoria da pergunta.
        _ = try await inicial.responder(ConversaInicial.perguntas[3], com: "Correr uma maratona")
        #expect(arquivo.documento.topicos(da: "Pessoas importantes").map(\.texto) == ["A filha se chama Bia"])
        #expect(arquivo.documento.topicos(da: "O que irrita").map(\.texto) == ["fila quebra meu dia"])
        #expect(arquivo.documento.topicos(da: "Objetivos").map(\.texto) == ["Correr uma maratona"])
    }

    @Test func soEntraOQueVoceMarcouComOrigemDoMac() async throws {
        let destilado = Sugestao.doDestilador("# Perfil de trabalho\n\n- Usa SwiftPM [1]\n- Testa antes [2]\n\n## Fontes\n\n[1] /a\n[2] /b")
        #expect(destilado.map(\.texto) == ["Usa SwiftPM", "Testa antes"])
        #expect(destilado.allSatisfy { $0.categoria == .trabalho && $0.fonte == "notas" })

        _ = try await caderno.acrescentar("Usa SwiftPM", em: .trabalho)
        let agenda = Sugestao(categoria: .rotina, texto: "Toda terça às 10h: Time", fonte: "agenda")
        let entraram = try await ConversaInicial(caderno: caderno, aprendiz: nil).aceitar(destilado + [agenda])
        #expect(entraram == 2)
        #expect(arquivo.documento.topicos(da: "Trabalho").map(\.texto) == ["Usa SwiftPM", "Testa antes"])
        #expect(arquivo.documento.topicos(da: "Rotina").map(\.texto) == ["Toda terça às 10h: Time"])
    }
}

@Suite struct SugestoesDaAgendaTests {
    private let calendario: Calendar = {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "America/Cuiaba")!
        return calendario
    }()

    /// `dia` 1 é segunda, 5 de janeiro de 2026.
    private func em(_ dia: Int, _ hora: Int, _ minuto: Int = 0) -> Date {
        calendario.date(from: DateComponents(year: 2026, month: 1, day: 4 + dia, hour: hora, minute: minuto))!
    }

    private func compromisso(_ titulo: String, _ inicio: Date, com: [String] = [], repete: Bool = false, diaInteiro: Bool = false) -> Compromisso {
        Compromisso(titulo: titulo, inicio: inicio, fim: inicio.addingTimeInterval(1_800), diaInteiro: diaInteiro, participantes: com, repete: repete)
    }

    @Test func oQueSeRepeteViraRotinaEQuemApareceViraPessoa() {
        var agenda: [Compromisso] = []
        // Toda terça às 10h, marcado para repetir, com a Ana e o Bruno.
        for semana in 0..<6 { agenda.append(compromisso("Reunião de time", em(2 + 7 * semana, 10), com: ["Ana Souza", "Bruno"], repete: true)) }
        // Todo dia útil às 9h15, sem a marca, mas muitas vezes.
        for dia in 1...5 { agenda.append(compromisso("Daily", em(dia, 9, 15))) }
        // Segundas e quartas, dia inteiro.
        for dia in [1, 3, 8, 10] { agenda.append(compromisso("Academia", em(dia, 0), diaInteiro: true)) }
        // Uma vez só, e a Carla em dois.
        agenda.append(compromisso("Dentista https://agenda.exemplo.com/x?token=abc", em(4, 15), com: ["Carla", "ana souza"]))
        agenda.append(compromisso("Café", em(5, 16), com: ["Carla"]))

        let sugestoes = SugestoesDaAgenda.sugerir(agenda, calendario: calendario)
        #expect(sugestoes.filter { $0.categoria == .rotina }.map(\.texto) == [
            "Toda terça às 10h: Reunião de time", "De segunda a sexta às 9h15: Daily", "Às segundas e quartas: Academia",
        ])
        #expect(sugestoes.filter { $0.categoria == .pessoas }.map(\.texto) == [
            "Ana Souza: aparece em 7 compromissos, como \"Reunião de time\"", "Bruno: aparece em 6 compromissos, como \"Reunião de time\"",
        ])
        #expect(sugestoes.allSatisfy { $0.fonte == "agenda" })
        #expect(!sugestoes.contains { $0.texto.contains("token") })
    }

    @Test func agendaVaziaNaoSugereNada() {
        #expect(SugestoesDaAgenda.sugerir([], calendario: calendario).isEmpty)
    }
}
