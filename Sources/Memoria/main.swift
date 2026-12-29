import Aplicacao
import Dominio
import Foundation
import Infra

#if canImport(SQLite3) && canImport(Accelerate) && canImport(CoreML) && canImport(Tokenizers)
struct Pergunta: Decodable {
    let pergunta: String
    /// Basta um destes aparecer no caminho de origem do trecho.
    let esperado: [String]
}

let uso = """
    uso: memoria indexar
         memoria buscar "sua pergunta"
         memoria buscar --pessoal "pergunta"  nos e-mails e na agenda, que o app indexa
         memoria avaliar [perguntas.json]
         memoria mcp                          servidor para o Claude Code (stdio)
         memoria perfil previa                mostra o que seria enviado ao Claude para montar o perfil
         memoria perfil                       monta a proposta de perfil (usa o seu plano do Claude)
         memoria perfil aceitar               troca a parte de trabalho do perfil pela proposta
    """

func abrir() throws -> ConhecimentoLocal {
    let local = try ConhecimentoLocal(pastasExcluidas: (try? Configuracao.carregar())?.conhecimento?.pastasExcluidas ?? [])
    if !local.comModelo {
        print("Sem o modelo de busca: só por palavras. Para instalar, rode scripts/instalar-modelo.sh")
    }
    return local
}

func indexar() async throws {
    let conhecimento = try abrir()
    let inicio = Date()
    let balanco = try await conhecimento.indexador.indexar()
    print("""
        \(balanco.atualizadas) origens atualizadas, \(balanco.inalteradas) sem mudança, \(balanco.removidas) removidas, \
        \(balanco.guardadas) guardadas sem arquivo.
        \(balanco.trechosNovos) trechos novos, \(try await conhecimento.indice.total()) no índice. \
        \(Int(Date().timeIntervalSince(inicio)))s
        """)
    if balanco.adiadas > 0 { print("\(balanco.adiadas) origens ficaram para a próxima vez.") }
    for falha in balanco.falhas { print("falha \(falha)") }
}

func buscar(_ argumentos: [String]) async throws {
    let pessoal = argumentos.first == "--pessoal"
    let pergunta = argumentos.dropFirst(pessoal ? 1 : 0).joined(separator: " ")
    let achados = try await Conversa(buscador: abrir().recuperador).procurar(pergunta, onde: pessoal ? .pessoal : .trabalho)
    guard !achados.isEmpty else {
        return print(pessoal ? "Nada nos e-mails e na agenda. Eles são ligados no app, em Ajustes › Conexões" : "Nada encontrado. Já rodou `memoria indexar`?")
    }
    for (numero, achado) in achados.enumerated() {
        let posicoes = achado.posicaoPorSentido == nil && achado.posicaoPorPalavra == nil ? "pela data" : "sentido \(achado.posicaoPorSentido.map(String.init) ?? "-"), palavra \(achado.posicaoPorPalavra.map(String.init) ?? "-")"
        let comeco = achado.trecho.texto.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(220)
        print("""
            \(numero + 1). [\(achado.trecho.tipo.rawValue)] \(achado.trecho.titulo)
               \(achado.trecho.escopo) · \(posicoes)
               \(achado.trecho.origem)
               \(comeco)

            """)
    }
}

/// Mede cada modo de busca: em quantas perguntas a resposta esperada vem em 1º e entre os 5 primeiros.
func avaliar(_ arquivo: URL) async throws {
    let perguntas = try JSONDecoder().decode([Pergunta].self, from: Data(contentsOf: arquivo))
    let recuperador = try abrir().recuperador
    for modo in Recuperador.Modo.allCases {
        var primeiro = 0
        var entreCinco = 0
        var erros: [String] = []
        for item in perguntas {
            let achados = try await recuperador.buscar(item.pergunta, modo: modo)
            let posicao = achados.firstIndex { achado in item.esperado.contains { achado.trecho.origem.contains($0) } }
            if posicao == 0 { primeiro += 1 }
            if posicao != nil {
                entreCinco += 1
            } else {
                let vieram = achados.prefix(3).map { ($0.trecho.origem as NSString).lastPathComponent }.joined(separator: ", ")
                erros.append("  \(item.pergunta)\n    veio: \(vieram)")
            }
        }
        let nome = modo.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)
        print("\(nome) 1º lugar \(primeiro)/\(perguntas.count)   top 5 \(entreCinco)/\(perguntas.count)")
        if modo == .hibrido, !erros.isEmpty { print("Fora do top 5:\n" + erros.joined(separator: "\n")) }
    }
}

func destilador() throws -> Destilador {
    let liberados = (try? Configuracao.carregar())?.conhecimento?.liberadosNoPerfil ?? []
    return Destilador(indice: try abrir().indice, permissoes: ConhecimentoLocal.permissoesDoPerfil(liberados))
}

private func gravarSoParaVoce(_ texto: String, em arquivo: URL) throws {
    try Data(texto.utf8).write(to: arquivo, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: arquivo.path)
}

func perfil(_ acao: String?) async throws {
    switch acao {
    case "previa":
        let material = try await destilador().material()
        let arquivo = ConhecimentoLocal.pasta.appendingPathComponent("perfil.entrada.txt")
        try gravarSoParaVoce(material.instrucoes, em: arquivo)
        print("Nada foi enviado. \(material.origens.count) itens, \(material.instrucoes.count) caracteres.\nLeia em \(arquivo.path)")
    case "aceitar":
        let proposto = ConhecimentoLocal.perfilProposto
        let topicos = Perfil.importarTopicos(try String(contentsOf: proposto, encoding: .utf8))
        let caderno = Caderno(arquivo: ConhecimentoLocal.memoria, historico: ConhecimentoLocal.historico)
        // Troca só os tópicos da seção "Trabalho, das suas notas". O resto do arquivo fica idêntico.
        try await caderno.trocarNotas(por: topicos)
        try FileManager.default.removeItem(at: proposto)
        print("""
            Memória atualizada: \(ConhecimentoLocal.memoria.arquivo.path)
            A parte de trabalho vale a partir da próxima tarefa do agente. Veja e corrija no app, em Ajustes › Memória.
            """)
        try await indexar()
    case nil:
        // Respeita o teto de uso do plano, como qualquer tarefa do agente.
        let destilador = try destilador()
        let texto = try await Configuracao.carregar().comMotorAvulso { motor, pasta in
            try await destilador.propor(com: motor, em: pasta)
        }
        try gravarSoParaVoce(texto, em: ConhecimentoLocal.perfilProposto)
        print("Proposta em \(ConhecimentoLocal.perfilProposto.path)\nLeia, edite o que quiser e rode `memoria perfil aceitar`.")
    default:
        print(uso)
        exit(2)
    }
}

do {
    let argumentos = Array(CommandLine.arguments.dropFirst())
    switch argumentos.first {
    case "indexar": try await indexar()
    case "perfil": try await perfil(argumentos.count > 1 ? argumentos[1] : nil)
    case "mcp":
        let ajustes = (try? Configuracao.carregar())?.conhecimento
        let projetos = ProjetosLocais(excluidas: ajustes?.pastasExcluidas ?? [])
        let buscador = BuscaSobDemanda(pastasExcluidas: ajustes?.pastasExcluidas ?? [])
        let escopo: @Sendable (String) async -> String = { await projetos.escopo(citado: $0) }
        // As Ferramentas de investigação leem os arquivos do app direto do disco, sem gravar nada.
        let investigador = Investigador(
            acervo: AcervoEmArquivo(pasta: Configuracao.pasta),
            consultas: Consultas(buscador: buscador, escopo: escopo, estadoDoAgente: { Estado() })
        )
        await ServidorMCP(buscador: buscador, investigador: investigador, escopo: escopo).rodar()
    case "buscar" where argumentos.count > 1: try await buscar(Array(argumentos.dropFirst()))
    case "avaliar":
        let arquivo = argumentos.count > 1 ? URL(fileURLWithPath: argumentos[1]) : ConhecimentoLocal.pasta.appendingPathComponent("avaliacao.json")
        try await avaliar(arquivo)
    default:
        print(uso)
        exit(2)
    }
} catch {
    print("falha: \(error)")
    exit(1)
}
#else
print("O conhecimento local roda só no macOS.")
#endif
