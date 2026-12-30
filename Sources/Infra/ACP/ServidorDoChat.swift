import Aplicacao
import Dominio
import Foundation

/// As únicas ferramentas do Claude numa conversa, numa rotina ou no Feed. Aqui só se traduz: as travas estão em `Atendente`, em
/// `Preparo` e em `Curadoria`.
struct ServidorDoChat: ServidorEmbutido {
    static let nome = "chat"
    static let declaracoes = [visivel(ServidorMCP.descricao)]
    /// Cada capacidade ligada acrescenta as suas.
    static let porCapacidade: [CapacidadeDoChat: [JSON]] = [
        .pessoal: [visivel(ServidorMCP.descricaoPessoal)], .agente: [visivel(verAgente)],
        .tarefas: [visivel(proporTarefa)], .mac: [visivel(moverParaLixeira)], .pesquisa: [visivel(pesquisar)], .paginas: [visivel(abrirPagina)],
        .navegador: [visivel(navegar), visivel(verPagina), visivel(agirNaPagina), visivel(usarLogin), visivel(pedirControle)],
        .rotinas: [visivel(criarRotina)], .acompanhar: [visivel(acompanhar)], .planejar: [visivel(planejar)], .delegar: [visivel(delegar)], .pendencias: [visivel(verPendencias)], .mudarPendencias: [visivel(mudarPendencia)],
        .avisos: [visivel(avisar), visivel(nadaNovo)], .agenda: ferramentasDaAgenda, .feed: [visivel(publicarNoFeed), visivel(nadaNovo)],
        .assuntos: [visivel(verAssunto)],
        // As do raciocínio ficam sem `visivel`: o Claude carrega o esquema pela busca de ferramentas, só quando vai usar.
        .investigar: ArgumentosDaInvestigacao.declaracoes(comPessoais: true, privado: false),
        .hipoteses: [registrarHipotese], .simular: [simularAcao],
        .espaco: ArgumentosDoEspaco.doEspaco, .visita: [visivel(ArgumentosDoEspaco.terminarVisita)],
    ]

    let ferramentas: any FerramentasDoChat
    var calendario = Calendar.current
    var guardaDeLicoes: GuardaDeLicoes? = nil
    var sessaoDeGuarda: UUID = UUID()
    var canalDeGuarda: Canal = .sessaoDeAssunto
    var repositorioDeGuarda: Repositorio? = nil
    var turnoDeGuarda: @Sendable () -> UUID = { UUID() }

    var oferecidas: [JSON] {
        Self.declaracoes + CapacidadeDoChat.allCases.filter(ferramentas.capacidades.contains).flatMap { capacidade in
            let declaracoes = Self.porCapacidade[capacidade] ?? []
            // Numa Visita, o Espaço é tudo o que há: não faz sentido o Claude ter que procurar por ele.
            return capacidade == .espaco && ferramentas.capacidades.contains(.visita) ? declaracoes.map(Self.visivel) : declaracoes
        }
    }

    func chamar(_ ferramenta: String, _ argumentos: JSON) async -> JSON {
        if let guardaDeLicoes, oferecidas.contains(where: { $0["name"].comoTexto == ferramenta }) {
            let turno = turnoDeGuarda()
            let campos = Self.extrairCamposTexto(de: argumentos)
            if let orientacao = await guardaDeLicoes.avaliar(
                escopoSessao: sessaoDeGuarda,
                canal: canalDeGuarda,
                turno: turno,
                repositorio: repositorioDeGuarda,
                ferramenta: ferramenta,
                argumentos: campos,
                nativa: false
            ) {
                await guardaDeLicoes.confirmarEnvio(orientacao, canal: canalDeGuarda, turno: turno)
                let texto = orientacao.mensagemAoModelo
                await ferramentas.entregou(texto.count)
                return Self.texto(texto)
            }
        }
        let resposta = await executar(ferramenta, argumentos)
        if let texto = resposta["result"]["content"].comoLista.first?["text"].comoTexto {
            await ferramentas.entregou(texto.count)
        }
        return resposta
    }

    private static func extrairCamposTexto(de argumentos: JSON) -> [String: String] {
        guard case .objeto(let mapa) = argumentos else { return [:] }
        var resultado: [String: String] = [:]
        for (chave, valor) in mapa {
            switch valor {
            case .texto(let s):
                resultado[chave] = s
                // Se `alvo` vier como `dono/repo#42`, extrai também o repositório para a Guarda achar o projeto.
                if chave == "alvo", let parsed = AlvoDeAcompanhamento(pr: s), case let .pr(repo, _) = parsed {
                    resultado["_repositorio_inferido"] = repo.description
                }
            case .lista(let itens):
                let textos = itens.compactMap(\.comoTexto)
                if !textos.isEmpty { resultado[chave] = textos.joined(separator: " ") }
            default:
                break
            }
        }
        return resultado
    }

    private func executar(_ ferramenta: String, _ argumentos: JSON) async -> JSON {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let limite = argumentos["limite"].comoInteiro(em: 1...10)
        guard oferecidas.contains(where: { $0["name"].comoTexto == ferramenta }) else { return Self.desconhecida(ferramenta) }
        do {
            switch ferramenta {
            case ServidorMCP.ferramenta, ServidorMCP.ferramentaPessoal:
                let pergunta = campo("pergunta")
                guard !pergunta.isEmpty else { return Self.texto("Faltou a `pergunta`.", erro: true) }
                if ferramenta == ServidorMCP.ferramenta {
                    let projeto = campo("projeto")
                    return Self.texto(try await ferramentas.buscarMemoria(pergunta, projeto: projeto.isEmpty ? nil : projeto, limite: limite))
                }
                let periodo = try ServidorMCP.periodo(argumentos, calendario: calendario)
                return Self.texto(try await ferramentas.buscarPessoal(pergunta, periodo: periodo, limite: limite))
            case "ver_agente":
                return Self.texto(try await ferramentas.verAgente())
            case "propor_tarefa":
                return Self.texto(try await ferramentas.proporTarefa(
                    repositorio: campo("repositorio"), titulo: campo("titulo"), instrucoes: campo("instrucoes")
                ))
            case "mover_para_lixeira":
                let caminhos = argumentos["caminhos"].comoLista.compactMap(\.comoTexto)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                guard !caminhos.isEmpty else { return Self.texto("Faltaram os `caminhos`.", erro: true) }
                return Self.texto(try await ferramentas.moverParaLixeira(Array(caminhos.prefix(Self.maximoNaLixeira))))
            case "pesquisar":
                let consulta = campo("consulta")
                guard !consulta.isEmpty else { return Self.texto("Faltou a `consulta`.", erro: true) }
                return Self.texto(try await ferramentas.pesquisar(consulta))
            case "abrir_pagina":
                let endereco = campo("endereco")
                guard !endereco.isEmpty else { return Self.texto("Faltou o `endereco`.", erro: true) }
                return Self.texto(try await ferramentas.abrirPagina(endereco))
            case "navegar":
                let endereco = campo("endereco")
                guard !endereco.isEmpty else { return Self.texto("Faltou o `endereco`.", erro: true) }
                return Self.texto(try await ferramentas.navegar(endereco))
            case "ver_pagina":
                let parte = argumentos["parte"].comoInteiro(em: 1...10_000) ?? 1
                return Self.texto(try await ferramentas.verPagina(parte: parte))
            case "agir_na_pagina":
                guard case .lista(let itens) = argumentos["acoes"] else {
                    return Self.texto("O campo `acoes` precisa ser uma lista.", erro: true)
                }
                var acoes: [AcaoNaPagina] = []
                for item in itens {
                    let tipo = (item["acao"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let codigo = (item["codigo"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    switch tipo {
                    case "clicar":
                        guard !codigo.isEmpty else { return Self.texto("Faltou o `codigo` em `clicar`.", erro: true) }
                        acoes.append(.clicar(codigo: codigo))
                    case "preencher":
                        guard !codigo.isEmpty else { return Self.texto("Faltou o `codigo` em `preencher`.", erro: true) }
                        guard let texto = item["texto"].comoTexto else { return Self.texto("Faltou o `texto` em `preencher`.", erro: true) }
                        acoes.append(.preencher(codigo: codigo, texto: texto, enter: item["enter"].comoLogico == true))
                    case "rolar":
                        let direcao = (item["direcao"].comoTexto ?? "baixo").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard direcao == "baixo" || direcao == "cima" else {
                            return Self.texto("A `direcao` em `rolar` é `baixo` ou `cima`.", erro: true)
                        }
                        acoes.append(.rolar(codigo: codigo.isEmpty ? nil : codigo, paraBaixo: direcao != "cima"))
                    default:
                        return Self.texto("Ação desconhecida em `agir_na_pagina`: `\(tipo)`. Use `clicar`, `preencher` ou `rolar`.", erro: true)
                    }
                }
                return Self.texto(try await ferramentas.agirNaPagina(acoes))
            case "usar_login":
                let nome = campo("login")
                return Self.texto(try await ferramentas.usarLogin(nome.isEmpty ? nil : nome))
            case "pedir_controle":
                let motivo = campo("motivo")
                guard !motivo.isEmpty else { return Self.texto("Faltou o `motivo`.", erro: true) }
                return Self.texto(try await ferramentas.pedirControle(motivo))
            case "criar_rotina":
                return Self.texto(try await ferramentas.criarRotina(try pedidoDeRotina(argumentos, tipoEm: "tipo")))
            case _ where ArgumentosDaInvestigacao.nomes.contains(ferramenta):
                return Self.texto(try await ferramentas.investigar(
                    try ArgumentosDaInvestigacao.ler(ferramenta, argumentos, calendario: calendario, comPessoais: true)
                ))
            case "registrar_hipotese":
                let texto = campo("texto")
                guard !texto.isEmpty else { return Self.texto("Faltou o `texto` da hipótese.", erro: true) }
                let projeto = campo("projeto")
                return Self.texto(try await ferramentas.registrarHipotese(PedidoDeHipotese(
                    texto: texto, comoConfirmar: campo("como_confirmar"), projeto: projeto.isEmpty ? nil : projeto,
                    pessoas: argumentos["pessoas"].comoLista.compactMap(\.comoTexto)
                )))
            case "simular_acao":
                return Self.texto(try await ferramentas.simular(try pedidoDeSimulacao(argumentos)))
            case "acompanhar":
                let ate = try ServidorMCP.periodo(["ate": argumentos["ate"]], calendario: calendario)?.end
                let titulo = campo("titulo")
                let cron = campo("cron")
                let trecho = campo("trecho")
                let produto = campo("produto")
                let variante = campo("variante")
                let moeda = campo("moeda")
                let conta = campo("conta")
                let participante = campo("participante")
                let calendarioNome = campo("calendario")
                let limite = argumentos["limite_centavos"].comoInteiro(em: 0...100_000_000_000_000)
                let ocorrencia = campo("ocorrencia").isEmpty ? nil : ISO8601DateFormatter().date(from: campo("ocorrencia"))
                return Self.texto(try await ferramentas.acompanhar(PedidoDeAcompanhamento(
                    tipo: campo("tipo"),
                    alvo: campo("alvo"),
                    titulo: titulo.isEmpty ? nil : titulo,
                    cron: cron.isEmpty ? nil : cron,
                    fim: ate,
                    pedeAnalise: argumentos["analise"].comoLogico == true,
                    trecho: trecho.isEmpty ? nil : trecho,
                    produto: produto.isEmpty ? nil : produto,
                    variante: variante.isEmpty ? nil : variante,
                    moeda: moeda.isEmpty ? nil : moeda,
                    limiteEmCentavos: limite,
                    conta: conta.isEmpty ? nil : conta,
                    participante: participante.isEmpty ? nil : participante,
                    calendario: calendarioNome.isEmpty ? nil : calendarioNome,
                    ocorrencia: ocorrencia
                )))
            case "planejar":
                let objetivo = campo("objetivo")
                guard !objetivo.isEmpty else { return Self.texto("Faltou o `objetivo` do plano.", erro: true) }
                guard case .lista(let etapasJSON) = argumentos["etapas"], !etapasJSON.isEmpty else {
                    return Self.texto("Informe a lista `etapas` com pelo menos uma etapa.", erro: true)
                }
                var etapas: [PedidoDeEtapa] = []
                for item in etapasJSON {
                    let codigo = (item["codigo"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let repo = (item["repositorio"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let resultado = (item["resultado_esperado"].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let criteriosBrutos = item["criterios"].comoLista.compactMap(\.comoTexto)
                    var criterios: [CriterioDeAceite] = []
                    for c in criteriosBrutos {
                        guard let valido = CriterioDeAceite(rawValue: c) else {
                            return Self.texto("Critério de aceite inválido: `\(c)`. Use `prEmRascunho`, `ciAprovado`, `testesPassaram` ou `decisaoHumana`.", erro: true)
                        }
                        criterios.append(valido)
                    }
                    let deps = item["depende_de"].comoLista.compactMap(\.comoTexto)
                    let orcamento = item["tentativas"].comoInteiro(em: 1...5) ?? 2
                    etapas.append(PedidoDeEtapa(
                        codigo: codigo, repositorio: repo, resultadoEsperado: resultado,
                        criterios: criterios, dependeDe: deps, orcamentoDeTentativas: orcamento
                    ))
                }
                return Self.texto(try await ferramentas.planejar(PedidoDePlano(objetivo: objetivo, etapas: etapas)))
            case "delegar":
                let especialista = campo("especialista")
                let pergunta = campo("pergunta")
                guard !especialista.isEmpty, !pergunta.isEmpty else {
                    return Self.texto("Informe `especialista` e `pergunta`.", erro: true)
                }
                var ferrs: Set<FerramentaDeLeitura> = []
                for nome in argumentos["ferramentas"].comoLista.compactMap(\.comoTexto) {
                    guard let valida = FerramentaDeLeitura(rawValue: nome) else {
                        return Self.texto("Ferramenta de leitura inválida: `\(nome)`.", erro: true)
                    }
                    ferrs.insert(valida)
                }
                var repos: [Repositorio] = []
                for textoRepo in argumentos["projetos"].comoLista.compactMap(\.comoTexto) {
                    guard let repo = Repositorio(textoRepo) else {
                        return Self.texto("Repositório inválido em `projetos`: `\(textoRepo)`.", erro: true)
                    }
                    repos.append(repo)
                }
                return Self.texto(try await ferramentas.delegar(PedidoDeDelegacao(
                    especialista: especialista, pergunta: pergunta, ferramentas: ferrs, projetos: repos
                )))
            case "ver_pendencias":
                return Self.texto(try await ferramentas.verPendencias(pessoais: argumentos["pessoais"].comoLogico == true))
            case "mudar_pendencia":
                guard let acao = PedidoDePendencia.Acao(rawValue: campo("acao")) else {
                    return Self.texto("A `acao` é `abrir`, `concluir`, `adiar` ou `descartar`.", erro: true)
                }
                let tipoTexto = campo("tipo")
                let tipo: Pendencia.Tipo?
                if tipoTexto.isEmpty {
                    tipo = nil
                } else if let valido = Pendencia.Tipo(rawValue: tipoTexto) {
                    tipo = valido
                } else {
                    return Self.texto("O `tipo` é `euDevo`, `meDevem`, `prazo` ou `revisar`.", erro: true)
                }
                let prazo = try Self.dia(campo("prazo"), campo: "prazo", calendario: calendario)
                let ate = try Self.dia(campo("ate"), campo: "ate", calendario: calendario)
                let pessoas = argumentos["pessoas"].comoLista.compactMap(\.comoTexto)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let idTexto = campo("id")
                let tituloTexto = campo("titulo")
                let detalheTexto = campo("detalhe")
                let projetoTexto = campo("projeto")
                let motivoTexto = campo("motivo")
                return Self.texto(try await ferramentas.mudarPendencia(PedidoDePendencia(
                    acao: acao,
                    id: idTexto.isEmpty ? nil : idTexto,
                    tipo: tipo,
                    titulo: tituloTexto.isEmpty ? nil : tituloTexto,
                    detalhe: detalheTexto.isEmpty ? nil : detalheTexto,
                    prazo: prazo,
                    pessoas: pessoas,
                    projeto: projetoTexto.isEmpty ? nil : projetoTexto,
                    ate: ate,
                    motivo: motivoTexto.isEmpty ? nil : motivoTexto
                )))
            case "avisar":
                let assunto = campo("assunto")
                return Self.texto(try await ferramentas.avisar(campo("titulo"), campo("mensagem"), assunto: assunto.isEmpty ? nil : assunto))
            case "nada_novo":
                return Self.texto(try await ferramentas.nadaNovo(campo("motivo")))
            case "publicar_no_feed":
                let preco = campo("preco")
                // O modelo às vezes manda um tema só, fora da lista.
                let temas = argumentos["temas"].comoTexto.map { [$0] } ?? argumentos["temas"].comoLista.compactMap(\.comoTexto)
                return Self.texto(try await ferramentas.publicarNoFeed(PropostaDeItem(
                    tipo: campo("tipo"), titulo: campo("titulo"), resumo: campo("resumo"), porque: campo("porque"), temas: temas, link: campo("link"),
                    preco: preco.isEmpty ? nil : preco
                )))
            case "ver_assunto":
                let codigo = campo("codigo")
                guard !codigo.isEmpty else { return Self.texto("Faltou o `codigo` (A1…) do assunto.", erro: true) }
                return Self.texto(try await ferramentas.verAssunto(codigo))
            case _ where ArgumentosDoEspaco.nomes.contains(ferramenta):
                return Self.texto(try await ferramentas.usarEspaco(try ArgumentosDoEspaco.ler(ferramenta, argumentos)))
            case _ where Self.nomesDaAgenda.contains(ferramenta):
                return try await chamarAgenda(ferramenta, argumentos)
            default:
                return Self.desconhecida(ferramenta)
            }
        } catch {
            return Self.texto("\(error)", erro: true)
        }
    }

    // MARK: Argumentos com mais de um dono

    /// Os campos de uma rotina, iguais em `criar_rotina` e em `simular_acao`, que já usa `tipo` para outra coisa.
    private func pedidoDeRotina(_ argumentos: JSON, tipoEm campoDoTipo: String) throws -> PedidoDeRotina {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let ate = try ServidorMCP.periodo(["ate": argumentos["ate"]], calendario: calendario)?.end
        let tipo = campo(campoDoTipo)
        guard let tipo = tipo.isEmpty ? .lembrete : Rotina.Tipo(rawValue: tipo), tipo != .acompanhamento else {
            throw ArgumentosDaInvestigacao.Invalido(
                description: "O `\(campoDoTipo)` é `lembrete`, `alerta` ou `pesquisa`. Para acompanhar sem gastar o plano, use `acompanhar`."
            )
        }
        return PedidoDeRotina(
            tipo: tipo, titulo: campo("titulo"), objetivo: campo("texto"), cron: campo("cron"),
            // Sem dizer, é uma vez só: repetir por engano incomoda mais.
            umaVez: argumentos["repete"].comoLogico != true, fim: ate
        )
    }

    /// Quem confere os campos que faltam é o Simulador, que diz o que cada `tipo` pede. Aqui só o que não dá para traduzir.
    private func pedidoDeSimulacao(_ argumentos: JSON) throws -> PedidoDeSimulacao {
        func campo(_ nome: String) -> String { (argumentos[nome].comoTexto ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func opcional(_ nome: String) -> String? { campo(nome).isEmpty ? nil : campo(nome) }
        func invalido(_ texto: String) -> ArgumentosDaInvestigacao.Invalido { .init(description: texto) }
        let caminhos = argumentos["caminhos"].comoLista.compactMap(\.comoTexto)

        switch campo("tipo") {
        case "comando": return .comando(campo("comando"))
        case "editar": return .editar(caminhos)
        case "lixeira": return .lixeira(caminhos)
        case "pagina": return .pagina(campo("endereco"))
        case "navegar": return .navegar(campo("endereco"))
        case "evento":
            guard let acao = MudancaNaAgenda.Tipo(rawValue: campo("acao")) else {
                throw invalido("O tipo `evento` pede a `acao`: `criar`, `mudar` ou `apagar`.")
            }
            return .evento(acao, codigo: opcional("codigo"), daquiEmDiante: argumentos["daqui_em_diante"].comoLogico == true)
        case "pendencia":
            guard let acao = PedidoDePendencia.Acao(rawValue: campo("acao")) else {
                throw invalido("O tipo `pendencia` pede a `acao`: `abrir`, `concluir`, `adiar` ou `descartar`.")
            }
            return .pendencia(acao, codigo: campo("codigo"))
        case "rotina": return .rotina(try pedidoDeRotina(argumentos, tipoEm: "tipo_da_rotina"))
        case "tarefa": return .tarefa(repositorio: campo("repositorio"), titulo: opcional("titulo"))
        default:
            throw invalido(
                "O `tipo` é `comando`, `editar`, `lixeira`, `pagina`, `navegar`, `evento`, `pendencia`, `rotina` ou `tarefa`."
            )
        }
    }

    // MARK: Declarações

    static let maximoNaLixeira = 50

    private static func visivel(_ declaracao: JSON) -> JSON {
        guard case .objeto(var campos) = declaracao else { return declaracao }
        campos["_meta"] = sempreVisivel
        return .objeto(campos)
    }

    private static let verAgente: JSON = [
        "name": "ver_agente",
        "description": "Mostra o que o agente está fazendo agora, a fila e as últimas tarefas, com o resultado e o PR de cada uma.",
        "inputSchema": ["type": "object", "properties": [:]],
        "annotations": ["readOnlyHint": true],
    ]

    private static let proporTarefa: JSON = [
        "name": "propor_tarefa",
        "description": """
            Mostra à pessoa um cartão com uma tarefa para o agente fazer num repositório. Não cria nada: só ela confirma, e \
            pode mudar o texto antes. Use só quando ela pedir que algo seja feito.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "repositorio": ["type": "string", "description": "`dono/repo`, um dos que o agente cuida."],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Proposta.maximoDoTitulo)),
                    "description": "Uma linha, no imperativo. Vira o título do pull request, que pode ser público.",
                ],
                "instrucoes": [
                    "type": "string", "maxLength": .numero(Double(Proposta.maximoDasInstrucoes)),
                    "description": """
                        O pedido completo, para quem não viu esta conversa: objetivo, o que já se sabe, restrições e como \
                        confirmar. Sem nada privado nem de outro projeto.
                        """,
                ],
            ],
            "required": ["repositorio", "titulo", "instrucoes"],
        ],
    ]

    private static let moverParaLixeira: JSON = [
        "name": "mover_para_lixeira",
        "description": """
            Move arquivos ou pastas deste Mac para a Lixeira, de onde a pessoa pode recuperar. Use no lugar de `rm`. O app \
            pede a aprovação dela quando precisa, uma vez para todos os caminhos.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "caminhos": [
                    "type": "array", "items": ["type": "string"], "maxItems": .numero(Double(maximoNaLixeira)),
                    "description": "Caminhos completos ou começando com ~.",
                ],
            ],
            "required": ["caminhos"],
        ],
    ]

    // todo: criar uma anotação para especificar ferramentas, para evitar repetição de schema e padronização

    private static let criarRotina: JSON = [
        "name": "criar_rotina",
        "description": """
            Agenda um lembrete, um alerta ou uma pesquisa, que o app roda sozinho neste Mac na hora marcada. Se a pessoa pediu nesta \
            conversa, já fica criado, e ela pode desfazer. Senão, ela recebe um cartão para confirmar. A resposta diz qual dos dois \
            aconteceu.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "tipo": [
                    "type": "string", "enum": ["lembrete", "alerta", "pesquisa"],
                    "description": """
                        `lembrete`, o padrão, só notifica. `alerta` confere se algo aconteceu e avisa quando acontecer. `pesquisa` traz o \
                        que há de novo sobre um assunto. Os dois últimos usam o Claude a cada vez.
                        """,
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Rotina.maximoDoTitulo)),
                    "description": "Do que se trata, em poucas palavras. Num lembrete, é o título da notificação.",
                ],
                "texto": [
                    "type": "string", "maxLength": .numero(Double(Rotina.maximoDoObjetivo)),
                    "description": """
                        Num lembrete, o detalhe que ajuda na hora, se houver. Num alerta ou numa pesquisa, é obrigatório: o que procurar, onde e \
                        quando avisar, para quem não viu esta conversa.
                        """,
                ],
                "cron": [
                    "type": "string",
                    "description": """
                        Quando, no fuso deste Mac, em 5 campos: minuto, hora, dia do mês, mês e dia da semana (0 é domingo). Para uma \
                        data, diga o dia e o mês: `0 9 5 3 *` é 5 de março às 9h. Não há ano: vale a próxima vez que a data chegar.
                        """,
                ],
                "repete": [
                    "type": "boolean",
                    "description": "Verdadeiro só se a pessoa quer que se repita, com no mínimo 30 minutos entre uma vez e outra. Um alerta quase sempre se repete. Sem isto, roda uma vez só.",
                ],
                "ate": [
                    "type": "string",
                    "description": "Só com `repete`: o último dia, como AAAA-MM-DD. Sem ele, expira em 30 dias, e a pessoa pode renovar.",
                ],
            ],
            "required": ["titulo", "cron"],
        ],
    ]

    private static let acompanhar: JSON = [
        "name": "acompanhar",
        "description": """
            Cria um Acompanhamento que confere uma fonte em código neste Mac, sem gastar o plano do Claude a cada verificação, e \
            só avisa quando uma condição abre ou o critério se cumpre. Para PRs, aceita `dono/repo#número` ou a URL do PR.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "tipo": [
                    "type": "string",
                    "enum": ["pr", "release", "rss", "pagina", "preco", "email", "reuniao"],
                    "description": "Tipo da fonte a acompanhar.",
                ],
                "alvo": [
                    "type": "string",
                    "description": "Identificador do alvo (ex.: `dono/repo#42` ou URL do PR, repositório, URL ou conversa).",
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Rotina.maximoDoTitulo)),
                    "description": "Título curto do acompanhamento.",
                ],
                "cron": [
                    "type": "string",
                    "description": "Cadência em 5 campos cron. Sem informar, usa a cada 30 minutos (`0,30 * * * *`).",
                ],
                "ate": [
                    "type": "string",
                    "description": "Data limite no formato AAAA-MM-DD. Sem informar, usa a validade padrão.",
                ],
                "analise": [
                    "type": "boolean",
                    "description": "Se verdadeiro, pede uma sessão de análise do Claude quando houver mudança. Padrão falso.",
                ],
                "trecho": ["type": "string", "description": "Título do trecho (só para `pagina`)."],
                "produto": ["type": "string", "description": "Nome do produto (só para `preco`)."],
                "variante": ["type": "string", "description": "Variante opcional (só para `preco`)."],
                "moeda": ["type": "string", "description": "Código da moeda, ex.: BRL (só para `preco`)."],
                "limite_centavos": ["type": "integer", "description": "Limite de preço em centavos (só para `preco`)."],
                "conta": ["type": "string", "description": "Conta de e-mail (só para `email`)."],
                "participante": ["type": "string", "description": "E-mail do participante esperado (só para `email`)."],
                "calendario": ["type": "string", "description": "Nome do calendário (só para `reuniao`)."],
                "ocorrencia": ["type": "string", "description": "Data/hora ISO-8601 da ocorrência (só para `reuniao`)."],
            ],
            "required": ["tipo", "alvo"],
        ],
    ]

    private static let avisar: JSON = [
        "name": "avisar",
        "description": """
            Notifica a pessoa e põe a mensagem numa conversa, quando esta sessão terminar. Use uma vez, só para o que ela ainda não sabe.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Aviso.maximoDoTitulo)),
                    "description": "O que aconteceu, em poucas palavras. É o título da notificação.",
                ],
                "mensagem": [
                    "type": "string", "maxLength": .numero(Double(Aviso.maximoDaMensagem)),
                    "description": "O aviso completo, em Markdown, com a fonte. O começo aparece na notificação.",
                ],
                "assunto": [
                    "type": "string", "enum": .lista(Assunto.allCases.map { .texto($0.rawValue) }),
                    "description": "Tema do aviso, para respeitar o que a pessoa prefere receber.",
                ],
            ],
            "required": ["titulo", "mensagem"],
        ],
    ]

    private static let publicarNoFeed: JSON = [
        "name": "publicar_no_feed",
        "description": """
            Põe um item no feed da pessoa. Chame uma vez para cada item, depois de ver a página dele. O app confere e, se recusar, diz por quê.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "tipo": [
                    "type": "string", "enum": .lista(TipoDeItem.allCases.map { .texto($0.rawValue) }),
                    "description": "`noticia` é um fato recente. `achado` vale conhecer sem ser notícia. `promocao` tem preço ou condição especial.",
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(TriagemDoFeed.maximoDoTitulo)),
                    "description": "Uma linha, em português, com o que é.",
                ],
                "resumo": [
                    "type": "string", "maxLength": .numero(Double(TriagemDoFeed.maximoDoResumo)),
                    "description": "O que é e por que importa, em 1 ou 2 frases curtas e informais, como quem conta para um amigo. Uns 200 caracteres. Texto simples, sem links.",
                ],
                "porque": [
                    "type": "string", "maxLength": .numero(Double(TriagemDoFeed.maximoDoPorque)),
                    "description": "Uma frase que liga o item a um gosto da pessoa.",
                ],
                "temas": [
                    "type": "array", "minItems": 1, "maxItems": .numero(Double(TriagemDoFeed.maximoDeTemas)),
                    "items": ["type": "string", "maxLength": .numero(Double(TriagemDoFeed.maximoDoTema))],
                    "description": "De 1 a 3 temas curtos. O primeiro é o principal.",
                ],
                "link": ["type": "string", "description": "O endereço de uma página que você viu nesta sessão, copiado sem mudar nada."],
                "preco": [
                    "type": "string", "maxLength": .numero(Double(TriagemDoFeed.maximoDoPreco)),
                    "description": "Só em `promocao`: o preço ou a condição que está na página, como \"R$ 199, de R$ 299\".",
                ],
            ],
            "required": ["tipo", "titulo", "resumo", "porque", "temas", "link"],
        ],
    ]

    private static let verPendencias: JSON = [
        "name": "ver_pendencias",
        "description": "Lista as pendências abertas no Livro do app. Passe `pessoais: true` só quando a pergunta precisar das pendências de e-mail ou agenda.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "pessoais": [
                    "type": "boolean",
                    "description": "Verdadeiro para incluir pendências pessoais (e-mail, agenda ou conversas pessoais). Padrão: falso.",
                ],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ]

    private static let mudarPendencia: JSON = [
        "name": "mudar_pendencia",
        "description": "Abre, conclui, adia ou descarta uma pendência no Livro do app. Use `P1`, `P2`… ou o id devolvido por `ver_pendencias`.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "acao": [
                    "type": "string", "enum": ["abrir", "concluir", "adiar", "descartar"],
                    "description": "O que fazer no Livro de pendências.",
                ],
                "id": [
                    "type": "string",
                    "description": "Código curto (`P1`…) ou id da pendência, em `concluir`, `adiar` e `descartar`.",
                ],
                "tipo": [
                    "type": "string", "enum": ["euDevo", "meDevem", "prazo", "revisar"],
                    "description": "Tipo da pendência ao `abrir`. Padrão: `euDevo`.",
                ],
                "titulo": [
                    "type": "string", "maxLength": .numero(Double(Pendencia.maximoDoTitulo)),
                    "description": "Resumo curto da pendência ao `abrir`.",
                ],
                "detalhe": [
                    "type": "string", "maxLength": .numero(Double(Pendencia.maximoDoDetalhe)),
                    "description": "Contexto extra ao `abrir`.",
                ],
                "prazo": [
                    "type": "string",
                    "description": "Data limite no formato AAAA-MM-DD.",
                ],
                "pessoas": [
                    "type": "array", "items": ["type": "string"],
                    "description": "Nomes das pessoas envolvidas.",
                ],
                "projeto": [
                    "type": "string",
                    "description": "Repositório `dono/repo`, se ligado a um projeto.",
                ],
                "ate": [
                    "type": "string",
                    "description": "Data até quando `adiar`, no formato AAAA-MM-DD.",
                ],
                "motivo": [
                    "type": "string",
                    "description": "Motivo curto em `concluir` ou `descartar`.",
                ],
            ],
            "required": ["acao"],
        ],
    ]

    private struct DataInvalida: Error, CustomStringConvertible {
        let description: String
    }

    private static func dia(_ texto: String, campo: String, calendario: Calendar) throws -> Date? {
        guard !texto.isEmpty else { return nil }
        let partes = texto.split(separator: "-")
        guard partes.count == 3, partes[0].count == 4, partes[1].count == 2, partes[2].count == 2,
              let ano = Int(partes[0]), let mes = Int(partes[1]), let dia = Int(partes[2]),
              let data = calendario.date(from: DateComponents(year: ano, month: mes, day: dia)),
              calendario.component(.year, from: data) == ano,
              calendario.component(.month, from: data) == mes,
              calendario.component(.day, from: data) == dia
        else {
            throw DataInvalida(description: "O campo `\(campo)` precisa estar no formato AAAA-MM-DD.")
        }
        return data
    }

    private static let nadaNovo: JSON = [
        "name": "nada_novo",
        "description": "Termina sem avisar a pessoa: não aconteceu o que ela espera, ou não há nada que ela já não saiba.",
        "inputSchema": [
            "type": "object",
            "properties": ["motivo": ["type": "string", "maxLength": 300, "description": "Em uma frase, o que você conferiu e o que encontrou."]],
            "required": ["motivo"],
        ],
    ]

    private static let pesquisar: JSON = [
        "name": "pesquisar",
        "description": """
            Pesquisa na internet e traz títulos, endereços e trechos. Os trechos são curtos: abra as páginas em que a resposta se \
            apoia. Nada pessoal na consulta.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "consulta": [
                    "type": "string", "maxLength": .numero(Double(Navegador.maximoDaConsulta)),
                    "description": "Poucas palavras, como numa busca. Sem endereços.",
                ],
            ],
            "required": ["consulta"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    private static let abrirPagina: JSON = [
        "name": "abrir_pagina",
        "description": """
            Lê uma página, um PDF ou um texto da internet, sem cookies nem login. O app confere o endereço antes e pode pedir a \
            aprovação da pessoa.
            """,
        "inputSchema": [
            "type": "object",
            "properties": ["endereco": ["type": "string", "description": "O endereço completo, como veio da pessoa, da busca ou de outra página."]],
            "required": ["endereco"],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    private static let navegar: JSON = [
        "name": "navegar",
        "description": """
            Abre um endereço no Chrome do assistente, que roda JavaScript e guarda o login dos sites. Para só ler, use \
            abrir_pagina. O app confere o endereço e, num site novo, pode pedir a aprovação da pessoa.
            """,
        "inputSchema": [
            "type": "object",
            "properties": ["endereco": ["type": "string"]],
            "required": ["endereco"],
        ],
        "annotations": ["openWorldHint": true],
    ]

    private static let verPagina: JSON = [
        "name": "ver_pagina",
        "description": """
            Mostra o texto da página aberta, com um código em cada link, campo e botão. Os códigos mudam a cada ver_pagina e a \
            cada navegação.
            """,
        "inputSchema": [
            "type": "object",
            "properties": ["parte": ["type": "integer", "minimum": 1]],
        ],
        "annotations": ["readOnlyHint": true, "openWorldHint": true],
    ]

    private static let agirNaPagina: JSON = [
        "name": "agir_na_pagina",
        "description": """
            Clica, preenche ou rola, na ordem. Até 10 ações, com no máximo um clique ou Enter, no fim. Senha só por usar_login. \
            Enviar, comprar, publicar ou apagar passa pela pessoa.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "acoes": [
                    "type": "array",
                    "maxItems": .numero(Double(LoteDeAcoes.maximo)),
                    "items": [
                        "type": "object",
                        "properties": [
                            "acao": ["type": "string", "enum": ["clicar", "preencher", "rolar"]],
                            "codigo": ["type": "string", "description": "Como e12, do último ver_pagina. Em rolar, opcional."],
                            "texto": ["type": "string", "description": "Em preencher: o texto, ou a opção de uma lista."],
                            "enter": ["type": "boolean", "description": "Em preencher: aperta Enter depois, o que costuma enviar o formulário."],
                            "direcao": ["type": "string", "enum": ["baixo", "cima"]],
                        ],
                        "required": ["acao"],
                    ],
                ],
            ],
            "required": ["acoes"],
        ],
        "annotations": ["openWorldHint": true],
    ]

    private static let usarLogin: JSON = [
        "name": "usar_login",
        "description": "Entra no site aberto com um login que a pessoa salvou. Você não vê a senha. Sem login, vale o único do site.",
        "inputSchema": [
            "type": "object",
            "properties": ["login": ["type": "string", "description": "O nome do login."]],
        ],
        "annotations": ["openWorldHint": true],
    ]

    private static let pedirControle: JSON = [
        "name": "pedir_controle",
        "description": "Passa o Chrome à pessoa num CAPTCHA, num código por SMS ou num pagamento, e espera ela devolver.",
        "inputSchema": [
            "type": "object",
            "properties": ["motivo": ["type": "string", "maxLength": .numero(Double(Piloto.maximoDoMotivoDoControle))]],
            "required": ["motivo"],
        ],
    ]

    private static let registrarHipotese: JSON = [
        "name": "registrar_hipotese",
        "description": """
            Anota uma suspeita ainda não comprovada, para conferir depois. A pessoa vê a nota e pode desfazer, e só ela confirma \
            ou refuta.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "texto": ["type": "string", "maxLength": .numero(Double(Hipotese.maximoDoTexto)), "description": "A suspeita, numa frase."],
                "como_confirmar": [
                    "type": "string", "maxLength": .numero(Double(Hipotese.maximoDoTexto)),
                    "description": "Opcional. O que mostraria que ela é verdadeira ou falsa.",
                ],
                "projeto": ["type": "string", "description": "Opcional. `dono/repo` a que ela se refere."],
                "pessoas": [
                    "type": "array", "items": ["type": "string"], "maxItems": .numero(Double(Hipotese.maximoDePessoas)),
                    "description": "Opcional. Quem tem a ver com ela.",
                ],
            ],
            "required": ["texto"],
        ],
    ]

    private static let simularAcao: JSON = [
        "name": "simular_acao",
        "description": """
            Mostra o que uma ação faria, sem fazer nada: se passaria sozinha, pelo revisor ou por um cartão, se volta atrás, o que \
            alcança e o que pode custar.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "tipo": [
                    "type": "string",
                    "enum": ["comando", "editar", "lixeira", "pagina", "navegar", "evento", "pendencia", "rotina", "tarefa"],
                ],
                "comando": ["type": "string", "description": "Só para `comando`: o comando de terminal."],
                "caminhos": ["type": "array", "items": ["type": "string"], "description": "Só para `editar` e `lixeira`."],
                "endereco": ["type": "string", "description": "Só para `pagina` e `navegar`."],
                "acao": [
                    "type": "string", "enum": ["criar", "mudar", "apagar", "abrir", "concluir", "adiar", "descartar"],
                    "description": "Para `evento` (`criar`, `mudar`, `apagar`) e `pendencia` (`abrir`, `concluir`, `adiar`, `descartar`).",
                ],
                "codigo": ["type": "string", "description": "O `E…` do evento ou o `P…` da pendência, desta conversa."],
                "daqui_em_diante": ["type": "boolean", "description": "Só para `evento` que se repete."],
                "tipo_da_rotina": ["type": "string", "enum": ["lembrete", "alerta", "pesquisa"], "description": "Só para `rotina`."],
                "titulo": ["type": "string", "description": "Para `rotina` e `tarefa`."],
                "texto": ["type": "string", "description": "Só para `rotina`: o detalhe ou o que procurar."],
                "cron": ["type": "string", "description": "Só para `rotina`: 5 campos, no fuso deste Mac."],
                "repete": ["type": "boolean", "description": "Só para `rotina`."],
                "ate": ["type": "string", "description": "Só para `rotina` que se repete: o último dia, como AAAA-MM-DD."],
                "repositorio": ["type": "string", "description": "Só para `tarefa`: `dono/repo`."],
            ],
            "required": ["tipo"],
        ],
        "annotations": ["readOnlyHint": true],
    ]

    private static let verAssunto: JSON = [
        "name": "ver_assunto",
        "description": """
            Lê as mensagens de outro assunto da conversa pelo código que aparece no bloco `<assuntos>`. Use só quando a pessoa se \
            referir a ele. Um assunto com "(marcado)" leu dados pessoais ou um texto suspeito, e lê-lo marca este assunto também.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "codigo": ["type": "string", "description": "o código do assunto, como A2, que aparece em <assuntos>"],
            ],
            "required": ["codigo"],
        ],
        "annotations": ["readOnlyHint": true],
    ]

    private static let planejar: JSON = [
        "name": "planejar",
        "description": """
            Propõe um Plano com até 10 etapas verificáveis (repositório, resultado esperado, critérios de aceite, dependências e orçamento). \
            Mostra um cartão para a pessoa confirmar sem começar nada.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "objetivo": ["type": "string", "description": "Objetivo do plano pedido pela pessoa."],
                "etapas": [
                    "type": "array", "minItems": 1, "maxItems": 10,
                    "items": [
                        "type": "object",
                        "properties": [
                            "codigo": ["type": "string", "description": "Código único curto da etapa (ex.: E1, E2)."],
                            "repositorio": ["type": "string", "description": "Repositório marcado no formato `dono/repo`."],
                            "resultado_esperado": ["type": "string", "description": "O que esta etapa precisa entregar."],
                            "criterios": [
                                "type": "array", "minItems": 1,
                                "items": ["type": "string", "enum": ["prEmRascunho", "ciAprovado", "testesPassaram", "decisaoHumana"]],
                            ],
                            "depende_de": ["type": "array", "items": ["type": "string"]],
                            "tentativas": ["type": "integer", "minimum": 1, "maximum": 5],
                        ],
                        "required": ["codigo", "repositorio", "resultado_esperado", "criterios"],
                    ],
                ],
            ],
            "required": ["objetivo", "etapas"],
        ],
    ]

    private static let delegar: JSON = [
        "name": "delegar",
        "description": """
            Propõe delegar uma análise somente leitura a um Perfil de especialista configurado pela pessoa (Pesquisador + Conferente, 2 sessões do Claude). \
            Mostra o cartão com as permissões efetivas e projetos excluídos sem começar nada.
            """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "especialista": ["type": "string", "description": "Nome do Perfil de especialista."],
                "pergunta": ["type": "string", "description": "O que investigar e conferir."],
                "ferramentas": [
                    "type": "array",
                    "items": ["type": "string", "enum": ["pesquisa", "paginas", "memoria", "pessoal", "pendencias", "agente", "investigar"]],
                ],
                "projetos": ["type": "array", "items": ["type": "string", "description": "Repositórios `dono/repo` no escopo."]],
            ],
            "required": ["especialista", "pergunta"],
        ],
    ]
}
