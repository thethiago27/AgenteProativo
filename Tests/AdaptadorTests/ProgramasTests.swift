import Foundation
import Testing
@testable import Infra

@Suite struct ProgramasTests {
    private func naPasta(_ corpo: (URL) async throws -> Void) async throws {
        let pasta = FileManager.default.temporaryDirectory.appendingPathComponent("programas-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        try await corpo(pasta)
    }

    private func roteiro(_ texto: String, em arquivo: URL) throws {
        try FileManager.default.createDirectory(at: arquivo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n\(texto)\n".utf8).write(to: arquivo)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: arquivo.path)
    }

    // MARK: Node

    @Test func usaOPrimeiroNodeNovoOBastante() async throws {
        try await naPasta { pasta in
            let (velho, novo) = (pasta.appendingPathComponent("velho/node"), pasta.appendingPathComponent("novo/node"))
            try roteiro("echo v20.11.0", em: velho)
            try roteiro("echo v22.21.0", em: novo)
            let ausente = pasta.appendingPathComponent("ausente/node")
            #expect(try Programas.node(entre: [ausente, velho, novo]) == novo)
            #expect(throws: SemNode(encontrado: "20.11.0")) { try Programas.node(entre: [ausente, velho]) }
            #expect(throws: SemNode(encontrado: nil)) { try Programas.node(entre: [ausente]) }
        }
    }

    @Test func umNodeQuebradoNaoConta() async throws {
        try await naPasta { pasta in
            let quebrado = pasta.appendingPathComponent("node")
            try roteiro("echo v22.0.0; exit 1", em: quebrado)
            #expect(throws: SemNode(encontrado: nil)) { try Programas.node(entre: [quebrado]) }
        }
    }

    @Test func procuraNasPastasDosGerenciadoresAMaisNovaPrimeiro() async throws {
        try await naPasta { casa in
            for versao in ["v9.1.0", "v22.21.0", "v24.0.1"] { try roteiro("", em: casa.appendingPathComponent(".nvm/versions/node/\(versao)/bin/node")) }
            let doNvm = Programas.candidatosDoNode(casa: casa).map(\.path).filter { $0.contains(".nvm") }
            #expect(doNvm.map { $0.split(separator: "/").suffix(3).first } == ["v24.0.1", "v22.21.0", "v9.1.0"])
        }
    }

    // MARK: Pacotes

    /// Um npm que cria o pacote que foi pedido, como o de verdade.
    private static let npm = """
        echo "$@" >> "$(dirname "$0")/pedidos.txt"
        while [ $# -gt 0 ]; do [ "$1" = "--prefix" ] && destino="$2"; ultimo="$1"; shift; done
        mkdir -p "$destino/node_modules/@x/pacote"
        echo "{\\"version\\":\\"${ultimo##*@}\\"}" > "$destino/node_modules/@x/pacote/package.json"
        """

    @Test func instalaQuandoFaltaOuAVersaoEhOutra() async throws {
        try await naPasta { pasta in
            let node = pasta.appendingPathComponent("bin/node")
            try roteiro(Self.npm, em: pasta.appendingPathComponent("bin/npm"))
            func pedidos() -> Int { ((try? String(contentsOf: pasta.appendingPathComponent("bin/pedidos.txt"), encoding: .utf8)) ?? "").split(separator: "\n").count }

            let primeiro = PacoteNpm(nome: "@x/pacote", versao: "1.2.3", pasta: pasta.appendingPathComponent("com espaço"))
            #expect(primeiro.instalada == nil)
            #expect(try await primeiro.garantir(node: node) { })
            #expect(primeiro.instalada == "1.2.3" && pedidos() == 1)
            #expect(try await !primeiro.garantir(node: node) { Issue.record("avisou sem instalar") })
            #expect(pedidos() == 1)

            let segundo = PacoteNpm(nome: "@x/pacote", versao: "2.0.0", pasta: primeiro.pasta)
            #expect(try await segundo.garantir(node: node) { })
            #expect(segundo.instalada == "2.0.0")
        }
    }

    @Test func semRedeSegueComOQueJaTem() async throws {
        try await naPasta { pasta in
            let node = pasta.appendingPathComponent("bin/node")
            try roteiro("echo sem rede >&2; exit 1", em: pasta.appendingPathComponent("bin/npm"))
            let pacote = PacoteNpm(nome: "@x/pacote", versao: "2.0.0", pasta: pasta.appendingPathComponent("p"))
            await #expect(throws: FalhaAoInstalar.self) { try await pacote.garantir(node: node) { } }

            let manifesto = pacote.pasta.appendingPathComponent("node_modules/@x/pacote/package.json")
            try FileManager.default.createDirectory(at: manifesto.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(#"{"version":"1.0.0"}"#.utf8).write(to: manifesto)
            #expect(try await !pacote.garantir(node: node) { })
        }
    }
}
