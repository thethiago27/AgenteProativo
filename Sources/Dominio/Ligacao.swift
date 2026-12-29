import Foundation

/// Quando um texto tem a ver com outro, pelas mesmas palavras que o Índice procura.
public enum Ligacao {
    public static func termos(_ texto: String) -> Set<String> {
        Set(Termos.de(texto, maximo: .max))
    }

    public static func comuns(_ consulta: Set<String>, _ texto: Set<String>) -> Int {
        consulta.intersection(texto).count
    }

    /// Consulta da chamada: dois Termos em comum ou, com um Termo só, esse Termo. Sem Termo nenhum, nada é Ligado.
    public static func ligado(_ texto: Set<String>, a consulta: Set<String>) -> Bool {
        !consulta.isEmpty && comuns(consulta, texto) >= min(consulta.count, 2)
    }

    /// Dois Itens: ao menos dois Termos em comum, como na Revisão da semana.
    public static func ligados(_ um: Set<String>, _ outro: Set<String>) -> Bool {
        comuns(um, outro) >= 2
    }
}

/// Faz uma resposta caber sem cortar um Item no meio.
public enum Corte {
    public static let maximoDaResposta = 10_000
    public static let maximoDoBloco = 2_000

    /// O texto até `maximo` caracteres, com "…" no lugar do que saiu.
    public static func ate(_ texto: String, _ maximo: Int) -> String {
        texto.count <= maximo ? texto : String(texto.prefix(maximo - 1)) + "…"
    }

    /// Uma linha só, sem espaços repetidos.
    public static func emUmaLinha(_ texto: String, ate maximo: Int) -> String {
        ate(texto.split(whereSeparator: \.isWhitespace).joined(separator: " "), maximo)
    }

    /// Os `mostrados` primeiros blocos, cada um cortado, e a nota de quantos ficaram de fora.
    public static func montar(cabecalho: String, blocos: [String], mostrados: Int, rodape: String, dica: String) -> String {
        let sobra = blocos.count - mostrados
        let nota = sobra > 0 ? "Mais \(sobra) ficaram de fora. \(dica)" : ""
        return ([cabecalho] + blocos.prefix(mostrados).map { ate($0, maximoDoBloco) } + [nota, rodape])
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Corta cada bloco em `maximoDoBloco`, põe os blocos na ordem enquanto couberem e, se sobrou algum, termina com
    /// "Mais N ficaram de fora. `dica`". O cabeçalho, o rodapé e a nota têm de caber sozinhos no máximo.
    public static func caber(cabecalho: String, blocos: [String], rodape: String, dica: String) -> (texto: String, mostrados: Int) {
        let cortados = blocos.map { ate($0, maximoDoBloco) }
        func montar(_ mostrados: Int) -> String {
            self.montar(cabecalho: cabecalho, blocos: blocos, mostrados: mostrados, rodape: rodape, dica: dica)
        }

        // Começa por quantos caberiam sem a nota e tira um a um até a resposta inteira caber.
        var soma = cabecalho.count + rodape.count
        var mostrados = 0
        while mostrados < cortados.count, soma + cortados[mostrados].count + 1 <= maximoDaResposta {
            soma += cortados[mostrados].count + 1
            mostrados += 1
        }
        var texto = montar(mostrados)
        while mostrados > 0, texto.count > maximoDaResposta {
            mostrados -= 1
            texto = montar(mostrados)
        }
        return (texto, mostrados)
    }
}
