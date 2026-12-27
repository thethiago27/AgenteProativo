import Testing
@testable import Dominio

@Suite struct LimpezaDeEmailTests {
    private func corpo(_ texto: String, assunto: String = "Assunto") -> String { LimpezaDeEmail.corpo(texto, assunto: assunto) }

    @Test(arguments: [
        "Em qui., 3 de dez. de 2026 às 10:12, Ana Souza <ana@x.com> escreveu:",
        "Em qui., 3 de dez. de 2026 às 10:12, Ana Souza <\nana@x.com> escreveu:",
        "On Thu, Dec 3, 2026 at 10:12 AM Ana Souza <ana@x.com> wrote:",
        "-----Mensagem original-----",
        "-----Original Message-----",
        "De: Ana Souza <ana@x.com>\nEnviado: quinta-feira, 3 de dezembro de 2026 10:12\nPara: Rui",
        "**From:** Ana Souza <ana@x.com>\n**Sent:** Thursday, December 3, 2026",
    ])
    func tiraAMensagemRespondida(_ marca: String) {
        #expect(corpo("Fechado, até lá.\r\n\r\n\(marca)\n\nVamos na sexta?") == "Fechado, até lá.")
    }

    @Test func ficaComQuemRespondeEmbaixoDaCitacao() {
        #expect(corpo("On Thu, Dec 3, 2026, Ana <a@x.com> wrote:\n> Vamos?\n> Que horas?\n\nSim, às 9h.") == "Sim, às 9h.")
    }

    @Test func encaminhamentoESoCitacaoFicam() {
        let encaminhado = "Olha isto.\n\n---------- Forwarded message ---------\nDe: Rui <r@x.com>\nDate: qui., 3 de dez.\n\nO contrato saiu."
        #expect(corpo(encaminhado) == encaminhado)
        #expect(corpo("> só isto\n> aqui") == "só isto\naqui")
    }

    @Test func frasesComunsNaoSaoCitacao() {
        for texto in ["Em anexo, o que a Ana escreveu: leia com calma.", "De: segunda a sexta\nVamos combinar.", "On my way."] {
            #expect(corpo(texto) == texto)
        }
    }

    @Test func tiraAssinaturaMasNaoOTextoDepoisDeUmSeparador() {
        #expect(corpo("Segue o relatório.\n\n-- \nAna Souza\nGerente\n+55 65 99999-0000") == "Segue o relatório.")
        #expect(corpo("Combinado!\n\nEnviado do meu iPhone") == "Combinado!")
        let longo = "Abertura\n--\n" + (1...20).map { "Item \($0)" }.joined(separator: "\n")
        #expect(corpo(longo) == longo)
    }

    @Test func linksFicamSemEnderecoNemToken() {
        #expect(corpo("[Redefinir senha](https://x.com/r?token=abc123) ou https://y.com/z?k=9 ![logo](https://t.co/p.gif)") == "Redefinir senha ou y.com")
    }

    @Test(arguments: [
        ("Seu código de verificação", "Olá,\n\n482913\n\nNão compartilhe.", "482913"),
        ("Entrar", "Your GitHub verification code is 123 456.", "123 456"),
        ("Google", "G-482913 é seu código de verificação do Google", "482913"),
        ("Steam", "Aqui está o seu código do Steam Guard:\n\nR7K2P", "R7K2P"),
        ("Banco", "Senha temporária: 90817263", "90817263"),
        ("Cadastro", "Código de confirmação:\n5512", "5512"),
    ])
    func apagaCodigos(assunto: String, texto: String, codigo: String) {
        let limpo = corpo(texto, assunto: assunto)
        #expect(!limpo.contains(codigo) && limpo.contains(LimpezaDeEmail.codigo))
    }

    @Test func codigoTambemSaiDoAssunto() {
        #expect(LimpezaDeEmail.assunto("482913 is your  verification code") == "[código] is your verification code")
        #expect(LimpezaDeEmail.assunto("Fatura 482913 de 12/2026") == "Fatura 482913 de 12/2026")
    }

    @Test func numerosUteisFicam() {
        for texto in [
            "Pedido 4829137 enviado. Total R$ 1.250,00 em 15/01/2027.", "Reunião na sala 1204 às 14:30.",
            "Código de confirmação da reserva: HMQ4X2TR", "Código de rastreio BR123456789",
        ] {
            #expect(corpo(texto) == texto)
        }
    }

    @Test func tiraEnchimentoELinhasEmBranco() {
        #expect(corpo("Promo\u{200C}\u{00A0}ção\u{034F}\n\n\n\n \nFim\u{FEFF}") == "Promo ção\n\nFim")
    }
}
