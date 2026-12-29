import Dominio
import Testing

@Suite struct MarkdownDoChatTests {
    @Test func tabelaDaRespostaViraTabela() {
        let texto = """
            Essa de Node/Angular o LinkedIn marca como boa correspondência. Vou abrir o formulário.

            Enviei mais 1 candidatura, então são 2 hoje.

            | Vaga (Jobgether, remota) | Ressalva |
            |---|---|
            | Senior Full Stack, Nest.JS/Vue.JS | anúncio em inglês |
            | Software Engineer, Node.js/Angular | pede inglês intermediário-alto |
            """
        #expect(MarkdownDoChat.blocos(texto) == [
            .texto("Essa de Node/Angular o LinkedIn marca como boa correspondência. Vou abrir o formulário.\n\nEnviei mais 1 candidatura, então são 2 hoje."),
            .tabela(TabelaDoChat(
                cabecalho: ["Vaga (Jobgether, remota)", "Ressalva"],
                alinhamentos: [.esquerda, .esquerda],
                linhas: [
                    ["Senior Full Stack, Nest.JS/Vue.JS", "anúncio em inglês"],
                    ["Software Engineer, Node.js/Angular", "pede inglês intermediário-alto"],
                ]
            )),
        ])
    }

    @Test func alinhamentoPipeEscapadoECelulasQueFaltamOuSobram() {
        let texto = """
            nome | meio | valor
            :--- | :---: | ---:
            a \\| b | c | 1
            só uma
            x | y | z | sobra
            """
        #expect(MarkdownDoChat.blocos(texto) == [
            .tabela(TabelaDoChat(
                cabecalho: ["nome", "meio", "valor"],
                alinhamentos: [.esquerda, .centro, .direita],
                linhas: [["a | b", "c", "1"]]
            )),
            // A tabela acaba na primeira linha sem barra; a linha com barra depois dela, sem divisão, é texto.
            .texto("só uma\nx | y | z | sobra"),
        ])
        // Linha com menos células completa com vazio; com mais, corta.
        let curta = MarkdownDoChat.blocos("| a | b |\n|---|---|\n| 1 |\n| 1 | 2 | 3 |")
        #expect(curta == [.tabela(TabelaDoChat(cabecalho: ["a", "b"], alinhamentos: [.esquerda, .esquerda], linhas: [["1", ""], ["1", "2"]]))])
    }

    @Test func semLinhaDeDivisaoAindaETexto() {
        // Durante o streaming o cabeçalho chega antes da linha `|---|`: até lá, é texto.
        #expect(MarkdownDoChat.blocos("Veja:\n\n| a | b |") == [.texto("Veja:\n\n| a | b |")])
        // Número de colunas diferente do cabeçalho não é tabela.
        #expect(MarkdownDoChat.blocos("| a | b |\n|---|") == [.texto("| a | b |\n|---|")])
        // Texto com barra, sem linha de divisão, continua texto.
        #expect(MarkdownDoChat.blocos("e/ou | talvez") == [.texto("e/ou | talvez")])
    }

    @Test func codigoNaoViraTabelaEBlocoSemFimJaECodigo() {
        let texto = "Antes\n```\n| a | b |\n|---|---|\n```\nDepois\n```swift\nlet x = 1"
        #expect(MarkdownDoChat.blocos(texto) == [
            .texto("Antes"),
            .codigo("| a | b |\n|---|---|"),
            .texto("Depois"),
            .codigo("let x = 1"),
        ])
    }

    @Test func divisoriaETextoColadoNaTabela() {
        let texto = "Um\n\n---\n\n| a |\n| - |\n| 1 |\nDois\n***"
        #expect(MarkdownDoChat.blocos(texto) == [
            .texto("Um"),
            .divisoria,
            .tabela(TabelaDoChat(cabecalho: ["a"], alinhamentos: [.esquerda], linhas: [["1"]])),
            .texto("Dois"),
            .divisoria,
        ])
        // Marcador de lista não é divisória.
        #expect(MarkdownDoChat.blocos("- item\n- outro") == [.texto("- item\n- outro")])
    }
}
