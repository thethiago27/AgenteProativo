import Aplicacao
import Dominio
import Foundation
import Synchronization
import Testing
@testable import Infra

@Suite struct HistoricoInfraTests {
    private func pastaNova() throws -> URL {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("historico-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        return pasta.resolvingSymlinksInPath()
    }

    private func permissao(_ arquivo: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: arquivo.path)[.posixPermissions] as? Int
    }

    /// Req 9.1, 9.2: mantém as 30 versões mais recentes por arquivo, todas com permissão 0600.
    @Test func mantem30VersoesComPermissao0600() throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let historico = HistoricoEmArquivo(pasta: pasta)
        let inicio = Date(timeIntervalSince1970: 1_800_000_000)

        for i in 1...35 {
            try historico.guardarVersao("versão \(i)", de: .memoria, quando: inicio.addingTimeInterval(Double(i)))
        }
        let guardadas = try historico.versoes(de: .memoria)
        #expect(guardadas.count == 30)
        #expect(guardadas.first?.texto == "versão 35")
        #expect(guardadas.last?.texto == "versão 6")

        let arquivos = try FileManager.default.contentsOfDirectory(at: historico.pastaDeVersoes(de: .memoria), includingPropertiesForKeys: nil)
        #expect(arquivos.count == 30)
        for arquivo in arquivos {
            #expect(try permissao(arquivo) == 0o600)
        }

        try historico.registrar(
            RegistroDeMudanca(quem: .consolidador, quando: inicio, mudancas: [DocumentoMarkdown.ResultadoDaMudanca(secao: "Fatos", antes: nil, depois: "X")]),
            em: .memoria
        )
        #expect(try permissao(historico.arquivoDeRegistros(de: .memoria)) == 0o600)
        #expect(try historico.registros(de: .memoria, limite: 10).count == 1)
    }

    /// Req 9.7: "Voltar a esta versão" guarda a versão atual no histórico antes de gravar a escolhida.
    @Test func voltarAVersaoGuardaAAtualAntesDeGravar() async throws {
        let pasta = try pastaNova()
        defer { try? FileManager.default.removeItem(at: pasta) }
        let alma = AlmaEmArquivo(pasta: pasta)
        let historico = HistoricoEmArquivo(pasta: pasta.appendingPathComponent("historico"))
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let passo = Mutex(0)
        let personalidade = Personalidade(arquivo: alma, historico: historico) {
            let n = passo.withLock { $0 += 1; return $0 }
            return base.addingTimeInterval(Double(n * 10))
        }

        let v1 = try await personalidade.ler().texto
        _ = try await personalidade.aplicar([.acrescentar(secao: "Jeito de falar", texto: "Mais sucinto")], de: .lapidador)
        let v2 = try await personalidade.atual().texto
        #expect(v2 != v1)

        let versoesAntes = await personalidade.versoesGuardadas()
        #expect(versoesAntes.map(\.texto) == [v1])

        try await personalidade.voltarA(versao: versoesAntes[0])
        #expect(try await personalidade.atual().texto == v1)
        let versoesDepois = await personalidade.versoesGuardadas()
        #expect(versoesDepois.count == 2)
        #expect(versoesDepois.first?.texto == v2)
        #expect(versoesDepois.last?.texto == v1)

        // Estado do consolidador também grava em 0600.
        let arquivoEstado = ConsolidadorEmArquivo(arquivo: pasta.appendingPathComponent("consolidador.json"))
        try arquivoEstado.salvar(EstadoDoConsolidador(ultimaRevisaoDaAlma: base))
        #expect(try permissao(arquivoEstado.arquivo) == 0o600)
        #expect(try arquivoEstado.carregar().ultimaRevisaoDaAlma == base)
    }
}
