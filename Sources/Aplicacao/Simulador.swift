import Dominio
import Foundation

/// O que o Simulador precisa saber da Sessão que pede.
public struct ContextoDaSimulacao: Sendable {
    public let conversa: Chat.ID
    public let porteiro: Porteiro.Contexto
    public let pasta: URL
    public let capacidades: Set<CapacidadeDoChat>
    /// Os `P1`… que `ver_pendencias` mostrou nesta Sessão.
    public let pendencias: [String: Pendencia.ID]
    /// A mensagem mais nova da pessoa, para o Agendador montar a Rotina.
    public let suas: String
    public let leuPessoal: Bool

    public init(
        conversa: Chat.ID, porteiro: Porteiro.Contexto, pasta: URL, capacidades: Set<CapacidadeDoChat>,
        pendencias: [String: Pendencia.ID] = [:], suas: String = "", leuPessoal: Bool = false
    ) {
        self.conversa = conversa
        self.porteiro = porteiro
        self.pasta = pasta
        self.capacidades = capacidades
        self.pendencias = pendencias
        self.suas = suas
        self.leuPessoal = leuPessoal
    }
}

/// Mostra o que uma ação faria, sem fazer nada: lê o que precisa, pergunta ao Porteiro e monta o texto. Não chama o
/// Revisor, não mostra cartão e não muda nada.
public struct Simulador: Sendable {
    public static let comeco = "Simulação: nada foi feito."
    public static let fim = "O que eu não prevejo: a decisão do Revisor, a saída do comando e o conteúdo da página."
    static let maximoDeCaminhos = 20
    static let maximoDeLicoes = 5

    private let porteiro: Porteiro?
    private let sandbox: SandboxDaSessao?
    private let casa: String?
    private let agenda: AgendaDoAssistente?
    private let piloto: Piloto?
    private let livro: Livro?
    private let agendador: Agendador?
    private let estadoDoAgente: @Sendable () async -> Estado
    private let limites: Limites
    private let repositorios: [Repositorio]
    private let projetos: CadernoDeProjetos?
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone

    public init(
        porteiro: Porteiro?, sandbox: SandboxDaSessao?, casa: String?, agenda: AgendaDoAssistente?, piloto: Piloto?,
        livro: Livro?, agendador: Agendador?, estadoDoAgente: @escaping @Sendable () async -> Estado, limites: Limites,
        repositorios: [Repositorio], projetos: CadernoDeProjetos?, agora: @escaping @Sendable () -> Date = { .now },
        fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.porteiro = porteiro
        self.sandbox = sandbox
        self.casa = casa
        self.agenda = agenda
        self.piloto = piloto
        self.livro = livro
        self.agendador = agendador
        self.estadoDoAgente = estadoDoAgente
        self.limites = limites
        self.repositorios = repositorios
        self.projetos = projetos
        self.agora = agora
        self.fuso = fuso
    }

    public func simular(_ pedido: PedidoDeSimulacao, em contexto: ContextoDaSimulacao) async throws -> String {
        let ficha = switch pedido {
        case .comando(let texto): try await comando(texto, contexto)
        case .editar(let caminhos): try await arquivos(caminhos, lixeira: false, contexto)
        case .lixeira(let caminhos): try await arquivos(caminhos, lixeira: true, contexto)
        case .pagina(let endereco): try await pagina(endereco, contexto)
        case .navegar(let endereco): try await navegar(endereco, contexto)
        case .evento(let tipo, let codigo, let daquiEmDiante): try await evento(tipo, codigo, daquiEmDiante, contexto)
        case .pendencia(let acao, let codigo): try await pendencia(acao, codigo, contexto)
        case .rotina(let pedido): try await rotina(pedido, contexto)
        case .tarefa(let repositorio, let titulo): try await tarefa(repositorio, titulo, contexto)
        }
        return ficha.texto
    }

    // MARK: A ficha

    /// As partes que toda Simulação mostra.
    private struct Ficha {
        var acao: String
        var encaminhamento: String
        var motivo: String
        var molde = "nenhum."
        var volta: String
        var alcanca: String
        var custa: String
        var mais: [String] = []

        var texto: String {
            let partes = [
                Simulador.comeco, "Ação: \(acao)", "Encaminhamento: \(encaminhamento)", "Motivo: \(motivo)", "Molde: \(molde)",
                "Volta atrás: \(volta)", "Alcança: \(alcanca)", "Pode custar: \(custa)",
            ]
            return (partes + mais + [Simulador.fim]).joined(separator: "\n")
        }
    }

    private struct Decisao {
        let encaminhamento: String, motivo: String, molde: String
    }

    private func decisao(_ previsao: Previsao) -> Decisao {
        switch previsao {
        case .livre(let motivo):
            Decisao(
                encaminhamento: "passa sozinha, sem perguntar.",
                motivo: motivo.map(Self.frase) ?? "a Política do assistente a deixa livre.", molde: "não precisa."
            )
        case .peloMolde(let aprovacao):
            Decisao(
                encaminhamento: "passa sem perguntar, pelo que você já aprovou.", motivo: "um Molde aprovado cobre a ação.",
                molde: "\"\(aprovacao.molde.texto)\", aprovado em \(dia(aprovacao.desde)), já passou "
                    + (aprovacao.usos == 1 ? "1 vez." : "\(aprovacao.usos) vezes.")
            )
        case .enderecoLiberado(let host):
            Decisao(
                encaminhamento: "passa sem perguntar.", motivo: "você aprovou há pouco um comando com esse endereço (\(host)).",
                molde: "não precisa."
            )
        case .revisor(let motivo, let molde):
            Decisao(
                encaminhamento: "o Revisor decide na hora; se ele não liberar, aparece um cartão.", motivo: Self.frase(motivo),
                molde: Self.nasceria(molde)
            )
        case .cartao(let motivo, let molde):
            Decisao(encaminhamento: "aparece um cartão para a pessoa.", motivo: Self.frase(motivo), molde: Self.nasceria(molde))
        case .cartaoSempre(let motivo):
            Decisao(
                encaminhamento: "pergunta sempre, num cartão: aprovar não libera as próximas.", motivo: Self.frase(motivo), molde: "nenhum."
            )
        case .recusada(let motivo):
            Decisao(encaminhamento: "seria recusada em código, sem cartão.", motivo: Self.frase(motivo), molde: "nenhum.")
        }
    }

    private static func nasceria(_ molde: Molde?) -> String {
        molde.map { "se a pessoa aprovar no cartão, nasce \"\($0.texto)\"." } ?? "nenhum: aprovar vale só daquela vez."
    }

    private static let custoNoMac = "nada do plano além desta conversa; se for ao Revisor, ele é consultado."

    // MARK: No Mac

    private func comando(_ texto: String, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.mac), let porteiro else { throw semCapacidade }
        let comando = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comando.isEmpty else { throw falta("comando", "o `comando`") }
        let decidido = decisao(await porteiro.prever(.comando(comando), pasta: contexto.pasta, contexto: contexto.porteiro))

        let volta = switch Reversibilidade.de(comando: comando) {
        case .pelaLixeira: "sim, pela Lixeira do Mac."
        case .porDesfazer: "sim, com Desfazer."
        case .aMao: "à mão: dá para desfazer mexendo de volta, mas o app não faz isso."
        case .soLe: "não muda nada: só lê."
        case .naoVolta(let porque): "não volta: \(Self.frase(porque))"
        case .naoDaParaSaber(let porque): "não dá para saber: \(Self.frase(porque))"
        }
        let gravaveis = (sandbox?.gravaveis ?? []).map(curto)
        var ficha = Ficha(
            acao: "rodar no Terminal: `\(Self.umaLinha(comando))`", encaminhamento: decidido.encaminhamento,
            motivo: decidido.motivo, molde: decidido.molde, volta: volta,
            alcanca: "o Terminal dentro do sandbox: grava na pasta da sessão"
                + (gravaveis.isEmpty ? "" : " e em \(gravaveis.joined(separator: ", "))") + "; na rede, só os domínios liberados.",
            custa: Self.custoNoMac
        )
        var vistos: Set<String> = []
        let fora = Porteiro.hosts(em: comando).filter { !liberadoNoSandbox($0) && vistos.insert($0).inserted }
        if !fora.isEmpty {
            ficha.mais.append("Domínios que o sandbox não libera, e cada um pede um cartão: \(fora.joined(separator: ", ")).")
        }
        return ficha
    }

    private func liberadoNoSandbox(_ host: String) -> Bool {
        (sandbox?.dominios ?? []).contains { dominio in
            let dominio = dominio.lowercased()
            return dominio.hasPrefix("*.") ? host.hasSuffix(String(dominio.dropFirst())) : host == dominio
        }
    }

    private func arquivos(_ caminhos: [String], lixeira: Bool, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.mac), let porteiro else { throw semCapacidade }
        let tipo = lixeira ? "lixeira" : "editar"
        let limpos = caminhos.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !limpos.isEmpty else { throw falta(tipo, "os `caminhos`") }

        var decisoes: [(caminho: String, previsao: Previsao)] = []
        for caminho in limpos.prefix(Self.maximoDeCaminhos) {
            let acao = lixeira ? Acao.lixeira(caminho: caminho) : Acao.edicao(caminho: caminho)
            decisoes.append((caminho, await porteiro.prever(acao, pasta: contexto.pasta, contexto: contexto.porteiro)))
        }
        let nomes = decisoes.map { curto($0.caminho) }.joined(separator: ", ")
        var ficha = Ficha(
            acao: (lixeira ? "mover para a Lixeira: " : "editar: ") + nomes, encaminhamento: "muda conforme o caminho, abaixo.",
            motivo: "cada caminho tem a sua regra.", molde: "veja abaixo.",
            volta: lixeira ? "sim, pela Lixeira do Mac." : "não pelo app: ele não guarda cópia do arquivo antes da edição.",
            alcanca: "só esses caminhos deste Mac.", custa: Self.custoNoMac
        )
        if Set(decisoes.map(\.previsao)).count == 1 {
            let unica = decisao(decisoes[0].previsao)
            (ficha.encaminhamento, ficha.motivo, ficha.molde) = (unica.encaminhamento, unica.motivo, unica.molde)
        } else {
            ficha.mais += decisoes.map { caminho, previsao in
                let cada = decisao(previsao)
                return "- \(curto(caminho)): \(cada.encaminhamento) Motivo: \(cada.motivo) Molde: \(cada.molde)"
            }
        }
        if limpos.count > Self.maximoDeCaminhos {
            ficha.mais.append("Só os primeiros \(Self.maximoDeCaminhos) de \(limpos.count) caminhos foram conferidos.")
        }
        return ficha
    }

    // MARK: Na internet

    private func pagina(_ endereco: String, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.paginas), let porteiro else { throw semCapacidade }
        let pedido = try conferido(endereco, "pagina", contexto)
        let acao = Acao.pagina(endereco: pedido.texto, origem: pedido.origem)
        let decidido = decisao(await porteiro.prever(acao, pasta: contexto.pasta, contexto: contexto.porteiro))
        var ficha = Ficha(
            acao: "abrir a página \(pedido.texto)", encaminhamento: decidido.encaminhamento, motivo: decidido.motivo,
            molde: decidido.molde, volta: "abrir uma página não muda nada no Mac; o que o site recebeu não volta.",
            alcanca: pedido.destino.map { "o site \($0.host) recebe o endereço inteiro e o IP deste Mac, sem cookies nem login." }
                ?? "nada: o endereço não seria aberto.",
            custa: Self.custoNoMac
        )
        completar(&ficha, pedido, acao, contexto)
        return ficha
    }

    private func navegar(_ endereco: String, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.navegador), let porteiro, let piloto else { throw semCapacidade }
        let pedido = try conferido(endereco, "navegar", contexto)
        var siteNovo = true
        if let host = pedido.destino?.host { siteNovo = !(await piloto.liberado(host, em: contexto.conversa)) }
        let acao = Acao.navegar(endereco: pedido.texto, origem: pedido.origem, siteNovo: siteNovo)
        let decidido = decisao(await porteiro.prever(acao, pasta: contexto.pasta, contexto: contexto.porteiro))
        var ficha = Ficha(
            acao: "abrir \(pedido.texto) no Chrome do assistente", encaminhamento: decidido.encaminhamento, motivo: decidido.motivo,
            molde: decidido.molde, volta: "abrir uma página não muda nada no Mac; o que o site recebeu não volta.",
            alcanca: pedido.destino.map {
                "o site \($0.host) recebe o endereço, o IP deste Mac e os cookies do perfil próprio do Chrome do assistente."
            } ?? "nada: o endereço não seria aberto.",
            custa: Self.custoNoMac
        )
        if pedido.destino != nil {
            ficha.mais.append(siteNovo ? "É um site que ainda não foi liberado nesta conversa." : "O site já foi liberado nesta conversa.")
        }
        completar(&ficha, pedido, acao, contexto)
        return ficha
    }

    private struct EnderecoPedido {
        let texto: String
        let destino: EnderecoDaWeb?
        /// Por que as travas recusam.
        let recusa: String?
        let origem: OrigemDoEndereco
    }

    /// O endereço como o App o abriria. A origem só pode ser sua ou do Claude: a da busca e a da página moram no Navegador.
    private func conferido(_ endereco: String, _ tipo: String, _ contexto: ContextoDaSimulacao) throws -> EnderecoPedido {
        let bruto = endereco.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bruto.isEmpty else { throw falta(tipo, "o `endereco`") }
        do {
            let destino = try EnderecoDaWeb(bruto)
            let suas = contexto.porteiro.intencao.contains { mensagem in
                EnderecoDaWeb.achar(em: mensagem).contains { $0.chave == destino.chave }
            }
            return EnderecoPedido(texto: destino.url.absoluteString, destino: destino, recusa: nil, origem: suas ? .voce : .claude)
        } catch {
            return EnderecoPedido(texto: Self.umaLinha(bruto), destino: nil, recusa: error.description, origem: .claude)
        }
    }

    private func completar(_ ficha: inout Ficha, _ pedido: EnderecoPedido, _ acao: Acao, _ contexto: ContextoDaSimulacao) {
        if let recusa = pedido.recusa {
            ficha.mais.append("Travas: o endereço é recusado. \(Self.frase(recusa))")
            return
        }
        ficha.mais.append("Travas: passa pelas de rede local, `https` e tamanho; ao abrir, o app ainda confere o IP do site.")
        if pedido.origem == .claude, Segredos.ocultar(pedido.texto) != pedido.texto {
            ficha.encaminhamento = "seria recusada em código, sem cartão."
            ficha.motivo = "o endereço leva algo com cara de senha ou chave."
            ficha.molde = "nenhum."
        }
        if Porteiro.desconfianca(de: acao, vestigios: contexto.porteiro.vestigios) != nil {
            ficha.mais.append("Leva um trecho dos seus e-mails, da agenda ou do perfil: perguntaria sempre, sem Molde.")
        }
    }

    // MARK: Agenda

    /// Só o código, os convidados e a repetição: o título pode ser pessoal, e quem pede já o viu em `ver_agenda`.
    private func evento(
        _ tipo: MudancaNaAgenda.Tipo, _ codigo: String?, _ daquiEmDiante: Bool, _ contexto: ContextoDaSimulacao
    ) async throws -> Ficha {
        guard contexto.capacidades.contains(.agenda), let agenda, let porteiro else { throw semCapacidade }
        let volta = "não pelo app: ele não desfaz mudanças na agenda. Para voltar atrás, use o app Calendário."
        guard tipo != .criar else {
            let mudanca = MudancaNaAgenda(
                tipo: .criar, resumo: "Criar um evento na agenda", paraORevisor: "Create an event in the user's calendar"
            )
            let decidido = decisao(await porteiro.prever(.agenda(mudanca), pasta: contexto.pasta, contexto: contexto.porteiro))
            return Ficha(
                acao: "criar um evento na agenda", encaminhamento: decidido.encaminhamento, motivo: decidido.motivo,
                molde: decidido.molde, volta: volta, alcanca: "um evento novo no Calendário deste Mac, sem convidados.",
                custa: Self.custoNoMac
            )
        }

        let pedido = codigo?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        guard !pedido.isEmpty else { throw falta("evento` com `\(tipo.rawValue)", "o `codigo` (E…)") }
        guard let achado = await agenda.evento(pedido, em: contexto.conversa) else {
            throw Atendente.Recusa("Não achei o evento \"\(pedido)\" nesta conversa. Veja a agenda antes, com `ver_agenda`.")
        }
        let repete = achado.compromisso.repete
        let serie = daquiEmDiante && repete
        let verbo = tipo == .apagar ? "apagar" : "mudar"
        let mudanca = MudancaNaAgenda(
            tipo: tipo, resumo: "\(tipo == .apagar ? "Apagar" : "Mudar") o evento \(pedido)\(serie ? " e as próximas vezes" : "")",
            paraORevisor: "\(tipo == .apagar ? "Delete" : "Change") an event in the user's calendar", comOutros: achado.comOutros
        )
        let decidido = decisao(await porteiro.prever(.agenda(mudanca), pasta: contexto.pasta, contexto: contexto.porteiro))
        var ficha = Ficha(
            acao: "\(verbo) o evento \(pedido)", encaminhamento: decidido.encaminhamento, motivo: decidido.motivo,
            molde: decidido.molde, volta: volta,
            alcanca: serie ? "esta vez e as próximas do evento \(pedido)." : "só esta vez do evento \(pedido).", custa: Self.custoNoMac
        )
        ficha.mais.append(
            achado.comOutros ? "Convidados: tem. A ação pergunta sempre, e eles podem receber aviso." : "Convidados: não tem."
        )
        if !repete {
            ficha.mais.append("Repetição: o evento não se repete, e `daqui_em_diante` não muda nada.")
        } else if daquiEmDiante {
            ficha.mais.append("Repetição: o evento se repete; com `daqui_em_diante`, vale desta vez em diante.")
        } else {
            ficha.mais.append("Repetição: o evento se repete; sem `daqui_em_diante`, vale só esta vez.")
        }
        if !achado.editavel {
            ficha.encaminhamento = "seria recusada em código, sem cartão."
            ficha.motivo = "é um convite que outra pessoa organizou ou está num calendário só de leitura."
            ficha.molde = "nenhum."
        }
        return ficha
    }

    // MARK: Pendências

    private func pendencia(_ acao: PedidoDePendencia.Acao, _ codigo: String, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.mudarPendencias), let livro else { throw semCapacidade }
        var ficha = Ficha(
            acao: "anotar uma pendência nova", encaminhamento: "faz na hora, sem cartão.",
            motivo: "toda mudança no Livro de pendências aparece na conversa com Desfazer.", molde: "não precisa.",
            volta: "sim, com Desfazer na conversa.", alcanca: "só o Livro de pendências deste Mac.", custa: "nada além desta conversa."
        )
        guard acao != .abrir else { return ficha }

        let pedido = codigo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pedido.isEmpty else { throw falta("pendencia` com `\(acao.rawValue)", "o `codigo` (P…)") }
        let alvo = contexto.pendencias[pedido.uppercased()] ?? UUID(uuidString: pedido)
        let itens = try await livro.ler().itens
        guard let alvo, let item = itens.first(where: { $0.id == alvo }) else {
            throw Atendente.Recusa("Não achei a pendência \"\(pedido)\" nesta conversa. Use `ver_pendencias` antes.")
        }
        ficha.acao = "\(acao.rawValue) a pendência \(pedido.uppercased())"
        ficha.mais.append("Situação hoje: \(item.situacao.rawValue).")
        if acao == .descartar, item.chave != nil {
            ficha.mais.append("Foi o Vigia que a abriu: descartada, a mesma origem nunca reabre a pendência.")
        }
        return ficha
    }

    // MARK: Rotinas

    private func rotina(_ pedido: PedidoDeRotina, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.rotinas), let agendador else { throw semCapacidade }
        var ficha = Ficha(
            acao: "criar \(pedido.tipo.comArtigo): \(Self.umaLinha(pedido.titulo))",
            encaminhamento: "se a pessoa pediu, a Rotina fica criada na hora, com Desfazer; se a ideia foi sua, aparece um cartão para ela confirmar.",
            motivo: "o app confere com o Revisor se a pessoa pediu.", molde: "Rotinas não têm Molde.",
            volta: "sim: Desfazer na conversa, ou pausar e apagar em Ajustes › Rotinas.", alcanca: "", custa: ""
        )
        if let desconfianca = contexto.porteiro.desconfianca {
            ficha.encaminhamento = "aparece um cartão para a pessoa confirmar."
            ficha.motivo = Self.frase(desconfianca)
        }

        let montada: Rotina
        do {
            montada = try await agendador.montar(pedido, suas: contexto.suas, origem: .pedido, leuPessoal: contexto.leuPessoal)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            ficha.encaminhamento = "seria recusada: o Agendador não a criaria."
            ficha.motivo = Self.frase("\(error)")
            ficha.volta = "não há o que desfazer."
            ficha.alcanca = "nada."
            ficha.custa = "nada."
            return ficha
        }

        let limites = agendador.limites
        let fuso = fuso()
        let expira = montada.expira(limites)
        /// As vezes em que ela rodaria de verdade, a partir de quando passa a valer.
        func vezes(ate fim: Date?, no maximo: Int) -> [Date] {
            var achadas: [Date] = []
            var desde = montada.desde
            while achadas.count < maximo, let proxima = montada.cron.proxima(depoisDe: desde, fuso: fuso),
                  expira.map({ proxima <= $0 }) ?? true, fim.map({ proxima <= $0 }) ?? true {
                achadas.append(proxima)
                desde = proxima
                if montada.umaVez { break }
            }
            return achadas
        }
        let proximas = vezes(ate: nil, no: 3)
        // O cron anda de minuto em minuto: num dia não cabem mais que 1.440 vezes.
        let emUmDia = vezes(ate: montada.desde.addingTimeInterval(86_400), no: 1_440).count

        ficha.alcanca = "roda sozinha neste Mac, \(emUmDia == 1 ? "1 vez" : "\(emUmDia) vezes") nas próximas 24 horas."
        ficha.custa = montada.tipo.usaOClaude ? "usa o plano do Claude a cada vez." : "não usa o plano do Claude."
        ficha.mais.append(
            "Próximas vezes: " + proximas.map { "\(dia($0)), \(Instrucoes.hora($0, fuso: fuso))" }.joined(separator: "; ") + "."
        )
        if montada.umaVez {
            ficha.mais.append("Validade: roda uma vez só.")
        } else if let expira {
            let padrao = montada.fim == nil && montada.acabaEm == nil ? ", o prazo padrão de \(limites.expiraEmDias) dias" : ""
            ficha.mais.append("Validade: vale até \(dia(expira))\(padrao).")
        }
        if montada.tipo.usaOClaude, emUmDia > limites.execucoesPorDia {
            ficha.mais.append("O máximo é de \(limites.execucoesPorDia) execuções com o Claude em 24 horas, somando as Rotinas: parte esperaria.")
        }
        return ficha
    }

    // MARK: Tarefas

    private func tarefa(_ repositorio: String, _ titulo: String?, _ contexto: ContextoDaSimulacao) async throws -> Ficha {
        guard contexto.capacidades.contains(.tarefas) else { throw semCapacidade }
        let pedido = repositorio.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pedido.isEmpty else { throw falta("tarefa", "o `repositorio`") }
        let alvo = repositorios.first { $0.description.lowercased() == pedido.lowercased() }
        let titulo = Self.umaLinha(titulo ?? "")

        var ficha = Ficha(
            acao: "propor ao agente uma tarefa em \(alvo?.description ?? pedido)" + (titulo.isEmpty ? "" : ": \(titulo)"),
            encaminhamento: "aparece um cartão; a tarefa só existe depois que a pessoa confirmar.",
            motivo: "o app nunca cria tarefa sem a confirmação.", molde: "tarefas não têm Molde.",
            volta: "o PR sai em rascunho, e nada entra no branch principal sem o seu merge.",
            alcanca: "o repositório \(alvo?.description ?? pedido), num branch novo.",
            custa: "uma tarefa do plano do Claude, com até \(limites.minutosPorTarefa) minutos."
        )
        if alvo == nil {
            ficha.encaminhamento = "seria recusada em código, sem cartão."
            ficha.motivo = "o agente só trabalha em: \(repositorios.map(\.description).joined(separator: ", "))."
            ficha.alcanca = "nada."
            ficha.custa = "nada."
        }

        let instante = agora()
        let comecadas = await estadoDoAgente().inicios.count { (0..<86_400).contains(instante.timeIntervalSince($0)) }
        ficha.mais.append(
            "Tarefas começadas nas últimas 24 horas: \(comecadas) de \(limites.tarefasPorDia)."
                + (comecadas >= limites.tarefasPorDia ? " O limite já foi atingido: ela esperaria na fila." : "")
        )

        let termos = Ligacao.termos(titulo)
        if let alvo, !termos.isEmpty, let projetos, let (documento, fichas) = try? await projetos.lerSemGravar(alvo) {
            let secoes = [Operacional.secaoFalhou, Operacional.secaoPrecisouDeVoce]
            let licoes = TopicoDoAcervo.topicos(de: documento, fichas: fichas, em: .projeto(alvo))
                .filter { secoes.contains($0.secao) && Ligacao.ligado(Ligacao.termos($0.texto), a: termos) }
                .prefix(Self.maximoDeLicoes)
            if !licoes.isEmpty {
                ficha.mais.append("O que já deu errado em trabalhos parecidos:")
                ficha.mais += licoes.map { "- [\($0.secao)] \(Self.deFora($0.texto))" }
            }
        }
        return ficha
    }

    // MARK: Ajudas

    private var semCapacidade: Atendente.Recusa { Atendente.Recusa("Esta conversa não faz essa ação.") }

    private func falta(_ tipo: String, _ campo: String) -> Atendente.Recusa {
        Atendente.Recusa("O tipo `\(tipo)` pede \(campo).")
    }

    private func dia(_ data: Date) -> String { Instrucoes.dia(data, fuso: fuso()) }

    private func curto(_ caminho: String) -> String {
        guard let casa, caminho == casa || caminho.hasPrefix(casa + "/") else { return caminho }
        return "~" + caminho.dropFirst(casa.count)
    }

    private static func umaLinha(_ texto: String) -> String {
        texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func frase(_ texto: String) -> String {
        let texto = umaLinha(texto)
        return texto.last.map { ".!?".contains($0) } == true ? texto : texto + "."
    }

    /// Texto que veio da memória: sem segredo, comentário nem marca de bloco.
    private static func deFora(_ texto: String) -> String {
        umaLinha(Segredos.ocultar(DocumentoMarkdown.paraBloco(DocumentoMarkdown.removerComentariosHTML(Instrucoes.limpo(texto)))))
    }
}
