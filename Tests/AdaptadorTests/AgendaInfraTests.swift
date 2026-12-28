import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct AgendaInfraTests {
    private final class Ferramentas: FerramentasDoChat {
        let pedidos = Mutex<[PedidoNaAgenda]>([])
        let capacidades: Set<CapacidadeDoChat>
        init(_ capacidades: Set<CapacidadeDoChat> = [.agenda]) { self.capacidades = capacidades }
        func buscarMemoria(_ pergunta: String, projeto: String?, limite: Int?) async throws -> String { "" }
        func buscarPessoal(_ pergunta: String, periodo: DateInterval?, limite: Int?) async throws -> String { "" }
        func verAgente() async throws -> String { "" }
        func usarAgenda(_ pedido: PedidoNaAgenda) async throws -> String {
            pedidos.withLock { $0.append(pedido) }
            return "ok"
        }
        var lista: [PedidoNaAgenda] { pedidos.withLock { $0 } }
    }

    private var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendario
    }

    private func data(_ dia: Int, _ hora: Int = 0, _ minuto: Int = 0) -> Date {
        calendario.date(from: DateComponents(year: 2027, month: 1, day: dia, hour: hora, minute: minuto))!
    }

    private func servidor(_ ferramentas: Ferramentas) -> ServidorDoChat {
        var servidor = ServidorDoChat(ferramentas: ferramentas)
        servidor.calendario = calendario
        return servidor
    }

    private func erro(_ servidor: ServidorDoChat, _ nome: String, _ argumentos: JSON) async -> Bool {
        let resposta = await servidor.responder("tools/call", ["name": .texto(nome), "arguments": argumentos])
        return resposta["result"]["isError"] == .logico(true) || resposta["error"]["code"].comoNumero != nil
    }

    @Test func soApareceComACapacidade() {
        func nomes(_ capacidades: Set<CapacidadeDoChat>) -> Set<String> {
            Set(ServidorDoChat(ferramentas: Ferramentas(capacidades)).oferecidas.compactMap { $0["name"].comoTexto })
                .intersection(ServidorDoChat.nomesDaAgenda)
        }
        #expect(nomes([.tarefas, .mac]).isEmpty)
        #expect(nomes([.agenda]) == ServidorDoChat.nomesDaAgenda)
    }

    @Test func semACapacidadeChamarPeloNomeNaoFunciona() async {
        let ferramentas = Ferramentas([.tarefas])
        #expect(await erro(servidor(ferramentas), "criar_evento", ["titulo": "Dentista", "inicio": "2027-01-05T14:00"]))
        #expect(ferramentas.lista.isEmpty)
    }

    @Test func traduzOsPedidosDaAgenda() async {
        let ferramentas = Ferramentas()
        let servidor = servidor(ferramentas)

        #expect(await !erro(servidor, "ver_agenda", ["de": "2027-01-04", "ate": "2027-01-06"]))
        #expect(await !erro(servidor, "criar_evento", ["titulo": "Dentista", "inicio": "2027-01-05T14:00", "fim": "2027-01-05 15:30:00", "local": "Centro"]))
        // Só o dia é dia inteiro, e o fim vira a meia-noite depois do último dia.
        #expect(await !erro(servidor, "criar_evento", ["titulo": "Férias", "inicio": "2027-01-10", "fim": "2027-01-12"]))
        #expect(await !erro(servidor, "mudar_evento", ["codigo": "e2", "inicio": "2027-01-06T09:00", "notas": "", "daqui_em_diante": true]))
        #expect(await !erro(servidor, "apagar_evento", ["codigo": "E3"]))

        #expect(ferramentas.lista == [
            .ver(DateInterval(start: data(4), end: data(7))),
            .criar(DadosDoEvento(titulo: "Dentista", inicio: data(5, 14), fim: data(5, 15, 30), local: "Centro")),
            .criar(DadosDoEvento(titulo: "Férias", inicio: data(10), fim: data(13), diaInteiro: true)),
            .mudar(codigo: "e2", DadosDoEvento(inicio: data(6, 9), notas: ""), daquiEmDiante: true),
            .apagar(codigo: "E3", daquiEmDiante: false),
        ])
    }

    @Test(arguments: [
        ("criar_evento", ["titulo": "Dentista", "inicio": "amanhã às 14h"] as JSON),
        ("criar_evento", ["titulo": "Dentista", "inicio": "2027-02-30T10:00"] as JSON),
        ("criar_evento", ["titulo": "Dentista", "inicio": "2027-01-05T25:00"] as JSON),
        ("ver_agenda", ["de": "2027-01-10", "ate": "2027-01-04"] as JSON),
        ("mudar_evento", ["titulo": "Outro"] as JSON),
        ("apagar_evento", [:] as JSON),
    ])
    func oQueNaoDaParaEntenderVoltaComoErro(_ nome: String, _ argumentos: JSON) async {
        let ferramentas = Ferramentas()
        #expect(await erro(servidor(ferramentas), nome, argumentos))
        #expect(ferramentas.lista.isEmpty)
    }
}
