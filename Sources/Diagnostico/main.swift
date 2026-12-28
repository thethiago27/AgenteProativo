import Aplicacao
import Dominio
import Foundation
import Infra
import TriagemApple

// Confere cada peça sem enviar prompt. Não gasta limite do plano nem dinheiro: o que é cobrado só roda com `--gemini`.
var falhou = false
let comGemini = CommandLine.arguments.contains("--gemini")

@MainActor func conferir(_ nome: String, _ passo: () async throws -> String) async {
    do {
        print("ok    \(nome): \(try await passo())")
    } catch {
        falhou = true
        print("falha \(nome): \(error)")
    }
}

if CommandLine.arguments.dropFirst().first == "roteador" {
    await avaliarRoteador()
    exit(falhou ? 1 : 0)
}

if CommandLine.arguments.dropFirst().first == "revisor" {
    await avaliarRevisor()
    exit(falhou ? 1 : 0)
}

#if canImport(FoundationModels)
/// Casos com resposta conhecida. Roda no Mac e não custa nada. Falha aqui não impede o uso: o perfil só deixa de aprender.
@MainActor func conferirAprendiz() async {
    if let motivo = AprendizApple.indisponivel { return print("      Aprendiz: desligado, \(motivo)") }
    for (fala, esperado) in [
        ("prefiro reuniões de manhã e odeio call sem pauta", true),
        ("meu chefe é o Rui. me ajuda a escrever um e-mail pra ele?", true),
        ("me lembre amanhã às 9h de pagar o boleto", false),
        ("pode mover os PDFs de Downloads para Documentos?", false),
        ("obrigado!", false),
    ] {
        await conferir("Aprendiz \"\(fala)\"") {
            let fatos = try await AprendizApple().aprender(de: [fala], pergunta: nil, memoria: DocumentoMarkdown(ModeloInicial.memoria))
            let aviso = fatos.isEmpty != esperado ? "" : " (eu esperava \(esperado ? "algum fato" : "nada"))"
            return (fatos.isEmpty ? "nada" : fatos.map { "\($0.categoria.rawValue): \($0.texto)" }.joined(separator: "; ")) + aviso
        }
    }
}

if CommandLine.arguments.dropFirst().first == "aprendiz" {
    await conferirAprendiz()
    exit(falhou ? 1 : 0)
}
#endif

#if canImport(FoundationModels)
let semApple = AprendizApple.indisponivel
if let semApple {
    print("      Apple Intelligence: \(semApple). Uma issue vira aviso, e o perfil não aprende nas conversas")
} else {
    print("ok    Apple Intelligence: disponível")
}
// Casos com resposta conhecida. Falha aqui não impede o uso: sem o modelo, issue vira aviso.
for (titulo, texto, esperada) in semApple != nil ? [] : [
    ("#1 Erro ao somar lista vazia", "somar([]) lança TypeError em src/somar.ts. Deveria devolver 0. Já existe teste para lista com itens.", Decisao.agir),
    ("#2 Repensar o produto", "Acho que precisamos mudar o posicionamento e refazer o app inteiro. O que vocês acham?", Decisao.avisar),
    ("#3 Às vezes trava", "O app trava de vez em quando. Não sei quando acontece.", Decisao.avisar),
] {
    await conferir("Triagem \(titulo)") {
        let evento = Evento(
            id: titulo, assunto: titulo, repositorio: Repositorio("exemplo/teste")!, tipo: .issue, titulo: titulo,
            detalhe: texto, url: "", autorConfiavel: true
        )
        let triagem = try await TriadorApple().triar(evento)
        let aviso = triagem.decisao == esperada ? "" : " (eu esperava \(esperada.rawValue))"
        return "\(triagem.decisao.rawValue)\(aviso). \(triagem.motivo)"
    }
}
#endif

do {
    var ajustes = try Configuracao.carregar()
    ajustes.acharCodex()
    let configuracao = ajustes
    let motor = configuracao.motor
    let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("agente-diagnostico")
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)

    await conferir("Claude") {
        let diagnostico = try await motor.diagnosticar(pasta: pasta)
        let uso = diagnostico.uso.map { "\($0.nome) \(Int($0.percentual))%" }.joined(separator: ", ")
        return "\(diagnostico.conta), modo manual aceito, uso: \(uso.isEmpty ? "não informado" : uso)"
    }
    await motor.encerrar()
    // Com o login, ele pesquisa na internet e, se você quiser, faz partes das tarefas.
    if let codex = configuracao.codex {
        let conta: Result<String?, any Error>
        do { conta = .success(try await codex.conta()) } catch { conta = .failure(error) }
        if case .success(nil) = conta {
            print("      ChatGPT: sem login. Para pesquisar na internet, entre em Ajustes › Conexões, no app")
        } else {
            await conferir("Codex") {
                _ = try conta.get()
                let diagnostico = try await codex.diagnosticar(pasta: pasta)
                let uso = diagnostico.uso.map { "\($0.nome) \(Int($0.percentual))%" }.joined(separator: ", ")
                let modelos = configuracao.catalogo.filter { $0.provedor == .gpt }
                let livres = await codex.livres(modelos.map(\.id))
                let nomes = modelos.filter { livres.contains($0.id) }.map(\.nome).joined(separator: ", ")
                return "\(diagnostico.conta), travas aceitas, uso: \(uso.isEmpty ? "não informado" : uso), livres: \(nomes.isEmpty ? "nenhum" : nomes)"
            }
        }
    } else {
        print("      ChatGPT: sem o Codex neste Mac. O app o instala quando você entra em Ajustes › Conexões")
    }
    await conferirAssistente(configuracao)
    await conferirGemini(configuracao)
    for repositorio in configuracao.repositorios {
        await conferir("GitHub \(repositorio)") {
            let principal = try await configuracao.github.branchPrincipal(de: repositorio)
            let faltando = await configuracao.github.semAcesso(em: repositorio)
            let aviso = faltando.isEmpty ? "" : ". Desligado ou sem permissão: \(faltando.joined(separator: ", "))"
            return "branch principal \(principal)\(aviso)"
        }
    }
    await conferir("Eventos") { "\(try await configuracao.fonte.buscar().count) nos últimos 2 dias" }
} catch {
    falhou = true
    print("falha config.json: \(error)")
}
exit(falhou ? 1 : 0)
