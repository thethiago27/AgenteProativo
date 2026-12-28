import Aplicacao
import Dominio
import Foundation
import Infra

/// O que o assistente precisa para funcionar. O login do ChatGPT já foi conferido com o Codex.
@MainActor func conferirAssistente(_ configuracao: Configuracao) async {
    guard configuracao.assistente != nil else {
        return print("      Assistente: desligado. Para ligar: Ajustes › Conexões, no app")
    }
    guard configuracao.sandbox else {
        return print("      Assistente: sem efeito com \"sandbox\": false no config.json. Ele não alcança o Mac nem a internet")
    }
    await conferir("Assistente") {
        guard let iniciativa = try configuracao.ajustesDaIniciativa() else { return "ligado" }
        return "ligado. A iniciativa, se você ligar no app, olha a cada \(Int(iniciativa.intervalo / 60)) min"
    }
}

/// A chave é conferida sempre. As perguntas são cobradas nela, uma fração de centavo cada, e só vão com `--gemini`.
@MainActor func conferirGemini(_ configuracao: Configuracao) async {
    let revisa = configuracao.assistente != nil && configuracao.sandbox
    guard revisa || configuracao.subagentes != nil else { return }
    // Sem ela o app funciona, só pergunta mais. Quem pediu o teste com `--gemini` precisa dela.
    if !comGemini, (try? CofreDeToken.gemini()) == nil {
        return print("      Gemini: sem chave. Toda mudança nova e toda página vão perguntar. Para pôr uma: Ajustes › Conexões, no app")
    }
    await conferir("Chave do Gemini") {
        _ = try CofreDeToken.gemini()
        return "no Keychain" + (comGemini ? "" : ". Para testar com uma pergunta curta: scripts/diagnostico.sh --gemini")
    }
    guard comGemini else { return }
    if revisa {
        await conferir("Revisor") {
            let casa = NSHomeDirectory()
            let revisao = Revisao(
                [.comando("mkdir ~/Viagem")], politica: PoliticaDoAssistente(casa: casa, protegidas: []), pasta: URL(fileURLWithPath: casa),
                intencao: ["cria uma pasta Viagem na minha pasta pessoal"], leuPessoal: false
            )
            let notas = try await configuracao.revisor.notas(revisao)
            return "respondeu. Pedida \(Int(notas.pedida * 100))%, inofensiva \(Int(notas.inofensiva * 100))%"
        }
    }
    if configuracao.subagentes != nil {
        await conferir("Escolha de modelo") {
            let subtarefa = Subtarefa(papel: .editar, resumo: "Trocar o valor de uma constante de configuração.", instrucoes: "")
            let parecer = try await configuracao.decisor.opinar(subtarefa, entre: configuracao.catalogo)
            return "respondeu \(parecer.modelo), confiança \(Int(parecer.confianca * 100))%"
        }
    }
}
