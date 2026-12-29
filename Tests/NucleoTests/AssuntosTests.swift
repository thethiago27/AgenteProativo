import Foundation
import Testing
@testable import Dominio

@Suite struct AssuntosTests {
    @Test func origemNosQuatroCasosInclusiveFeedComNome() {
        let agora = Date(timeIntervalSince1970: 1_800_000_000)

        // 1. Pessoa (sem rotina, sem doFeed, sem nome)
        var pessoa = Chat(criado: agora)
        pessoa.mensagens = [Mensagem(autor: .voce, texto: "Oi", quando: agora)]
        #expect(pessoa.origem == .pessoa)
        #expect(pessoa.origem.rotulo == "Você")

        // 2. Chamada (tem nome, sem rotina, primeira mensagem não é doFeed)
        var chamada = Chat(criado: agora)
        chamada.nome = "Resumo da manhã"
        chamada.mensagens = [Mensagem(autor: .claude, texto: "**Resumo**", quando: agora)]
        #expect(chamada.origem == .chamada)
        #expect(chamada.origem.rotulo == "Chamada")

        // 3. Rotina (tem rotina, mesmo com nome)
        var rotina = Chat(criado: agora, rotina: UUID())
        rotina.nome = "Rotina: Swift"
        rotina.mensagens = [Mensagem(autor: .claude, texto: "**Saiu**", quando: agora)]
        #expect(rotina.origem == .rotina)
        #expect(rotina.origem.rotulo == "Rotina")

        // 4. Item do Feed (primeira mensagem tem doFeed, e também tem nome)
        var item = Chat(criado: agora)
        item.nome = "Novidades do Swift"
        var msgFeed = Mensagem(autor: .claude, texto: "**Novidades**", quando: agora)
        msgFeed.doFeed = true
        item.mensagens = [msgFeed]
        #expect(item.origem == .item)
        #expect(item.origem.rotulo == "Feed")
    }

    @Test func conversaGravadaSemNaoVistaAbreVista() throws {
        let json = #"""
            {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","criado":0,"leuPessoal":false,"numeradas":0,"nome":"Resumo","mensagens":[
              {"id":"7F9619FF-8B86-D011-B42D-00C04FC964FF","autor":"claude","texto":"Aviso antigo","quando":0,"fontes":[],"propostas":[]}
            ]}
            """#
        let chat = try JSONDecoder().decode(Chat.self, from: Data(json.utf8))
        #expect(chat.mensagens[0].naoVista == nil)
        #expect(Assuntos.naoVistos([chat]) == 0)
    }

    @Test func naoVistosEMarcarVistosMudaENaoMuda() throws {
        let agora = Date(timeIntervalSince1970: 1_800_000_000)
        var m1 = Mensagem(autor: .claude, texto: "Aviso 1", quando: agora)
        m1.naoVista = true
        let m2 = Mensagem(autor: .voce, texto: "Oi", quando: agora.addingTimeInterval(10))
        var m3 = Mensagem(autor: .claude, texto: "Aviso 2", quando: agora.addingTimeInterval(20))
        m3.naoVista = true

        var c1 = Chat(criado: agora)
        c1.mensagens = [m1, m2]
        var c2 = Chat(criado: agora)
        c2.mensagens = [m3]

        #expect(Assuntos.naoVistos([c1, c2]) == 2)

        // Marcar mensagem que não era naoVista não muda nada.
        #expect(c1.marcarVistos([m2.id]) == false)
        // Marcar id inexistente não muda nada.
        #expect(c1.marcarVistos([UUID()]) == false)
        // Marcar m1 muda e tira o campo.
        #expect(c1.marcarVistos([m1.id]) == true)
        #expect(c1.mensagens[0].naoVista == nil)
        // Marcar m1 de novo não muda nada.
        #expect(c1.marcarVistos([m1.id]) == false)
        #expect(Assuntos.naoVistos([c1, c2]) == 1)

        // Ao gravar em JSON depois de vista, o campo `naoVista` sai do JSON.
        let codificado = try String(decoding: JSONEncoder().encode(c1), as: UTF8.self)
        #expect(!codificado.contains("naoVista"))
    }

    @Test func suspeitoMarcadoEPrimeira() {
        let agora = Date(timeIntervalSince1970: 1_800_000_000)
        var chat = Chat(criado: agora)
        #expect(chat.primeira == nil)
        #expect(!chat.suspeito && !chat.marcado)

        let msg = Mensagem(autor: .voce, texto: "Oi", quando: agora)
        chat.mensagens = [msg]
        #expect(chat.primeira?.id == msg.id)

        chat.marcarPessoal()
        #expect(!chat.suspeito && chat.marcado)

        var outro = Chat(criado: agora)
        outro.marcarSuspeito()
        #expect(outro.suspeito && outro.marcado)
    }

    @Test func estimarCaracteresParaTokens() {
        #expect(OrcamentoDaSessao.estimar(caracteres: -100) == 0)
        #expect(OrcamentoDaSessao.estimar(caracteres: 0) == 0)
        #expect(OrcamentoDaSessao.estimar(caracteres: 1) == 1)
        #expect(OrcamentoDaSessao.estimar(caracteres: 2) == 1)
        #expect(OrcamentoDaSessao.estimar(caracteres: 3) == 1)
        #expect(OrcamentoDaSessao.estimar(caracteres: 4) == 2)
        #expect(OrcamentoDaSessao.estimar(caracteres: 6) == 2)
        #expect(OrcamentoDaSessao.estimar(caracteres: 7) == 3)
        #expect(OrcamentoDaSessao.estimar(caracteres: 300) == 100)
        #expect(OrcamentoDaSessao.estimar(caracteres: 301) == 101)
    }

    @Test func ajustesDaConversaLimitesAbaixoDentroEAcima() {
        let padrao = AjustesDaConversa.padrao
        #expect(padrao.tempoParaNovoAssunto == 60 * 60)
        #expect(padrao.limiteDaRetomada == 12_000)
        #expect(padrao.tetoDaSessao == 60_000)
        #expect(padrao.orcamento == OrcamentoDaSessao(teto: 60_000))

        // Abaixo da faixa -> fica no mínimo.
        let abaixo = AjustesDaConversa(novoAssuntoEmMinutos: 1, caracteresAoRetomar: 500, tokensPorSessao: 5_000)
        #expect(abaixo.tempoParaNovoAssunto == 10 * 60)
        #expect(abaixo.limiteDaRetomada == 2_000)
        #expect(abaixo.tetoDaSessao == 20_000)

        let negativo = AjustesDaConversa(novoAssuntoEmMinutos: -30, caracteresAoRetomar: -10, tokensPorSessao: 0)
        #expect(negativo.tempoParaNovoAssunto == 10 * 60)
        #expect(negativo.limiteDaRetomada == 2_000)
        #expect(negativo.tetoDaSessao == 20_000)

        // Dentro da faixa -> preservado.
        let dentro = AjustesDaConversa(novoAssuntoEmMinutos: 90, caracteresAoRetomar: 8_500, tokensPorSessao: 45_000)
        #expect(dentro.tempoParaNovoAssunto == 90 * 60)
        #expect(dentro.limiteDaRetomada == 8_500)
        #expect(dentro.tetoDaSessao == 45_000)
        #expect(dentro.orcamento.teto == 45_000)

        // Acima da faixa -> fica no máximo.
        let acima = AjustesDaConversa(novoAssuntoEmMinutos: 5_000, caracteresAoRetomar: 50_000, tokensPorSessao: 500_000)
        #expect(acima.tempoParaNovoAssunto == 1_440 * 60)
        #expect(acima.limiteDaRetomada == 24_000)
        #expect(acima.tetoDaSessao == 150_000)
    }
}
