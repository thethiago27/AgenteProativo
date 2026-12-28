import Dominio
import Foundation

/// Onde a iniciativa guarda o que lembra.
public protocol ArquivoDaIniciativa: Sendable {
    /// Desligada e vazia quando ainda não há nada.
    func carregar() throws -> MemoriaDaIniciativa
    func salvar(_ memoria: MemoriaDaIniciativa) throws
}

/// De tempos em tempos, olha o que mudou e pensa em como ajudar. Só te chama quando tem algo pronto.
///
/// Quem a acorda é o app, no mesmo ciclo dos alertas e das pesquisas: assim as duas nunca usam o Claude ao mesmo tempo.
public actor Iniciativa {
    public struct Retrato: Hashable, Sendable {
        public var memoria = MemoriaDaIniciativa()
        public var pensando = false
        public init() {}
    }

    /// O que o revisor sabe do que você quer. É fixo: ninguém escreveu nada, e o que ele leu não pode ir junto.
    static let intencao = "Olhe o que mudou no meu dia e prepare algo que me ajude, como uma pesquisa sobre um compromisso ou sobre o meu trabalho."
    /// Quanto esperar pelo plano quando ninguém diz quando ele renova.
    static let esperaPeloPlano: TimeInterval = 3_600

    private let arquivo: any ArquivoDaIniciativa
    private let ajustes: AjustesDaIniciativa
    private let fontes: FontesDoPanorama
    private let preparador: Preparador
    /// Sem ele, ela não propõe rotinas.
    private let agendador: Agendador?
    private let agora: @Sendable () -> Date
    private let fuso: @Sendable () -> TimeZone

    /// Nula até a primeira leitura que der certo.
    private var memoria: MemoriaDaIniciativa?
    private var pensando = false
    /// Só na memória: ao reabrir o app, não custa conferir o plano de novo.
    private var adiadaAte: Date?

    public nonisolated let mudancas: AsyncStream<Retrato>
    private let avisar: AsyncStream<Retrato>.Continuation

    public init(
        arquivo: any ArquivoDaIniciativa, ajustes: AjustesDaIniciativa, fontes: FontesDoPanorama, preparador: Preparador,
        agendador: Agendador? = nil, agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent }
    ) {
        self.arquivo = arquivo
        self.ajustes = ajustes
        self.fontes = fontes
        self.preparador = preparador
        self.agendador = agendador
        self.agora = agora
        self.fuso = fuso
        (mudancas, avisar) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Um arquivo estragado é um erro, e não uma memória vazia: gravar por cima apagaria o que você dispensou.
    @discardableResult
    public func ler() throws -> MemoriaDaIniciativa {
        if let memoria { return memoria }
        let lida = try arquivo.carregar()
        memoria = lida
        publicar()
        return lida
    }

    private func publicar() {
        var retrato = Retrato()
        retrato.memoria = memoria ?? MemoriaDaIniciativa()
        retrato.pensando = pensando
        avisar.yield(retrato)
    }

    // MARK: Para você

    public func ligar(_ sim: Bool) throws {
        try gravar { memoria in
            memoria.ligada = sim
            memoria.falha = nil
            // Ligada agora, ela já olha.
            if sim { memoria.ultima = nil }
        }
        adiadaAte = nil
    }

    /// "Agora não": a mesma sugestão não volta, e as próximas passadas ficam sabendo.
    public func dispensar(_ conversa: Chat.ID) throws { try gravar { $0.dispensar(conversa) } }

    private func gravar(_ mudanca: (inout MemoriaDaIniciativa) -> Void) throws {
        var nova = try ler()
        mudanca(&nova)
        try arquivo.salvar(nova)
        memoria = nova
        publicar()
    }

    /// Vale na memória mesmo sem conseguir gravar: senão, com o disco cheio, ela pensaria de novo a cada minuto.
    private func anotar(_ mudanca: (inout MemoriaDaIniciativa) -> Void) {
        guard var nova = memoria else { return }
        mudanca(&nova)
        do { try arquivo.salvar(nova) } catch { nova.falha = "Não consegui gravar iniciativa.json: \(error)" }
        memoria = nova
        publicar()
    }

    // MARK: Pensar

    /// Não faz nada fora do horário, antes do intervalo, com o plano no teto, depois da última chamada do dia ou quando nada mudou.
    ///
    /// `entregar` cria a conversa e notifica. Devolve qual é, e falso quando a notificação não saiu. Lança quando nem a
    /// conversa deu para gravar.
    public func passar(entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)) async {
        let agora = agora()
        guard let antes = try? ler(), antes.ligada, ajustes.dentro(agora, fuso: fuso()), adiadaAte.map({ $0 <= agora }) != false,
              antes.chamadas(noDiaDe: agora, fuso: fuso()) < ajustes.chamadasPorDia
        else { return }
        if let ultima = antes.ultima, (0..<ajustes.intervalo).contains(agora.timeIntervalSince(ultima)) { return }
        adiadaAte = nil

        let panorama = await Panorama.olhar(fontes, conhecidas: antes.conhecidas, ultima: antes.ultima, agora: agora)
        guard !Task.isCancelled else { return }
        guard panorama.temNovidade else {
            return anotar { memoria in
                memoria.ultima = agora
                memoria.conhecidas = panorama.marcas
                memoria.motivo = "Nada mudou desde a vez anterior."
                memoria.falha = nil
            }
        }
        pensando = true
        // Antes de abrir o Claude: se o app cair no meio, ele não recomeça assim que voltar.
        anotar { $0.ultima = agora }
        let resultado: Result<Desfecho, any Error>
        do { resultado = .success(try await preparar(panorama, antes, agora)) } catch { resultado = .failure(error) }
        pensando = false
        await concluir(resultado, panorama, antes, entregar)
    }

    private func preparar(_ panorama: Panorama, _ antes: MemoriaDaIniciativa, _ agora: Date) async throws -> Desfecho {
        var ajustes = Preparo.Ajustes(titulo: "Iniciativa", intencao: [Self.intencao])
        ajustes.jaAvisados = antes.chamadas.map(\.resumo)
        ajustes.dispensados = antes.chamadas.filter(\.dispensada).map(\.titulo)
        ajustes.leuPessoal = panorama.pessoal
        ajustes.trechos = panorama.trechos
        panorama.guardar(em: &ajustes.vestigios)
        if let agendador {
            // Fixo pelo mesmo motivo da intenção: é o que o revisor vai ler quando ela rodar.
            ajustes.montar = { try await agendador.montar($0, suas: "Confirmei no app uma rotina que o assistente sugeriu.", origem: .sugestao, leuPessoal: $1) }
        }
        let pedido = Instrucoes.pedido(panorama, chamadas: antes.chamadas, em: agora, fuso: fuso())
        return try await preparador.rodar(ajustes, pedido) { [rotinas = agendador != nil] in
            Instrucoes.daIniciativa(perfil: $0, alma: $1, pesquisa: $2, rotinas: rotinas)
        }
    }

    private func concluir(
        _ resultado: Result<Desfecho, any Error>, _ panorama: Panorama, _ antes: MemoriaDaIniciativa,
        _ entregar: @Sendable (Aviso) async throws -> (conversa: Chat.ID, notificou: Bool)
    ) async {
        do {
            switch try resultado.get() {
            case .nada(let motivo): quieta(motivo, panorama)
            case .aviso(let aviso):
                // Desligada no meio, ela não chama mais.
                guard memoria?.ligada == true else { return publicar() }
                let (conversa, notificou) = try await entregar(aviso)
                anotar { memoria in
                    memoria.chamou(Chamada(conversa: conversa, titulo: aviso.titulo, resumo: aviso.resumo, quando: agora()))
                    memoria.conhecidas = panorama.marcas
                    memoria.motivo = nil
                    memoria.falha = notificou ? nil : "A sugestão está na conversa, mas as notificações do app estão desligadas nos Ajustes do Sistema."
                }
            }
        } catch is CancellationError {
            // O app está fechando: ela olha de novo quando ele voltar.
            anotar { $0.ultima = antes.ultima }
        } catch ErroDoMotor.limiteDoPlano(let ate) {
            let agora = agora()
            let volta = ate.flatMap { $0 > agora ? $0 : nil } ?? agora.addingTimeInterval(Self.esperaPeloPlano)
            adiadaAte = volta
            anotar { memoria in
                memoria.ultima = antes.ultima
                memoria.falha = "O plano está no teto. Volto \(Rotina.quando(volta, agora: agora, fuso: fuso()))."
            }
        } catch is PesquisaSemCota {
            quieta("A cota da pesquisa acabou.", panorama)
        } catch {
            // As novidades continuam novas: ela tenta de novo no próximo intervalo.
            anotar { $0.falha = "\(error)" }
        }
    }

    private func quieta(_ motivo: String, _ panorama: Panorama) {
        anotar { memoria in
            memoria.conhecidas = panorama.marcas
            memoria.motivo = motivo
            memoria.falha = nil
        }
    }
}
