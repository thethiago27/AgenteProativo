import Foundation
import Testing
@testable import Aplicacao
@testable import Dominio

@Suite struct NavegadorDoAssistenteDominioTests {
    private let pasta = URL(fileURLWithPath: "/Users/voce/Library/Caches/AgenteProativo/chat")
    private let politica = PoliticaDoAssistente(casa: "/Users/voce", protegidas: ["~/.ssh"])

    // MARK: Task 1.1 & Property 16

    @Test func politicaDeAutonomiaNegaAcoesDoNavegador() {
        let autonomia = PoliticaDeAutonomia()
        let acoes: [Acao] = [
            .navegar(endereco: "https://exemplo.com", origem: .voce, siteNovo: true),
            .clicar(BotaoNaPagina(rotulo: "Enviar", site: "exemplo.com")),
            .preencher(site: "exemplo.com", campo: "Busca", texto: "swift"),
            .usarLogin(nome: "Banco", site: "banco.com", email: "eu@exemplo.com"),
        ]
        for acao in acoes {
            if case .negar = autonomia.avaliar(acao, pasta: pasta, aprovacoes: 100) {
                // esperado
            } else {
                Issue.record("Autonomia deveria negar \(acao)")
            }
        }
    }

    @Test func politicaDoAssistenteAvaliaAcoesDoNavegador() {
        #expect(politica.avaliar(.navegar(endereco: "http://127.0.0.1/admin", origem: .claude, siteNovo: true), pasta: pasta) == .negar("127.0.0.1 fica na rede local ou neste Mac. Só abro páginas da internet."))

        if case .revisar(let motivo) = politica.avaliar(.navegar(endereco: "https://www.exemplo.com/a", origem: .busca, siteNovo: true), pasta: pasta) {
            #expect(motivo.contains("exemplo.com") && motivo.contains("veio de uma busca"))
        } else {
            Issue.record("Site novo deveria ir para revisão")
        }

        if case .livreSemDesconfianca(let motivo) = politica.avaliar(.navegar(endereco: "https://www.exemplo.com/b", origem: .pagina, siteNovo: false), pasta: pasta) {
            #expect(motivo.contains("exemplo.com"))
        } else {
            Issue.record("Mesmo site deveria ser livreSemDesconfianca")
        }

        let botao = BotaoNaPagina(rotulo: "Comprar agora", site: "www.loja.com", titulo: "Carrinho", camposDoFormulario: ["Cupom", "CEP"])
        if case .revisar(let motivo) = politica.avaliar(.clicar(botao), pasta: pasta) {
            #expect(motivo.contains("Comprar agora") && motivo.contains("loja.com"))
        } else {
            Issue.record("Botão deveria ir para revisão")
        }

        let textoRevisor = politica.paraORevisor(.clicar(botao), pasta: pasta)
        #expect(textoRevisor.contains("Comprar agora") && textoRevisor.contains("loja.com") && textoRevisor.contains("Carrinho") && textoRevisor.contains("Cupom, CEP"))

        let textoSiteRevisor = politica.paraORevisor(.navegar(endereco: "https://loja.com", origem: .voce, siteNovo: true), pasta: pasta)
        #expect(textoSiteRevisor.contains("JavaScript") && textoSiteRevisor.contains("cookies"))

        if case .livreSemDesconfianca = politica.avaliar(.preencher(site: "loja.com", campo: "CEP", texto: "01000-000"), pasta: pasta) {
            // esperado
        } else {
            Issue.record("Preencher deveria ser livreSemDesconfianca")
        }

        if case .perguntarUmaVez(let motivo) = politica.avaliar(.usarLogin(nome: "Banco", site: "banco.com", email: "eu@x.com"), pasta: pasta) {
            #expect(motivo.contains("banco.com") && motivo.contains("eu@x.com") && motivo.contains("Banco"))
        } else {
            Issue.record("usarLogin deveria ser perguntarUmaVez")
        }

        // Molde só para usarLogin, nunca para navegar ou clicar.
        #expect(Molde.de(.navegar(endereco: "https://loja.com", origem: .voce, siteNovo: true), politica: politica, pasta: pasta) == nil)
        #expect(Molde.de(.clicar(botao), politica: politica, pasta: pasta) == nil)
        #expect(Molde.de(.preencher(site: "loja.com", campo: "CEP", texto: "123"), politica: politica, pasta: pasta) == nil)
        let moldeLogin = Molde.de(.usarLogin(nome: "Banco", site: "www.banco.com", email: "eu@x.com"), politica: politica, pasta: pasta)
        #expect(moldeLogin == Molde(operacao: "entrar em banco.com como eu@x.com", pastas: []))
    }

    @Test func property16MoldeDoLoginDependeDoSiteEDoEmail() {
        verificarPropriedade("Property 16: molde do login depende do site e do e-mail") { g in
            let sites = ["banco.com", "www.banco.com", "loja.com.br", "mail.exemplo.org", "app.servico.io"]
            let emails = ["ana@exemplo.com", "bruno@teste.org", "carla.dias", "diego@empresa.com.br"]
            let nomes = ["Pessoal", "Trabalho", "Conta 1", "Principal"]

            let s1 = g.escolher(sites), e1 = g.escolher(emails), n1 = g.escolher(nomes)
            let s2 = g.escolher(sites), e2 = g.escolher(emails), n2 = g.escolher(nomes)

            let m1 = Molde.de(.usarLogin(nome: n1, site: s1, email: e1), politica: politica, pasta: pasta)
            let m2 = Molde.de(.usarLogin(nome: n2, site: s2, email: e2), politica: politica, pasta: pasta)
            #expect(m1 != nil && m2 != nil)
            let mesmoSiteEEmail = Site.mesmo(s1, s2) && e1 == e2
            #expect((m1 == m2) == mesmoSiteEEmail)
        }
    }

    // MARK: Task 2 & Properties 13, 14, 18

    @Test func siteNormalizadoEMesmo() {
        #expect(Site.normalizado("WWW.Exemplo.COM.") == "exemplo.com")
        #expect(Site.mesmo("www.exemplo.com", "exemplo.com"))
        #expect(!Site.mesmo("login.exemplo.com", "exemplo.com"))
        #expect(!Site.mesmo("", ""))
    }

    @Test func loginValidarRecusaFaltantesEDuplicados() {
        let existente = Login(nome: "Banco", site: "banco.com", email: "eu@x.com")
        #expect(throws: Login.Recusa.self) {
            _ = try Login.validar(nome: "  ", site: "banco.com", email: "a@b.com", senha: true, outros: [])
        }
        #expect(throws: Login.Recusa.self) {
            _ = try Login.validar(nome: "Outro", site: "banco.com", email: "", senha: true, outros: [])
        }
        #expect(throws: Login.Recusa.self) {
            _ = try Login.validar(nome: "Outro", site: "banco.com", email: "a@b.com", senha: false, outros: [])
        }
        #expect(throws: Login.Recusa.self) {
            _ = try Login.validar(nome: "banco", site: "banco.com", email: "a@b.com", senha: true, outros: [existente])
        }
        // Editar o mesmo id mantém o nome sem erro.
        let editado = try? Login.validar(id: existente.id, nome: "Banco", site: "https://www.banco.com/entrar", email: "novo@x.com", senha: true, outros: [existente])
        #expect(editado?.site == "www.banco.com" && editado?.atende("banco.com") == true)
    }

    @Test func senhaNuncaVazaNaImpressaoOuMirror() {
        let segredo = "MinhaSenhaUltraSecreta99!"
        let senha = Senha(segredo)
        #expect("\(senha)" == "••••")
        #expect(String(reflecting: senha) == "••••")
        #expect(Mirror(reflecting: senha).children.isEmpty)
        #expect(senha.usar { $0 } == segredo)
    }

    @Test func property13MetadadosDoLoginVaoEVoltamIguais() throws {
        try verificarPropriedade("Property 13: metadados do Login vão e voltam iguais") { g in
            let id = g.uuidDaSemente()
            let nome = "Login \(g.inteiro(em: 1...9999))"
            let site = g.escolher(["banco.com", "www.loja.com.br", "app.servico.io", "conta.exemplo.org"])
            let email = "usuario\(g.inteiro(em: 1...999))@exemplo.com"
            let login = Login(id: id, nome: nome, site: site, email: email)

            let dados = try MetadadosDoLogin.codificar(login)
            let json = String(decoding: dados, as: UTF8.self)
            #expect(!json.lowercased().contains("senha") && !json.lowercased().contains("password"))
            let volta = try MetadadosDoLogin.decodificar(dados, id: id)
            #expect(volta == login)
        }
    }

    @Test func property14SiteDoLoginNormalizadoESeguro() throws {
        try verificarPropriedade("Property 14: site do Login normalizado e seguro") { g in
            let prefixo = g.escolher(["", "https://", "HTTPS://"])
            let www = g.logico() ? "WWW." : ""
            let corpo = g.escolher(["Banco.COM", "Loja.Exemplo.Org", "sub.App-Teste.com.br"])
            let ponto = g.logico() ? "." : ""
            let caminho = g.escolher(["", "/", "/entrar?ok=1", "/conta#topo"])
            let valido = "\(prefixo)\(www)\(corpo)\(ponto)\(caminho)"

            let resultado = try Login.site(de: valido)
            #expect(resultado == resultado.lowercased())
            #expect(!resultado.contains("://") && !resultado.contains("/") && !resultado.contains(":") && !resultado.hasSuffix("."))
            #expect(try Login.site(de: resultado) == resultado)

            let invalido = g.escolher([
                "http://exemplo.com",
                "http://www.banco.com/entrar",
                "https://1.1.1.1",
                "8.8.8.8",
                "127.0.0.1",
                "127.1",
                "0x7f000001",
                "2130706433",
                "https://[::1]/a",
                "https://[2001:db8::1]/a",
                "https://exemplo.com:443/a",
                "exemplo.com:8443",
                "https://user:pass@exemplo.com",
                "https://user@exemplo.com",
                "localhost",
                "https://meu-mac.local",
                "roteador.lan",
                "intranet",
                "ftp://exemplo.com",
            ])
            #expect(throws: Login.Recusa.self) {
                _ = try Login.site(de: invalido)
            }
        }
    }

    @Test func property18TarjaTapaTodaSenhaESoEla() {
        let letras = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!@#$%&*_-")
        verificarPropriedade("Property 18: Tarja tapa toda senha e só ela") { g in
            var tarja = Tarja()
            var senhas: [String] = []
            let qtd = g.inteiro(em: 1...4)
            for _ in 0..<qtd {
                let tam = g.inteiro(em: 6...18)
                let texto = String((0..<tam).map { _ in g.escolher(letras) })
                senhas.append(texto)
                tarja.lembrar(Senha(texto))
            }

            // O Mirror da Tarja não guarda a senha em claro.
            let dump = String(reflecting: tarja)
            for senha in senhas { #expect(!dump.contains(senha)) }

            // Texto com senhas inseridas em posições variadas.
            var textoComSenhas = g.frase() + " " + senhas[0] + " meio " + g.escolher(senhas) + " fim"
            if senhas.count > 1 { textoComSenhas += " " + senhas[1] }
            let tarjado = tarja.tarjar(textoComSenhas)
            for senha in senhas { #expect(!tarjado.contains(senha)) }
            #expect(tarja.tarjar(tarjado) == tarjado)

            // Texto sem nenhuma senha volta igual.
            let limpo = "Texto completamente normal sobre agenda e café \(g.inteiro(em: 100...999))."
            if senhas.allSatisfy({ !limpo.contains($0) }) {
                #expect(tarja.tarjar(limpo) == limpo)
            }
        }
    }

    // MARK: Task 3 & Properties 3, 4, 5, 6, 8, 12

    @Test func property3ConferenciaDeDocumento() {
        verificarPropriedade("Property 3: documento local ou http na página principal nunca segue") { g in
            let principal = g.logico()
            let modo = g.inteiro(em: 0...4)
            let endereco: String
            let ips: [String]
            let deveBarrar: Bool

            switch modo {
            case 0: // tudo válido
                endereco = (principal ? "https://" : g.escolher(["https://", "http://"])) + g.escolher(["exemplo.com/a", "www.swift.org"])
                ips = [g.escolher(["93.184.216.34", "1.1.1.1", "2606:2800:220:1:248:1893:25c8:1946"])]
                deveBarrar = false
            case 1: // http na página principal
                endereco = "http://exemplo.com/pagina"
                ips = ["93.184.216.34"]
                deveBarrar = principal
            case 2: // IP local na lista
                endereco = "https://exemplo.com/pagina"
                let local = g.escolher(["127.0.0.1", "10.0.0.1", "192.168.1.1", "172.16.0.5", "169.254.1.1", "::1", "::ffff:127.0.0.1", "fe80::1", "fc00::1"])
                ips = g.logico() ? [local] : ["93.184.216.34", local]
                deveBarrar = true
            case 3: // lista de IPs vazia
                endereco = "https://exemplo.com/pagina"
                ips = []
                deveBarrar = true
            default: // Travas recusam o endereço
                endereco = g.escolher(["file:///etc/passwd", "javascript:alert(1)", "https://user:pass@exemplo.com", "https://localhost/a", "https://mac.local", "https://127.0.0.1/"])
                ips = ["93.184.216.34"]
                deveBarrar = true
            }

            let decisao = ConferenciaDeDocumento.decidir(endereco: endereco, ips: ips, principal: principal)
            if deveBarrar {
                if case .barrar = decisao {} else { Issue.record("Deveria barrar (\(endereco), \(ips), principal=\(principal))") }
            } else {
                #expect(decisao == .seguir)
            }
        }
    }

    @Test func property4E5E6ApresentacaoDaPagina() {
        verificarPropriedade("Property 4, 5 e 6: códigos, valores sensíveis e partes da apresentação") { g in
            let qtdBlocos = g.inteiro(em: 1...25)
            var blocos: [RetratoDaPagina.Bloco] = []
            var elementosEsperados: [ElementoDaPagina] = []
            var valoresProibidos: [String] = []
            var valoresEsperados: [String] = []

            for i in 0..<qtdBlocos {
                if g.logico(chance: 0.4) {
                    blocos.append(.texto(g.frase()))
                } else {
                    let alvo = AlvoNaPagina(sessao: "s\(i % 3)", no: i + 1)
                    let tipoEscolha = g.inteiro(em: 0...6)
                    let valorUnico = "VAL_\(i)_\(g.inteiro(em: 10000...99999))"
                    let elemento: ElementoDaPagina
                    switch tipoEscolha {
                    case 0:
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .link(destino: "https://www.exemplo.com/p\(i)"), rotulo: "Link \(i)")
                    case 1:
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .botao, rotulo: "Botão \(i)", desativado: g.logico(chance: 0.2))
                    case 2:
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .campo(.senha), rotulo: "Senha \(i)", valor: valorUnico, sensivel: true)
                        valoresProibidos.append(valorUnico)
                    case 3:
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .campo(.texto), rotulo: "Cartão \(i)", valor: valorUnico, sensivel: true)
                        valoresProibidos.append(valorUnico)
                    case 4:
                        let porLogin = g.logico()
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .campo(.texto), rotulo: "Campo \(i)", valor: valorUnico, sensivel: false, preenchidoPorLogin: porLogin)
                        if porLogin { valoresProibidos.append(valorUnico) } else { valoresEsperados.append(valorUnico) }
                    case 5:
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .campo(.lista(opcoes: ["A", "B"])), rotulo: "Lista \(i)", valor: valorUnico)
                        valoresEsperados.append(valorUnico)
                    default:
                        let tipoCampo: TipoDeCampo = g.logico() ? .marcar(g.logico()) : .escolha(g.logico())
                        elemento = ElementoDaPagina(alvo: alvo, tipo: .campo(tipoCampo), rotulo: "Opção \(i)")
                    }
                    elementosEsperados.append(elemento)
                    blocos.append(.elemento(elemento))
                }
            }

            let retrato = RetratoDaPagina(endereco: "https://exemplo.com", titulo: "Página \(g.inteiro(em: 1...99))", blocos: blocos)
            // Usa um limite pequeno para exercitar várias partes com frequência.
            let limite = g.escolher([220, 500, ApresentacaoDaPagina.maximoPorParte])
            let apresentacao = ApresentacaoDaPagina(retrato: retrato, maximoPorParte: limite)

            // Property 4: cada elemento tem código único na ordem, e o mapa volta ao elemento.
            #expect(apresentacao.ordem.count == elementosEsperados.count)
            #expect(Set(apresentacao.ordem).count == elementosEsperados.count)
            var posicaoAnterior = apresentacao.textoCompleto.startIndex
            for (indice, esperado) in elementosEsperados.enumerated() {
                let codigo = "e\(indice + 1)"
                #expect(apresentacao.ordem[indice] == codigo)
                #expect(apresentacao.codigos[codigo] == esperado)
                let marca = "[\(codigo)] "
                let faixa = apresentacao.textoCompleto.range(of: marca, range: posicaoAnterior..<apresentacao.textoCompleto.endIndex)
                #expect(faixa != nil)
                if let faixa { posicaoAnterior = faixa.upperBound }
            }

            // Property 5: valor sensível ou preenchido por login nunca aparece; os outros aparecem.
            for proibido in valoresProibidos {
                #expect(!apresentacao.textoCompleto.contains(proibido))
            }
            for esperado in valoresEsperados {
                #expect(apresentacao.textoCompleto.contains(esperado))
            }

            // Property 6: partes respeitam o limite, anunciam o total e recompõem o texto completo.
            let total = apresentacao.partes.count
            #expect(total >= 1)
            var semCabecalhos: [String] = []
            for (indice, parte) in apresentacao.partes.enumerated() {
                #expect(parte.count <= limite)
                let cabecalho = "Parte \(indice + 1) de \(total)\n"
                #expect(parte.hasPrefix(cabecalho))
                let corpo = String(parte.dropFirst(cabecalho.count))
                semCabecalhos.append(corpo)
            }
            #expect(semCabecalhos.joined(separator: "\n") == apresentacao.textoCompleto)
        }
    }

    @Test func property8ClassificacaoSegueAsRegras() {
        verificarPropriedade("Property 8: classificação segue as regras") { g in
            // input password -> campo(.senha), sensivel = true
            let senha = Classificacao.de(ElementoBruto(papel: "textbox", marca: "input", tipoInput: "password"))
            #expect(senha?.tipo == .campo(.senha) && senha?.sensivel == true)

            // autocomplete cc-* ou one-time-code -> campo sensível
            let auto = g.escolher(["cc-number", "billing cc-csc", "cc-exp", "one-time-code"])
            let sensivel = Classificacao.de(ElementoBruto(papel: "textbox", marca: "input", tipoInput: "text", autocomplete: auto))
            if case .campo = sensivel?.tipo, sensivel?.sensivel == true {} else {
                Issue.record("autocomplete \(auto) deveria ser campo sensível")
            }

            // checkbox e radio -> campo
            let chk = Classificacao.de(ElementoBruto(marca: "input", tipoInput: "checkbox", marcado: true))
            #expect(chk?.tipo == .campo(.marcar(true)))
            let rad = Classificacao.de(ElementoBruto(marca: "input", tipoInput: "radio", marcado: false))
            #expect(rad?.tipo == .campo(.escolha(false)))

            // a com href http/https -> link
            let esquema = g.escolher(["http://", "https://"])
            let link = Classificacao.de(ElementoBruto(papel: "link", marca: "a", href: "\(esquema)exemplo.com/x"))
            #expect(link?.tipo == .link(destino: "\(esquema)exemplo.com/x") && link?.sensivel == false)

            // a com href=# ou javascript: -> botao
            let pseudoLink = Classificacao.de(ElementoBruto(papel: "link", marca: "a", href: g.escolher(["#", "javascript:void(0)", ""])))
            #expect(pseudoLink?.tipo == .botao)

            // clicavel -> botao
            let divClicavel = Classificacao.de(ElementoBruto(marca: "div", clicavel: true))
            #expect(divClicavel?.tipo == .botao)

            // texto comum -> nil
            let paragrafo = Classificacao.de(ElementoBruto(papel: "StaticText", marca: "p"))
            #expect(paragrafo == nil)
        }
    }

    @Test func soReageAoCliqueSeparaContainerDeBotaoDeVerdade() {
        // Contêiner com ouvinte de clique (React, Ember): o retrato tem de descer nele.
        #expect(Classificacao.soReageAoClique(ElementoBruto(papel: "generic", marca: "div", clicavel: true)))
        #expect(Classificacao.soReageAoClique(ElementoBruto(papel: "generic", marca: "li", clicavel: true)))
        #expect(Classificacao.soReageAoClique(ElementoBruto(papel: "", marca: "#document", clicavel: true)))
        // `a` sem destino: o Chrome dá papel genérico e não tira o nome do texto de dentro.
        #expect(Classificacao.soReageAoClique(ElementoBruto(papel: "generic", marca: "a")))

        // Botões e links de verdade levam o texto de dentro no nome.
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "button", marca: "button", clicavel: true)))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "button", marca: "div", clicavel: true)))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "link", marca: "a", href: "#", clicavel: true)))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "button", marca: "input", tipoInput: "submit")))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "tab", marca: "div", clicavel: true)))
        // O que não é botão nunca é contêiner clicável.
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "link", marca: "a", href: "https://x.com", clicavel: true)))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "textbox", marca: "input", tipoInput: "text", clicavel: true)))
        #expect(!Classificacao.soReageAoClique(ElementoBruto(papel: "generic", marca: "div")))
    }

    @Test func property12TrechoPessoalCopiadoReconhecidoEmTexto() {
        let pontuacao = ["", " ", "-", ".", "/", ",", " (", ") "]
        verificarPropriedade("Property 12: trecho pessoal copiado reconhecido em texto") { g in
            let pessoal = "\(g.frase(palavras: 4...8)) \(g.inteiro(em: 100000...999999))"
            let letras = Array(pessoal.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber })
            guard letras.count >= Vestigios.minimo else { return }

            var vestigios = Vestigios()
            vestigios.guardar(pessoal)

            let inicio = g.inteiro(em: 0...(letras.count - Vestigios.minimo))
            let janela = Array(letras[inicio..<(inicio + Vestigios.minimo)])
            let alterado = janela.map { caractere -> String in
                let base = g.logico() ? String(caractere).uppercased() : String(caractere)
                return base + g.escolher(pontuacao)
            }.joined()

            let texto = "\(g.frase()) \(alterado) \(g.frase())"
            #expect(vestigios.aparecem(emTexto: texto))
        }
    }

    // MARK: Task 4.2 & 4.3 — Property 9 & Porteiro / FilaDeAprovacoes

    @Test func property9PorteiroSegueTabelaDeLiberacao() async {
        await verificarPropriedadeAsync("Property 9: Porteiro segue a tabela de liberação", iteracoes: 120) { g in
            let conversa = g.uuidDaSemente()
            let estado = g.escolher(["comum", "pessoal", "trancada"])
            let temVestigio = g.logico(chance: 0.3)
            let siteLiberado = g.logico()
            let temMolde = g.logico()
            let respostaRevisor: Result<Revisao.Resultado, RevisorQuebrado> = g.escolher([
                .success(.seguro),
                .success(.perguntar("duvida")),
                .failure(RevisorQuebrado()),
            ])
            let respostaPessoa = g.escolher([Resposta.aprovado, .recusado])

            var vestigios = Vestigios()
            let trechoPessoal = "segredopessoal12345"
            vestigios.guardar("dado muito confidencial \(trechoPessoal)")

            let tipoAcao = g.escolher(["navegar", "preencher", "clicar", "usarLogin"])
            let acao: Acao = switch tipoAcao {
            case "navegar":
                .navegar(
                    endereco: temVestigio ? "https://exemplo.com/q?\(trechoPessoal)" : "https://exemplo.com/pagina",
                    origem: .busca,
                    siteNovo: !siteLiberado
                )
            case "preencher":
                .preencher(
                    site: "exemplo.com",
                    campo: "Busca",
                    texto: temVestigio ? "valor \(trechoPessoal)" : "texto comum"
                )
            case "clicar":
                .clicar(BotaoNaPagina(rotulo: "Enviar", site: "exemplo.com"))
            default:
                .usarLogin(nome: "Banco", site: "banco.com", email: "eu@x.com")
            }

            let moldeDoLogin = Molde(operacao: "entrar em banco.com como eu@x.com", pastas: [])
            let memoria = AprovacoesFalsas(temMolde ? [Aprovacao(molde: moldeDoLogin, desde: Date(timeIntervalSince1970: 1_800_000_000))] : [])
            let aprovador = AprovadorQueAnota(respostaPessoa)
            let revisor = RevisorFalso(respostaRevisor)
            let porteiro = Porteiro(politica: politica, aprovador: aprovador, memoria: memoria, revisor: revisor)

            let contexto = Porteiro.Contexto(
                conversa: conversa,
                titulo: "Teste",
                leuPessoal: estado == "pessoal",
                vestigios: vestigios
            )

            let liberado = await porteiro.autorizar(acao, pasta: pasta, contexto: contexto)

            // Modelo de referência da tabela "Quem libera cada ação". Ter lido e-mail, agenda ou um texto suspeito não
            // muda nada ("trancada" vale como "comum"): só um trecho pessoal no endereço ou no campo faz perguntar sempre.
            let desconfianca = temVestigio && (tipoAcao == "navegar" || tipoAcao == "preencher")

            let revisorSeguro: Bool = if case .success(.seguro) = respostaRevisor { true } else { false }

            switch tipoAcao {
            case "navegar":
                if !siteLiberado {
                    if desconfianca {
                        #expect(revisor.revisoes.isEmpty)
                        #expect(aprovador.pedidos.count == 1)
                        #expect(liberado == (respostaPessoa == .aprovado))
                    } else {
                        #expect(revisor.revisoes.count == 1)
                        #expect(revisor.revisoes[0].tipo == .site)
                        #expect(aprovador.pedidos.count == (revisorSeguro ? 0 : 1))
                        #expect(liberado == (revisorSeguro || respostaPessoa == .aprovado))
                    }
                } else {
                    // Mesmo site liberado: livre, a menos que o endereço leve um trecho pessoal.
                    #expect(revisor.revisoes.isEmpty)
                    if desconfianca {
                        #expect(aprovador.pedidos.count == 1)
                        #expect(liberado == (respostaPessoa == .aprovado))
                    } else {
                        #expect(aprovador.pedidos.isEmpty)
                        #expect(liberado == true)
                    }
                }
                // Site nunca vira molde.
                #expect(memoria.aprovacoes.count == (temMolde ? 1 : 0))

            case "preencher":
                #expect(revisor.revisoes.isEmpty)
                if desconfianca {
                    #expect(aprovador.pedidos.count == 1)
                    #expect(liberado == (respostaPessoa == .aprovado))
                } else {
                    #expect(aprovador.pedidos.isEmpty)
                    #expect(liberado == true)
                }

            case "clicar":
                if desconfianca {
                    #expect(revisor.revisoes.isEmpty)
                    #expect(aprovador.pedidos.count == 1)
                    #expect(liberado == (respostaPessoa == .aprovado))
                } else {
                    #expect(revisor.revisoes.count == 1)
                    #expect(revisor.revisoes[0].tipo == .botao)
                    #expect(aprovador.pedidos.count == (revisorSeguro ? 0 : 1))
                    #expect(liberado == (revisorSeguro || respostaPessoa == .aprovado))
                }
                // Clique nunca vira molde.
                #expect(memoria.aprovacoes.count == (temMolde ? 1 : 0))

            default: // usarLogin
                #expect(revisor.revisoes.isEmpty)
                if desconfianca {
                    // Sem molde: pergunta sempre e não salva nem apaga molde.
                    #expect(aprovador.pedidos.count == 1)
                    #expect(liberado == (respostaPessoa == .aprovado))
                    #expect(memoria.aprovacoes.count == (temMolde ? 1 : 0))
                } else if temMolde {
                    #expect(aprovador.pedidos.isEmpty)
                    #expect(liberado == true)
                } else {
                    #expect(aprovador.pedidos.count == 1)
                    #expect(liberado == (respostaPessoa == .aprovado))
                    #expect(memoria.aprovacoes.contains(where: { $0.molde == moldeDoLogin }) == (respostaPessoa == .aprovado))
                }
            }
        }
    }

    @Test func loteComPreencherEClicarViraUmCartaoSo() async {
        let aprovador = AprovadorQueAnota(.aprovado)
        let porteiro = Porteiro(politica: politica, aprovador: aprovador, revisor: RevisorFalso(.success(.perguntar("envia"))))
        let contexto = Porteiro.Contexto(conversa: UUID(), titulo: "Formulário", leuPessoal: true)
        let acoes: [Acao] = [
            .preencher(site: "loja.com", campo: "Endereço", texto: "Rua A, 10"),
            .clicar(BotaoNaPagina(rotulo: "Comprar", site: "loja.com")),
        ]
        let liberadas = await porteiro.autorizar(acoes, resumo: "Preencher Endereço e clicar em Comprar", pasta: pasta, contexto: contexto)
        #expect(liberadas == [true, true])
        #expect(aprovador.pedidos.count == 1)
    }

    @Test func controleUsaPrazoDoPedidoERespondeDevolverDesistirEPrazo() async {
        let fila = FilaDeAprovacoes(prazo: .seconds(300))
        let porteiro = Porteiro(politica: politica, aprovador: fila)
        let contexto = Porteiro.Contexto(conversa: UUID(), titulo: "Login", leuPessoal: false)

        // Prazo curto no pedido de controle vence sem esperar os 300s padrão.
        let expirou = await porteiro.passarControle(site: "www.banco.com", motivo: "CAPTCHA", contexto: contexto, prazo: .milliseconds(30))
        #expect(expirou == .semResposta)

        // Devolver e Desistir via FilaDeAprovacoes.
        let ultimoPedido = Caixa<Pedido?>(nil)
        let filaManual = FilaDeAprovacoes(prazo: .seconds(300)) { pedidos in
            ultimoPedido.valor.withLock { $0 = pedidos.last }
        }
        let porteiroManual = Porteiro(politica: politica, aprovador: filaManual)

        async let devolver = porteiroManual.passarControle(site: "www.banco.com", motivo: "SMS", contexto: contexto, prazo: .seconds(600))
        while ultimoPedido.valor.withLock({ $0 }) == nil { await Task.yield() }
        let pedido1 = ultimoPedido.valor.withLock { $0 }!
        #expect(pedido1.tipo == .controle(site: "banco.com") && pedido1.prazo == .seconds(600))
        await filaManual.responder(pedido1.id, .aprovado)
        #expect(await devolver == .aprovado)

        ultimoPedido.valor.withLock { $0 = nil }
        async let desistir = porteiroManual.passarControle(site: "banco.com", motivo: "Pagamento", contexto: contexto)
        while ultimoPedido.valor.withLock({ $0 }) == nil { await Task.yield() }
        let pedido2 = ultimoPedido.valor.withLock { $0 }!
        await filaManual.responder(pedido2.id, .recusado)
        #expect(await desistir == .recusado)
    }

    @Test func esquecerLoginTiraOMolde() async throws {
        let aprovador = AprovadorQueAnota(.aprovado)
        let memoria = AprovacoesFalsas()
        let porteiro = Porteiro(politica: politica, aprovador: aprovador, memoria: memoria)
        let contexto = Porteiro.Contexto(conversa: UUID(), titulo: "Conta", leuPessoal: false)
        let login = Login(nome: "Banco", site: "www.banco.com", email: "eu@x.com")

        #expect(await porteiro.autorizar(.usarLogin(nome: login.nome, site: login.site, email: login.email), pasta: pasta, contexto: contexto))
        #expect(aprovador.pedidos.count == 1)
        #expect(await porteiro.autorizar(.usarLogin(nome: login.nome, site: "banco.com", email: login.email), pasta: pasta, contexto: contexto))
        #expect(aprovador.pedidos.count == 1)

        try await porteiro.esquecer(login: login)
        #expect(await porteiro.autorizar(.usarLogin(nome: login.nome, site: login.site, email: login.email), pasta: pasta, contexto: contexto))
        #expect(aprovador.pedidos.count == 2)
    }
}
