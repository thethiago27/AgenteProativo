import Foundation
import Testing
@testable import Dominio

struct HipotesesModeloTests {
    /// O que o modelo sabe de cada Hipótese.
    private struct Modelo: Equatable {
        var numero: Int
        var texto: String
        var projeto: String?
        var situacao: Hipotese.Situacao
        var concluida: Date?
        var pessoal: Bool
        var titulos: [String]
    }

    private func modelo(_ hipotese: Hipotese) -> Modelo {
        Modelo(
            numero: hipotese.numero, texto: hipotese.texto, projeto: hipotese.projeto, situacao: hipotese.situacao,
            concluida: hipotese.concluida, pessoal: hipotese.pessoal, titulos: hipotese.evidencias.map(\.titulo)
        )
    }

    /// Property 7: o Caderno de hipóteses segue o modelo.
    @Test func propriedade7OCadernoDeHipotesesSegueOModelo() {
        var repetidas = 0
        var podadas = 0
        verificarPropriedade("Property 7: o Caderno de hipóteses segue o modelo") { g in
            var hipoteses = Hipoteses()
            var esperado: [(id: UUID, modelo: Modelo)] = []
            var registradas: [Hipotese] = []
            var proximo = 1
            var agora = Gerador.instanteDoAcervo
            let semente: Comment = "semente \(g.semente)"

            func abertas() -> Int { esperado.count { $0.modelo.situacao == .aberta } }

            for passo in g.operacoesDoCaderno(1...60) {
                agora += passo.avanco
                switch passo.operacao {
                case .registrar(let texto, let comoConfirmar, let projeto, let pessoas, let pessoal):
                    let limpo = Pendencia.limparTexto(texto, maximo: 300, umaLinha: true)
                    let repositorio = Pendencia.limparProjeto(projeto)
                    let jaExiste = esperado.first {
                        $0.modelo.situacao == .aberta && $0.modelo.projeto?.lowercased() == repositorio?.lowercased()
                            && DocumentoMarkdown.iguais($0.modelo.texto, limpo)
                    }
                    let resultado = try? hipoteses.registrar(
                        texto: texto, comoConfirmar: comoConfirmar, projeto: projeto, pessoas: pessoas, pessoal: pessoal,
                        procedencia: g.procedenciaDoAcervo(), em: agora
                    )
                    if limpo.isEmpty {
                        #expect(resultado == nil, semente)
                    } else if let jaExiste {
                        repetidas += 1
                        guard case .existente(let existente) = resultado else {
                            Issue.record("devia devolver a que já existe: \(semente)")
                            continue
                        }
                        #expect(existente.id == jaExiste.id, semente)
                    } else {
                        guard case .nova(let nova) = resultado else {
                            Issue.record("devia registrar: \(semente)")
                            continue
                        }
                        #expect(nova.numero == proximo && nova.situacao == .aberta && nova.criada == agora, semente)
                        esperado.append((nova.id, Modelo(
                            numero: proximo, texto: limpo, projeto: repositorio, situacao: .aberta, concluida: nil, pessoal: pessoal,
                            titulos: []
                        )))
                        registradas.append(nova)
                        proximo += 1
                    }
                case .concluir(let alvo, let como, let evidencias):
                    guard !esperado.isEmpty else {
                        #expect(throws: RecusaDaHipotese.self) {
                            try hipoteses.concluir(UUID(), como: como, evidencias: evidencias, em: agora)
                        }
                        continue
                    }
                    let posicao = alvo % esperado.count
                    let resultado = try? hipoteses.concluir(esperado[posicao].id, como: como, evidencias: evidencias, em: agora)
                    guard esperado[posicao].modelo.situacao == .aberta else {
                        #expect(resultado == nil, semente)
                        continue
                    }
                    let guardadas = evidencias.prefix(10)
                    esperado[posicao].modelo.situacao = como
                    esperado[posicao].modelo.concluida = agora
                    esperado[posicao].modelo.titulos = guardadas.map {
                        Pendencia.limparTexto($0.titulo, maximo: 160, umaLinha: true)
                    }
                    if guardadas.contains(where: \.pessoal) { esperado[posicao].modelo.pessoal = true }
                    #expect(resultado != nil, semente)
                    #expect(resultado?.evidencias.allSatisfy { $0.titulo.count <= 160 } == true, semente)
                case .reabrir(let alvo):
                    guard !esperado.isEmpty else { continue }
                    let posicao = alvo % esperado.count
                    let resultado = try? hipoteses.reabrir(esperado[posicao].id)
                    guard esperado[posicao].modelo.situacao != .aberta, abertas() < 100 else {
                        #expect(resultado == nil, semente)
                        continue
                    }
                    esperado[posicao].modelo.situacao = .aberta
                    esperado[posicao].modelo.concluida = nil
                    #expect(resultado != nil, semente)
                case .esquecer(let alvo):
                    guard !esperado.isEmpty else { continue }
                    let posicao = alvo % esperado.count
                    let esqueceu = hipoteses.esquecer(esperado[posicao].id)
                    #expect(esqueceu, semente)
                    esperado.remove(at: posicao)
                case .desfazer(let alvo):
                    guard !registradas.isEmpty else { continue }
                    let registrada = registradas[alvo % registradas.count]
                    let posicao = esperado.firstIndex { $0.id == registrada.id }
                    // Só sai se nada mudou desde o registro.
                    let intacta = posicao.map { esperado[$0].modelo == modelo(registrada) } ?? false
                    let saiu = hipoteses.desfazer(registrada)
                    #expect(saiu == intacta, semente)
                    if saiu, let posicao { esperado.remove(at: posicao) }
                case .podar:
                    let antes = esperado.count
                    esperado.removeAll {
                        $0.modelo.situacao != .aberta && $0.modelo.concluida.map { agora.timeIntervalSince($0) > 90 * 86_400 } == true
                    }
                    podadas += antes - esperado.count
                    hipoteses.podar(em: agora)
                }

                #expect(hipoteses.itens.map(\.id) == esperado.map(\.id), semente)
                #expect(hipoteses.itens.map(modelo) == esperado.map(\.modelo), semente)
                #expect(hipoteses.proximoNumero == proximo, semente)
                let numeros = hipoteses.itens.map(\.numero)
                #expect(zip(numeros, numeros.dropFirst()).allSatisfy { $0 < $1 } && (numeros.last ?? 0) < proximo, semente)
                #expect(abertas() <= 100, semente)
            }
        }
        #expect(repetidas > 0)
        #expect(podadas > 0)
    }

    @Test func noTetoDe100AbertasNaoRegistraNemReabreMasDevolveARepetida() throws {
        var g = Gerador(semente: 100)
        var hipoteses = Hipoteses()
        let procedencia = g.procedenciaDoAcervo()
        func registrar(_ texto: String) throws -> ResultadoDoRegistro {
            try hipoteses.registrar(
                texto: texto, comoConfirmar: "", projeto: nil, pessoas: [], pessoal: false, procedencia: procedencia,
                em: Gerador.instanteDoAcervo
            )
        }
        guard case .nova(let concluida) = try registrar("a que vai ser concluída") else { return }
        _ = try hipoteses.concluir(concluida.id, como: .refutada, evidencias: [], em: Gerador.instanteDoAcervo)
        for numero in 1...100 { _ = try registrar("hipótese número \(numero)") }

        #expect(throws: RecusaDaHipotese.self) { try registrar("uma a mais") }
        #expect(throws: RecusaDaHipotese.self) { try hipoteses.reabrir(concluida.id) }
        guard case .existente = try registrar("HIPÓTESE NÚMERO 1.") else {
            Issue.record("a repetida não conta para o teto")
            return
        }
        #expect(hipoteses.itens.count == 101)
        #expect(hipoteses.proximoNumero == 102)
        #expect(hipoteses.pelo(codigo: " h1 ")?.id == concluida.id)
    }
}
