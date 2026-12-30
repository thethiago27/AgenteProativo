import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite("Seguir Trilha")
struct SeguirTrilhaTests {
    @Test func entregaPassosAcrescentadosNaOrdemEPassaParaODiaSeguinte() async throws {
        let pasta = FileManager.default.temporaryDirectory
            .appendingPathComponent("seguir-trilha-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: pasta) }

        let fuso = TimeZone(secondsFromGMT: 0)!
        let dia1 = Date(timeIntervalSince1970: 1_776_729_600) // 2026-04-21T00:00:00Z
        let dia2 = dia1.addingTimeInterval(86_400)            // 2026-04-22T00:00:00Z
        let dia1Texto = LinhaDaTrilha.dia(de: dia1, fuso: fuso)
        let dia2Texto = LinhaDaTrilha.dia(de: dia2, fuso: fuso)

        let relogio = Mutex(dia1)
        let arquivos = TrilhaEmArquivo(pasta: pasta)

        // Grava um passo inicial antes de começar a seguir
        let p0 = PassoDaTrilha(quando: dia1, ordem: 1, tipo: .abriu, rastro: .app, descricao: "antes")
        try arquivos.acrescentar(LinhaDaTrilha.codificar(p0), dia: dia1Texto, protocolo: false)

        let leitor = LeitorDaTrilha(pasta: pasta, agora: { relogio.withLock { $0 } })
        let posicaoInicial = leitor.tamanho(dia: dia1Texto, protocolo: false)
        let stream = leitor.seguir(desde: dia1Texto, posicao: posicaoInicial, fuso: fuso, intervalo: .milliseconds(25))

        let coletor = Task<[PassoDaTrilha], Never> {
            var recebidos: [PassoDaTrilha] = []
            for await item in stream {
                recebidos.append(item.passo)
                if recebidos.count == 3 { break }
            }
            return recebidos
        }

        // Acrescenta dois passos no dia 1
        try await Task.sleep(for: .milliseconds(50))
        let p1 = PassoDaTrilha(quando: dia1.addingTimeInterval(1), ordem: 2, tipo: .decisao, rastro: .app, descricao: "passo 1")
        let p2 = PassoDaTrilha(quando: dia1.addingTimeInterval(2), ordem: 3, tipo: .decisao, rastro: .app, descricao: "passo 2")
        try arquivos.acrescentar(LinhaDaTrilha.codificar(p1), dia: dia1Texto, protocolo: false)
        try arquivos.acrescentar(LinhaDaTrilha.codificar(p2), dia: dia1Texto, protocolo: false)

        // Vira o dia no relógio falso e grava no dia 2
        try await Task.sleep(for: .milliseconds(80))
        relogio.withLock { $0 = dia2 }
        let p3 = PassoDaTrilha(quando: dia2.addingTimeInterval(1), ordem: 4, tipo: .fechou, rastro: .app, descricao: "passo dia 2")
        try arquivos.acrescentar(LinhaDaTrilha.codificar(p3), dia: dia2Texto, protocolo: false)

        let recebidos = await coletor.value
        #expect(recebidos.map(\.descricao) == ["passo 1", "passo 2", "passo dia 2"])
        #expect(recebidos.map(\.ordem) == [2, 3, 4])
    }
}
