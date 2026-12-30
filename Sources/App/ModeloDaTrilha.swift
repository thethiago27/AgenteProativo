#if os(macOS)
import Aplicacao
import Dominio
import Foundation
import Infra
import Observation

/// Pedido de abertura da Janela da Trilha em um dia e Fio específicos (ex.: "Ver na Trilha" de um Assunto).
struct PedidoDaTrilha: Identifiable, Equatable, Sendable {
    let id = UUID()
    let dia: String
    let fio: ChaveDoFio
}

/// Liga a Janela da Trilha à `VisaoDaTrilha`, ao `LeitorDaTrilha` e às novidades ao vivo.
@MainActor @Observable
final class ModeloDaTrilha {
    let painel: Painel
    private let leitor: LeitorDaTrilha
    var visao: VisaoDaTrilha
    private(set) var diasDisponiveis: [String] = []
    private(set) var carregando = false
    private(set) var erroDeLeitura: String?
    var selecionado: PassoDaTrilha.ID?
    /// Muda sempre que um dia termina de carregar, para a lista rolar até o fim.
    private(set) var versaoDaCarga = 0

    private var linhasPorId: [PassoDaTrilha.ID: Data] = [:]
    private var tarefaDeCarga: Task<Void, Never>?
    private var tarefaDeNovidades: Task<Void, Never>?

    init(painel: Painel, pasta: URL = Configuracao.pastaDaTrilha) {
        self.painel = painel
        self.leitor = LeitorDaTrilha(pasta: pasta)
        let hoje = LinhaDaTrilha.dia(de: .now, fuso: .autoupdatingCurrent)
        self.visao = VisaoDaTrilha(dia: hoje)
        self.diasDisponiveis = [hoje]
    }

    var hoje: String {
        LinhaDaTrilha.dia(de: .now, fuso: .autoupdatingCurrent)
    }

    func iniciar() {
        atualizarDias()
        if let pedido = painel.consumirPedidoDaTrilha() {
            atenderPedido(pedido)
        } else {
            carregar(dia: visao.dia)
        }
        iniciarNovidades()
    }

    func parar() {
        tarefaDeCarga?.cancel()
        tarefaDeCarga = nil
        tarefaDeNovidades?.cancel()
        tarefaDeNovidades = nil
    }

    func atenderPedido(_ pedido: PedidoDaTrilha) {
        visao.filtro = FiltroDaTrilha(fio: pedido.fio)
        selecionado = nil
        carregar(dia: pedido.dia)
    }

    func atualizarDias() {
        let leitor = self.leitor
        let hojeAtual = self.hoje
        let diaAtual = self.visao.dia
        Task {
            let encontrados: [String] = await Task.detached(priority: .utility) {
                (try? leitor.dias().map(\.dia)) ?? []
            }.value
            var conjunto = Set(encontrados)
            conjunto.insert(hojeAtual)
            conjunto.insert(diaAtual)
            diasDisponiveis = conjunto.sorted(by: >)
        }
    }

    func carregar(dia: String) {
        tarefaDeCarga?.cancel()
        carregando = true
        erroDeLeitura = nil
        let leitor = self.leitor
        let hojeAtual = self.hoje
        tarefaDeCarga = Task {
            do {
                let (lidas, diasEncontrados): ([LeitorDaTrilha.Lida], [String]) = try await Task.detached(priority: .userInitiated) {
                    let lidas = try leitor.ler(dia: dia)
                    let dias = (try? leitor.dias().map(\.dia)) ?? []
                    return (lidas, dias)
                }.value
                guard !Task.isCancelled else { return }
                var mapa: [PassoDaTrilha.ID: Data] = [:]
                mapa.reserveCapacity(lidas.count)
                for item in lidas { mapa[item.passo.id] = item.linha }
                linhasPorId = mapa
                visao.carregar(lidas.map(\.passo), dia: dia)
                var conjunto = Set(diasEncontrados)
                conjunto.insert(hojeAtual)
                conjunto.insert(dia)
                diasDisponiveis = conjunto.sorted(by: >)
                if let selecionado, !visao.todos.contains(where: { $0.id == selecionado }) {
                    self.selecionado = nil
                }
                versaoDaCarga += 1
            } catch is CancellationError {
                return
            } catch {
                erroDeLeitura = "Não consegui ler a Trilha de \(dia): \(error.localizedDescription)"
            }
            carregando = false
        }
    }

    func recarregar() {
        carregar(dia: visao.dia)
    }

    func mostrarAnteriores() {
        visao.mostrarAnteriores()
    }

    func limparFiltros() {
        visao.filtro = FiltroDaTrilha(fio: visao.filtro.fio)
    }

    func alternar(categoria: CategoriaDoPasso) {
        if visao.filtro.categorias.contains(categoria) {
            visao.filtro.categorias.remove(categoria)
        } else {
            visao.filtro.categorias.insert(categoria)
        }
    }

    func alternar(origem: OrigemNaTrilha) {
        if visao.filtro.origens.contains(origem) {
            visao.filtro.origens.remove(origem)
        } else {
            visao.filtro.origens.insert(origem)
        }
    }

    func passoSelecionado() -> PassoDaTrilha? {
        guard let selecionado else { return nil }
        return visao.todos.first { $0.id == selecionado }
    }

    func linhaJSON(de passo: PassoDaTrilha) -> String {
        let dados = linhasPorId[passo.id] ?? LinhaDaTrilha.codificar(passo)
        return String(decoding: dados, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    func titulo(de fio: Fio) -> String {
        switch fio.chave {
        case .assunto(let id):
            if let chat = painel.conversas.chat(id), !chat.titulo.isEmpty {
                return chat.titulo
            }
            return fio.titulo ?? "Assunto \(id.uuidString.prefix(8))"
        case .tarefa(let id):
            return fio.titulo ?? "Tarefa \(id.prefix(12))"
        case .plano(let id):
            return fio.titulo ?? "Plano \(id.uuidString.prefix(8))"
        case .rotina(let id):
            return fio.titulo ?? "Rotina \(id.uuidString.prefix(8))"
        case .origem(let origem):
            return fio.titulo ?? origem.rotuloNaTrilha
        }
    }

    private func iniciarNovidades() {
        tarefaDeNovidades?.cancel()
        let stream = painel.trilha.novidades()
        tarefaDeNovidades = Task {
            for await passo in stream {
                guard !Task.isCancelled else { break }
                let hojeAtual = self.hoje
                if passo.tipo == .apagada {
                    linhasPorId = [passo.id: LinhaDaTrilha.codificar(passo)]
                    visao.carregar([passo], dia: hojeAtual)
                    diasDisponiveis = [hojeAtual]
                    selecionado = nil
                    versaoDaCarga += 1
                    continue
                }
                if visao.dia == hojeAtual {
                    linhasPorId[passo.id] = LinhaDaTrilha.codificar(passo)
                    visao.receber(passo, hoje: hojeAtual)
                }
            }
        }
    }
}

extension CategoriaDoPasso {
    var rotuloNaTrilha: String {
        switch self {
        case .modelo: "Modelo"
        case .ferramenta: "Ferramenta"
        case .decisao: "Decisão"
        case .trabalho: "Trabalho"
        case .pessoa: "Pessoa"
        case .externo: "Externo"
        case .app: "App"
        }
    }

    var iconeNaTrilha: String {
        switch self {
        case .modelo: "sparkles"
        case .ferramenta: "wrench"
        case .decisao: "arrow.triangle.branch"
        case .trabalho: "gearshape"
        case .pessoa: "person"
        case .externo: "network"
        case .app: "app"
        }
    }
}

extension OrigemNaTrilha {
    var rotuloNaTrilha: String {
        switch self {
        case .conversa: "Conversa"
        case .tarefa: "Tarefa"
        case .subagente: "Subagente"
        case .rotina: "Rotina"
        case .acompanhamento: "Acompanhamento"
        case .iniciativa: "Iniciativa"
        case .feed: "Feed"
        case .espaco: "Espaço"
        case .delegacao: "Delegação"
        case .plano: "Plano"
        case .consolidador: "Consolidador"
        case .lapidador: "Lapidador"
        case .vigia: "Vigia"
        case .indice: "Índice"
        case .tela: "Tela"
        case .avulso: "Avulso"
        case .app: "App"
        }
    }
}

extension NivelDaTrilha {
    var tituloNaTrilha: String {
        switch self {
        case .desligada: "Desligada"
        case .resumo: "Resumo"
        case .completa: "Completa"
        }
    }

    var explicacaoNaTrilha: String {
        switch self {
        case .desligada: "Não grava nada na Trilha."
        case .resumo: "Grava cada passo, decisão, ferramenta e duração, sem os textos inteiros de pedidos, respostas ou saídas."
        case .completa: "Grava tudo do Resumo mais os textos inteiros de pedidos, pensamentos, respostas e saídas (sempre com segredos ocultados)."
        }
    }
}
#endif
