import Foundation

/// O texto de fábrica do SOUL.md e do MEMORIA.md, e os nomes das seções que o código trata de um jeito especial.
public enum ModeloInicial {
    public static let secaoFixo = "Fixo"
    public static let secaoTrabalho = "Trabalho"
    public static let secaoNotas = "Trabalho, das suas notas"

    /// As únicas seções que vão para as tarefas de repositório e para o índice.
    public static let secoesDeTrabalho = [secaoTrabalho, secaoNotas]

    public static let secoesDaMemoria = [
        "Fatos", "Gostos", "O que irrita", "Como se comunica", "Rotina", "Pessoas importantes", "Objetivos", "Compromissos", secaoTrabalho, secaoNotas,
    ]

    public static let secoesDaAlma = [secaoFixo, "Princípios", "Jeito de falar", "Limites"]

    /// As seções que o Consolidador e a pessoa mudam numa Memória de projeto.
    public static let secoesDoProjeto = ["Objetivos", "Arquitetura", "Decisões"]

    /// As seções que a MemoriaOperacional e a pessoa mudam numa Memória de projeto.
    public static let secoesOperacionais = ["Funcionou", "Falhou", "Precisou de você"]

    public static func ehSecaoDeTrabalho(_ titulo: String) -> Bool {
        secoesDeTrabalho.contains { DocumentoMarkdown.iguais($0, titulo) }
    }

    public static func ehSecaoNotas(_ titulo: String) -> Bool { DocumentoMarkdown.iguais(secaoNotas, titulo) }

    public static func ehSecaoFixo(_ titulo: String) -> Bool { DocumentoMarkdown.iguais(secaoFixo, titulo) }

    public static func ehSecaoDoProjeto(_ titulo: String) -> Bool {
        secoesDoProjeto.contains { DocumentoMarkdown.iguais($0, titulo) }
    }

    public static func ehSecaoOperacional(_ titulo: String) -> Bool {
        secoesOperacionais.contains { DocumentoMarkdown.iguais($0, titulo) }
    }

    public static func projeto(_ repositorio: Repositorio) -> String {
        """
        <!--
        Memória do projeto \(repositorio.description). Objetivos, Arquitetura e Decisões vêm das suas conversas e de você.
        Funcionou, Falhou e Precisou de você vêm das tarefas do agente. Vai para as tarefas deste repositório.
        -->

        ## Objetivos

        ## Arquitetura

        ## Decisões

        ## Funcionou

        ## Falhou

        ## Precisou de você

        """
    }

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

        ## Como se comunica

        ## Rotina

        ## Pessoas importantes

        ## Objetivos

        ## Compromissos

        ## Trabalho

        ## Trabalho, das suas notas

        """
}

/// O caminho relativo de uma Memória de projeto dentro de `conhecimento/projetos`.
public enum CaminhoDoProjeto {
    /// `<dono>/<repo>.md`, em minúsculas. `Repositorio` já recusa `/`, `.` e `..`.
    public static func relativo(_ repositorio: Repositorio) -> String {
        "\(repositorio.dono.lowercased())/\(repositorio.nome.lowercased()).md"
    }

    /// `<dono>/<repo>`, em minúsculas, para pastas de histórico e arquivos ao lado.
    public static func relativoSemExtensao(_ repositorio: Repositorio) -> String {
        "\(repositorio.dono.lowercased())/\(repositorio.nome.lowercased())"
    }
}
