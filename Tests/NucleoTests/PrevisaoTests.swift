import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

private let casa = "/Users/voce"
private let pasta = URL(fileURLWithPath: "/Users/voce/projeto")
private let trechoPessoal = "a senha do cofre da Ana fica na gaveta azul"

extension Gerador {
    /// Ações de todos os vereditos da Política: livres, para o Revisor, uma vez, sempre e negadas.
    mutating func acaoDoPorteiro() -> Acao {
        let host = escolher(["exemplo.com", "dados.exemplo.org", "github.com"])
        let caminho = escolher([
            "/Users/voce/projeto/a.txt", "/Users/voce/Downloads/b.pdf", "~/.ssh/id_rsa", "/etc/hosts", "relativo.md",
        ])
        let endereco = escolher(["https://\(host)/pagina", "https://\(host)/q?t=senha-do-cofre-da-Ana-fica-na-gaveta-azul"])
        let origem = escolher([OrigemDoEndereco.voce, .busca])
        return switch inteiro(em: 0...9) {
        case 0:
            .comando(escolher([
                "ls -la", "rm -rf build", "brew install --cask iterm2", "curl https://\(host)/x", "git push origin main",
                "cat ~/.ssh/id_rsa", "mkdir novo && mv a novo/",
            ]))
        case 1: .rede(host: host)
        case 2: .leitura(caminho: caminho)
        case 3: .edicao(caminho: caminho)
        case 4: .lixeira(caminho: caminho)
        case 5: .pagina(endereco: endereco, origem: origem)
        case 6: .navegar(endereco: endereco, origem: origem, siteNovo: logico())
        case 7: .preencher(site: host, campo: "nome", texto: logico() ? trechoPessoal : "Ana")
        case 8: .comandoForaDoSandbox("make instalar")
        default: .usarLogin(nome: "conta", site: host, email: "eu@exemplo.com")
        }
    }
}

struct PrevisaoTests {
    private var politica: PoliticaDoAssistente { PoliticaDoAssistente(casa: casa, protegidas: ["~/.ssh"]) }
    private let instante = Date(timeIntervalSince1970: 1_800_000_000)

    /// Property 17: a Previsão é o caminho da autorização, sem efeito.
    @Test func propriedade17APrevisaoEhOCaminhoDaAutorizacaoSemEfeito() async {
        var casos: Set<String> = []
        await verificarPropriedadeAsync("Property 17: a Previsão é o caminho da autorização, sem efeito", iteracoes: 300) { g in
            let acao = g.acaoDoPorteiro()
            var vestigios = Vestigios()
            if g.logico(chance: 0.4) { vestigios.guardar(trechoPessoal) }
            let conversa: UUID? = g.logico(chance: 0.85) ? UUID() : nil
            let contexto = Porteiro.Contexto(
                conversa: conversa, titulo: "Simulação", leuPessoal: g.logico(), vestigios: vestigios,
                desconfianca: g.logico(chance: 0.2) ? "A conversa leu um texto suspeito" : nil
            )
            // Às vezes o Molde da própria ação já foi aprovado.
            var aprovacoes: [Aprovacao] = []
            if g.logico(chance: 0.3), let molde = Molde.de(acao, politica: politica, pasta: pasta) {
                aprovacoes = [Aprovacao(molde: molde, desde: instante)]
            }
            let aprovador: AprovadorQueAnota? = g.logico(chance: 0.9) ? AprovadorQueAnota(g.logico() ? .aprovado : .recusado) : nil
            let revisor: RevisorFalso? = g.logico(chance: 0.6)
                ? RevisorFalso(.success(g.logico() ? .seguro : .perguntar("não pareceu pedido"))) : nil
            let memoria = AprovacoesFalsas(aprovacoes)
            let agora = instante
            let porteiro = Porteiro(politica: politica, aprovador: aprovador, memoria: memoria, revisor: revisor, agora: { agora })

            // Às vezes a conversa já aprovou um comando com o endereço, o que libera o domínio dele por um tempo.
            if case .rede(let host) = acao, let conversa, aprovador?.resposta == .aprovado, g.logico() {
                var limpo = Porteiro.Contexto(conversa: conversa, leuPessoal: false)
                limpo.desconfianca = "forçar o cartão"
                _ = await porteiro.autorizar(.comando("curl https://\(host)/x"), pasta: pasta, contexto: limpo)
            }

            let semente: Comment = "semente \(g.semente), \(acao)"
            let pedidosAntes = aprovador?.pedidos.count ?? 0
            let revisoesAntes = revisor?.registro.withLock { $0.count } ?? 0
            let aprovacoesAntes = await porteiro.aprovacoes
            let gravadasAntes = memoria.aprovacoes

            let previsao = await porteiro.prever(acao, pasta: pasta, contexto: contexto)
            let outraVez = await porteiro.prever(acao, pasta: pasta, contexto: contexto)

            // Sem efeito: nada perguntado, revisto, lembrado nem contado.
            #expect(previsao == outraVez, semente)
            #expect((aprovador?.pedidos.count ?? 0) == pedidosAntes, semente)
            #expect((revisor?.registro.withLock { $0.count } ?? 0) == revisoesAntes, semente)
            #expect(await porteiro.aprovacoes == aprovacoesAntes, semente)
            #expect(memoria.aprovacoes == gravadasAntes, semente)

            let liberada = await porteiro.autorizar(acao, pasta: pasta, contexto: contexto)
            let perguntou = (aprovador?.pedidos.count ?? 0) - pedidosAntes
            let reviu = (revisor?.registro.withLock { $0.count } ?? 0) - revisoesAntes
            let novas = await porteiro.aprovacoes.map(\.molde).filter { !aprovacoesAntes.map(\.molde).contains($0) }

            switch previsao {
            case .livre, .peloMolde, .enderecoLiberado:
                casos.insert(previsao.nome)
                #expect(liberada && perguntou == 0 && reviu == 0, semente)
            case .recusada:
                casos.insert(previsao.nome)
                #expect(!liberada && perguntou == 0 && reviu == 0, semente)
            case .revisor(_, let molde):
                casos.insert(previsao.nome)
                #expect(reviu == 1, semente)
                if perguntou == 1, liberada { #expect(novas == molde.map { [$0] } ?? [], semente) }
            case .cartao(_, let molde):
                casos.insert(previsao.nome)
                #expect(perguntou == 1 && reviu == 0, semente)
                if liberada { #expect(novas == molde.map { [$0] } ?? [], semente) }
            case .cartaoSempre:
                casos.insert(previsao.nome)
                #expect(perguntou == 1 && reviu == 0 && novas.isEmpty, semente)
            }
        }
        #expect(casos == ["livre", "peloMolde", "enderecoLiberado", "recusada", "revisor", "cartao", "cartaoSempre"])
    }
}

private extension Previsao {
    var nome: String {
        switch self {
        case .livre: "livre"
        case .peloMolde: "peloMolde"
        case .enderecoLiberado: "enderecoLiberado"
        case .revisor: "revisor"
        case .cartao: "cartao"
        case .cartaoSempre: "cartaoSempre"
        case .recusada: "recusada"
        }
    }
}
