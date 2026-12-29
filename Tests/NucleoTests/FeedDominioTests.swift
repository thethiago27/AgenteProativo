import Foundation
import Testing
@testable import Dominio

@Suite struct FeedDominioTests {
    private static let agora = segundaAs13
    private static func haDias(_ dias: Double) -> Date { agora.addingTimeInterval(-dias * 86_400) }

    // MARK: Itens e Feed

    /// Task 1.2 — Property 1: ida e volta em JSON (Req 7.1).
    @Test func idaEVoltaEmJSON() throws {
        try verificarPropriedade("Property 1: ida e volta em JSON do Feed") { g in
            let item = g.itemDoFeed(agora: Self.agora)
            let itemDeVolta = try JSONDecoder().decode(ItemDoFeed.self, from: JSONEncoder().encode(item))
            #expect(itemDeVolta == item, "semente \(g.semente)")
            let feed = g.feedGerado(agora: Self.agora)
            let feedDeVolta = try JSONDecoder().decode(Feed.self, from: JSONEncoder().encode(feed))
            #expect(feedDeVolta == feed, "semente \(g.semente)")
        }
        // Sem os campos novos, o que falta fica vazio e o Feed, desligado. Um campo que o app não conhece não atrapalha.
        #expect(try JSONDecoder().decode(Feed.self, from: Data("{}".utf8)) == Feed())
        let antigo = try JSONDecoder().decode(Feed.self, from: Data(#"{"itens": [], "tentativas": 1, "deOutraVersao": [1]}"#.utf8))
        #expect(!antigo.ligado && antigo.avisar && antigo.tentativas == 1 && antigo.removidos.isEmpty && antigo.aprendizadoDesde == nil)
    }

    /// Task 1.3 — Property 2: a Reação é um alternador com no máximo uma marca (Req 2.2–2.5).
    @Test func aReacaoEUmAlternador() {
        verificarPropriedade("Property 2: a Reação é um alternador") { g in
            var feed = Feed(itens: g.itensDoFeed(agora: Self.agora, quantidade: 1...6))
            let alvo = g.escolher(feed.itens).id
            let outros = feed.itens.filter { $0.id != alvo }
            for passo in 0..<g.inteiro(em: 1...12) {
                let toque = g.escolher(Reacao.allCases)
                let antes = feed.itens.first { $0.id == alvo }!.reacao
                let quando = Self.agora.addingTimeInterval(Double(passo))
                feed.reagir(toque, em: alvo, agora: quando)
                let item = feed.itens.first { $0.id == alvo }!
                #expect(item.reacao == (antes == toque ? nil : toque), "semente \(g.semente)")
                #expect(item.reagiuEm == (item.reacao == nil ? nil : quando), "semente \(g.semente)")
            }
            #expect(feed.itens.filter { $0.id != alvo } == outros, "semente \(g.semente): mexeu em outro Item")
        }
    }

    /// Task 1.4 — Property 9: os filtros do Feed são uma partição (Req 1.9).
    @Test func osFiltrosSaoUmaParticao() {
        verificarPropriedade("Property 9: os filtros do Feed são uma partição") { g in
            let feed = Feed(itens: g.itensDoFeed(agora: Self.agora))
            let todos = Set(feed.itens.map(\.id))
            let porTipo = [FiltroDoFeed.noticias, .achados, .promocoes].flatMap { feed.visiveis(filtro: $0) }.map(\.id)
            #expect(porTipo.count == todos.count && Set(porTipo) == todos, "semente \(g.semente)")
            #expect(Set(feed.visiveis().map(\.id)) == todos && feed.visiveis().count == todos.count, "semente \(g.semente)")
            #expect(Set(feed.visiveis(filtro: .interessaram)) == Set(feed.itens.filter { $0.reacao == .interessa }), "semente \(g.semente)")
            #expect(feed.novos == feed.itens.count { $0.visto == nil }, "semente \(g.semente)")
            for filtro in FiltroDoFeed.allCases {
                let grupos = feed.grupos(filtro: filtro, fuso: saoPaulo)
                // Os dias não mudam o que aparece nem a ordem: só separam.
                #expect(grupos.flatMap(\.itens) == feed.visiveis(filtro: filtro), "semente \(g.semente)")
                #expect(grupos.map(\.dia) == Set(grupos.map(\.dia)).sorted(by: >), "semente \(g.semente)")
            }
        }
    }

    @Test func doMaisNovoAoMaisAntigoNaOrdemDaCuradoria() {
        func item(_ titulo: String, _ chegou: Date, _ curadoria: UUID) -> ItemDoFeed {
            ItemDoFeed(tipo: .achado, titulo: titulo, resumo: "r", porque: "p", temas: ["t"], link: "https://a.com/\(titulo)", chegou: chegou, curadoria: curadoria)
        }
        let (ontem, hoje) = (UUID(), UUID())
        var feed = Feed()
        // Aceitos em momentos diferentes da sessão, chegam juntos.
        feed.guardar([item("a", Self.haDias(1.1), ontem), item("b", Self.haDias(1.05), ontem)], agora: Self.haDias(1))
        feed.guardar([item("c", Self.haDias(0.1), hoje), item("d", Self.haDias(0.05), hoje)], agora: Self.agora)
        let grupos = feed.grupos(fuso: saoPaulo)
        #expect(grupos.map { $0.itens.map(\.titulo) } == [["c", "d"], ["a", "b"]])
    }

    /// Task 1.5 — Property 11: a poda guarda só o que deve e lembra o que saiu (Req 7.4–7.7).
    @Test func aPodaGuardaSoOQueDeveELembraOQueSaiu() {
        verificarPropriedade("Property 11: a poda guarda só o que deve") { g in
            // Uma em cada dez passa do máximo.
            let cheio = g.inteiro(em: 0...9) == 0
            var feed = g.feedGerado(agora: Self.agora)
            feed.itens = g.itensDoFeed(agora: Self.agora, quantidade: cheio ? 1_100...1_300 : 0...40, dias: 0...(cheio ? 95 : 400))
            let antes = feed
            feed.podar(em: Self.agora)

            func vencido(_ item: ItemDoFeed) -> Bool { item.chegou < Self.haDias(item.reacao == .interessa ? 365 : 90) }
            let ficaram = Set(feed.itens.map(\.id))
            let noPrazo = antes.itens.filter { !vencido($0) }
            #expect(!feed.itens.contains(where: vencido), "semente \(g.semente)")
            #expect(feed.itens == antes.itens.filter { ficaram.contains($0.id) }, "semente \(g.semente): mudou a ordem ou um Item")
            #expect(feed.itens.count == min(noPrazo.count, Feed.maximoDeItens), "semente \(g.semente)")
            let cortados = noPrazo.filter { !ficaram.contains($0.id) }
            for curtido in [false, true] {
                let foram = cortados.filter { ($0.reacao == .interessa) == curtido }, sobraram = feed.itens.filter { ($0.reacao == .interessa) == curtido }
                if let maisNovo = foram.map(\.chegou).max(), let maisAntigo = sobraram.map(\.chegou).min() {
                    #expect(maisNovo <= maisAntigo, "semente \(g.semente): cortou um mais novo")
                }
                if curtido, !foram.isEmpty { #expect(!feed.itens.contains { $0.reacao != .interessa }, "semente \(g.semente)") }
            }

            let sairam = Set(antes.itens.filter { !ficaram.contains($0.id) }.map(\.chaveDoLink))
            #expect(sairam.allSatisfy { feed.removidos[$0] == Self.agora }, "semente \(g.semente)")
            let lembrados = antes.removidos.filter { $0.value >= Self.haDias(180) }
            #expect(feed.removidos.filter { !sairam.contains($0.key) } == lembrados.filter { !sairam.contains($0.key) }, "semente \(g.semente)")
        }
    }

    @Test func ligarSemItensPedeUmaCuradoriaEDesligarMantemTudo() {
        var feed = Feed()
        feed.ligar(true, agora: Self.agora)
        #expect(feed.ligado && feed.pedirAgora && feed.ligadoEm == Self.agora)
        feed.ligar(false, agora: Self.agora)
        #expect(!feed.ligado && !feed.pedirAgora)

        let item = ItemDoFeed(
            tipo: .noticia, titulo: "t", resumo: "r", porque: "p", temas: ["t"], link: "https://a.com/1", chegou: Self.agora, curadoria: UUID(),
            reacao: .interessa, reagiuEm: Self.agora
        )
        feed.guardar([item], agora: Self.agora)
        feed.ligar(true, agora: Self.agora + 60)
        #expect(!feed.pedirAgora && feed.ligadoEm == Self.agora + 60)
        feed.ligar(false, agora: Self.agora + 120)
        #expect(feed.itens == [item])
    }

    @Test func vistoEAbertoGuardamSoAPrimeiraVez() {
        var g = Gerador(semente: 1)
        var feed = Feed(itens: [g.itemDoFeed(agora: Self.agora, sinal: .some(nil)), g.itemDoFeed(agora: Self.agora, sinal: .some(nil))])
        let id = feed.itens[0].id
        for depois in [0.0, 60] {
            feed.verVistos([id], agora: Self.agora + depois)
            feed.abriu(id, agora: Self.agora + depois)
        }
        #expect(feed.itens[0].visto == Self.agora && feed.itens[0].abertoEm == Self.agora)
        #expect(feed.itens[1].visto == nil && feed.novos == 1)
        let conversa = UUID()
        feed.ligarConversa(id, conversa: conversa, agora: Self.agora)
        #expect(feed.itens[0].conversa == conversa && feed.itens[0].conversaEm == Self.agora)
    }

    @Test func oEnderecoDoFeed() throws {
        #expect(LinkDoApp.abrirFeed.absoluteString == "agenteproativo://feed" && LinkDoApp.feed(em: LinkDoApp.abrirFeed))
        #expect(LinkDoApp.conversa(em: LinkDoApp.abrirFeed) == nil && !LinkDoApp.feed(em: LinkDoApp.abrir(UUID())))
        for outro in ["https://feed", "agenteproativo://conversa/feed", "outro://feed"] { #expect(!LinkDoApp.feed(em: try #require(URL(string: outro)))) }
        #expect(TipoDeItem.de(" Notícia ") == .noticia && TipoDeItem.de("PROMOÇÃO") == .promocao && TipoDeItem.de("anúncio") == nil)
    }

    // MARK: Horário

    /// Task 4.1 — Property 10: cada ocorrência do feed roda uma vez, na hora (Req 4.1, 4.2).
    @Test func cadaOcorrenciaDoFeedRodaUmaVezNaHora() {
        verificarPropriedade("Property 10: cada ocorrência do feed roda uma vez") { g in
            let cron = try! ExpressaoCron(g.escolher(["0 9 * * *", "30 7 * * 1-5", "0 */6 * * *", "15 10,20 * * *", "\(g.inteiro(em: 0...59)) \(g.inteiro(em: 0...23)) * * *"]))
            let tolerancia = TimeInterval(g.escolher([1_800, 3 * 3_600, 12 * 3_600]))
            let ligado = Self.agora, fim = ligado.addingTimeInterval(8 * 86_400)
            var passadas: [Date] = [], cursor = ligado
            while cursor < fim {
                cursor += TimeInterval(g.logico(chance: 0.1) ? g.inteiro(em: 20_000...150_000) : g.inteiro(em: 600...9_000))
                passadas.append(cursor)
            }

            var desde = ligado, rodadas: [Date] = []
            for agora in passadas {
                switch AgendaDosMomentos.devida(cron, desde: desde, agora: agora, tolerancia: tolerancia, fuso: saoPaulo) {
                case .rodar(let horario):
                    #expect(horario > ligado && agora >= horario && agora.timeIntervalSince(horario) <= tolerancia, "semente \(g.semente)")
                    rodadas.append(horario)
                    desde = horario
                case .perdida(let horario):
                    #expect(agora.timeIntervalSince(horario) > tolerancia, "semente \(g.semente)")
                    desde = horario
                case nil: break
                }
            }
            #expect(rodadas == Set(rodadas).sorted(), "semente \(g.semente): rodou duas vezes")

            var horario = cron.proxima(depoisDe: ligado, fuso: saoPaulo)
            while let este = horario, este <= fim {
                let seguinte = cron.proxima(depoisDe: este, fuso: saoPaulo)
                // Quando o horário seguinte já chegou, é a vez dele.
                let caiu = passadas.contains { $0 >= este && $0 <= este + tolerancia && $0 < (seguinte ?? .distantFuture) }
                if caiu { #expect(rodadas.contains(este), "semente \(g.semente): não rodou \(este)") }
                horario = seguinte
            }
        }
    }

    // MARK: Interesses

    private static func calcular(_ itens: [ItemDoFeed], desde: Date? = nil) -> InteressesDoFeed {
        InteressesDoFeed.calcular(itens, desde: desde, agora: agora, fuso: saoPaulo)
    }

    /// Task 2.2 — Property 3: o interesse acompanha os Sinais (Req 3.1–3.6, 3.10).
    @Test func oInteresseAcompanhaOsSinais() {
        verificarPropriedade("Property 3: o interesse acompanha os Sinais") { g in
            let historico = g.itensDoFeed(agora: Self.agora)
            let base = Self.calcular(historico)
            let tema = g.escolher(Gerador.temasDoFeed), tipo = g.escolher(TipoDeItem.allCases)
            for (chave, valor) in [(tema, base.interesse(tema: tema)), (tipo.titulo, base.interesse(tipo: tipo))] {
                #expect((0...1).contains(valor), "semente \(g.semente): \(chave)")
            }

            // 1 e 2. Um positivo não baixa, um negativo não sobe.
            for sinal in SinalDoFeed.allCases {
                let com = Self.calcular(historico + [g.itemDoFeed(agora: Self.agora, dias: 4...80, temas: [tema], tipo: tipo, sinal: .some(sinal))])
                let (doTema, doTipo) = (com.interesse(tema: tema) - base.interesse(tema: tema), com.interesse(tipo: tipo) - base.interesse(tipo: tipo))
                #expect(sinal.ehPositivo ? doTema >= 0 && doTipo >= 0 : doTema <= 0 && doTipo <= 0, "semente \(g.semente): \(sinal)")
            }

            // 3. Outro Tema e outro Tipo não mudam o alvo.
            let outroTema = g.escolher(Gerador.temasDoFeed.filter { ChavesDoTema.de($0) != ChavesDoTema.de(tema) })
            let outroTipo = g.escolher(TipoDeItem.allCases.filter { $0 != tipo })
            let comOutro = Self.calcular(historico + [g.itemDoFeed(agora: Self.agora, temas: [outroTema], tipo: outroTipo)])
            #expect(comOutro.interesse(tema: tema) == base.interesse(tema: tema) && comOutro.interesse(tipo: tipo) == base.interesse(tipo: tipo), "semente \(g.semente)")

            // 4. O mesmo Sinal, mais antigo, afasta menos de 0,5.
            let sinal = g.escolher(SinalDoFeed.allCases), dias = g.inteiro(em: 4...40)
            func forca(_ dias: Int, _ g: inout Gerador) -> (Double, Double) {
                let so = Self.calcular([g.itemDoFeed(agora: Self.agora, dias: dias...dias, temas: [tema], tipo: tipo, sinal: .some(sinal))])
                return (abs(so.interesse(tema: tema) - 0.5), abs(so.interesse(tipo: tipo) - 0.5))
            }
            let nova = forca(dias, &g), antiga = forca(dias + g.inteiro(em: 1...45), &g)
            #expect(nova.0 > 0 && antiga.0 <= nova.0 && antiga.1 <= nova.1, "semente \(g.semente)")

            // 5. As grafias do mesmo Tema contam juntas.
            let mesmaGrafia = historico.map { item in
                var temas = item.temas
                for i in temas.indices where ChavesDoTema.de(temas[i]) == ChavesDoTema.de(tema) { temas[i] = tema }
                return ItemDoFeed(
                    id: item.id, tipo: item.tipo, titulo: item.titulo, resumo: item.resumo, porque: item.porque, temas: temas, link: item.link,
                    chegou: item.chegou, curadoria: item.curadoria, visto: item.visto, reacao: item.reacao, reagiuEm: item.reagiuEm,
                    abertoEm: item.abertoEm, conversa: item.conversa, conversaEm: item.conversaEm
                )
            }
            #expect(Self.calcular(mesmaGrafia).interesse(tema: tema) == base.interesse(tema: tema), "semente \(g.semente)")

            // 6. Esquecer é contar só o que chegou depois.
            let corte = Self.haDias(Double(g.inteiro(em: 1...80)))
            #expect(Self.calcular(historico, desde: corte) == Self.calcular(historico.filter { $0.chegou > corte }), "semente \(g.semente)")
        }
    }

    /// Task 2.3 — Property 4: o silêncio de um Tema segue a regra (Req 3.7).
    @Test func oSilencioDeUmTemaSegueARegra() {
        var silenciou = 0
        verificarPropriedade("Property 4: o silêncio de um Tema segue a regra") { g in
            var itens = g.itensDoFeed(agora: Self.agora, dias: 0...45)
            // Um Tema só deste teste: nos outros, quase sempre há um Sinal positivo.
            for _ in 0..<g.inteiro(em: 0...7) {
                itens.append(g.itemDoFeed(agora: Self.agora, dias: 0...45, temas: [g.escolher(["Óperas", "operas"])], sinal: .some(.naoInteressa)))
            }
            if g.logico(chance: 0.3) { itens.append(g.itemDoFeed(agora: Self.agora, dias: 0...45, temas: ["óperas"])) }
            let interesses = Self.calcular(itens)
            for chave in ChavesDoTema.chaves(Gerador.temasDoFeed + ["Óperas"]) {
                let doTema = itens.filter { ChavesDoTema.chaves($0.temas).contains(chave) && $0.chegou >= Self.haDias(30) }
                let recusas = doTema.filter { $0.reacao == .naoInteressa }
                let positivo = doTema.contains { $0.reacao == .interessa || ($0.reacao == nil && ($0.abertoEm != nil || $0.conversaEm != nil)) }
                let ate = recusas.count >= 3 && !positivo ? recusas.compactMap(\.reagiuEm).max()!.addingTimeInterval(30 * 86_400) : nil
                let esperado = ate.flatMap { Self.agora < $0 ? $0 : nil }
                #expect(interesses.silenciado(tema: chave) == esperado, "semente \(g.semente): \(chave)")
                if esperado != nil { silenciou += 1 }
            }
        }
        #expect(silenciou > 10)
    }

    @Test func soOSinalMaisForteVale() {
        func item(visto: Double? = nil, _ mudar: (inout ItemDoFeed) -> Void = { _ in }) -> SinalDoFeed? {
            var item = ItemDoFeed(
                tipo: .achado, titulo: "t", resumo: "r", porque: "p", temas: ["t"], link: "https://a.com/1", chegou: Self.haDias(10), curadoria: UUID(),
                visto: visto.map(Self.haDias)
            )
            mudar(&item)
            return InteressesDoFeed.sinal(de: item, em: Self.agora)
        }
        #expect(item() == nil && item(visto: 3) == nil && item(visto: 3.1) == .ignorado)
        #expect(item(visto: 9) { $0.abertoEm = Self.agora } == .abriu)
        #expect(item { $0.abertoEm = Self.agora; $0.conversaEm = Self.agora } == .conversou)
        #expect(item { $0.conversaEm = Self.agora; $0.reacao = .naoInteressa } == .naoInteressa)
        #expect(item { $0.abertoEm = Self.agora; $0.reacao = .interessa } == .interessa)
        let pesos = [SinalDoFeed.interessa, .conversou, .abriu].map(\.peso)
        #expect(pesos == pesos.sorted(by: >) && SinalDoFeed.allCases.allSatisfy { $0 == .ignorado || abs($0.peso) > abs(SinalDoFeed.ignorado.peso) })
    }

    @Test func osMotivosEOPedidoDizemOQueAprendeu() {
        func item(_ tema: String, _ reacao: Reacao, tipo: TipoDeItem = .noticia, dias: Double = 1) -> ItemDoFeed {
            ItemDoFeed(
                tipo: tipo, titulo: tema, resumo: "r", porque: "p", temas: [tema], link: "https://a.com/\(tema)", chegou: Self.haDias(dias),
                curadoria: UUID(), reacao: reacao, reagiuEm: Self.haDias(dias)
            )
        }
        let interesses = Self.calcular([
            item("swift", .interessa, dias: 3), item("Swift", .interessa), item("Futebol", .naoInteressa, tipo: .achado),
            item("Carros", .naoInteressa, tipo: .promocao), item("Carros", .naoInteressa, tipo: .promocao), item("Carros", .naoInteressa, tipo: .promocao),
        ])
        #expect(interesses.temasEmAlta == ["Swift"] && interesses.temasComPoucoInteresse == ["Futebol"])
        #expect(interesses.silenciados == ["carros": Self.haDias(-29)])
        #expect(interesses.tiposEmAlta == [.noticia] && interesses.tiposBaixos == [.achado, .promocao])
        #expect(interesses.motivos == [
            "Mais de \"Swift\": 2 Me interessa.", "Menos de \"Futebol\": 1 Não me interessa.",
            "Nada de \"Carros\" até 26/01/2027: 3 Não me interessa, e nada a favor nos últimos 30 dias.",
            "Mais itens do tipo Notícia: 2 Me interessa.", "Menos itens do tipo Achado: 1 Não me interessa.",
            "Menos itens do tipo Promoção: 3 Não me interessa.",
        ])
        #expect(interesses.paraOPrompt == """
            Temas em alta: Swift.
            Temas com pouco interesse: Futebol.
            Temas silenciados, que não entram: Carros (até 26/01/2027).
            Tipos em alta: Notícia.
            Tipos com pouco interesse: Achado, Promoção.
            """)
        let vazio = Self.calcular([])
        #expect(vazio.paraOPrompt.isEmpty && vazio.motivos.isEmpty && vazio.interesse(tema: "Swift") == 0.5)
    }

    // MARK: Triagem

    /// Task 3.2 — Property 5: todo Item aceito é limpo e cabe (Req 6.1–6.5).
    @Test func todoItemAceitoELimpoECabe() {
        var aceitos = 0
        verificarPropriedade("Property 5: todo Item aceito é limpo e cabe") { g in
            let links = (0..<12).map { _ in g.linkDoFeed() }
            let abertas = Dictionary(links.map { (chave($0), Self.agora) }, uniquingKeysWith: { um, _ in um })
            let porVez = g.inteiro(em: 1...10)
            var triagem = TriagemDoFeed(.init(itensPorVez: porVez, abertas: abertas))
            for _ in 0..<30 {
                let proposta = g.propostaDeItem(links: links)
                let antes = triagem.aceitos
                guard case .success(let item) = triagem.aceitar(proposta, agora: Self.agora) else {
                    #expect(triagem.aceitos == antes, "semente \(g.semente): a recusa mudou algo")
                    continue
                }
                aceitos += 1
                #expect(triagem.aceitos == antes + [item], "semente \(g.semente)")
                for campo in [item.titulo, item.resumo, item.porque, item.preco ?? "-"] + item.temas {
                    #expect(!campo.isEmpty && Links.soSite(campo) == campo && Segredos.ocultar(campo) == campo, "semente \(g.semente): \(campo)")
                    #expect(DocumentoMarkdown.removerMarcasDeBloco(campo) == campo, "semente \(g.semente): \(campo)")
                }
                #expect(([item.titulo, item.porque, item.preco ?? ""] + item.temas).allSatisfy { !$0.contains(where: \.isNewline) }, "semente \(g.semente)")
                #expect(item.titulo.count <= 120 && item.resumo.count <= 300 && item.porque.count <= 200, "semente \(g.semente)")
                #expect((1...3).contains(item.temas.count) && item.temas.allSatisfy { $0.count <= 40 }, "semente \(g.semente)")
                #expect((item.preco == nil || item.tipo == .promocao) && (item.preco ?? "").count <= 40, "semente \(g.semente)")
                #expect((item.lidoEm != nil) == (item.tipo == .promocao), "semente \(g.semente)")
                #expect(item.link.hasPrefix("https://") && !item.link.contains("#"), "semente \(g.semente)")
            }
            #expect(triagem.aceitos.count <= porVez, "semente \(g.semente)")
        }
        #expect(aceitos > 100)
    }

    private func chave(_ link: String) -> String { try! EnderecoDaWeb(link).chave }

    /// Uma proposta que só pode ser recusada pelo que o teste mudar.
    private func proposta(_ link: String, _ titulo: String, tipo: TipoDeItem = .achado, temas: [String] = ["Swift"]) -> PropostaDeItem {
        PropostaDeItem(tipo: tipo.rawValue, titulo: titulo, resumo: "Um resumo.\n\nO contexto.", porque: "Porque sim.", temas: temas, link: link)
    }

    /// Task 3.3 — Property 6: o Link veio de uma página vista (Req 6.6–6.8).
    @Test func oLinkVeioDeUmaPaginaVista() {
        var vezes: [Bool: Int] = [:]
        verificarPropriedade("Property 6: o Link veio de uma página vista") { g in
            let links = (0..<8).map { "https://site\($0).com/pagina/\(g.inteiro(em: 1...999))" }
            var contexto = TriagemDoFeed.Contexto(itensPorVez: 10)
            for link in links {
                if g.logico(chance: 0.6) { contexto.vistos.insert(chave(link)) }
                if g.logico(chance: 0.4) { contexto.abertas[chave(link)] = Self.agora - 60 }
                if g.logico(chance: 0.2) { contexto.suspeitos.insert(chave(link)) }
            }
            for (posicao, link) in links.enumerated() {
                let tipo = g.escolher(TipoDeItem.allCases), qual = chave(link)
                var triagem = TriagemDoFeed(contexto)
                let resultado = triagem.aceitar(proposta(g.variante(link), "Título \(posicao)", tipo: tipo), agora: Self.agora)
                let aberta = contexto.abertas[qual] != nil
                let esperada: TriagemDoFeed.Recusa? = if !aberta && !contexto.vistos.contains(qual) { .linkNaoVisto }
                    else if tipo == .promocao && !aberta { .promocaoSemPagina }
                    else if contexto.suspeitos.contains(qual) { .linkSuspeito }
                    else if tipo == .noticia && !aberta { .noticiaSemPagina }
                    else { nil }
                switch resultado {
                case .success(let item):
                    #expect(esperada == nil && item.chaveDoLink == qual, "semente \(g.semente): \(link)")
                    #expect(item.lidoEm == (tipo == .promocao ? Self.agora - 60 : nil), "semente \(g.semente)")
                case .failure(let recusa):
                    #expect(recusa == esperada && !recusa.description.isEmpty, "semente \(g.semente): \(link)")
                }
                vezes[esperada == nil, default: 0] += 1
            }
        }
        #expect(vezes.values.allSatisfy { $0 > 100 } && vezes.count == 2)
    }

    @Test(arguments: ["http://localhost:8080/x", "https://192.168.0.1/a", "ftp://a.com/x", "https://eu:senha@a.com/x", "não é um endereço"])
    func oLinkPassaPelasTravasDeEndereco(_ link: String) {
        var triagem = TriagemDoFeed(.init(itensPorVez: 5))
        guard case .failure(.endereco) = triagem.aceitar(proposta(link, "T"), agora: Self.agora) else { Issue.record("devia recusar \(link)"); return }
    }

    /// Task 3.4 — Property 7: a Curadoria não repete nem amontoa (Req 6.9, 6.10, 6.12).
    @Test func aCuradoriaNaoRepeteNemAmontoa() {
        verificarPropriedade("Property 7: a Curadoria não repete nem amontoa") { g in
            // Poucos links, títulos e Temas, para que se repitam.
            let links = (1...14).map { "https://site.com/\($0)" }
            let titulos = ["Olá, mundo!", "ola mundo", "OLÁ  MUNDO", "Swift 7", "Swift-7?", "Café & cia", "Trilha nova", "Outra", "Mais uma", "E outra"]
            let temas = ["Swift", "swift ", "Corrida", "Café", "cafe"]
            var feed = Feed(itens: (0..<3).map { _ in
                ItemDoFeed(
                    tipo: .achado, titulo: g.escolher(titulos), resumo: "r", porque: "p", temas: ["x"], link: g.escolher(links),
                    chegou: Self.haDias(Double(g.escolher([1, 29, 31, 80]))), curadoria: UUID()
                )
            })
            for _ in 0..<2 { feed.removidos[chave(g.escolher(links))] = Self.haDias(Double(g.escolher([10, 179, 181]))) }
            var contexto = TriagemDoFeed.Contexto(feed, interesses: Self.calcular(feed.itens), itensPorVez: 10, agora: Self.agora)
            contexto.vistos = Set(links.map(chave))
            var triagem = TriagemDoFeed(contexto)

            for _ in 0..<25 {
                let (link, titulo, tema) = (g.escolher(links), g.escolher(titulos), g.escolher(temas))
                let antes = triagem.aceitos
                let normalizado = ItemDoFeed.normalizar(titulo)
                let linkRepetido = feed.itens.contains { $0.chaveDoLink == chave(link) } || antes.contains { $0.chaveDoLink == chave(link) }
                    || (feed.removidos[chave(link)].map { $0 >= Self.haDias(180) } ?? false)
                let tituloRepetido = feed.itens.contains { $0.chegou >= Self.haDias(30) && $0.tituloNormalizado == normalizado }
                    || antes.contains { $0.tituloNormalizado == normalizado }
                let temaCheio = antes.count { ChavesDoTema.de($0.temas[0]) == ChavesDoTema.de(tema) } == 2
                let resultado = triagem.aceitar(proposta(g.variante(link), titulo, temas: [tema, "Geral"]), agora: Self.agora)
                let esperada: TriagemDoFeed.Recusa? = antes.count == 10 ? .cheio(10) : linkRepetido ? .linkRepetido : tituloRepetido ? .tituloRepetido
                    : temaCheio ? .temaCheio(tema.trimmingCharacters(in: .whitespaces)) : nil
                switch resultado {
                case .success: #expect(esperada == nil, "semente \(g.semente): \(link) \(titulo) \(tema)")
                case .failure(let recusa): #expect(recusa == esperada, "semente \(g.semente): \(link) \(titulo) \(tema)")
                }
            }
            #expect(Set(triagem.aceitos.map(\.chaveDoLink)).count == triagem.aceitos.count, "semente \(g.semente)")
            #expect(Set(triagem.aceitos.map(\.tituloNormalizado)).count == triagem.aceitos.count, "semente \(g.semente)")
        }
    }

    /// Task 3.5 — Property 8: o Tema silenciado não entra (Req 6.11).
    @Test func oTemaSilenciadoNaoEntra() {
        var recusados = 0
        verificarPropriedade("Property 8: o Tema silenciado não entra") { g in
            let silenciados = ChavesDoTema.chaves(Gerador.temasDoFeed.filter { _ in g.logico(chance: 0.25) })
            for posicao in 0..<6 {
                let link = "https://site.com/\(posicao)"
                var temas = [g.escolher(Gerador.temasDoFeed)]
                for tema in Gerador.temasDoFeed.shuffled(using: &g.rng) where temas.count < 3 && !ChavesDoTema.chaves(temas).contains(ChavesDoTema.de(tema)) {
                    temas.append(tema)
                }
                var triagem = TriagemDoFeed(.init(itensPorVez: 5, silenciados: silenciados, vistos: [chave(link)]))
                let resultado = triagem.aceitar(proposta(link, "Título \(posicao)", temas: temas), agora: Self.agora)
                let silenciado = !ChavesDoTema.chaves(temas).isDisjoint(with: silenciados)
                switch resultado {
                case .success: #expect(!silenciado, "semente \(g.semente): \(temas)")
                case .failure(let recusa):
                    guard case .temaSilenciado = recusa, silenciado else { Issue.record("semente \(g.semente): \(recusa)"); continue }
                    recusados += 1
                }
            }
        }
        #expect(recusados > 50)
    }

    /// Uma notícia tem o mesmo limite dos outros tipos.
    @Test(arguments: TipoDeItem.allCases)
    func oResumoEhCurtoEmTodosOsTipos(_ tipo: TipoDeItem) throws {
        var triagem = TriagemDoFeed(.init(itensPorVez: 1, abertas: ["a.com/1": Self.agora]))
        var pedido = proposta("https://a.com/1", "Título", tipo: tipo)
        pedido.resumo = String(repeating: "a", count: 301)
        #expect(triagem.aceitar(pedido, agora: Self.agora) == .failure(.longo("o resumo", 300)))
        pedido.resumo.removeLast()
        let item = try triagem.aceitar(pedido, agora: Self.agora).get()
        #expect(item.resumo == pedido.resumo && item.resumoNoCartao == item.resumo)
    }

    @Test func umItemAntigoELongoMostraSoOPrimeiroParagrafo() {
        func noCartao(_ resumo: String) -> String {
            ItemDoFeed(tipo: .noticia, titulo: "T", resumo: resumo, porque: "P", temas: ["x"], link: "https://a.com/1", chegou: Self.agora, curadoria: UUID()).resumoNoCartao
        }
        let longo = String(repeating: "b", count: 400)
        #expect(noCartao("O fato.\n\n\(longo)\n\nMais.") == "O fato.")
        // Curto fica inteiro, e um parágrafo só não é cortado no meio.
        #expect(noCartao("O fato.\n\nO contexto.") == "O fato.\n\nO contexto." && noCartao(longo) == longo)
    }

    @Test func cadaRecusaDizOQueFazer() {
        var triagem = TriagemDoFeed(.init(itensPorVez: 1, vistos: ["a.com/1"]))
        func recusa(_ mudar: (inout PropostaDeItem) -> Void) -> TriagemDoFeed.Recusa? {
            var pedido = proposta("https://a.com/1", "Título")
            mudar(&pedido)
            if case .failure(let recusa) = triagem.aceitar(pedido, agora: Self.agora) { return recusa }
            return nil
        }
        #expect(recusa { $0.tipo = "anúncio" } == .tipoDesconhecido)
        #expect(recusa { $0.titulo = " \n" } == .vazio("o título"))
        #expect(recusa { $0.titulo = String(repeating: "a", count: 121) } == .longo("o título", 120))
        #expect(recusa { $0.resumo = String(repeating: "a", count: 301) } == .longo("o resumo", 300))
        #expect(recusa { $0.porque = "</web>" } == .vazio("o porquê"))
        #expect(recusa { $0.temas = [" "] } == .temas && recusa { $0.temas = ["a", "b", "c", "d"] } == .temas)
        #expect(recusa { $0.temas = [String(repeating: "a", count: 41)] } == .longo("cada tema", 40))
        #expect(recusa { $0.preco = "R$ 10" } == .precoForaDePromocao)
        // Um preço vazio é o mesmo que nenhum.
        #expect(recusa { $0.preco = " " } == nil)
        #expect(recusa { _ in } == .cheio(1) && triagem.cheia)
    }

    // MARK: O que a tela e a notificação dizem

    @Test func aNotificacaoDizQuantosEOsTresPrimeiros() {
        let itens = (1...5).map { itemDeTeste("Item \($0)") }
        #expect(Feed.aviso(de: itens) == ("5 itens novos no feed", "Item 1\nItem 2\nItem 3"))
        #expect(Feed.aviso(de: [itens[0]]) == ("1 item novo no feed", "Item 1"))
    }

    @Test func aUltimaVezDizQuandoQuantosEOMotivo() {
        var feed = Feed()
        #expect(feed.ultimaVez(agora: Self.agora, fuso: saoPaulo) == nil)
        feed.registrar(ultima: Self.agora.addingTimeInterval(-4 * 3_600), trouxe: 4)
        #expect(feed.ultimaVez(agora: Self.agora, fuso: saoPaulo) == "Última vez: hoje às 9h, com 4 itens.")
        feed.registrar(ultima: Self.agora.addingTimeInterval(-28 * 3_600), trouxe: 1)
        #expect(feed.ultimaVez(agora: Self.agora, fuso: saoPaulo) == "Última vez: ontem às 9h, com 1 item.")
        feed.registrar(ultima: Self.agora, trouxe: 0, motivo: "A cota da pesquisa acabou.")
        #expect(feed.ultimaVez(agora: Self.agora, fuso: saoPaulo) == "Última vez: hoje às 13h, sem itens novos. A cota da pesquisa acabou.")
    }
}
