import Aplicacao
#if canImport(AppKit)
import AppKit
#endif
import Darwin
import Dominio
import Foundation

/// Aplica as preferências obrigatórias do Perfil do assistente em `Default/Preferences`, preservando o resto que o Chrome escreveu.
public enum PreferenciasDoPerfil {
    static var obrigatorias: [String: Any] {
        [
            "credentials_enable_service": false,
            "profile": [
                "name": "Assistente",
                "password_manager_enabled": false,
                "default_content_setting_values": [
                    "notifications": 2,
                    "geolocation": 2,
                    "media_stream_camera": 2,
                    "media_stream_mic": 2,
                ],
            ],
            "autofill": [
                "profile_enabled": false,
                "credit_card_enabled": false,
            ],
            "signin": [
                "allowed": false,
            ],
            "browser": [
                "has_seen_welcome_page": true,
            ],
        ]
    }

    public static func aplicar(_ dados: Data?) -> Data {
        let base: [String: Any]
        if let dados, !dados.isEmpty,
           let obj = try? JSONSerialization.jsonObject(with: dados) as? [String: Any] {
            base = obj
        } else {
            base = [:]
        }
        let mesclado = mesclar(base, com: obrigatorias)
        return (try? JSONSerialization.data(withJSONObject: mesclado, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    private static func mesclar(_ base: [String: Any], com extras: [String: Any]) -> [String: Any] {
        var resultado = base
        for (chave, valor) in extras {
            if let dictNovo = valor as? [String: Any], let dictAtual = resultado[chave] as? [String: Any] {
                resultado[chave] = mesclar(dictAtual, com: dictNovo)
            } else {
                resultado[chave] = valor
            }
        }
        return resultado
    }
}

/// Resposta sintética para o `servir` de testes de integração (sem rede real).
public struct RespostaServida: Sendable {
    public let status: Int
    public let headers: [(String, String)]
    public let corpo: Data

    public init(status: Int = 200, headers: [(String, String)] = [("Content-Type", "text/html; charset=utf-8")], corpo: Data) {
        self.status = status
        self.headers = headers
        self.corpo = corpo
    }

    public init(html: String, status: Int = 200, headers: [(String, String)] = [("Content-Type", "text/html; charset=utf-8")]) {
        self.init(status: status, headers: headers, corpo: Data(html.utf8))
    }
}

/// Controla uma instância própria do Google Chrome via `--remote-debugging-pipe` (descritores 3 e 4).
public actor ChromePorPipe: ControleDoChrome {
    public typealias ResolvedorDNS = @Sendable (String) async -> [String]
    public typealias ServidorDeTeste = @Sendable (URL) -> RespostaServida?

    private struct EstadoSessao {
        let targetId: String
        let tipo: String // "page" ou "iframe"
        var abaPai: AbaDoChrome
        var mainFrameId: String?
    }

    private let executavelCustomizado: URL?
    private let pasta: URL
    private let headless: Bool
    private let resolver: ResolvedorDNS
    private let servir: ServidorDeTeste?
    private let prazoCDP: Duration

    private var processo: ProcessoComPipe?
    private var conexao: ConexaoCDP?
    private var jaAbriuAntes = false
    private var reabertoPendente = false

    /// Sessão CDP -> metadados do target.
    private var sessoes: [String: EstadoSessao] = [:]
    /// Sessões já com `Fetch.enable`, `Page.enable`, `DOM.enable` concluídos.
    private var sessoesProntas: Set<String> = []
    /// Configuração em andamento por aba, para `navegar`/`abrirAba` nunca rodarem antes do `Fetch.enable`.
    private var configurandoAba: [AbaDoChrome: Task<Void, Never>] = [:]
    /// Aba (targetId da página) -> sessionId principal da página.
    private var sessaoDaAba: [AbaDoChrome: String] = [:]
    /// Abas que já foram entregues ao Piloto (para distinguir `about:blank` inicial e detectar popups).
    private var abasConhecidas: Set<AbaDoChrome> = []
    /// Primeira aba `about:blank` aberta junto com o Chrome, disponível para reaproveitar no primeiro `abrirAba`.
    private var abaInicialLivre: AbaDoChrome?
    /// Abas que estão sendo criadas pelo próprio `abrirAba()`, para não disparar `.abaNova`.
    private var criandoAbaInterna = false

    /// Cache DNS (60s) para `Fetch.requestPaused`.
    private var cacheDNS: [String: (ips: [String], ate: ContinuousClock.Instant)] = [:]
    /// Última página principal barrada no `Fetch`, por aba.
    private var barradaPorAba: [AbaDoChrome: Navegacao.Barrada] = [:]
    /// Diálogos e arquivos barrados durante uma ação.
    private var dialogoRecente: [AbaDoChrome: Efeito.Dialogo] = [:]
    private var arquivoBarradoRecente: Set<AbaDoChrome> = []
    /// Até quando uma confirmação JS é aceita nesta aba (5s após clique aprovado em Cartão).
    private var confirmarAte: [AbaDoChrome: ContinuousClock.Instant] = [:]
    /// Esperas de fim de navegação (`Page.loadEventFired` / `Page.frameStoppedLoading`).
    private var esperaDeCarga: [AbaDoChrome: [CheckedContinuation<Void, Never>]] = [:]
    /// Última atividade de frame/DOM por aba, para `esperarEstabilizar`.
    private var ultimaMudanca: [AbaDoChrome: ContinuousClock.Instant] = [:]

    public nonisolated let eventos: AsyncStream<EventoDoChrome>
    private let produtorEventos: AsyncStream<EventoDoChrome>.Continuation

    public init(
        pasta: URL = Configuracao.pasta.appendingPathComponent("navegador"),
        executavel: URL? = nil,
        headless: Bool = false,
        prazoCDP: Duration = .seconds(15),
        resolver: @escaping ResolvedorDNS = Piloto.resolverSistema,
        servir: ServidorDeTeste? = nil
    ) {
        self.pasta = pasta
        self.executavelCustomizado = executavel
        self.headless = headless
        self.prazoCDP = prazoCDP
        self.resolver = resolver
        self.servir = servir
        (eventos, produtorEventos) = AsyncStream.makeStream()
    }

    public nonisolated var instalado: Bool {
        (executavelCustomizado ?? Programas.chrome()) != nil
    }

    /// PID do Chrome em execução (para verificação em testes).
    public var pidAtual: pid_t? { processo?.pid }

    // MARK: ControleDoChrome — Ciclo de vida e abas

    public func abrirAba() async throws -> (aba: AbaDoChrome, reaberto: Bool) {
        let conexao = try await garantirConectado()
        let reaberto = reabertoPendente
        reabertoPendente = false

        if let livre = abaInicialLivre, sessaoDaAba[livre] != nil {
            abaInicialLivre = nil
            abasConhecidas.insert(livre)
            return (livre, reaberto)
        }

        criandoAbaInterna = true
        defer { criandoAbaInterna = false }
        let resposta = try await conexao.pedir("Target.createTarget", ["url": "about:blank"])
        guard let targetId = resposta["targetId"].comoTexto, !targetId.isEmpty else {
            throw ErroCDP(codigo: -3, mensagem: "O Chrome não devolveu a aba criada.")
        }
        let aba = AbaDoChrome(id: targetId)
        abasConhecidas.insert(aba)
        try await garantirSessaoDaAba(aba, conexao: conexao)
        return (aba, reaberto)
    }

    public func fecharAba(_ aba: AbaDoChrome) async {
        abasConhecidas.remove(aba)
        if abaInicialLivre == aba { abaInicialLivre = nil }
        guard let conexao else { return }
        _ = try? await conexao.pedir("Target.closeTarget", ["targetId": .texto(aba.id)])
        sessaoDaAba[aba] = nil
    }

    public func trazerParaFrente(_ aba: AbaDoChrome) async {
        if let conexao, let sessao = sessaoDaAba[aba] {
            _ = try? await conexao.pedir("Page.bringToFront", [:], sessao: sessao)
        }
        #if canImport(AppKit)
        if let pid = processo?.pid {
            _ = await MainActor.run {
                NSRunningApplication(processIdentifier: pid)?.activate(options: [])
            }
        }
        #endif
    }

    public func encerrar() async {
        if let conexao {
            _ = try? await conexao.pedir("Browser.close", [:], prazo: .seconds(3))
            await conexao.encerrar()
        }
        if let proc = processo {
            let limite = ContinuousClock.now + .seconds(5)
            while proc.emExecucao && ContinuousClock.now < limite {
                try? await Task.sleep(for: .milliseconds(50))
            }
            if proc.emExecucao {
                proc.encerrar()
                try? await Task.sleep(for: .milliseconds(300))
                if proc.emExecucao { proc.matar() }
            }
        }
        limparEstadoDeConexao(emitirFechou: false)
    }

    // MARK: Navegar e endereço

    public func navegar(_ aba: AbaDoChrome, para url: URL, prazo: Duration) async throws -> Navegacao {
        let conexao = try await garantirConectado()
        let sessao = try await garantirSessaoDaAba(aba, conexao: conexao)
        barradaPorAba[aba] = nil
        dialogoRecente[aba] = nil
        arquivoBarradoRecente.remove(aba)

        let espera = Task { await self.aguardarCarga(da: aba, prazo: prazo) }
        let resultado: JSON
        do {
            resultado = try await conexao.pedir("Page.navigate", ["url": .texto(url.absoluteString)], sessao: sessao)
        } catch {
            espera.cancel()
            throw error
        }

        if let erro = resultado["errorText"].comoTexto, !erro.isEmpty {
            espera.cancel()
            if let barrada = barradaPorAba.removeValue(forKey: aba) {
                let atual = (try? await endereco(aba)) ?? url
                return Navegacao(endereco: atual, carregouNoPrazo: true, barrada: barrada)
            }
            // Se o erro for ERR_BLOCKED_BY_CLIENT mas o barrada acabou de chegar, dá uma breve janela.
            if erro.contains("ERR_BLOCKED_BY_CLIENT") {
                try? await Task.sleep(for: .milliseconds(50))
                if let barrada = barradaPorAba.removeValue(forKey: aba) {
                    let atual = (try? await endereco(aba)) ?? url
                    return Navegacao(endereco: atual, carregouNoPrazo: true, barrada: barrada)
                }
            }
            throw FalhaNaWeb("Não consegui abrir a página (\(erro)).")
        }

        let carregou = await espera.value
        if let barrada = barradaPorAba.removeValue(forKey: aba) {
            let atual = (try? await endereco(aba)) ?? url
            return Navegacao(endereco: atual, carregouNoPrazo: true, barrada: barrada)
        }

        // Pequena estabilização após o evento de carga.
        if carregou {
            await esperarEstabilizar(aba, maximo: .milliseconds(600))
        }
        let final = (try? await endereco(aba)) ?? url
        return Navegacao(endereco: final, carregouNoPrazo: carregou, barrada: nil)
    }

    public func endereco(_ aba: AbaDoChrome) async throws -> URL {
        let conexao = try await garantirConectado()
        let sessao = try await garantirSessaoDaAba(aba, conexao: conexao)
        let arvore = try await conexao.pedir("Page.getFrameTree", [:], sessao: sessao)
        let texto = arvore["frameTree"]["frame"]["url"].comoTexto ?? "about:blank"
        return URL(string: texto) ?? URL(string: "about:blank")!
    }

    // MARK: Task 10.2 — Retratar a página

    public func retratar(_ aba: AbaDoChrome) async throws -> RetratoDaPagina {
        let conexao = try await garantirConectado()
        let sessaoPrincipal = try await garantirSessaoDaAba(aba, conexao: conexao)

        let arvore = try await conexao.pedir("Page.getFrameTree", [:], sessao: sessaoPrincipal)
        let quadroPrincipal = arvore["frameTree"]["frame"]
        let urlPrincipal = quadroPrincipal["url"].comoTexto ?? "about:blank"
        let mainFrameId = quadroPrincipal["id"].comoTexto

        let tituloRes = try? await conexao.pedir(
            "Runtime.evaluate",
            ["expression": "document.title || ''", "returnByValue": true],
            sessao: sessaoPrincipal
        )
        let tituloTexto = tituloRes?["result"]["value"].comoTexto?.trimmingCharacters(in: .whitespacesAndNewlines)
        let titulo = (tituloTexto?.isEmpty == false) ? tituloTexto : nil

        // Captura snapshot de cada sessão pertencente a esta aba (principal + OOPIFs).
        let sessoesDaAba = [sessaoPrincipal] + sessoes.compactMap { sid, info -> String? in
            sid != sessaoPrincipal && info.abaPai == aba ? sid : nil
        }

        var blocos: [RetratoDaPagina.Bloco] = []
        var quadrosVisitados: Set<String> = []
        for sessao in sessoesDaAba {
            let novos = try await retratarSessao(
                sessao,
                conexao: conexao,
                framePrincipal: sessao == sessaoPrincipal ? mainFrameId : nil,
                quadrosVisitados: &quadrosVisitados
            )
            blocos.append(contentsOf: novos)
        }

        return RetratoDaPagina(endereco: urlPrincipal, titulo: titulo, blocos: blocos)
    }

    struct InfoNoDOM {
        let marca: String
        let tipoInput: String?
        let href: String?
        let autocomplete: String?
        let editavel: Bool
        let clicavel: Bool
        let desativado: Bool
        let marcado: Bool
        let valor: String?
        let opcoes: [String]
        let formulario: Int?
        let rotuloDOM: String?
    }

    private func retratarSessao(
        _ sessao: String,
        conexao: ConexaoCDP,
        framePrincipal: String?,
        quadrosVisitados: inout Set<String>
    ) async throws -> [RetratoDaPagina.Bloco] {
        // 1. DOMSnapshot traz todos os documentos (principal e iframes do mesmo processo) numa única chamada.
        let snapshot = try? await conexao.pedir(
            "DOMSnapshot.captureSnapshot",
            ["computedStyles": .lista([]), "includeDOMRects": false],
            sessao: sessao
        )
        let (mapaDOM, framesNoSnapshot) = Self.extrairDOM(de: snapshot)

        // 2. Determina a lista de frameIds a retratar nesta sessão.
        var frameIds: [String?] = []
        if let framePrincipal { frameIds.append(framePrincipal) }
        for fid in framesNoSnapshot where !frameIds.contains(fid) { frameIds.append(fid) }
        if frameIds.isEmpty { frameIds = [nil] }

        var blocos: [RetratoDaPagina.Bloco] = []
        for fid in frameIds {
            if let fid, !quadrosVisitados.insert("\(sessao):\(fid)").inserted { continue }
            var params: [String: JSON] = [:]
            if let fid { params["frameId"] = .texto(fid) }
            guard let ax = try? await conexao.pedir("Accessibility.getFullAXTree", .objeto(params), sessao: sessao),
                  case .lista(let nos) = ax["nodes"], !nos.isEmpty
            else { continue }

            let extraidos = Self.extrairBlocosDaAXTree(nos, sessao: sessao, mapaDOM: mapaDOM)
            blocos.append(contentsOf: extraidos)
        }
        return blocos
    }

    private static func extrairDOM(de snapshot: JSON?) -> ([Int: InfoNoDOM], [String]) {
        guard let snapshot,
              case .lista(let tabelaStrings) = snapshot["strings"],
              case .lista(let documentos) = snapshot["documents"]
        else { return ([:], []) }

        let strings = tabelaStrings.map { $0.comoTexto ?? "" }
        func str(_ idx: Int) -> String { (idx >= 0 && idx < strings.count) ? strings[idx] : "" }

        var mapa: [Int: InfoNoDOM] = [:]
        var frameIds: [String] = []

        for doc in documentos {
            let docURL = URL(string: str(Int(doc["documentURL"].comoNumero ?? -1)))
            let fid = str(Int(doc["frameId"].comoNumero ?? -1))
            if !fid.isEmpty { frameIds.append(fid) }

            let nodes = doc["nodes"]
            let parentIndices = nodes["parentIndex"].comoLista.map { Int($0.comoNumero ?? -1) }
            let nodeNames = nodes["nodeName"].comoLista.map { Int($0.comoNumero ?? -1) }
            let backendIds = nodes["backendNodeId"].comoLista.map { Int($0.comoNumero ?? 0) }
            let attrsLista = nodes["attributes"].comoLista

            // Mapas esparsos.
            var inputValues: [Int: String] = [:]
            let ivIdx = nodes["inputValue"]["index"].comoLista.map { Int($0.comoNumero ?? -1) }
            let ivVal = nodes["inputValue"]["value"].comoLista.map { Int($0.comoNumero ?? -1) }
            for (i, v) in zip(ivIdx, ivVal) { inputValues[i] = str(v) }

            let checkedSet = Set(nodes["inputChecked"]["index"].comoLista.map { Int($0.comoNumero ?? -1) })
            let selectedSet = Set(nodes["optionSelected"]["index"].comoLista.map { Int($0.comoNumero ?? -1) })
            let clickableSet = Set(nodes["isClickable"]["index"].comoLista.map { Int($0.comoNumero ?? -1) })

            let total = backendIds.count
            let nomesLower = nodeNames.map { str($0).lowercased() }

            // Coleta opções e texto selecionado de cada `<select>`.
            var opcoesPorSelect: [Int: [String]] = [:]
            var valorPorSelect: [Int: String] = [:]
            let nodeValues = nodes["nodeValue"].comoLista.map { Int($0.comoNumero ?? -1) }
            var textoPorNo: [Int: String] = [:]
            for idx in 0..<total where idx < nomesLower.count && nomesLower[idx] == "#text" {
                let pai = idx < parentIndices.count ? parentIndices[idx] : -1
                if pai >= 0, idx < nodeValues.count {
                    textoPorNo[pai, default: ""] += str(nodeValues[idx])
                }
            }
            for idx in 0..<total where idx < nomesLower.count && nomesLower[idx] == "option" {
                var pai = idx < parentIndices.count ? parentIndices[idx] : -1
                while pai >= 0 && pai < total && nomesLower[pai] != "select" {
                    pai = pai < parentIndices.count ? parentIndices[pai] : -1
                }
                if pai >= 0 && pai < total && nomesLower[pai] == "select" {
                    let rotuloOpcao = (textoPorNo[idx] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rotuloOpcao.isEmpty {
                        opcoesPorSelect[pai, default: []].append(rotuloOpcao)
                        if selectedSet.contains(idx) { valorPorSelect[pai] = rotuloOpcao }
                    }
                }
            }

            // Para cada nó, sobe até encontrar `<form>` para agrupar campos do mesmo formulário.
            func formularioAncestral(_ idx: Int) -> Int? {
                var atual = idx < parentIndices.count ? parentIndices[idx] : -1
                var passos = 0
                while atual >= 0 && atual < total && passos < 64 {
                    if nomesLower[atual] == "form" { return backendIds[atual] }
                    atual = atual < parentIndices.count ? parentIndices[atual] : -1
                    passos += 1
                }
                return nil
            }

            for idx in 0..<total {
                let bid = backendIds[idx]
                guard bid > 0 else { continue }
                let marca = idx < nomesLower.count ? nomesLower[idx] : ""
                var attrs: [String: String] = [:]
                if idx < attrsLista.count {
                    let pares = attrsLista[idx].comoLista.map { Int($0.comoNumero ?? -1) }
                    var p = 0
                    while p + 1 < pares.count {
                        attrs[str(pares[p]).lowercased()] = str(pares[p + 1])
                        p += 2
                    }
                }

                var hrefResolvido: String?
                if let hrefBruto = attrs["href"]?.trimmingCharacters(in: .whitespacesAndNewlines), !hrefBruto.isEmpty {
                    let baixo = hrefBruto.lowercased()
                    if baixo.hasPrefix("#") || baixo.hasPrefix("javascript:") || baixo.hasPrefix("mailto:") || baixo.hasPrefix("tel:") {
                        hrefResolvido = hrefBruto
                    } else if let docURL, let resolvido = URL(string: hrefBruto, relativeTo: docURL)?.absoluteString {
                        hrefResolvido = resolvido
                    } else {
                        hrefResolvido = hrefBruto
                    }
                }

                let tipoInput = attrs["type"]?.lowercased()
                let autocomplete = attrs["autocomplete"]
                let editavel = attrs["contenteditable"].map { $0.lowercased() != "false" } ?? false
                let desativado = attrs["disabled"] != nil || attrs["aria-disabled"]?.lowercased() == "true"
                let marcado = checkedSet.contains(idx)
                let clicavel = clickableSet.contains(idx) || attrs["onclick"] != nil

                // Classifica preliminarmente para nunca ler valor de Campo sensível.
                let brutoTemp = ElementoBruto(
                    papel: attrs["role"] ?? "", marca: marca, tipoInput: tipoInput, href: hrefResolvido,
                    autocomplete: autocomplete, editavel: editavel, clicavel: clicavel, marcado: marcado,
                    opcoes: opcoesPorSelect[idx] ?? []
                )
                let sensivel = Classificacao.de(brutoTemp)?.sensivel ?? (marca == "input" && tipoInput == "password")
                let valorSeguro: String? = sensivel ? nil : (marca == "select" ? valorPorSelect[idx] : (inputValues[idx] ?? attrs["value"]))
                let rotuloDOM = attrs["aria-label"] ?? attrs["placeholder"] ?? attrs["title"] ?? attrs["name"]

                mapa[bid] = InfoNoDOM(
                    marca: marca,
                    tipoInput: tipoInput,
                    href: hrefResolvido,
                    autocomplete: autocomplete,
                    editavel: editavel,
                    clicavel: clicavel,
                    desativado: desativado,
                    marcado: marcado,
                    valor: valorSeguro,
                    opcoes: opcoesPorSelect[idx] ?? [],
                    formulario: formularioAncestral(idx),
                    rotuloDOM: rotuloDOM
                )
            }
        }
        return (mapa, frameIds)
    }

    /// Até este tamanho, o texto de dentro de um contêiner que só reage ao clique vira o rótulo dele.
    static let maximoDoRotuloDeContainer = 200

    static func extrairBlocosDaAXTree(_ nos: [JSON], sessao: String, mapaDOM: [Int: InfoNoDOM]) -> [RetratoDaPagina.Bloco] {
        var porId: [String: JSON] = [:]
        for no in nos {
            if let id = no["nodeId"].comoTexto { porId[id] = no }
        }
        guard let raizId = nos.first?["nodeId"].comoTexto else { return [] }

        var visitados: Set<String> = []
        var alvosEmitidos: Set<Int> = []
        /// Contêineres que só reagem ao clique e entraram no retrato como botão.
        var containers: Set<Int> = []

        func propBool(_ no: JSON, _ nome: String) -> Bool {
            for p in no["properties"].comoLista where p["name"].comoTexto == nome {
                if p["value"]["value"].comoLogico == true { return true }
                if let t = p["value"]["value"].comoTexto?.lowercased(), ["true", "mixed"].contains(t) { return true }
            }
            return false
        }

        func propTexto(_ no: JSON, _ nome: String) -> String? {
            for p in no["properties"].comoLista where p["name"].comoTexto == nome {
                if let t = p["value"]["value"].comoTexto { return t }
            }
            return nil
        }

        func umaLinha(_ texto: String) -> String {
            texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        func percorrer(_ id: String) -> [RetratoDaPagina.Bloco] {
            guard visitados.insert(id).inserted, let no = porId[id] else { return [] }
            let ignorado = no["ignored"].comoLogico == true
            let papel = no["role"]["value"].comoTexto ?? ""
            let nome = (no["name"]["value"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let filhos = no["childIds"].comoLista.compactMap(\.comoTexto)

            func dosFilhos() -> [RetratoDaPagina.Bloco] { filhos.flatMap(percorrer) }

            guard !ignorado else { return dosFilhos() }

            if let bid = no["backendDOMNodeId"].comoNumero.map(Int.init), bid > 0, !alvosEmitidos.contains(bid) {
                let dom = mapaDOM[bid]
                let editavelAX = propTexto(no, "editable") != nil
                let desativadoAX = propBool(no, "disabled")
                let marcadoAX = propBool(no, "checked")
                let bruto = ElementoBruto(
                    papel: papel,
                    marca: dom?.marca ?? "",
                    tipoInput: dom?.tipoInput,
                    href: dom?.href,
                    autocomplete: dom?.autocomplete,
                    editavel: (dom?.editavel ?? false) || editavelAX,
                    clicavel: dom?.clicavel ?? false,
                    marcado: (dom?.marcado ?? false) || marcadoAX,
                    opcoes: dom?.opcoes ?? []
                )
                if let (tipo, sensivel) = Classificacao.de(bruto) {
                    let rotulo = !nome.isEmpty ? nome : (dom?.rotuloDOM ?? "")
                    func emitir(_ rotulo: String, container: Bool = false) -> RetratoDaPagina.Bloco {
                        alvosEmitidos.insert(bid)
                        if container { containers.insert(bid) }
                        let valorAX = no["value"]["value"].comoTexto
                        return .elemento(ElementoDaPagina(
                            alvo: AlvoNaPagina(sessao: sessao, no: bid),
                            tipo: tipo,
                            rotulo: rotulo,
                            valor: sensivel ? nil : (dom?.valor ?? valorAX),
                            sensivel: sensivel,
                            desativado: (dom?.desativado ?? false) || desativadoAX,
                            preenchidoPorLogin: false,
                            formulario: dom?.formulario
                        ))
                    }

                    // Contêiner que só reage ao clique: o nome dele não traz o que há dentro, então desce sempre.
                    if Classificacao.soReageAoClique(bruto) {
                        let dentro = dosFilhos()
                        // Com botões, links ou campos dentro, quem age são eles: o contêiner não aparece.
                        if dentro.contains(where: { if case .elemento = $0 { true } else { false } }) { return dentro }
                        let texto = umaLinha(dentro.compactMap { if case .texto(let t) = $0 { t } else { nil } }.joined(separator: " "))
                        if texto.isEmpty { return rotulo.isEmpty ? [] : [emitir(rotulo, container: true)] }
                        if !rotulo.isEmpty && umaLinha(rotulo) != texto { return [emitir(rotulo, container: true)] + dentro }
                        if texto.count <= maximoDoRotuloDeContainer { return [emitir(texto, container: true)] }
                        return [emitir(String(texto.prefix(80)) + "…", container: true)] + dentro
                    }

                    // Botão, link e campo já trazem no nome ou no valor o que há dentro deles. Descer repetiria o
                    // texto e, num `input` ou `textarea`, faria do editor interno dois campos fantasmas.
                    return [emitir(rotulo)]
                }
            }

            if papel == "StaticText" && !nome.isEmpty { return [.texto(nome)] }
            return dosFilhos()
        }

        var blocos = percorrer(raizId)
        // O `<label>` de um campo reage ao clique, mas só leva ao campo, que já aparece com o mesmo nome.
        // Se o campo estiver escondido (caixa de marcar estilizada), o rótulo fica: é por ele que se clica.
        let nomesDeCampo = Set(blocos.compactMap { bloco -> String? in
            guard case .elemento(let elemento) = bloco, case .campo = elemento.tipo else { return nil }
            return umaLinha(elemento.rotulo)
        })
        blocos.removeAll { bloco in
            guard case .elemento(let elemento) = bloco, containers.contains(elemento.alvo.no) else { return false }
            return nomesDeCampo.contains(umaLinha(elemento.rotulo))
        }
        return blocos
    }

    // MARK: Task 10.2 — Agir na página

    public func clicar(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, confirmar: Bool) async throws -> Efeito {
        let conexao = try await garantirConectado()
        let urlAntes = try await endereco(aba)
        dialogoRecente[aba] = nil
        arquivoBarradoRecente.remove(aba)
        if confirmar {
            confirmarAte[aba] = ContinuousClock.now + .seconds(5)
        } else {
            confirmarAte[aba] = nil
        }

        let ponto = try await prepararAlvo(alvo, aba: aba, conexao: conexao)
        let sessaoAlvo = ponto.sessaoParaInput

        _ = try await conexao.pedir("Input.dispatchMouseEvent", [
            "type": "mouseMoved", "x": .numero(ponto.x), "y": .numero(ponto.y),
        ], sessao: sessaoAlvo)
        _ = try await conexao.pedir("Input.dispatchMouseEvent", [
            "type": "mousePressed", "x": .numero(ponto.x), "y": .numero(ponto.y), "button": "left", "clickCount": 1,
        ], sessao: sessaoAlvo)
        _ = try await conexao.pedir("Input.dispatchMouseEvent", [
            "type": "mouseReleased", "x": .numero(ponto.x), "y": .numero(ponto.y), "button": "left", "clickCount": 1,
        ], sessao: sessaoAlvo)

        await esperarEstabilizar(aba, maximo: .seconds(10))
        return await montarEfeito(aba: aba, urlAntes: urlAntes)
    }

    public func escrever(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, _ texto: String, enter: Bool, confirmar: Bool) async throws -> Efeito {
        let conexao = try await garantirConectado()
        let urlAntes = try await endereco(aba)
        dialogoRecente[aba] = nil
        arquivoBarradoRecente.remove(aba)
        if enter && confirmar {
            confirmarAte[aba] = ContinuousClock.now + .seconds(5)
        } else if enter {
            confirmarAte[aba] = nil
        }

        let ponto = try await prepararAlvo(alvo, aba: aba, conexao: conexao)
        _ = try await conexao.pedir("DOM.focus", ["backendNodeId": .numero(Double(alvo.no))], sessao: alvo.sessao)

        // Seleciona o conteúdo atual num mundo isolado / callFunctionOn para `Input.insertText` trocá-lo inteiro.
        _ = try? await conexao.pedir("Runtime.callFunctionOn", [
            "objectId": .texto(ponto.objectId),
            "functionDeclaration": """
                function() {
                    this.focus();
                    if (typeof this.select === 'function') {
                        this.select();
                    } else if (this.isContentEditable) {
                        var range = document.createRange();
                        range.selectNodeContents(this);
                        var sel = window.getSelection();
                        sel.removeAllRanges();
                        sel.addRange(range);
                    }
                }
                """,
        ], sessao: alvo.sessao)

        if texto.isEmpty {
            _ = try await conexao.pedir("Input.dispatchKeyEvent", [
                "type": "keyDown", "key": "Backspace", "code": "Backspace", "windowsVirtualKeyCode": 8,
            ], sessao: alvo.sessao)
            _ = try await conexao.pedir("Input.dispatchKeyEvent", [
                "type": "keyUp", "key": "Backspace", "code": "Backspace", "windowsVirtualKeyCode": 8,
            ], sessao: alvo.sessao)
        } else {
            _ = try await conexao.pedir("Input.insertText", ["text": .texto(texto)], sessao: alvo.sessao)
        }

        if enter {
            try await enviarEnter(em: alvo.sessao, conexao: conexao)
        }

        await esperarEstabilizar(aba, maximo: .seconds(10))
        return await montarEfeito(aba: aba, urlAntes: urlAntes)
    }

    public func escolher(_ aba: AbaDoChrome, _ alvo: AlvoNaPagina, opcao: String) async throws -> Efeito {
        let conexao = try await garantirConectado()
        let urlAntes = try await endereco(aba)
        dialogoRecente[aba] = nil
        arquivoBarradoRecente.remove(aba)

        let ponto = try await prepararAlvo(alvo, aba: aba, conexao: conexao)
        let res = try await conexao.pedir("Runtime.callFunctionOn", [
            "objectId": .texto(ponto.objectId),
            "arguments": .lista([["value": .texto(opcao)]]),
            "returnByValue": true,
            "functionDeclaration": """
                function(desejada) {
                    var alvo = String(desejada || '').trim().toLowerCase();
                    if (this.tagName && this.tagName.toLowerCase() === 'select') {
                        var opcoes = Array.from(this.options);
                        var achada = opcoes.findIndex(function(o) {
                            return o.text.trim().toLowerCase() === alvo || o.value.trim().toLowerCase() === alvo;
                        });
                        if (achada < 0) {
                            achada = opcoes.findIndex(function(o) { return o.text.trim().toLowerCase().includes(alvo); });
                        }
                        if (achada < 0) return { ok: false, motivo: 'opção não encontrada' };
                        this.selectedIndex = achada;
                        this.dispatchEvent(new Event('input', { bubbles: true }));
                        this.dispatchEvent(new Event('change', { bubbles: true }));
                        return { ok: true };
                    }
                    return { ok: false, motivo: 'elemento não é uma lista' };
                }
                """,
        ], sessao: alvo.sessao)
        if res["result"]["value"]["ok"].comoLogico != true {
            let motivo = res["result"]["value"]["motivo"].comoTexto ?? "não consegui escolher a opção"
            throw FalhaNaWeb(motivo)
        }

        await esperarEstabilizar(aba, maximo: .seconds(10))
        return await montarEfeito(aba: aba, urlAntes: urlAntes)
    }

    public func rolar(_ aba: AbaDoChrome, ate alvo: AlvoNaPagina?, paraBaixo: Bool) async throws {
        let conexao = try await garantirConectado()
        if let alvo {
            _ = try await conexao.pedir("DOM.scrollIntoViewIfNeeded", ["backendNodeId": .numero(Double(alvo.no))], sessao: alvo.sessao)
        } else {
            let sessao = try await garantirSessaoDaAba(aba, conexao: conexao)
            let delta = paraBaixo ? 600 : -600
            _ = try await conexao.pedir("Runtime.evaluate", [
                "expression": .texto("window.scrollBy({ top: \(delta), behavior: 'instant' }); true;"),
                "returnByValue": true,
            ], sessao: sessao)
        }
    }

    // MARK: Task 10.3 — Entrar com login

    public func camposDeLogin(_ aba: AbaDoChrome) async throws -> CamposDeLogin? {
        let conexao = try await garantirConectado()
        let sessaoPrincipal = try await garantirSessaoDaAba(aba, conexao: conexao)
        let origemDaPagina = try await endereco(aba)

        var melhorUsuario: CamposDeLogin.Campo?
        var melhorSenha: CamposDeLogin.Campo?
        var melhorEnviar: AlvoNaPagina?

        // Inspeciona todos os quadros (principal + iframes do mesmo processo + OOPIFs) em mundos isolados.
        let sessoesDaAba = [sessaoPrincipal] + sessoes.compactMap { sid, info -> String? in
            sid != sessaoPrincipal && info.abaPai == aba ? sid : nil
        }

        for sessao in sessoesDaAba {
            let frames = await listarFrameIds(em: sessao, conexao: conexao)
            for frameId in frames {
                guard let mundo = try? await conexao.pedir(
                    "Page.createIsolatedWorld",
                    ["frameId": .texto(frameId), "worldName": "agente_login", "grantUniveralAccess": false],
                    sessao: sessao
                ),
                      let contextId = mundo["executionContextId"].comoNumero
                else { continue }

                let achado = try? await conexao.pedir("Runtime.evaluate", [
                    "contextId": .numero(contextId),
                    "expression": .texto(Self.scriptBuscarCamposDeLogin),
                    "returnByValue": false,
                ], sessao: sessao)

                guard let objId = achado?["result"]["objectId"].comoTexto else { continue }
                defer {
                    Task { _ = try? await conexao.pedir("Runtime.releaseObject", ["objectId": .texto(objId)], sessao: sessao) }
                }

                guard let props = try? await conexao.pedir(
                    "Runtime.getProperties",
                    ["objectId": .texto(objId), "ownProperties": true],
                    sessao: sessao
                ),
                      case .lista(let listaProps) = props["result"]
                else { continue }

                var quadroURLTexto = ""
                var userObjId: String?
                var passObjId: String?
                var submitObjId: String?

                for prop in listaProps {
                    let nome = prop["name"].comoTexto ?? ""
                    switch nome {
                    case "href": quadroURLTexto = prop["value"]["value"].comoTexto ?? ""
                    case "user": userObjId = prop["value"]["objectId"].comoTexto
                    case "pass": passObjId = prop["value"]["objectId"].comoTexto
                    case "submit": submitObjId = prop["value"]["objectId"].comoTexto
                    default: break
                    }
                }

                let quadroURL = URL(string: quadroURLTexto) ?? origemDaPagina
                if let passObjId, let noPass = await backendNodeId(de: passObjId, sessao: sessao, conexao: conexao) {
                    melhorSenha = CamposDeLogin.Campo(alvo: AlvoNaPagina(sessao: sessao, no: noPass), origemDoQuadro: quadroURL)
                    if let userObjId, let noUser = await backendNodeId(de: userObjId, sessao: sessao, conexao: conexao) {
                        melhorUsuario = CamposDeLogin.Campo(alvo: AlvoNaPagina(sessao: sessao, no: noUser), origemDoQuadro: quadroURL)
                    }
                    if let submitObjId, let noSub = await backendNodeId(de: submitObjId, sessao: sessao, conexao: conexao) {
                        melhorEnviar = AlvoNaPagina(sessao: sessao, no: noSub)
                    }
                    break
                } else if melhorUsuario == nil, let userObjId, let noUser = await backendNodeId(de: userObjId, sessao: sessao, conexao: conexao) {
                    melhorUsuario = CamposDeLogin.Campo(alvo: AlvoNaPagina(sessao: sessao, no: noUser), origemDoQuadro: quadroURL)
                    if let submitObjId, let noSub = await backendNodeId(de: submitObjId, sessao: sessao, conexao: conexao) {
                        melhorEnviar = AlvoNaPagina(sessao: sessao, no: noSub)
                    }
                }
            }
            if melhorSenha != nil { break }
        }

        guard melhorSenha != nil || melhorUsuario != nil else { return nil }
        return CamposDeLogin(origemDaPagina: origemDaPagina, usuario: melhorUsuario, senha: melhorSenha, enviar: melhorEnviar)
    }

    public func escreverSenha(_ aba: AbaDoChrome, _ campo: AlvoNaPagina, _ senha: Senha, site: String) async throws {
        let conexao = try await garantirConectado()
        _ = try await conexao.pedir("DOM.scrollIntoViewIfNeeded", ["backendNodeId": .numero(Double(campo.no))], sessao: campo.sessao)
        let resolvido = try await conexao.pedir("DOM.resolveNode", ["backendNodeId": .numero(Double(campo.no))], sessao: campo.sessao)
        guard let objectId = resolvido["object"]["objectId"].comoTexto else {
            throw FalhaNaWeb("O campo de senha saiu da página.")
        }

        // Confere no próprio quadro que o campo é `type=password`, que o quadro é `https:` e que o Site é `site`, só então foca.
        let conferencia = try await conexao.pedir("Runtime.callFunctionOn", [
            "objectId": .texto(objectId),
            "arguments": .lista([["value": .texto(Site.normalizado(site))]]),
            "returnByValue": true,
            "functionDeclaration": """
                function(siteEsperado) {
                    if (!this.isConnected) return { ok: false, motivo: 'o campo saiu da página' };
                    if (!this.tagName || this.tagName.toLowerCase() !== 'input' || (this.type || '').toLowerCase() !== 'password') {
                        return { ok: false, motivo: 'o campo não é de senha' };
                    }
                    if (window.location.protocol !== 'https:') {
                        return { ok: false, motivo: 'o quadro não usa https' };
                    }
                    var host = (window.location.hostname || '').toLowerCase().replace(/\\.+$/, '').replace(/^www\\./, '');
                    if (!host || host !== siteEsperado) {
                        return { ok: false, motivo: 'o quadro é de ' + (host || 'desconhecido') + ', não de ' + siteEsperado };
                    }
                    this.focus();
                    if (typeof this.select === 'function') this.select();
                    return { ok: true };
                }
                """,
        ], sessao: campo.sessao)

        guard conferencia["result"]["value"]["ok"].comoLogico == true else {
            let motivo = conferencia["result"]["value"]["motivo"].comoTexto ?? "o campo não passou na conferência"
            throw FalhaNaWeb("Não escrevi a senha: \(motivo).")
        }

        // Lê a senha apenas neste instante e a envia direto pelo pipe com `Input.insertText`.
        let textoDaSenha = senha.usar { $0 }
        _ = try await conexao.pedir("Input.insertText", ["text": .texto(textoDaSenha)], sessao: campo.sessao)
    }

    public func enviarLogin(_ aba: AbaDoChrome, _ campos: CamposDeLogin) async throws -> Efeito {
        if let botao = campos.enviar {
            return try await clicar(aba, botao, confirmar: false)
        }
        let conexao = try await garantirConectado()
        let urlAntes = try await endereco(aba)
        if let alvo = campos.senha?.alvo ?? campos.usuario?.alvo {
            _ = try? await conexao.pedir("DOM.focus", ["backendNodeId": .numero(Double(alvo.no))], sessao: alvo.sessao)
            try await enviarEnter(em: alvo.sessao, conexao: conexao)
        }
        await esperarEstabilizar(aba, maximo: .seconds(10))
        return await montarEfeito(aba: aba, urlAntes: urlAntes)
    }

    // MARK: Conexão, preparação e eventos CDP

    private func garantirConectado() async throws -> ConexaoCDP {
        if let conexao, await conexao.aberta { return conexao }

        guard let executavel = executavelCustomizado ?? Programas.chrome() else {
            throw FalhaNaWeb("Google Chrome não está instalado.")
        }

        try prepararPastaDoPerfil()

        var argumentos = [
            "--user-data-dir=\(pasta.path)",
            "--remote-debugging-pipe",
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-sync",
            "--hide-crash-restore-bubble",
        ]
        if headless { argumentos.append("--headless=new") }
        argumentos.append("about:blank")

        let processo = try ProcessoComPipe(executavel: executavel, argumentos: argumentos) { [weak self] in
            Task { await self?.quandoProcessoTerminar() }
        }
        self.processo = processo

        let conexao = ConexaoCDP(
            escrita: processo.escrita,
            leitura: processo.leitura,
            prazo: prazoCDP,
            aoEvento: { [weak self] metodo, params, sessao in
                await self?.tratarEventoCDP(metodo, params, sessao: sessao)
            },
            aoEncerrar: { [weak self] in
                await self?.quandoConexaoEncerrar()
            }
        )
        self.conexao = conexao

        if jaAbriuAntes { reabertoPendente = true }
        jaAbriuAntes = true

        // Confirma que o pipe respondeu (ex.: política corporativa de empresa que bloqueia depuração falha aqui).
        do {
            _ = try await conexao.pedir("Browser.getVersion", [:], prazo: .seconds(10))
        } catch {
            await encerrar()
            throw FalhaNaWeb("O Chrome não respondeu pelo canal de controle (\(error)).")
        }

        // Permissões negadas globalmente para todos os sites (Req 4.4 e 9.3).
        let permissoesNegadas = [
            "local-network-access", "local-network", "loopback-network",
            "notifications", "geolocation", "videoCapture", "audioCapture",
        ]
        for permissao in permissoesNegadas {
            _ = try? await conexao.pedir("Browser.setPermission", [
                "permission": ["name": .texto(permissao)],
                "setting": "denied",
            ])
        }

        // Downloads recusados (Req 9.1).
        _ = try? await conexao.pedir("Browser.setDownloadBehavior", [
            "behavior": "deny",
            "eventsEnabled": true,
        ])

        _ = try? await conexao.pedir("Target.setDiscoverTargets", ["discover": true])
        _ = try? await conexao.pedir("Target.setAutoAttach", [
            "autoAttach": true,
            "waitForDebuggerOnStart": true,
            "flatten": true,
        ])

        // Anexa à aba inicial `about:blank` já existente.
        if let lista = try? await conexao.pedir("Target.getTargets", [:]),
           case .lista(let targets) = lista["targetInfos"] {
            for target in targets where target["type"].comoTexto == "page" {
                guard let tid = target["targetId"].comoTexto else { continue }
                let aba = AbaDoChrome(id: tid)
                if sessaoDaAba[aba] == nil {
                    _ = try? await garantirSessaoDaAba(aba, conexao: conexao)
                }
                if abaInicialLivre == nil { abaInicialLivre = aba }
            }
        }

        return conexao
    }

    private func prepararPastaDoPerfil() throws {
        let fm = FileManager.default
        let defaultDir = pasta.appendingPathComponent("Default")
        try fm.createDirectory(at: defaultDir, withIntermediateDirectories: true)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pasta.path)

        // Encerra um Chrome órfão de uma execução anterior preso a esta pasta de perfil.
        let lockPath = pasta.appendingPathComponent("SingletonLock").path
        if let destino = try? fm.destinationOfSymbolicLink(atPath: lockPath),
           let pidStr = destino.split(separator: "-").last,
           let pid = Int32(pidStr), pid > 1 {
            if kill(pid, 0) == 0 {
                _ = kill(pid, SIGTERM)
                let fim = Date().addingTimeInterval(3)
                while kill(pid, 0) == 0 && Date() < fim {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if kill(pid, 0) == 0 { _ = kill(pid, SIGKILL) }
            }
            try? fm.removeItem(atPath: lockPath)
        }

        // Aplica as preferências obrigatórias ao `Default/Preferences`.
        let prefsURL = defaultDir.appendingPathComponent("Preferences")
        let atuais = try? Data(contentsOf: prefsURL)
        let novas = PreferenciasDoPerfil.aplicar(atuais)
        try ArquivoSoSeu.gravar(novas, em: prefsURL)
    }

    @discardableResult
    private func garantirSessaoDaAba(_ aba: AbaDoChrome, conexao: ConexaoCDP) async throws -> String {
        if let tarefa = configurandoAba[aba] {
            await tarefa.value
        }
        if let existente = sessaoDaAba[aba], sessoesProntas.contains(existente) { return existente }
        let res = try await conexao.pedir("Target.attachToTarget", ["targetId": .texto(aba.id), "flatten": true])
        guard let sid = res["sessionId"].comoTexto, !sid.isEmpty else {
            throw ErroCDP(codigo: -4, mensagem: "Não consegui conectar à aba.")
        }
        await configurarSessao(sid, targetId: aba.id, tipo: "page", abaPai: aba, esperandoDebugger: false, conexao: conexao)
        return sid
    }

    private func configurarSessao(
        _ sid: String, targetId: String, tipo: String, abaPai: AbaDoChrome, esperandoDebugger: Bool, conexao: ConexaoCDP
    ) async {
        let jaIniciada = sessoes[sid] != nil
        if !jaIniciada {
            sessoes[sid] = EstadoSessao(targetId: targetId, tipo: tipo, abaPai: abaPai, mainFrameId: tipo == "page" ? targetId : nil)
            let tarefa = Task {
                _ = try? await conexao.pedir("Page.enable", [:], sessao: sid)
                _ = try? await conexao.pedir("DOM.enable", [:], sessao: sid)
                _ = try? await conexao.pedir("Accessibility.enable", [:], sessao: sid)
                _ = try? await conexao.pedir("Page.setInterceptFileChooserDialog", ["enabled": true], sessao: sid)
                _ = try? await conexao.pedir("Fetch.enable", [
                    "patterns": .lista([["urlPattern": "*", "requestStage": "Request", "resourceType": "Document"]]),
                ], sessao: sid)
                _ = try? await conexao.pedir("Target.setAutoAttach", [
                    "autoAttach": true,
                    "waitForDebuggerOnStart": true,
                    "flatten": true,
                ], sessao: sid)
                self.marcarSessaoPronta(sid, tipo: tipo, abaPai: abaPai)
            }
            if tipo == "page" { configurandoAba[abaPai] = tarefa }
            await tarefa.value
            if tipo == "page", configurandoAba[abaPai] == tarefa { configurandoAba[abaPai] = nil }
        } else if tipo == "page", let tarefa = configurandoAba[abaPai] {
            await tarefa.value
        }
        if esperandoDebugger {
            _ = try? await conexao.pedir("Runtime.runIfWaitingForDebugger", [:], sessao: sid)
        }
    }

    private func marcarSessaoPronta(_ sid: String, tipo: String, abaPai: AbaDoChrome) {
        sessoesProntas.insert(sid)
        if tipo == "page" { sessaoDaAba[abaPai] = sid }
    }

    private func tratarEventoCDP(_ metodo: String, _ params: JSON, sessao: String?) async {
        guard let conexao else { return }

        switch metodo {
        case "Target.attachedToTarget":
            guard let sid = params["sessionId"].comoTexto else { return }
            let info = params["targetInfo"]
            let tipo = info["type"].comoTexto ?? ""
            guard tipo == "page" || tipo == "iframe" else {
                if params["waitingForDebugger"].comoLogico == true {
                    _ = try? await conexao.pedir("Runtime.runIfWaitingForDebugger", [:], sessao: sid)
                }
                return
            }
            let tid = info["targetId"].comoTexto ?? sid
            let abaPai: AbaDoChrome
            if tipo == "page" {
                abaPai = AbaDoChrome(id: tid)
            } else if let sessao, let pai = sessoes[sessao]?.abaPai {
                abaPai = pai
            } else {
                abaPai = AbaDoChrome(id: tid)
            }
            let esperando = params["waitingForDebugger"].comoLogico == true
            await configurarSessao(sid, targetId: tid, tipo: tipo, abaPai: abaPai, esperandoDebugger: esperando, conexao: conexao)

        case "Target.detachedFromTarget":
            if let sid = params["sessionId"].comoTexto {
                if let info = sessoes.removeValue(forKey: sid), info.tipo == "page" {
                    if sessaoDaAba[info.abaPai] == sid { sessaoDaAba[info.abaPai] = nil }
                }
            }

        case "Target.targetCreated":
            let info = params["targetInfo"]
            guard info["type"].comoTexto == "page", let tid = info["targetId"].comoTexto else { return }
            let nova = AbaDoChrome(id: tid)
            if !criandoAbaInterna, let opener = info["openerId"].comoTexto, !opener.isEmpty {
                let origem = AbaDoChrome(id: opener)
                if abasConhecidas.contains(origem) {
                    abasConhecidas.insert(nova)
                    produtorEventos.yield(.abaNova(origem: origem, nova: nova))
                }
            }

        case "Target.targetDestroyed":
            if let tid = params["targetId"].comoTexto {
                let aba = AbaDoChrome(id: tid)
                if abasConhecidas.remove(aba) != nil {
                    sessaoDaAba[aba] = nil
                    produtorEventos.yield(.abaFechou(aba))
                }
            }

        case "Fetch.requestPaused":
            guard let requestId = params["requestId"].comoTexto, let sessao else { return }
            let url = params["request"]["url"].comoTexto ?? ""
            let frameId = params["frameId"].comoTexto
            let infoSessao = sessoes[sessao]
            let principal = (infoSessao?.tipo == "page") && (frameId == nil || frameId == infoSessao?.mainFrameId || frameId == infoSessao?.targetId)

            if url.hasPrefix("about:") {
                _ = try? await conexao.pedir("Fetch.continueRequest", ["requestId": .texto(requestId)], sessao: sessao)
                return
            }

            let ips: [String]
            if let host = URLComponents(string: url)?.host, !host.isEmpty {
                ips = await resolverComCache(host)
            } else {
                ips = []
            }

            switch ConferenciaDeDocumento.decidir(endereco: url, ips: ips, principal: principal) {
            case .barrar(let motivo):
                if principal, let aba = infoSessao?.abaPai {
                    barradaPorAba[aba] = Navegacao.Barrada(endereco: url, motivo: motivo)
                }
                _ = try? await conexao.pedir(
                    "Fetch.failRequest",
                    ["requestId": .texto(requestId), "errorReason": "BlockedByClient"],
                    sessao: sessao
                )
            case .seguir:
                if let servir, let u = URL(string: url), let resposta = servir(u) {
                    let headers: [JSON] = resposta.headers.map { ["name": .texto($0.0), "value": .texto($0.1)] }
                    _ = try? await conexao.pedir("Fetch.fulfillRequest", [
                        "requestId": .texto(requestId),
                        "responseCode": .numero(Double(resposta.status)),
                        "responseHeaders": .lista(headers),
                        "body": .texto(resposta.corpo.base64EncodedString()),
                    ], sessao: sessao)
                } else {
                    _ = try? await conexao.pedir("Fetch.continueRequest", ["requestId": .texto(requestId)], sessao: sessao)
                }
            }

        case "Page.loadEventFired", "Page.frameStoppedLoading":
            if let sessao, let aba = sessoes[sessao]?.abaPai {
                ultimaMudanca[aba] = ContinuousClock.now
                soltarEsperasDeCarga(da: aba)
            }

        case "Page.frameNavigated", "DOM.documentUpdated":
            if let sessao, let aba = sessoes[sessao]?.abaPai {
                ultimaMudanca[aba] = ContinuousClock.now
            }

        case "Page.javascriptDialogOpening":
            guard let sessao else { return }
            let aba = sessoes[sessao]?.abaPai
            let tipo = params["type"].comoTexto ?? "alert"
            let podeConfirmar = aba.flatMap { confirmarAte[$0] }.map { $0 > ContinuousClock.now } ?? false
            let aceitar: Bool
            let dialogo: Efeito.Dialogo
            switch tipo {
            case "alert", "beforeunload":
                aceitar = true
                dialogo = .alertaFechado
            case "confirm":
                aceitar = podeConfirmar
                dialogo = aceitar ? .confirmacaoAceita : .confirmacaoCancelada
            default: // prompt
                aceitar = podeConfirmar
                dialogo = aceitar ? .confirmacaoAceita : .textoCancelado
            }
            _ = try? await conexao.pedir("Page.handleJavaScriptDialog", ["accept": .logico(aceitar)], sessao: sessao)
            if let aba {
                dialogoRecente[aba] = dialogo
                produtorEventos.yield(.dialogo(aba: aba, dialogo))
            }

        case "Page.fileChooserOpened":
            if let sessao, let aba = sessoes[sessao]?.abaPai {
                arquivoBarradoRecente.insert(aba)
                produtorEventos.yield(.escolhaDeArquivoCancelada(aba: aba))
            }

        case "Browser.downloadWillBegin":
            // Identifica a aba pelo frameId ou pela sessão.
            let frameId = params["frameId"].comoTexto
            let aba = sessoes.values.first { $0.targetId == frameId || $0.mainFrameId == frameId }?.abaPai
                ?? sessao.flatMap { sessoes[$0]?.abaPai }
                ?? abasConhecidas.first
            if let aba {
                arquivoBarradoRecente.insert(aba)
                produtorEventos.yield(.downloadRecusado(aba: aba))
            }

        default:
            break
        }
    }

    private func quandoProcessoTerminar() async {
        await conexao?.encerrar()
        limparEstadoDeConexao(emitirFechou: true)
    }

    private func quandoConexaoEncerrar() async {
        limparEstadoDeConexao(emitirFechou: true)
    }

    private func limparEstadoDeConexao(emitirFechou: Bool) {
        let tinhaConexao = conexao != nil || processo != nil
        conexao = nil
        processo = nil
        sessoes = [:]
        sessoesProntas = []
        configurandoAba = [:]
        sessaoDaAba = [:]
        abasConhecidas = []
        abaInicialLivre = nil
        barradaPorAba = [:]
        for (_, esperas) in esperaDeCarga {
            for c in esperas { c.resume() }
        }
        esperaDeCarga = [:]
        if emitirFechou && tinhaConexao {
            reabertoPendente = true
            produtorEventos.yield(.fechou)
        }
    }

    // MARK: Auxiliares internos

    private func resolverComCache(_ host: String) async -> [String] {
        let chave = host.lowercased()
        if let guardado = cacheDNS[chave], guardado.ate > ContinuousClock.now {
            return guardado.ips
        }
        let ips = await resolver(chave)
        cacheDNS[chave] = (ips, ContinuousClock.now + .seconds(60))
        return ips
    }

    private struct AlvoPreparado {
        let objectId: String
        let x: Double
        let y: Double
        let sessaoParaInput: String
    }

    private func prepararAlvo(_ alvo: AlvoNaPagina, aba: AbaDoChrome, conexao: ConexaoCDP) async throws -> AlvoPreparado {
        _ = try? await conexao.pedir("DOM.scrollIntoViewIfNeeded", ["backendNodeId": .numero(Double(alvo.no))], sessao: alvo.sessao)
        let resolvido = try await conexao.pedir("DOM.resolveNode", ["backendNodeId": .numero(Double(alvo.no))], sessao: alvo.sessao)
        guard let objectId = resolvido["object"]["objectId"].comoTexto else {
            throw FalhaNaWeb("saiu da página")
        }

        let check = try await conexao.pedir("Runtime.callFunctionOn", [
            "objectId": .texto(objectId),
            "returnByValue": true,
            "functionDeclaration": """
                function() {
                    if (!this.isConnected) return { ok: false, motivo: 'saiu da página' };
                    if (this.disabled || this.getAttribute('aria-disabled') === 'true') {
                        return { ok: false, motivo: 'está desativado' };
                    }
                    var alvo = this;
                    // Clicar no `<label>` de um campo aciona o campo. Caixas de marcar estilizadas (o "Seguir"
                    // do LinkedIn) escondem o `input` e mostram só o rótulo: é nele que se clica.
                    var rotulos = Array.prototype.slice.call(this.labels || []);
                    var raiz = this.getRootNode();
                    var tela = (raiz && raiz.elementFromPoint) ? raiz : document;
                    function aciona(hit, doProprio) {
                        if (!hit) return doProprio;
                        if (hit === alvo || alvo.contains(hit)) return true;
                        return rotulos.some(function(l) { return l === hit || l.contains(hit); });
                    }
                    var cx = null, cy = null, coberto = false;
                    var candidatos = [this].concat(rotulos);
                    for (var i = 0; i < candidatos.length && cx === null; i++) {
                        var r = candidatos[i].getBoundingClientRect();
                        if (r.width <= 0 || r.height <= 0) continue;
                        var px = r.left + r.width / 2, py = r.top + r.height / 2;
                        // Um contêiner em volta no ponto não conta: o clique pararia nele, sem chegar ao campo.
                        if (aciona(tela.elementFromPoint(px, py), i === 0)) { cx = px; cy = py; } else { coberto = true; }
                    }
                    if (cx === null) return { ok: false, motivo: coberto ? 'algo o cobre' : 'saiu da página' };
                    // Soma o deslocamento de iframes do mesmo processo para as coordenadas da janela da aba.
                    var x = cx, y = cy, w = window;
                    try {
                        while (w && w !== w.parent && w.frameElement) {
                            var fr = w.frameElement.getBoundingClientRect();
                            x += fr.left;
                            y += fr.top;
                            w = w.parent;
                        }
                    } catch (e) {}
                    return { ok: true, x: x, y: y };
                }
                """,
        ], sessao: alvo.sessao)

        let val = check["result"]["value"]
        guard val["ok"].comoLogico == true else {
            let motivo = val["motivo"].comoTexto ?? "não dá para interagir com o elemento"
            throw FalhaNaWeb(motivo)
        }
        let x = val["x"].comoNumero ?? 0
        let y = val["y"].comoNumero ?? 0
        // Para OOPIF, `Input.dispatchMouseEvent` vai na própria sessão do OOPIF; para iframe do mesmo processo, na da página.
        let sessaoInput = (sessoes[alvo.sessao]?.tipo == "iframe") ? alvo.sessao : (sessaoDaAba[aba] ?? alvo.sessao)
        return AlvoPreparado(objectId: objectId, x: x, y: y, sessaoParaInput: sessaoInput)
    }

    private func enviarEnter(em sessao: String, conexao: ConexaoCDP) async throws {
        _ = try await conexao.pedir("Input.dispatchKeyEvent", [
            "type": "keyDown", "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13, "text": "\r",
        ], sessao: sessao)
        _ = try await conexao.pedir("Input.dispatchKeyEvent", [
            "type": "keyUp", "key": "Enter", "code": "Enter", "windowsVirtualKeyCode": 13,
        ], sessao: sessao)
    }

    private func aguardarCarga(da aba: AbaDoChrome, prazo: Duration) async -> Bool {
        let terminou = await withTaskGroup(of: Bool.self) { grupo in
            grupo.addTask {
                await self.registrarEsperaDeCarga(da: aba)
                return true
            }
            grupo.addTask {
                try? await Task.sleep(for: prazo)
                await self.soltarEsperasDeCarga(da: aba)
                return false
            }
            let primeiro = await grupo.next() ?? false
            grupo.cancelAll()
            return primeiro
        }
        return terminou
    }

    private func registrarEsperaDeCarga(da aba: AbaDoChrome) async {
        await withCheckedContinuation { continuacao in
            esperaDeCarga[aba, default: []].append(continuacao)
        }
    }

    private func soltarEsperasDeCarga(da aba: AbaDoChrome) {
        guard let lista = esperaDeCarga.removeValue(forKey: aba) else { return }
        for c in lista { c.resume() }
    }

    private func esperarEstabilizar(_ aba: AbaDoChrome, maximo: Duration) async {
        let inicio = ContinuousClock.now
        let limite = inicio + maximo
        while ContinuousClock.now < limite {
            guard !Task.isCancelled else { return }
            let pronto: Bool
            if let conexao, let sessao = sessaoDaAba[aba] {
                let res = try? await conexao.pedir("Runtime.evaluate", [
                    "expression": "document.readyState === 'complete'", "returnByValue": true,
                ], sessao: sessao, prazo: .seconds(2))
                pronto = res?["result"]["value"].comoLogico ?? true
            } else {
                pronto = true
            }
            let semMudanca = ultimaMudanca[aba].map { ContinuousClock.now - $0 >= .milliseconds(500) } ?? (ContinuousClock.now - inicio >= .milliseconds(500))
            if pronto && semMudanca { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private func montarEfeito(aba: AbaDoChrome, urlAntes: URL) async -> Efeito {
        let urlDepois = (try? await endereco(aba)) ?? urlAntes
        let dialogo = dialogoRecente.removeValue(forKey: aba)
        let arquivoBarrado = arquivoBarradoRecente.remove(aba) != nil
        return Efeito(endereco: urlDepois, mudouDeEndereco: urlDepois != urlAntes, dialogo: dialogo, arquivoBarrado: arquivoBarrado)
    }

    private func listarFrameIds(em sessao: String, conexao: ConexaoCDP) async -> [String] {
        guard let arvore = try? await conexao.pedir("Page.getFrameTree", [:], sessao: sessao) else { return [] }
        var ids: [String] = []
        func coletar(_ no: JSON) {
            if let id = no["frame"]["id"].comoTexto, !id.isEmpty { ids.append(id) }
            for filho in no["childFrames"].comoLista { coletar(filho) }
        }
        coletar(arvore["frameTree"])
        return ids
    }

    private func backendNodeId(de objectId: String, sessao: String, conexao: ConexaoCDP) async -> Int? {
        guard let res = try? await conexao.pedir("DOM.describeNode", ["objectId": .texto(objectId)], sessao: sessao) else { return nil }
        return res["node"]["backendNodeId"].comoNumero.map(Int.init)
    }

    private static let scriptBuscarCamposDeLogin = """
        (function() {
            function visivel(el) {
                if (!el || !el.isConnected || el.disabled) return false;
                var st = window.getComputedStyle(el);
                if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity) === 0) return false;
                var r = el.getBoundingClientRect();
                return r.width > 0 && r.height > 0;
            }
            function textoRotulo(el) {
                var partes = [el.name || '', el.id || '', el.placeholder || '', el.getAttribute('aria-label') || '', el.autocomplete || ''];
                if (el.labels) {
                    for (var i = 0; i < el.labels.length; i++) partes.push(el.labels[i].innerText || '');
                }
                return partes.join(' ').toLowerCase();
            }
            function ehUsuario(el) {
                if (!visivel(el)) return false;
                var t = (el.type || 'text').toLowerCase();
                if (['password', 'hidden', 'checkbox', 'radio', 'submit', 'button', 'file', 'reset'].indexOf(t) >= 0) return false;
                var auto = (el.autocomplete || '').toLowerCase();
                if (auto.includes('username') || auto.includes('email')) return true;
                if (t === 'email') return true;
                var rot = textoRotulo(el);
                return /(user|usu[aá]rio|e-?mail|login|cpf)/.test(rot);
            }
            function acharSubmit(form) {
                if (!form) return null;
                var candidatos = form.querySelectorAll('button[type="submit"], input[type="submit"], button:not([type])');
                for (var i = 0; i < candidatos.length; i++) {
                    if (visivel(candidatos[i])) return candidatos[i];
                }
                return null;
            }
            var senhas = Array.from(document.querySelectorAll('input[type="password"]')).filter(visivel);
            var pass = senhas[0] || null;
            var user = null;
            var form = pass ? pass.form : null;
            if (form) {
                var doForm = Array.from(form.querySelectorAll('input')).filter(ehUsuario);
                user = doForm[0] || null;
            }
            if (!user) {
                var todos = Array.from(document.querySelectorAll('input')).filter(ehUsuario);
                user = todos[0] || null;
                if (!form && user) form = user.form;
            }
            var submit = acharSubmit(form);
            return { href: window.location.href, user: user, pass: pass, submit: submit };
        })()
        """
}
