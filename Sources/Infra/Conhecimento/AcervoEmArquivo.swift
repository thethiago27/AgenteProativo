import Aplicacao
import Dominio
import Foundation

/// O Acervo lido direto dos arquivos do app, para o `memoria mcp`. Só lê: não grava, não migra, não move um arquivo estragado
/// e não reconcilia em disco.
///
/// Do `MEMORIA.md` entram só as seções de trabalho: o resto nem chega ao Retrato. Um arquivo que falta ou não abre vira uma
/// `FalhaDaFonte` com o nome dele, sem o conteúdo, e os outros seguem.
public struct AcervoEmArquivo: AcervoDaMemoria {
    /// A pasta do app.
    public let pasta: URL

    public init(pasta: URL) { self.pasta = pasta }

    public func retrato(agora: Date, fuso: TimeZone) async -> RetratoDaMemoria {
        var retrato = RetratoDaMemoria(agora: agora, fuso: fuso)
        ler("conhecimento/diario.json", em: &retrato) { arquivo, retrato in
            retrato.episodios = try DiarioEmArquivo(arquivo: arquivo).carregar().itens
        }
        ler("conhecimento/pendencias.json", em: &retrato) { arquivo, retrato in
            let pendencias = try PendenciasEmArquivo(arquivo: arquivo).carregar()
            retrato.pendencias = pendencias.itens
            retrato.prsDoAgente = pendencias.prsDoAgente ?? []
        }
        ler("conhecimento/MEMORIA.md", em: &retrato) { arquivo, retrato in
            retrato.topicos += try topicos(em: arquivo, como: .memoria, "conhecimento/MEMORIA", &retrato)
                .filter { ModeloInicial.ehSecaoDeTrabalho($0.secao) }
        }
        lerProjetos(em: &retrato)
        lerCada("planos", em: &retrato) { arquivo, _, retrato in
            retrato.planos.append(try JSONDecoder().decode(Plano.self, from: Data(contentsOf: arquivo)))
        }
        ler("estado.json", em: &retrato) { arquivo, retrato in
            retrato.guardar(try MemoriaEmArquivo(arquivo: arquivo).carregar())
        }
        var rotinas: [Rotina] = []
        ler("rotinas.json", em: &retrato) { arquivo, _ in rotinas = try RotinasEmArquivo(arquivo: arquivo).carregar() }
        var acompanhamentos: [Rotina.ID: Acompanhamento] = [:]
        lerCada("acompanhamentos", em: &retrato) { arquivo, nome, _ in
            guard let id = UUID(uuidString: nome) else { return }
            acompanhamentos[id] = try JSONDecoder().decode(Acompanhamento.self, from: Data(contentsOf: arquivo))
        }
        retrato.acompanhamentos = ResumoDoAcompanhamento.resumos(acompanhamentos, rotinas: rotinas)
        ler("conhecimento/hipoteses.json", em: &retrato) { arquivo, retrato in
            retrato.hipoteses = try HipotesesEmArquivo(arquivo: arquivo).carregar().itens
        }
        return retrato
    }

    private func falhar(_ nome: String, _ motivo: String, em retrato: inout RetratoDaMemoria) {
        retrato.falhas.append(FalhaDaFonte(fonte: nome, motivo: motivo))
    }

    /// Um arquivo ou uma pasta que precisa existir.
    private func ler(_ nome: String, em retrato: inout RetratoDaMemoria, _ leitura: (URL, inout RetratoDaMemoria) throws -> Void) {
        let arquivo = pasta.appendingPathComponent(nome)
        guard FileManager.default.fileExists(atPath: arquivo.path) else { return falhar(nome, "não existe", em: &retrato) }
        // O erro fica de fora da resposta: ele pode citar o que está no arquivo.
        do { try leitura(arquivo, &retrato) } catch { falhar(nome, "não consegui abrir", em: &retrato) }
    }

    /// Cada `.json` de uma pasta, em ordem. O que não abre é citado pelo nome, e os outros seguem.
    private func lerCada(
        _ nome: String, em retrato: inout RetratoDaMemoria, _ leitura: (URL, String, inout RetratoDaMemoria) throws -> Void
    ) {
        ler(nome, em: &retrato) { diretorio, retrato in
            for arquivo in try Self.conteudo(de: diretorio) where arquivo.pathExtension == "json" {
                do {
                    try leitura(arquivo, arquivo.deletingPathExtension().lastPathComponent, &retrato)
                } catch {
                    falhar("\(nome)/\(arquivo.lastPathComponent)", "não consegui abrir", em: &retrato)
                }
            }
        }
    }

    private func lerProjetos(em retrato: inout RetratoDaMemoria) {
        let raiz = "conhecimento/projetos"
        ler(raiz, em: &retrato) { diretorio, retrato in
            for dono in try Self.conteudo(de: diretorio) where dono.hasDirectoryPath {
                for arquivo in try Self.conteudo(de: dono) where arquivo.pathExtension == "md" {
                    let projeto = arquivo.deletingPathExtension().lastPathComponent
                    guard let repositorio = Repositorio("\(dono.lastPathComponent)/\(projeto)") else { continue }
                    let nome = "\(raiz)/\(dono.lastPathComponent)/\(projeto)"
                    do {
                        retrato.topicos += try topicos(em: arquivo, como: .projeto(repositorio), nome, &retrato)
                    } catch {
                        falhar("\(nome).md", "não consegui abrir", em: &retrato)
                    }
                }
            }
        }
    }

    /// Os Tópicos de um Markdown, com a Procedência reconciliada só na memória.
    private func topicos(
        em arquivo: URL, como documento: TopicoDoAcervo.Documento, _ nome: String, _ retrato: inout RetratoDaMemoria
    ) throws -> [TopicoDoAcervo] {
        let texto = DocumentoMarkdown(try String(contentsOf: arquivo, encoding: .utf8))
        let fichas = FichasEmArquivo.aoLado(de: arquivo)
        let guardadas = (try? fichas.carregarSemMexer()) ?? nil
        if guardadas == nil, FileManager.default.fileExists(atPath: fichas.arquivo.path) {
            falhar("\(nome).procedencia.json", "não consegui abrir", em: &retrato)
        }
        let fichario = guardadas?.reconciliado(com: texto, agora: retrato.agora)
            ?? Fichario.migrar(texto, agora: retrato.agora, fuso: retrato.fuso)
        return TopicoDoAcervo.topicos(de: texto, fichas: fichario.fichas, em: documento)
    }

    private static func conteudo(de diretorio: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: diretorio, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
