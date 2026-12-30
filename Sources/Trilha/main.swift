import Dominio
import Foundation
import Infra

private enum TrilhaCLI {
    static func main() async {
        let argumentos = Array(CommandLine.arguments.dropFirst())
        let pedido: PedidoDoComando
        switch PedidoDoComando.ler(argumentos) {
        case .success(let p):
            pedido = p
        case .failure(.uso(let texto)):
            escreverErro(texto + "\n")
            exit(2)
        case .failure(.identificadorCurto):
            escreverErro("O identificador precisa de pelo menos 8 caracteres.\n")
            exit(2)
        }

        let pasta = Configuracao.pastaDaTrilha
        let leitor = LeitorDaTrilha(pasta: pasta)
        guard leitor.existe else {
            escreverErro("A Trilha ainda não gravou nada.\n")
            exit(1)
        }

        let fuso = TimeZone.autoupdatingCurrent
        do {
            switch pedido {
            case .dias:
                try executarDias(leitor: leitor)
            case .ver(let id, let protocolo):
                try executarVer(leitor: leitor, identificador: id, protocolo: protocolo, fuso: fuso)
            case .seguir(let filtro, let completa, let protocolo):
                await executarSeguir(leitor: leitor, filtro: filtro, completa: completa, protocolo: protocolo, fuso: fuso)
            }
        } catch {
            escreverErro("Erro ao ler a Trilha: \(error)\n")
            exit(1)
        }
    }

    private static func executarDias(leitor: LeitorDaTrilha) throws {
        let lista = try leitor.dias()
        if lista.isEmpty {
            print("Nenhum dia gravado na Trilha.")
            return
        }
        for item in lista {
            let passos = (try? leitor.ler(dia: item.dia).count) ?? 0
            let trilhaTexto = formatarBytes(item.bytes)
            let protoTexto = formatarBytes(item.bytesDoProtocolo)
            print("\(item.dia)  \(passos) passos  trilha: \(trilhaTexto)  protocolo: \(protoTexto)")
        }
    }

    private static func executarVer(leitor: LeitorDaTrilha, identificador: String, protocolo: Bool, fuso: TimeZone) throws {
        let filtro = FiltroDaTrilha(identificador: identificador)
        let diasOrdenados = try leitor.dias().map(\.dia).sorted()
        for dia in diasOrdenados {
            var passos = try leitor.ler(dia: dia, protocolo: false).map(\.passo)
            if protocolo {
                passos.append(contentsOf: try leitor.ler(dia: dia, protocolo: true).map(\.passo))
                passos.sort { a, b in
                    if a.quando != b.quando { return a.quando < b.quando }
                    return a.ordem < b.ordem
                }
            }
            for passo in passos where filtro.aceita(passo) {
                imprimir(passo, completa: true, fuso: fuso)
            }
        }
    }

    private static func executarSeguir(
        leitor: LeitorDaTrilha, filtro: FiltroDaTrilha, completa: Bool, protocolo: Bool, fuso: TimeZone
    ) async {
        let hoje = LinhaDaTrilha.dia(de: Date(), fuso: fuso)
        let posTrilha = leitor.tamanho(dia: hoje, protocolo: false)
        let posProto = protocolo ? leitor.tamanho(dia: hoje, protocolo: true) : 0

        var iniciais = (try? leitor.ler(dia: hoje, protocolo: false).map(\.passo)) ?? []
        if protocolo {
            iniciais.append(contentsOf: (try? leitor.ler(dia: hoje, protocolo: true).map(\.passo)) ?? [])
            iniciais.sort { a, b in
                if a.quando != b.quando { return a.quando < b.quando }
                return a.ordem < b.ordem
            }
        }
        let filtrados = iniciais.filter { filtro.aceita($0) }
        for passo in filtrados.suffix(20) {
            imprimir(passo, completa: completa, fuso: fuso)
        }

        if protocolo {
            await withTaskGroup(of: Void.self) { grupo in
                grupo.addTask {
                    let stream = leitor.seguir(desde: hoje, posicao: posTrilha, protocolo: false, fuso: fuso, intervalo: .milliseconds(500))
                    for await item in stream {
                        if filtro.aceita(item.passo) {
                            imprimir(item.passo, completa: completa, fuso: fuso)
                        }
                    }
                }
                grupo.addTask {
                    let stream = leitor.seguir(desde: hoje, posicao: posProto, protocolo: true, fuso: fuso, intervalo: .milliseconds(500))
                    for await item in stream {
                        if filtro.aceita(item.passo) {
                            imprimir(item.passo, completa: completa, fuso: fuso)
                        }
                    }
                }
            }
        } else {
            let stream = leitor.seguir(desde: hoje, posicao: posTrilha, protocolo: false, fuso: fuso, intervalo: .milliseconds(500))
            for await item in stream {
                if filtro.aceita(item.passo) {
                    imprimir(item.passo, completa: completa, fuso: fuso)
                }
            }
        }
    }

    private static func imprimir(_ passo: PassoDaTrilha, completa: Bool, fuso: TimeZone) {
        print(TextoDoPasso.linha(passo, fuso: fuso))
        if completa {
            let detalhe = TextoDoPasso.detalhe(passo)
            if !detalhe.isEmpty {
                print(detalhe)
            }
        }
        fflush(stdout)
    }

    private static func formatarBytes(_ bytes: Int) -> String {
        if bytes < 1_000 { return "\(bytes) B" }
        if bytes < 1_000_000 {
            return String(format: "%.1f KB", Double(bytes) / 1_000.0).replacingOccurrences(of: ".", with: ",")
        }
        return String(format: "%.1f MB", Double(bytes) / 1_000_000.0).replacingOccurrences(of: ".", with: ",")
    }

    private static func escreverErro(_ texto: String) {
        FileHandle.standardError.write(Data(texto.utf8))
    }
}

await TrilhaCLI.main()
