import Dominio
import Foundation
@testable import Aplicacao

extension Gerador {
    private static let alfabeto = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")

    mutating func cadeiaAleatoria(tamanho: Int) -> String {
        String((0..<tamanho).map { _ in escolher(Self.alfabeto) })
    }

    /// Todos os Tipos e Origens, Rastros com e sem ids, `quando` em milissegundos, Campos e Conteúdo variados.
    mutating func passoDaTrilha(
        tipo: TipoDePasso? = nil,
        origem: OrigemNaTrilha? = nil,
        maxTexto: Int = 400
    ) -> PassoDaTrilha {
        let tipoEscolhido = tipo ?? escolher(TipoDePasso.allCases)
        let origemEscolhida = origem ?? escolher(OrigemNaTrilha.allCases)
        let rastro = Rastro(
            origem: origemEscolhida,
            conversa: logico(chance: 0.4) ? uuidDaSemente() : nil,
            tarefa: logico(chance: 0.35) ? "dono/repo#t-\(inteiro(em: 100000...999999))" : nil,
            plano: logico(chance: 0.25) ? uuidDaSemente() : nil,
            rotina: logico(chance: 0.25) ? uuidDaSemente() : nil,
            sessao: logico(chance: 0.5) ? "sess-\(cadeiaAleatoria(tamanho: 10))" : nil,
            turno: logico(chance: 0.5) ? uuidDaSemente() : nil,
            chamada: logico(chance: 0.35) ? "toolu_\(cadeiaAleatoria(tamanho: 10))" : nil,
            motor: logico(chance: 0.5) ? escolher(["claude", "codex", "gemini", "apple"]) : nil,
            quem: logico(chance: 0.3) ? escolher(["Pesquisador", "Conferente", "conversas", "codex", "sub-1"]) : nil
        )

        let baseMs = Int64(1_760_000_000_000) + Int64(inteiro(em: 0...86_400_000))
        let quando = Date(timeIntervalSince1970: Double(baseMs) / 1_000.0)
        let textosEspeciais = [
            "texto com \"aspas\" e \\barra\\ e /caminho/",
            "linha 1\nlinha 2\tcom   espaços",
            "emoji 🚀🎉 e acentos ação coração",
            "controle \u{0007}\u{0008} e unicode 🇧🇷",
            frase(),
        ]
        let descricao = escolher(textosEspeciais) + (logico(chance: 0.25) ? " " + String(repeating: "x", count: inteiro(em: 0...maxTexto)) : "")

        var campos: [String: String] = [:]
        for i in 0..<inteiro(em: 0...4) {
            let chave = escolher(["nome", "motivo", "resultado", "titulo", "ponto", "c\(i)"])
            campos[chave] = escolher(textosEspeciais)
        }

        var conteudo: [String: String] = [:]
        for i in 0..<inteiro(em: 0...2) {
            let chave = escolher(["pedido", "texto", "entrada", "saida", "k\(i)"])
            conteudo[chave] = escolher(textosEspeciais) + (logico(chance: 0.3) ? String(repeating: "a", count: inteiro(em: 0...maxTexto)) : "")
        }

        let duracao: Double? = logico(chance: 0.5) ? Double(inteiro(em: 0...50_000)) / 1_000.0 : nil
        return PassoDaTrilha(
            id: uuidDaSemente(),
            quando: quando,
            ordem: inteiro(em: 0...10_000),
            tipo: tipoEscolhido,
            rastro: rastro,
            descricao: descricao,
            campos: campos,
            duracao: duracao,
            falhou: logico(chance: 0.25),
            conteudo: conteudo
        )
    }

    /// Segredos de formatos conhecidos de `Segredos`, junto com o texto em que estão inseridos.
    /// Retorna `(texto, segredosPresentes)` onde cada item em `segredosPresentes` é o valor sensível que não pode sobrar.
    mutating func textoComSegredos(tamanhoAlvo: Int = 500, incluirPEMCortada: Bool = false) -> (texto: String, segredos: [String]) {
        let sufixo = cadeiaAleatoria(tamanho: 24)
        let akia = "AKIA" + String((0..<16).map { _ in escolher(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")) })
        let aiza = "AIza" + cadeiaAleatoria(tamanho: 32)
        let bearerValor = cadeiaAleatoria(tamanho: 24)
        let senhaUrl = "s3nha\(inteiro(em: 10000...99999))"
        let envValor = "segredoEnv\(inteiro(em: 10000...99999))"
        let pemMiolo = "MIIEowIBAAKCAQEA\(cadeiaAleatoria(tamanho: 40))"

        let catalogo: [(inserir: String, proibido: String)] = [
            ("ghp_\(sufixo)", "ghp_\(sufixo)"),
            ("sk-\(sufixo)", "sk-\(sufixo)"),
            (akia, akia),
            (aiza, aiza),
            ("Bearer \(bearerValor)", bearerValor),
            ("https://usuario:\(senhaUrl)@exemplo.com/api", senhaUrl),
            ("\nAPI_SECRET=\(envValor)\n", envValor),
            ("-----BEGIN PRIVATE KEY-----\n\(pemMiolo)\n-----END PRIVATE KEY-----", pemMiolo),
        ]

        var texto = ""
        var proibidos: [String] = []
        let qtd = inteiro(em: 1...4)
        let bloco = max(0, tamanhoAlvo / max(1, qtd + 1))

        for _ in 0..<qtd {
            if bloco > 0 {
                texto += String(repeating: "z", count: bloco) + " "
            }
            let item = escolher(catalogo)
            texto += item.inserir + " "
            proibidos.append(item.proibido)
        }

        if incluirPEMCortada {
            let pemCortada = "MIIECortada\(cadeiaAleatoria(tamanho: 36))"
            texto += "\n-----BEGIN RSA PRIVATE KEY-----\n\(pemCortada)"
            proibidos.append(pemCortada)
        }

        return (texto, proibidos)
    }

    /// Sequência de novidades do turno para testar `ColetorDoTurno`.
    mutating func novidadesDoTurno() -> [ColetorDoTurno.Novidade] {
        var lista: [ColetorDoTurno.Novidade] = []
        let numFerramentas = inteiro(em: 0...8)
        let idsFerramentas = (0..<numFerramentas).map { "call_\($0)_\(inteiro(em: 100...999))" }
        let tiposAviso = ["config_option", "mode_change", "heartbeat", "status_info", "session_meta", "extra_event"]
        let quantosAvisos = inteiro(em: 0...6)
        let avisosAtivos = Array(tiposAviso.prefix(quantosAvisos))

        // Pedaços iniciais
        for _ in 0..<inteiro(em: 0...4) {
            if logico() { lista.append(.texto(frase() + " ")) }
            else { lista.append(.pensamento(frase() + " ")) }
        }

        for id in idsFerramentas {
            let soEmMudanca = logico(chance: 0.25)
            let nativa = logico(chance: 0.7)
            let nome = nativa ? escolher(["Bash", "Read", "Edit", "Grep"]) : escolher(["buscar_memoria", "abrir_pagina"])
            if !soEmMudanca {
                lista.append(.ferramentaComecou(
                    id: id, nome: nome, nativa: nativa, tipo: escolher(["command", "read", nil]),
                    titulo: "\(nome): \(frase(palavras: 1...2))",
                    entrada: "{\"arg\":\"\(inteiro(em: 1...99))\"}"
                ))
            }
            let numAtualizacoes = inteiro(em: 0...5)
            for k in 0..<numAtualizacoes {
                if logico(chance: 0.3) { lista.append(.texto(frase() + " ")) }
                if logico(chance: 0.2) { lista.append(.pensamento(frase() + " ")) }
                let situacao: ColetorDoTurno.Situacao? = logico(chance: 0.45)
                    ? escolher([.pendente, .emAndamento, .concluida, .falhou, .recusada])
                    : nil
                lista.append(.ferramentaMudou(
                    id: id,
                    titulo: logico(chance: 0.4) ? "\(nome) passo \(k)" : nil,
                    entrada: logico(chance: 0.5) ? "{\"v\":\(k)}" : nil,
                    saida: logico(chance: 0.7) ? "saida-\(id)-\(k)" : nil,
                    situacao: situacao,
                    codigoDeSaida: situacao == .concluida ? 0 : (situacao == .falhou ? inteiro(em: 1...2) : nil)
                ))
            }
            // Possível situação final repetida
            if logico(chance: 0.3) {
                lista.append(.ferramentaMudou(
                    id: id, titulo: nil, entrada: "{\"tarde\":true}", saida: "tarde",
                    situacao: escolher([.concluida, .falhou]), codigoDeSaida: 99
                ))
            }
            if logico(chance: 0.25) {
                lista.append(.plano(["passo 1: ok", "passo 2: em andamento"]))
            }
            if logico(chance: 0.4) {
                lista.append(.uso(usados: inteiro(em: 500...100_000), tamanho: logico() ? 200_000 : nil))
            }
            if !avisosAtivos.isEmpty, logico(chance: 0.5) {
                lista.append(.aviso(escolher(avisosAtivos)))
            }
        }

        // Pedaços finais e avisos extras
        for _ in 0..<inteiro(em: 0...4) {
            if logico() { lista.append(.texto(frase())) }
            else { lista.append(.pensamento(frase())) }
        }
        for _ in 0..<inteiro(em: 0...5) where !avisosAtivos.isEmpty {
            lista.append(.aviso(escolher(avisosAtivos)))
        }
        if logico(chance: 0.5) {
            lista.append(.uso(usados: inteiro(em: 1_000...150_000), tamanho: 200_000))
        }
        return lista
    }

    /// Lista de arquivos da Trilha (dias com buracos, com e sem protocolo, bytes variados) e o dia `hoje`.
    mutating func arquivosDaTrilha() -> (arquivos: [ArquivoDaTrilha], hoje: String) {
        var cal = Calendar(identifier: .gregorian)
        let utc = TimeZone(secondsFromGMT: 0)!
        cal.timeZone = utc
        let dataHoje = cal.date(from: DateComponents(year: 2026, month: 12, day: 30))!
        let hoje = LinhaDaTrilha.dia(de: dataHoje, fuso: utc)

        var arquivos: [ArquivoDaTrilha] = []
        let alcance = inteiro(em: 0...45)
        for offset in 0...alcance {
            if offset > 0 && logico(chance: 0.3) { continue } // buracos
            if offset == 0 && logico(chance: 0.2) { continue } // às vezes hoje não tem arquivo ainda
            let d = cal.date(byAdding: .day, value: -offset, to: dataHoje)!
            let diaStr = LinhaDaTrilha.dia(de: d, fuso: utc)
            arquivos.append(ArquivoDaTrilha(dia: diaStr, protocolo: false, bytes: inteiro(em: 100...50_000)))
            if logico(chance: 0.5) {
                arquivos.append(ArquivoDaTrilha(dia: diaStr, protocolo: true, bytes: inteiro(em: 100...50_000)))
            }
        }
        arquivos.shuffle(using: &rng)
        return (arquivos, hoje)
    }

    /// Passos de 1 a 4 Assuntos e de Origens sem Assunto, com Sessões e linhas de protocolo dessas Sessões.
    mutating func entregasComAssuntos() -> (assuntos: [UUID], sessoesPorAssunto: [UUID: [String]], passos: [PassoDaTrilha]) {
        let numAssuntos = inteiro(em: 1...4)
        let assuntos = (0..<numAssuntos).map { _ in uuidDaSemente() }
        var sessoesPorAssunto: [UUID: [String]] = [:]
        for a in assuntos {
            let qtdSessoes = inteiro(em: 1...2)
            sessoesPorAssunto[a] = (0..<qtdSessoes).map { "sess-\(a.uuidString.prefix(6))-\($0)" }
        }
        let sessaoAvulsa = "sess-avulsa-\(inteiro(em: 100...999))"

        var passos: [PassoDaTrilha] = []
        let base = Date(timeIntervalSince1970: 1_767_100_000) // 2025-12-30
        let total = inteiro(em: 10...35)
        for i in 0..<total {
            let quando = base.addingTimeInterval(Double(i))
            if logico(chance: 0.65) {
                let assunto = escolher(assuntos)
                let sessao = escolher(sessoesPorAssunto[assunto]!)
                let eProtocolo = logico(chance: 0.3)
                if eProtocolo {
                    // Linha de protocolo só leva a sessão (sem conversa no rastro, exatamente como no MotorACP)
                    passos.append(PassoDaTrilha(
                        id: uuidDaSemente(), quando: quando, tipo: .protocolo,
                        rastro: Rastro(origem: .app, sessao: sessao),
                        descricao: "proto \(i)", conteudo: ["linha": "{\"id\":\(i)}"]
                    ))
                } else {
                    passos.append(PassoDaTrilha(
                        id: uuidDaSemente(), quando: quando, tipo: .texto,
                        rastro: Rastro(origem: .conversa, conversa: assunto, sessao: sessao),
                        descricao: "msg assunto \(i)"
                    ))
                }
            } else {
                let eProtocolo = logico(chance: 0.25)
                passos.append(PassoDaTrilha(
                    id: uuidDaSemente(), quando: quando,
                    tipo: eProtocolo ? .protocolo : .trabalhoFim,
                    rastro: Rastro(origem: eProtocolo ? .app : .tarefa, tarefa: eProtocolo ? nil : "repo#1", sessao: eProtocolo ? sessaoAvulsa : nil),
                    descricao: "outro \(i)",
                    conteudo: eProtocolo ? ["linha": "{\"ok\":true}"] : [:]
                ))
            }
        }
        return (assuntos, sessoesPorAssunto, passos)
    }
}
