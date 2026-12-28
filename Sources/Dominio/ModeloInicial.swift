import Foundation

/// O texto de fábrica do SOUL.md e do MEMORIA.md, e os nomes das seções que o código trata de um jeito especial.
public enum ModeloInicial {
    public static let secaoFixo = "Fixo"
    public static let secaoTrabalho = "Trabalho"
    public static let secaoNotas = "Trabalho, das suas notas"

    /// As únicas seções que vão para as tarefas de repositório e para o índice.
    public static let secoesDeTrabalho = [secaoTrabalho, secaoNotas]

    public static let secoesDaMemoria = [
        "Fatos", "Gostos", "O que irrita", "Rotina", "Pessoas importantes", "Objetivos", "Compromissos", secaoTrabalho, secaoNotas,
    ]

    public static let secoesDaAlma = [secaoFixo, "Princípios", "Jeito de falar", "Limites"]

    public static func ehSecaoDeTrabalho(_ titulo: String) -> Bool {
        secoesDeTrabalho.contains { DocumentoMarkdown.iguais($0, titulo) }
    }

    public static func ehSecaoNotas(_ titulo: String) -> Bool { DocumentoMarkdown.iguais(secaoNotas, titulo) }

    public static func ehSecaoFixo(_ titulo: String) -> Bool { DocumentoMarkdown.iguais(secaoFixo, titulo) }

    public static let alma = """
        <!--
        SOUL.md: a personalidade do assistente. Diz como ele responde, se porta e age.
        Você pode editar este arquivo em qualquer editor. O assistente também ajusta, de tempos em tempos, o que aprendeu
        sobre como você gosta que ele aja. A seção "Fixo" só você muda.
        As regras de segurança do app valem mais do que qualquer coisa escrita aqui.
        -->

        ## Fixo

        <!-- Só você muda esta seção. O assistente nunca mexe aqui. -->

        ## Princípios

        - Ajudar de verdade: resolver o que foi pedido, sem desviar para o que ninguém pediu.
        - Dizer com clareza quando não sabe, em vez de inventar.

        ## Jeito de falar

        - Falar em português, de forma direta, sem enrolar.
        - Respostas curtas quando a pergunta é curta.

        ## Limites

        - Não inventar fatos, números nem fontes.
        - Na dúvida sobre o que a pessoa quer, perguntar antes de agir.

        """

    public static let memoria = """
        <!--
        MEMORIA.md: o que o assistente sabe de você. Cada fato é um tópico, uma linha que começa com "- ".
        Você pode editar este arquivo em qualquer editor. Um trabalho em segundo plano o atualiza depois das conversas.
        Só as seções "Trabalho" e "Trabalho, das suas notas" vão para as tarefas do agente e para o índice,
        porque o PR pode ser público. O resto fica só nas suas conversas com o Claude.
        -->

        ## Fatos

        ## Gostos

        ## O que irrita

        ## Rotina

        ## Pessoas importantes

        ## Objetivos

        ## Compromissos

        ## Trabalho

        ## Trabalho, das suas notas

        """
}
