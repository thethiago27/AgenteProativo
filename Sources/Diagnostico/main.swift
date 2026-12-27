import Dominio
import Foundation
import Infra
import TriagemApple

// Confere cada peça sem enviar prompt. Não gasta limite do plano.
var falhou = false

@MainActor func conferir(_ nome: String, _ passo: () async throws -> String) async {
    do {
        print("ok    \(nome): \(try await passo())")
    } catch {
        falhou = true
        print("falha \(nome): \(error)")
    }
}

#if canImport(FoundationModels)
// Casos com resposta conhecida. Falha aqui não impede o uso: sem o modelo, issue vira aviso.
for (titulo, texto, esperada) in [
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
    let configuracao = try Configuracao.carregar()
    let motor = configuracao.motor
    let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("agente-diagnostico")
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)

    await conferir("Claude") {
        let diagnostico = try await motor.diagnosticar(pasta: pasta)
        let uso = diagnostico.uso.map { "\($0.nome) \(Int($0.percentual))%" }.joined(separator: ", ")
        return "\(diagnostico.conta), modo manual aceito, uso: \(uso.isEmpty ? "não informado" : uso)"
    }
    await motor.encerrar()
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
