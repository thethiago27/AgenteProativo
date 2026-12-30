import Foundation

/// Se o que uma ação faz volta atrás, e como.
public enum Reversibilidade: Hashable, Sendable {
    case pelaLixeira, porDesfazer, aMao, soLe
    case naoVolta(String)
    case naoDaParaSaber(String)

    private static let enviam: Set<String> = ["curl", "scp", "sftp", "rsync"]
    private static let voltamAMao: Set<String> = ["mv", "cp", "mkdir", "tar", "ln", "brew", "npm", "pnpm", "yarn", "pip", "pip3"]
    /// Rodam o que estiver escrito num arquivo ou no próprio argumento.
    private static let rodamCodigo: Set<String> = ["sh", "bash", "zsh", "python", "python3", "node", "ruby", "perl", "make", "npx"]
    private static let rodamRoteiro: Set<String> = ["npm", "pnpm", "yarn"]
    private static let subcomandosDeRoteiro: Set<String> = ["run", "test", "exec", "start"]

    /// Pela primeira palavra de cada etapa. Num comando composto, ou que roda um programa escrito na hora, não dá para saber.
    public static func de(comando: String) -> Reversibilidade {
        let limpo = PoliticaDoAssistente.semRuido(comando)
        guard let etapas = AnalisadorDeComando.etapas(de: limpo) else {
            return .naoDaParaSaber("é um comando composto, e não dá para saber tudo o que ele roda")
        }
        let partes = etapas.map(etapa)
        // A etapa mais séria decide.
        for parte in partes { if case .naoVolta = parte { return parte } }
        for parte in partes { if case .naoDaParaSaber = parte { return parte } }
        return partes.contains(.aMao) ? .aMao : .soLe
    }

    private static func etapa(_ palavras: [String]) -> Reversibilidade {
        let reais = PoliticaDoAssistente.semEmbrulho(palavras.drop { $0 == "sudo" || $0 == "doas" }.map { $0 })
        guard let primeira = reais.first else { return .naoDaParaSaber("não há programa no comando") }
        let programa = (primeira as NSString).lastPathComponent
        let argumentos = Array(reais.dropFirst())

        if programa == "rm" { return .naoVolta("`rm` apaga sem passar pela Lixeira") }
        if programa == "find", argumentos.contains("-delete") { return .naoVolta("`find -delete` apaga sem passar pela Lixeira") }
        if enviam.contains(programa) { return .naoVolta("`\(programa)` troca dados com outra máquina, e o que sai não volta") }
        if programa == "git", argumentos.contains("push") { return .naoVolta("`git push` envia para fora do Mac, e o que sai não volta") }

        if rodamCodigo.contains(programa)
            || (rodamRoteiro.contains(programa) && argumentos.first.map(subcomandosDeRoteiro.contains) == true) {
            return .naoDaParaSaber("`\(programa)` roda um programa escrito na hora")
        }
        if PoliticaDoAssistente.soLe(programa, argumentos) { return .soLe }
        if voltamAMao.contains(programa) { return .aMao }
        return .naoDaParaSaber("não sei o que `\(programa)` muda")
    }
}
