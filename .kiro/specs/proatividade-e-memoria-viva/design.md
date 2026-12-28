# Design Document

## Overview

O assistente passa a acompanhar o contexto ao longo do tempo e a lembrar de mais coisas, com a origem de cada uma:

- **Livro de pendências.** O que a pessoa ficou de fazer, o que estão devendo a ela, os prazos e os PRs que esperam por ela. O Vigia percebe pendências nos e-mails, na agenda e no GitHub só com regras em código. O Consolidador tira as das conversas. A pessoa vê e muda tudo na aba Pendências ou conversando.
- **Momentos do dia.** Resumo da manhã, preparação de reuniões, fechamento do dia e revisão da semana. Cada um é uma sessão do Preparo, como as rotinas, com um Material montado em código. O seguimento do que ficou sem resposta, o acompanhamento de objetivos e a detecção de padrões entram nesses Materiais e no Panorama da Chamada livre.
- **Memória em camadas.** O MEMORIA.md continua sendo a camada pessoal. Entram o Diário (Episódios), a Memória de cada projeto e, no mesmo arquivo do projeto, as Seções operacionais com o que funcionou, falhou ou precisou da pessoa.
- **Procedência.** Cada Tópico do MEMORIA.md e das Memórias de projeto ganha origem, datas, Confiança e Data de revisão, guardadas num arquivo ao lado. As Pendências e os Episódios já nascem com a Procedência deles.
- **Aprender com as reações.** As Chamadas guardam o que a pessoa fez com cada uma. As Preferencias saem delas por uma conta pura e explicável, que silencia assuntos, evita horários e reduz a frequência quando a pessoa não quer ser chamada.

### Decisões principais

1. **Pendências e Episódios em JSON, projetos em Markdown.** Pendências e Episódios têm ciclo de vida, datas e filtros, e a pessoa mexe neles por botões, como nas rotinas (`rotinas.json`). A Memória de projeto é lida e editada como o MEMORIA.md, então reaproveita o `DocumentoMarkdown`, o `EditorDeDocumento`, o Histórico e o `ValidarMudancas`. As camadas Projetos e Operacional moram no mesmo arquivo por repositório, porque as duas vão juntas para a tarefa daquele repositório. Cada camada tem um escritor próprio, com seções proibidas para os outros.
2. **Decidir em código, escrever com o Claude.** Perceber pendências, marcar horários, ligar objetivos, achar padrões e aprender com as reações são regras puras, testadas no Domínio e sem custo de plano. O Claude só escreve: o texto do resumo, a preparação, o fechamento. As contagens do resumo ("três reuniões, dois PRs") são calculadas em código e mandadas prontas, porque um modelo erra contas.
3. **Nenhuma chamada nova em segundo plano.** O JSON da Passada ganha as chaves `pendencias`, `episodios` e `projetos`, em vez de outra execução do Claude. A Lição vem da última linha do resumo que o Agente já escreve. O uso a mais do plano fica só nos Momentos que a pessoa ligar.
4. **Procedência ao lado do texto.** Um arquivo `<documento>.procedencia.json` guarda uma ficha por Tópico, achada pela seção e pelo texto. O Markdown continua limpo e preservado byte a byte, e uma edição de fora é percebida ao reconciliar. A ordem de gravação (Fichario unido, documento, Fichario final) garante que uma interrupção não atribui à pessoa algo que o App escreveu. O final "Isso veio de …, registrado em …" continua no texto, porque a pessoa já o conhece, e serve para a primeira Procedência.
5. **Momentos dentro da Iniciativa.** Os Momentos usam o mesmo `Preparador`, o mesmo `Preparo`, o mesmo motor com Teto do plano e a mesma vez no ciclo das rotinas. Assim continua valendo uma sessão do Claude por vez, com as mesmas travas. Cada Momento só acrescenta um gatilho e um montador de Material.
6. **Aprender a partir das Chamadas.** As Preferencias são uma função pura das Chamadas guardadas em `iniciativa.json`, agora com as Reações. Não há modelo nem arquivo novo. As regras são poucas e cada uma aparece na aba Iniciativa com o motivo. "Esquecer o que aprendeu" só marca a data a partir da qual as Reações contam.
7. **As mesmas travas de privacidade.** Pendências e Episódios vindos de e-mail, agenda ou conversa Trancada são Pessoais. Vê-los tranca a conversa, e o índice os guarda com um tipo pessoal. A Memória de projeto só recebe o que a pessoa disse e o que o Agente fez, nunca uma Leitura, porque vai para as tarefas, e o PR pode ser público. Nada das camadas novas vai ao Gemini nem à OpenAI.
8. **Sem dependências novas.** As propriedades rodam no harness `Gerador`, com RNG semeado e ao menos 100 casos, como na spec anterior.

## Architecture

```mermaid
flowchart TD
    subgraph Dominio
        PRO[Procedencia + Fichario\nreconciliar, migrar, sugestões, revisão]
        PEN[Pendencias\nciclo de vida, grupos, sincronizar]
        SEG[Seguimento\nPedidoNoEmail, PalavrasDePrazo]
        EPI[Episodios\nmapeamento para o índice]
        MOM[Momento + AgendaDosMomentos\nPreparacoes]
        PRF[Preferencias\ninteresse, silêncio, limite]
        OBJ[Acompanhamento\nobjetivos e horas]
        PAD[DetectorDePadroes]
        VAL[ValidarMudancas .projeto\nValidarPendencias, ValidarEpisodios]
        LIC[Licao + Operacional]
    end
    subgraph Aplicacao
        CAD[Caderno\nMEMORIA.md]
        CDP[CadernoDeProjetos\nprojetos/dono/repo.md]
        LIV[Livro\npendencias.json]
        VIG[Vigia]
        DIA[Diario\ndiario.json]
        OPE[MemoriaOperacional]
        CON[Consolidador]
        INI[Iniciativa\nMomentos + Chamada livre]
        PRE[Preparador / Preparo]
        ATE[Atendente]
        AGE[Agente]
    end
    subgraph Infra
        ARQ[PendenciasEmArquivo, DiarioEmArquivo\nFichasEmArquivo, ProjetosEmMarkdown]
        IDX[FonteDoDiario, FonteDeProjetos]
        GH[PRsNoGitHub]
        SRV[ServidorDoChat\nver_pendencias, mudar_pendencia]
    end
    CAD --> PRO
    CDP --> PRO
    LIV --> PEN
    VIG --> SEG
    VIG --> LIV
    VIG --> GH
    VIG --> OPE
    OPE --> LIC
    OPE --> CDP
    AGE --> OPE
    AGE --> CDP
    CON --> VAL
    CON --> CAD
    CON --> CDP
    CON --> LIV
    CON --> DIA
    INI --> MOM
    INI --> PRF
    INI --> OBJ
    INI --> PAD
    INI --> PRE
    INI --> LIV
    INI --> DIA
    ATE --> LIV
    PRE --> LIV
    LIV --> ARQ
    DIA --> ARQ
    CAD --> ARQ
    CDP --> ARQ
    DIA --> IDX
    CDP --> IDX
    ATE --> SRV
    PRE --> SRV
```

### Um dia

```mermaid
sequenceDiagram
    participant V as Vigia (a cada 30 min)
    participant L as Livro
    participant I as Iniciativa
    participant P as Preparo + Claude
    participant A as Atendente
    participant C as Consolidador
    participant D as Diario
    V->>L: e-mails sem resposta, PRs, prazos (em código)
    I->>I: 8h30 resumo da manhã: Material em código, com contagens
    I->>P: sessão só de leitura
    P-->>A: aviso numa conversa nova (Trancada se tem agenda)
    A-->>I: Reações: abriu, respondeu, Útil, Agora não
    I->>P: 60 min antes da reunião: preparação
    A->>C: conversa parada (Descanso)
    C->>L: Pendências do JSON da Passada
    C->>D: Episódios do JSON da Passada
    I->>P: 18h fechamento do dia
    P-->>D: Episódio do dia
```

### Onde cada camada mora

| Camada | Onde | Quem escreve | Quem lê |
| --- | --- | --- | --- |
| Pessoal | `conhecimento/MEMORIA.md` e `MEMORIA.procedencia.json` | Aprendiz, Consolidador, a pessoa | conversas, rotinas, Momentos e Chamada livre, inteiro; tarefas e índice, só as seções de trabalho |
| Episódica | `conhecimento/diario.json` | Consolidador, fechamento do dia, a pessoa (corrigir, esquecer) | índice (`episodio`, `episodioPessoal`), Materiais dos Momentos |
| Projetos | `conhecimento/projetos/<dono>/<repo>.md` (Objetivos, Arquitetura, Decisões) e a Procedência ao lado | Consolidador, a pessoa | tarefa daquele repositório, índice, revisão da semana |
| Operacional | as Seções operacionais do mesmo arquivo (Funcionou, Falhou, Precisou de você) | MemoriaOperacional, a pessoa | tarefa daquele repositório, índice |
| Pendências | `conhecimento/pendencias.json` | Vigia, Consolidador, Assistente (`mudar_pendencia`), a pessoa | Momentos, Chamada livre, `ver_pendencias`, aba Pendências |
| Reações | `iniciativa.json`, dentro de cada Chamada | Iniciativa, a partir da Janela principal e das notificações | Preferencias, aba Iniciativa |

## Components and Interfaces

### Dominio

**`Procedencia`** e **`Fichario`** (novos, `Procedencia.swift` e `Fichario.swift`).

```swift
public enum Confianca: String, Codable, Comparable, Sendable { case baixa, media, alta }

public enum OrigemDaInformacao: Codable, Hashable, Sendable {
    case voce                       // escreveu, confirmou, corrigiu, aceitou ou restaurou com Desfazer
    case conversa([UUID])           // Aprendiz ou Consolidador, das mensagens da pessoa
    case leitura(deOnde: String)    // e-mail, agenda, página, busca
    case agente(tarefa: UUID)       // o Registro da tarefa
    case vigia(chave: String)
    case momento(Momento)           // o Episódio do dia
    case semRegistro                // anterior à Procedência
}

public struct Procedencia: Codable, Hashable, Sendable {
    public var origem: OrigemDaInformacao
    public var registrado: Date
    public var mudado: Date?
    public var confirmado: Date?
    public var confianca: Confianca
    public var reverEm: Date?
}

public enum PoliticaDeRevisao {
    /// Baixa: 30 dias. Média: 120. Alta: 180, só em Compromissos, Rotina e Objetivos. Seções operacionais: nunca.
    public static func data(confianca: Confianca, secao: String, desde: Date) -> Date?
}

public struct FichaDeTopico: Codable, Hashable, Sendable {
    public let secao: String
    public let texto: String
    public var procedencia: Procedencia
    /// Até 5. O que uma Leitura quis mudar num Tópico de Confiança alta.
    public var sugestoes: [SugestaoGuardada]
}

public struct Fichario: Codable, Hashable, Sendable {
    public var criadoEm: Date
    public var fichas: [FichaDeTopico]

    /// Primeira vez: "Isso veio de X, registrado em D." vira leitura, baixa, na data D; o resto, sem registro, média.
    public static func migrar(_ documento: DocumentoMarkdown, agora: Date, fuso: TimeZone) -> Fichario
    /// Casa por seção e texto, depois só por texto (Tópico que mudou de seção). Texto novo: você, alta. Fichas sem Tópico saem.
    public func reconciliado(com documento: DocumentoMarkdown, agora: Date) -> Fichario
    public func registrando(_ resultados: [DocumentoMarkdown.ResultadoDaMudanca], _ procedencia: Procedencia) -> Fichario
    /// Antigas e novas juntas: é o que vai ao disco antes do documento.
    public func unido(com novo: Fichario) -> Fichario
    /// Separa o que vai ser aplicado do que vira Sugestão guardada (Leitura sobre Tópico de Confiança alta).
    public func separar(_ mudancas: [MudancaComProcedencia], em documento: DocumentoMarkdown) -> (aplicar: [MudancaComProcedencia], sugeridas: Fichario)
    public func itensParaRevisar(em documento: DocumentoMarkdown, hoje: Date) -> [ItemParaRevisar]
}

public struct MudancaComProcedencia: Hashable, Sendable {
    public let mudanca: DocumentoMarkdown.Mudanca
    public let procedencia: Procedencia
}
```

| Quem | Origem | Confiança |
| --- | --- | --- |
| Janela, editor de fora, Apresentação, `memoria perfil aceitar`, Confirmar, Corrigir, Aceitar, Desfazer | você | alta |
| Aprendiz; Consolidador com fonte "pessoa" e âncora | conversa | média |
| Consolidador com fonte "leitura", ou sem âncora | leitura | baixa |
| MemoriaOperacional | agente | média; alta quando o PR é aceito |
| Vigia | vigia | média |
| Episódio do dia | momento | média |

**`Pendencia`** e **`Pendencias`** (novos, `Pendencia.swift`). A coleção é o conteúdo do `pendencias.json`. O nome `Livro` fica para o `actor` da Aplicação.

```swift
public struct Pendencia: Codable, Hashable, Identifiable, Sendable {
    public enum Tipo: String, Codable, CaseIterable, Sendable { case euDevo, meDevem, prazo, revisao }
    public enum Situacao: String, Codable, Sendable { case sugerida, aberta, feita, descartada }
    public let id: UUID
    public var tipo: Tipo
    public var titulo: String          // uma linha, até 160
    public var detalhe: String         // até 1.000
    public var pessoas: [String]       // só nomes, até 6
    public var projeto: String?        // dono/repo
    public var prazo: Date?
    public var desde: Date             // começo da espera: a mensagem que pediu, o pedido na conversa
    public var situacao: Situacao
    public var esperarAte: Date?
    public var concluida: Date?
    public var motivo: String?
    public var chave: String?          // Chave de origem, só do Vigia
    public var pessoal: Bool
    public var procedencia: Procedencia
    public var cobrada: Date?          // a pessoa escreveu de novo enquanto esperava
}

public enum AcaoNaPendencia: Hashable, Sendable {
    case confirmar, concluir(motivo: String?), adiar(ate: Date), descartar(motivo: String?), reabrir
    case editar(titulo: String, detalhe: String, prazo: Date?)
}

public struct Pendencias: Codable, Hashable, Sendable {
    public var acompanhar = true
    public private(set) var itens: [Pendencia]
    /// Limpa links e segredos e corta nos tetos. Nulo quando a Chave de origem já existe.
    public mutating func abrir(_ nova: Pendencia) -> Pendencia?
    /// Lança `TransicaoInvalida` sem mudar nada, como concluir uma descartada.
    public mutating func aplicar(_ acao: AcaoNaPendencia, em id: Pendencia.ID, agora: Date) throws(TransicaoInvalida) -> (antes: Pendencia, depois: Pendencia)
    public func visiveis(em agora: Date) -> [Pendencia]               // abertas e não adiadas
    public func grupos(em agora: Date, fuso: TimeZone) -> GruposDePendencias
    public func diasDeEspera(_ pendencia: Pendencia, em agora: Date, fuso: TimeZone) -> Int
    public mutating func podar(em agora: Date)                          // feitas e descartadas há mais de 90 dias
    public mutating func sincronizar(_ leitura: LeituraDoVigia, em agora: Date) -> BalancoDaSincronizacao
}
```

| Situação | Confirmar | Feita | Adiar | Descartar | Reabrir | Editar |
| --- | --- | --- | --- | --- | --- | --- |
| sugerida | aberta, alta | | | descartada | | aberta, alta |
| aberta | | feita | aberta, adiada | descartada | | aberta, alta |
| feita, descartada | | | | | aberta | |

Os grupos seguem esta ordem, e cada Pendência cai no primeiro que serve: Para confirmar (sugerida), Atrasadas (prazo antes de hoje), Hoje (prazo hoje), Esperando resposta (me devem), Próximas (as outras abertas), Feitas nos últimos 7 dias.

**`Seguimento`** (novo, `Seguimento.swift`). Regras puras do Vigia.

```swift
public enum PedidoNoEmail { public static func tem(_ corpo: String) -> Bool }       // "?", "poderia", "aguardo", "orçamento", "por favor", "could you"…
public enum PalavrasDePrazo { public static func tem(_ titulo: String) -> Bool }    // "entrega", "prazo", "vencimento", "deadline", "due"…

public struct ConversaDeEmail: Hashable, Sendable {
    public struct Mensagem: Hashable, Sendable { public let data: Date; public let daPessoa: Bool; public let pedido: Bool; public let de: String; public let assunto: String }
    public let origem: String                    // gmail:conta/conversa
    public let mensagens: [Mensagem]             // da mais antiga para a mais nova
    /// Um e-mail longo vira vários trechos: vale o primeiro de cada mensagem. A ordem da entrada não importa.
    public static func agrupar(_ trechos: [Trecho]) -> [ConversaDeEmail]
}

public enum LeituraDoVigia: Sendable {
    case emails([ConversaDeEmail], seguimentoEmDias: Int)
    case agenda([Compromisso], horizonte: DateInterval)
    case github(doAgente: [EstadoDoPR], revisoes: [PRPedido])
}
```

As regras da sincronização, por fonte:

- **E-mail.** A Chave de origem é `email:<origem>@<data da mensagem que pede>`. Numa conversa sem Pendência aberta, vale a regra dos critérios 2.4 e 2.5. Numa conversa com Pendência aberta, uma mensagem mais nova do lado que responde (a outra parte num me devem, a pessoa num eu devo) a fecha com o motivo. Uma mensagem mais nova do mesmo lado só guarda `cobrada`, sem abrir outra.
- **Agenda.** A chave é `agenda:<dia>:<título normalizado>`. Um compromisso com Palavra de prazo abre. Uma Pendência aberta cuja chave sumiu da agenda, com a data ainda no horizonte, é descartada com "saiu da agenda".
- **GitHub.** A chave é `pr:<endereço>`. Um PR do Agente aberto mantém a Pendência. Aceito ou fechado, ela fica feita. Uma revisão pedida abre. Quando o pedido some da lista, a Pendência fica feita com "revisado ou fechado".
- Em todas: uma chave já descartada ou feita não reabre, e uma fonte que não foi lida não mexe nas Pendências dela.
- As Pendências de e-mail e de agenda nascem Pessoais, e as do GitHub, não. Todas entram com origem `vigia` e Confiança média.

**`Episodio`** e **`Episodios`** (novos, `Episodio.swift`).

```swift
public struct Episodio: Codable, Hashable, Identifiable, Sendable {
    public enum Tipo: String, Codable, CaseIterable, Sendable { case decisao, combinado, reuniao, conversa, dia }
    public let id: UUID
    public var tipo: Tipo
    public var quando: Date
    public var titulo: String         // até 160
    public var resumo: String         // até 1.500
    public var pessoas: [String]      // até 10
    public var projeto: String?
    public var decisoes: [String]     // até 10, cada uma com até 300
    public var pessoal: Bool
    public var procedencia: Procedencia
    public var conversas: [UUID]
    /// Pessoal: `episodioPessoal`, escopo pessoal. Senão: `episodio`, escopo do projeto ou global.
    public var documento: Documento { get }
}

public struct Episodios: Codable, Hashable, Sendable {
    public private(set) var itens: [Episodio]
    public mutating func registrar(_ novos: [Episodio])            // mesmo dia e título igual: fica o que já estava
    public mutating func podar(em agora: Date)                       // 365 dias, até 2.000, os mais antigos saem primeiro
    public func ligados(pessoas: [String], titulo: String, projeto: String?) -> [Episodio]
}
```

`TipoDeTrecho` ganha `.episodio` (de trabalho) e `.episodioPessoal`, que entra em `TipoDeTrecho.pessoais`. Assim `buscar_pessoal` acha o segundo e `buscar_memoria` nunca o devolve.

**`ModeloInicial`** (existente, ampliado). O MEMORIA.md ganha a seção "Como se comunica", depois de "O que irrita". Como o Consolidador manda ao Claude as seções de `secoesDaMemoria`, ela entra também na lista dele. Num MEMORIA.md antigo, a seção nasce na primeira vez que alguém acrescenta um Tópico nela. `ModeloInicial.projeto(_:)` dá o texto de fábrica de uma Memória de projeto. As listas `secoesDoProjeto` (Objetivos, Arquitetura, Decisões) e `secoesOperacionais` (Funcionou, Falhou, Precisou de você) ficam ao lado. `CaminhoDoProjeto.relativo(_ repositorio: Repositorio)` devolve `<dono>/<repo>.md`, em minúsculas. A validação do `Repositorio` já recusa `/`, `.` e `..`.

**`ValidarMudancas`** (existente, ampliado). `validarComProcedencia(_:para:conversas:agora:)` devolve cada mudança com a Procedência dela, e `validar` continua igual por cima dela. O alvo novo `.projeto(enviados:mensagensDaPessoa:)` só aceita projeto enviado, fonte "pessoa" com âncora e as seções do projeto, até 10 mudanças de 800 caracteres. **`ValidarPendencias`** e **`ValidarEpisodios`** (novos, `ValidarDaPassada.swift`) fazem o mesmo com as chaves novas do JSON. De Leitura ou de conversa Trancada: sugerida, Pessoal e baixa para a Pendência, Pessoal e baixa para o Episódio.

`DocumentoMarkdown.marcasDeBloco` passa a tirar também `pendencias`, `episodios`, `projetos`, `projeto` e `preferencias`, as marcas dos blocos novos.

**`Licao`** e **`Operacional`** (novos, `Licao.swift`).

```swift
public enum Licao {
    public static let maximo = 300
    /// A última linha "Lição: …" com conteúdo, em uma linha, sem links e sem segredos.
    public static func extrair(de resumo: String) -> String?
}

public enum Operacional {
    public static let maximoPorSecao = 20
    public static func secao(para situacao: Situacao) -> String?     // publicado, semMudanca: Funcionou; falhou: Falhou
    /// Os Tópicos que passam dos 20 mais novos, pela data de registro da Procedência.
    public static func excedentes(em documento: DocumentoMarkdown, _ fichario: Fichario, secao: String) -> [DocumentoMarkdown.Mudanca]
}
```

**`Momento`**, **`AgendaDosMomentos`** e **`Preparacoes`** (novos, `Momento.swift`).

```swift
public enum Momento: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable { case livre, manha, reuniao, fimDoDia, semana }

public struct AjustesDosMomentos: Hashable, Sendable {
    public var manha: ExpressaoCron        // "30 8 * * 1-5"
    public var fimDoDia: ExpressaoCron     // "0 18 * * 1-5"
    public var semana: ExpressaoCron       // "0 17 * * 5"
    public var antecedencia: TimeInterval  // 60 minutos
    public var preparacoesPorDia: Int      // 4
    public func tolerancia(_ momento: Momento) -> TimeInterval   // 3 h, 3 h, 24 h
}

public struct EstadoDoMomento: Codable, Hashable, Sendable {
    public var ligado = false
    public var ligadoEm: Date?
    public var ultimaOcorrencia: Date?
    public var tentativas = 0
    public var motivo: String?
    public var falha: String?
}

public enum AgendaDosMomentos {
    public enum Ocorrencia: Hashable, Sendable { case rodar(Date), perdida(Date) }
    /// A última ocorrência do cron depois de `desde` e até `agora`. Dentro da Tolerância, roda; depois, é perdida.
    public static func devida(_ cron: ExpressaoCron, desde: Date, agora: Date, tolerancia: TimeInterval, fuso: TimeZone) -> Ocorrencia?
}

public enum Preparacoes {
    /// A primeira reunião elegível entre o início menos a Antecedência e o início: com participante, sem dia inteiro,
    /// dentro da Janela da iniciativa, ainda não preparada, de título não silenciado e abaixo do limite do dia.
    public static func proxima(_ compromissos: [Compromisso], agora: Date, janela: AjustesDaIniciativa, ajustes: AjustesDosMomentos,
                               preparadas: [String: Date], silenciadas: [String: Date], fuso: TimeZone) -> Compromisso?
    public static func marca(_ compromisso: Compromisso) -> String
    public static func serie(_ titulo: String) -> String
}
```

`MemoriaDaIniciativa` ganha `momentos: [Momento: EstadoDoMomento]`, `preparadas`, `seriesSilenciadas`, `padroesSugeridos` e `aprendizadoDesde`. Todos são lidos com `decodeIfPresent`, para abrir o arquivo de versões anteriores. `maximoDeChamadas` passa de 50 para 200, e o resumo das que passam das 50 mais novas fica com 400 caracteres. `chamadas(noDiaDe:)` conta só as Chamadas livres.

**`Assunto`**, **`Chamada`** e **`Preferencias`** (novos e ampliados, `Preferencias.swift`).

```swift
public enum Assunto: String, Codable, CaseIterable, Sendable { case reuniao, pendencia, email, agenda, agente, arquivos, pesquisa, objetivo, automacao, outro }
public enum FaixaDoDia: String, CaseIterable, Sendable { case manha, tarde, noite }

// Chamada (existente) ganha, todos opcionais na leitura:
//   momento: Momento (nulo = livre), assunto: Assunto?, aberta: Date?, respondida: Date?, avaliacao: Bool? (true = Útil)

public struct Preferencias: Hashable, Sendable {
    public static func calcular(_ chamadas: [Chamada], desde: Date?, agora: Date, fuso: TimeZone) -> Preferencias
    public func interesse(_ assunto: Assunto) -> Double
    public func interesse(_ faixa: FaixaDoDia) -> Double
    public func interesse(_ momento: Momento) -> Double
    public func silenciado(_ assunto: Assunto) -> Date?      // até quando
    public func evita(_ faixa: FaixaDoDia) -> Bool
    public func limiteDoDia(base: Int) -> Int
    public func recusasSeguidas(_ momento: Momento) -> Int
    public var paraOPrompt: String
    public var motivos: [String]
}
```

A conta, numa Chamada: Útil +3; Não ajudou −3; Agora não −2; respondeu +2; abriu +1; nada em 24 horas −0,5; antes de 24 horas, ainda não conta. Vale o sinal mais forte da Chamada, nessa ordem. Cada peso cai pela metade a cada 30 dias. Interesse = (P + 1) / (P + N + 2), em que P é a soma dos pesos positivos e N a dos negativos, nos últimos 60 dias e depois de `aprendizadoDesde`. Sem nenhuma Reação, o interesse é 0,5. O silêncio, a Faixa evitada e o limite seguem os critérios 16.7 a 16.9.

**`Acompanhamento`** (novo, `Objetivos.swift`).

```swift
public struct Objetivo: Hashable, Sendable { public let texto: String; public let projeto: String?; public let procedencia: Procedencia? }

public struct ObjetivoAcompanhado: Hashable, Sendable {
    public let objetivo: Objetivo
    public let pendencias: [Pendencia.ID]
    public let episodios: [Episodio.ID]
    public let tarefas: Int
    public let parado: Bool
}

public enum Acompanhamento {
    /// Duas ou mais palavras em comum pelos `Termos` do índice. A tarefa conta pelo repositório do projeto do Objetivo
    /// ou, num Objetivo pessoal, pelas palavras do título dela.
    public static func acompanhar(_ objetivos: [Objetivo], pendencias: [Pendencia], episodios: [Episodio], registros: [Registro], agora: Date) -> [ObjetivoAcompanhado]
    public static func ligados(_ um: String, _ outro: String) -> Bool
    public static func horasPorTitulo(_ compromissos: [Compromisso], semana: DateInterval) -> [(titulo: String, horas: Double)]
}
```

**`DetectorDePadroes`** (novo, `Padroes.swift`).

```swift
public struct PedidoDaPessoa: Hashable, Sendable { public let texto: String; public let quando: Date }

public struct Padrao: Hashable, Sendable {
    public let chave: String           // os termos do primeiro pedido, para não sugerir de novo
    public let exemplo: String
    public let vezes: Int
    public let dias: Int
    public let cron: ExpressaoCron
}

public enum DetectorDePadroes {
    /// Ordena por data e texto antes de agrupar, então a ordem da entrada não importa. Parecidos: Jaccard dos `Termos` de
    /// pelo menos 0,5. Mesmo dia da semana em 3 ou mais vezes: semanal. 3 ou mais dias úteis diferentes: de segunda a sexta.
    public static func detectar(_ pedidos: [PedidoDaPessoa], rotinas: [Rotina], jaSugeridos: Set<String>, agora: Date, fuso: TimeZone) -> [Padrao]
}
```

### Aplicacao

**`EditorDeDocumento`** (existente, ampliado). Recebe um `ArquivoDeFichas` opcional e passa a gravar a Procedência. A Personalidade continua sem ela.

```swift
public protocol ArquivoDeFichas: Sendable {
    func carregar() throws -> Fichario?   // nulo quando não existe
    func salvar(_ fichario: Fichario) throws
}
```

Ordem de uma mudança: (1) lê o documento e o Fichario (reconcilia, ou migra se não existe); (2) separa as Sugestões guardadas e aplica o resto; (3) grava o Fichario unido; (4) grava o documento com `seAindaFor`; (5) grava o Fichario final. Um conflito no passo 4 recomeça do 1, até 3 vezes, como hoje. Ler para a tela também reconcilia e, se algo mudou (uma edição de fora), grava só o Fichario, para a data de registro não mudar a cada leitura. Falhar ao gravar o Fichario nunca impede a gravação do documento: a reconciliação seguinte resolve.

**`Caderno`** (existente, ampliado). Além do que já tem:

```swift
public func procedencias() throws -> [FichaDeTopico]
public func paraRevisar(hoje: Date) throws -> [ItemParaRevisar]
public func confirmar(_ topico: ReferenciaDeTopico) throws
public func corrigir(_ topico: ReferenciaDeTopico, para texto: String) throws
public func esquecer(_ topico: ReferenciaDeTopico) throws
public func aceitar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws
public func recusar(_ sugestao: SugestaoGuardada.ID, em topico: ReferenciaDeTopico) throws
public func aplicar(_ mudancas: [MudancaComProcedencia], de quem: AutorDaMudanca, conversas: [UUID]) throws -> ResultadoDaAplicacao
```

Cada caminho antigo (`anotar`, `acrescentar`, `salvarTexto`, `trocarNotas`, `desfazer`) passa a Procedência da tabela de Confiança. A revisão mora no `EditorDeDocumento`, e o `CadernoDeProjetos` usa o mesmo código. `AutorDaMudanca` ganha `revisao` (Confirmar, Corrigir, Esquecer, Aceitar) e `operacional` (a MemoriaOperacional), para o Histórico dizer quem mudou.

**`CadernoDeProjetos`** (novo `actor`).

```swift
public protocol ArquivosDeProjetos: Sendable {
    func documento(_ repositorio: Repositorio) -> any ArquivoDeDocumento   // carrega do modelo quando não existe
    func fichas(_ repositorio: Repositorio) -> any ArquivoDeFichas
    func historico(_ repositorio: Repositorio) -> any Historico
}

public actor CadernoDeProjetos {
    public init(arquivos: any ArquivosDeProjetos, conhecidos: @escaping @Sendable () async -> [Repositorio], agora: @escaping @Sendable () -> Date = { .now })
    public func conhecidos() async -> [Repositorio]
    public func ler(_ repositorio: Repositorio) throws -> DocumentoMarkdown
    /// Limpo, até 8.000 caracteres, cortado em Tópicos inteiros. Nulo sem nada.
    public func texto(paraTarefa repositorio: Repositorio) -> String?
    /// Descarta a lista inteira quando o resultado passaria de 20.000 caracteres.
    public func aplicar(_ mudancas: [MudancaComProcedencia], em repositorio: Repositorio, de quem: AutorDaMudanca, conversas: [UUID]) throws -> ResultadoDaAplicacao
    public func salvarTexto(_ texto: String, em repositorio: Repositorio, seAindaFor esperado: String?) throws
    // registros, desfazer, paraRevisar, confirmar, corrigir, esquecer, aceitar, recusar: como no Caderno, por repositório
    public nonisolated let mudancas: AsyncStream<Repositorio>
}
```

Os Projetos conhecidos são os repositórios do `config.json` mais os `dono/repo` de `ProjetosLocais`, até 50.

**`Livro`** (novo `actor`, sobre `Pendencias`).

```swift
public protocol ArquivoDePendencias: Sendable {
    func carregar() throws -> Pendencias     // vazio quando não existe; lança quando está estragado
    func salvar(_ pendencias: Pendencias) throws
}

public actor Livro {
    public func ler() throws -> Pendencias
    public func abrir(_ nova: Pendencia) throws -> Pendencia?
    public func aplicar(_ acao: AcaoNaPendencia, em id: Pendencia.ID) throws -> MudancaNaPendencia   // antes e depois, para o Desfazer
    public func desfazer(_ mudanca: MudancaNaPendencia) throws -> Bool
    public func sincronizar(_ leitura: LeituraDoVigia) throws -> BalancoDaSincronizacao
    public func acompanhar(_ sim: Bool) throws
    public nonisolated let mudancas: AsyncStream<Pendencias>
}
```

Como a `Iniciativa`, um arquivo estragado é um erro, e não um livro vazio: o `Livro` recusa gravar por cima dele. Cada gravação poda o que passou de 90 dias.

**`Vigia`** (novo `actor`). Uma conferência por vez. Sem Acompanhar pendências, não faz nada.

```swift
public struct FontesDoVigia: Sendable {
    public var emails: @Sendable (_ desde: Date) async throws -> [Trecho]
    public var agenda: @Sendable (DateInterval) async throws -> [Compromisso]
    public var estado: @Sendable () async throws -> Estado
    public var prs: @Sendable ([PullRequestDoAgente]) async throws -> [EstadoDoPR]
    public var revisoes: @Sendable () async throws -> [PRPedido]
}

public actor Vigia {
    public init(livro: Livro, fontes: FontesDoVigia, seguimentoEmDias: Int = 3,
                aoDesfechoDePR: @escaping @Sendable (EstadoDoPR) async -> Void = { _ in },
                agora: @escaping @Sendable () -> Date = { .now }, fuso: @escaping @Sendable () -> TimeZone = { .autoupdatingCurrent })
    public func conferir() async -> BalancoDoVigia
}
```

Os e-mails vêm do índice (`recentes(desde:tipos:[.email], limite: 3_000)`), desde o mais antigo entre 30 dias atrás e o `desde` da Pendência de e-mail aberta mais antiga, sem passar de 90 dias. A agenda cobre os próximos 14 dias. Os PRs do Agente saem dos registros `publicado` dos últimos 30 dias. Quando um PR do Agente é aceito ou fechado, o Vigia avisa a `MemoriaOperacional`.

**`Diario`** (novo `actor`, sobre `Episodios`): `ler`, `registrar`, `corrigir`, `esquecer`, `noPeriodo`, `mudancas`. Ele poda a cada gravação e recusa gravar por cima de um arquivo estragado. Corrigir troca o título e o resumo e deixa a Procedência com origem "você" e Confiança alta.

**`MemoriaOperacional`** (novo `actor`, sobre o `CadernoDeProjetos`).

```swift
public actor MemoriaOperacional {
    public func terminou(_ registro: Registro, recusas: [String]) async     // Lição do `detalhe`; recusas em Precisou de você
    public func desfeito(_ registro: Registro) async                        // Falhou: "você desfez"
    public func desfecho(_ estado: EstadoDoPR, de registro: Registro?) async // aceito: Lição vai para alta; fechado: Falhou
}
```

Depois de cada escrita, ela apaga os `Operacional.excedentes`, pelo `CadernoDeProjetos`, com registro no Histórico. Ela só monta mudanças nas Seções operacionais, e o `CadernoDeProjetos` recusa vindo dela (autor `operacional`) qualquer outra seção. Um PR fechado pelo Desfazer não conta duas vezes: com o registro já `desfeito`, o desfecho do GitHub é ignorado.

**`Agente`** (existente, ampliado). Ganha `projeto: (Repositorio) async -> String?` e os ganchos `aoTerminar` e `aoDesfazer`. Em `resolver`, cada `.recusado` entra na lista de recusas da tarefa em andamento, e a lista vai junto quando a tarefa termina. `Instrucoes.montar` ganha `projeto:`. Ela põe "Memória deste projeto" dentro do bloco `<memoria>`, que já é marcado como dado, e a regra da Lição.

**`Consolidador`** (existente, ampliado). Recebe `livro`, `diario`, `projetos` e `projetosConhecidos`, todos opcionais. O prompt ganha:

- `<pendencias>`: as abertas, até 40, cada uma com um número curto (`P1`…), tipo, título, desde e pessoas;
- `<projetos>`: as Memórias numeradas dos até 3 Projetos conhecidos cujo nome aparece nas conversas da Passada, com o pedido de juntar Tópicos quando uma passa de 15.000;
- as regras de cada chave nova. Fato de Leitura nunca vai para projeto. Pendência e Episódio só com o que vale acompanhar ou lembrar.

A resposta passa a ser:

```json
{"mudancas":[…],
 "projetos":[{"projeto":"dono/repo","acao":"acrescentar","secao":"Decisões","alvo":"","texto":"…","fonte":"pessoa"}],
 "pendencias":[{"acao":"abrir","id":"","tipo":"meDevem","titulo":"…","detalhe":"…","pessoas":["Ana"],"projeto":"","prazo":"2027-01-08","fonte":"pessoa","deOnde":""}],
 "episodios":[{"tipo":"decisao","quando":"2026-12-28","titulo":"…","resumo":"…","pessoas":[],"projeto":"","decisoes":["…"],"fonte":"pessoa","deOnde":""}]}
```

As chaves novas são opcionais. Um JSON que não decodifica continua descartando tudo, como no critério 7.11 da spec anterior. A ordem de aplicação é memória, projetos, pendências e episódios. A Marca avança quando a memória grava. Uma parte nova que falha ao gravar fica registrada em `ultimaFalha` e não impede as outras.

**`Iniciativa`** (existente, ampliada).

```swift
public func ligar(_ momento: Momento, _ sim: Bool) throws
public func abriu(_ conversa: Chat.ID) throws
public func respondeu(_ conversa: Chat.ID) throws
public func avaliar(_ conversa: Chat.ID, util: Bool) throws
public func esquecerAprendizado() throws
public func preferencias() -> Preferencias
/// Devolve quando quer passar de novo: a próxima ocorrência de um Momento ou a próxima preparação.
public func passar(entregar: …) async -> Date?
```

Uma passada faz uma sessão, nesta ordem: o Momento com horário mais antigo que está para rodar (manhã, fim do dia, semana); a próxima preparação; a Chamada livre, que exige `ligada`, a Janela da iniciativa e o limite das Preferencias. Antes de abrir o Claude para a Chamada livre, ela confere a Faixa evitada. O Assunto silenciado é conferido no `avisar`, porque só ali se sabe o Assunto.

Cada Momento segue o mesmo caminho:

- Com o Material vazio, a ocorrência é gasta sem abrir o Claude, e o motivo fica no `EstadoDoMomento`.
- `Material.pessoal` vai para `ajustes.leuPessoal`, como o Panorama faz hoje. Assim o aviso sai com `leuPessoal` e o `Atendente.chamar` cria a conversa Trancada.
- O aviso vai pelo mesmo `entregar` da Chamada livre (conversa nova e notificação com Abrir e Agora não), e a Chamada guarda o Momento e o Assunto.
- Quando o fechamento do dia entrega um aviso, a Iniciativa guarda pelo `guardarEpisodio` um Episódio `dia`, com o título e o texto do aviso sem as citações e com origem `momento(.fimDoDia)`. Ele é Pessoal quando o aviso leu dado pessoal.
- Duas respostas Agora não ou Não ajudou seguidas a preparações do mesmo título gravam `seriesSilenciadas[serie]` para 30 dias depois.
- Um Padrão que vai no Material da semana entra em `padroesSugeridos` e não volta.
- `dispensados`, os títulos barrados por Agora não, passa a ter só os das Chamadas livres. Um Momento tem título novo a cada dia e aprende pelas Preferencias. `FontesDoPanorama` ganha `pendencias`, `episodios`, `objetivos`, `pedidos`, `itensParaRevisar` e `guardarEpisodio`, todos com padrão vazio, para os testes que já existem continuarem compilando.

Os montadores (`Materiais.swift`) são funções puras sobre o que as fontes devolveram:

| Momento | Material | Vazio quando |
| --- | --- | --- |
| manhã | compromissos de hoje, Pendências que vencem hoje e atrasadas, Seguimentos, revisões, registros do Agente desde o último resumo, contagens (reuniões, PRs, entregas) | não há nada disso |
| reunião | o compromisso; Episódios e Pendências com as mesmas pessoas, título ou projeto citado no título | nunca: a sessão pode terminar com `nada_novo` |
| fim do dia | compromissos de hoje, registros de hoje, Pendências feitas hoje, que vencem amanhã e atrasadas, Episódios de hoje | não há nada disso |
| semana | Objetivos acompanhados, horas por título, Pendências da semana, até 3 Padrões novos, quantos Itens para revisar | sem Objetivo, Padrão nem Pendência |

O Panorama da Chamada livre ganha duas partes: Pendências abertas pelo Vigia desde a última passada (marca `pendencia:<id>`) e Seguimentos que passaram de `seguimentoEmDias` (marca `seguimento:<id>`). As adiadas e as sugeridas ficam de fora.

**`Preparo`** (existente, ampliado). `Ajustes` ganha `momento`, `assuntoFixo`, `silenciados` e `pendencias`, a leitura do Livro. Com a leitura, as capacidades incluem `.pendencias`. `avisar(_:_:assunto:)` guarda o Assunto ou "outro" e recusa sair com um Assunto silenciado. `temQueAvisar` passa a valer para manhã e fim do dia com Material cheio, com uma mensagem que fala de Momento, e não de rotina. A intenção que vai ao revisor é a frase fixa do Momento (`Iniciativa.intencao(de:)`). Os textos do Material vão para os `vestigios` como os do Panorama.

**`FerramentasDoChat`** (existente, ampliado). Os métodos novos têm padrão que lança `FerramentaIndisponivel`. O `avisar` de três argumentos chama o de dois, para os falsos de hoje continuarem valendo.

```swift
func verPendencias(pessoais: Bool) async throws -> String                    // .pendencias
func mudarPendencia(_ pedido: PedidoDePendencia) async throws -> String      // .mudarPendencias
func avisar(_ titulo: String, _ mensagem: String, assunto: String?) async throws -> String
```

**`Atendente`** (existente, ampliado). Implementa as duas ferramentas. `ver_pendencias` numera as Pendências na conversa (`P1`…). Com `pessoais` e alguma Pessoal, a conversa fica Trancada e os textos entram nos `vestigios`. `mudar_pendencia` passa pelo `Livro`, guarda a `MudancaNaPendencia` na resposta (`Mensagem.pendencias`, opcional para as conversas antigas) e grava sugerida quando a conversa está Trancada ou leu texto suspeito. `desfazerPendencia(_:em:)` volta a Pendência ao estado de antes, se ela ainda estiver como a mudança deixou.

**`Instrucoes`** (existente, ampliada). `daMomento(_:perfil:alma:pesquisa:rotinas:preferencias:)` tem as regras da Chamada livre e mais as de cada Momento:

- manhã: abrir com uma frase com as contagens recebidas, sem mudar os números;
- reunião: decisões anteriores, e-mails relacionados e pendências, com `nada_novo` quando nada ajuda;
- seguimento: o que, a quem, há quantos dias, oferecendo escrever a cobrança;
- fechamento: entregas, decisões e pendências para amanhã;
- semana: para cada Objetivo em risco, o que atrasa e um próximo passo;
- em todos, nunca dizer que enviou, cobrou ou respondeu.

`pedido(_ material:…)` põe o Material num bloco `<material>`, marcado como dado. `blocoDasPreferencias` faz o bloco `<preferencias>`. Nenhum desses vai para `montar`, o prompt das tarefas.

### Infra

- **`PendenciasEmArquivo`**, **`DiarioEmArquivo`** e **`FichasEmArquivo`** (`Local/`): JSON em `conhecimento/`, com `ArquivoSoSeu.gravar` (0600, atômico). As fichas ficam em `<documento>.procedencia.json`. Uma ficha estragada é renomeada para `.estragado` e a Procedência é migrada de novo, porque o documento é a fonte de verdade.
- **`ProjetosEmMarkdown`** (`Local/`): implementa `ArquivosDeProjetos`, com o documento em `conhecimento/projetos/<dono>/<repo>.md`, a Procedência ao lado e um `HistoricoEmArquivo` por projeto em `conhecimento/historico/projetos/<dono>/<repo>`.
- **`FonteDoDiario`** e **`FonteDeProjetos`** (`Conhecimento/`): fontes do índice, registradas no `ConhecimentoLocal`. Cada Episódio vira um documento pelo mapeamento do Domínio, com origem `diario:<id>`, e um Episódio apagado sai do índice na passada seguinte. Cada Memória de projeto vira um documento `memoria` no escopo do repositório.
- **`PRsNoGitHub`** (`GitHub/`): `estados(_:)` lê `repos/{r}/pulls/{n}` (`merged_at`, `state`). `revisoesPedidas(_:)` lê `user` uma vez por conferência e `repos/{r}/pulls?state=open&per_page=50` por repositório, procurando o login em `requested_reviewers`. A tradução do JSON fica em funções estáticas, como em `FonteGitHub`. Um 403, 404 ou 410 num repositório vira lista vazia.
- **`ServidorDoChat`**: declara `ver_pendencias` (`pessoais`) e `mudar_pendencia` (`acao`, `id`, `tipo`, `titulo`, `detalhe`, `prazo`, `pessoas`, `ate`). `avisar` ganha `assunto`, com a lista do App em `enum`.
- **`Configuracao`**: `assistente.iniciativa` ganha `manha`, `fimDoDia`, `semana` (cron), `antecedenciaEmMinutos` e `preparacoesPorDia`. O bloco novo `pendencias` tem `seguimentoEmDias`. Um cron errado vira erro na aba Iniciativa, com os Momentos parados, como um horário errado hoje.
- **`PastasProtegidas`**: a lista nova `daMemoriaQueEvolui` (`pendencias.json`, `diario.json`, `projetos`, `MEMORIA.procedencia.json`) entra na leitura protegida e na escrita negada, ao lado de `daAlmaEMemoria`.

### App

- **`Painel`**: monta o Livro, o Vigia (laço de 30 minutos e Conferir agora), o Diario, o CadernoDeProjetos e a MemoriaOperacional, e liga a Iniciativa aos Momentos. As Reações chegam assim: `conversas.escolhida` igual à conversa de uma Chamada vira `abriu`, `Conversas.aoEnviar` vira `respondeu`, e os botões viram `avaliar`. O Vigia, os Momentos e a Chamada livre só existem com o assistente ligado. O ciclo dorme até o menor horário entre o das rotinas e o que a Iniciativa devolveu.
- **`PendenciasView`** (aba nova Pendências): os grupos, as ações de cada Situação, a origem, a data, os dias de espera, Acompanhar pendências e Conferir agora.
- **`MemoriaArquivoView`**: um seletor no topo com Você (o editor de hoje), Projetos (`ProjetosView`), Diário (`DiarioView`) e Revisar (`RevisarView`, com Confirmar, Corrigir, Esquecer, Aceitar e Recusar, e "Ver a procedência de tudo").
- **`IniciativaView`**: um botão por Momento, com o horário em português (`ExpressaoCron.descricao`); "O que ele aprendeu", com os motivos; Esquecer o que aprendeu; e a sugestão de desligar um Momento recusado 5 vezes seguidas.
- **`ConversarView`**: Útil e Não ajudou no topo das conversas de Chamadas, e a nota "Anotei a pendência: … · Desfazer" nas respostas com `pendencias`.

## Data Models

`conhecimento/pendencias.json` (0600):

```json
{"acompanhar": true, "itens": [{
  "id": "…", "tipo": "meDevem", "titulo": "Resposta sobre \"Orçamento do evento\"", "detalhe": "Você pediu o orçamento à Acme.",
  "pessoas": ["Ana Souza"], "projeto": null, "prazo": null, "desde": "2026-12-23T13:02:00Z", "situacao": "aberta",
  "esperarAte": null, "concluida": null, "motivo": null, "chave": "email:gmail:voce@exemplo.com/18c2…@1766494920",
  "pessoal": true, "procedencia": {"origem": {"vigia": {"chave": "…"}}, "registrado": "…", "confianca": "media"}, "cobrada": null}]}
```

`conhecimento/diario.json` (0600): `{"itens": [Episodio…]}`, com os campos do Domínio.

`conhecimento/MEMORIA.procedencia.json` e `conhecimento/projetos/<dono>/<repo>.procedencia.json` (0600):

```json
{"criadoEm": "2026-12-28T12:00:00Z", "fichas": [{
  "secao": "Fatos", "texto": "Mora em Cuiabá.",
  "procedencia": {"origem": {"conversa": [["…"]]}, "registrado": "…", "mudado": null, "confirmado": null, "confianca": "media", "reverEm": "2027-04-27T12:00:00Z"},
  "sugestoes": [{"id": "…", "acao": "trocar", "texto": "Mora em São Paulo. Isso veio de um e-mail de Ana, registrado em 27/12/2026.", "deOnde": "um e-mail de Ana", "quando": "…"}]}]}
```

`conhecimento/projetos/<dono>/<repo>.md`:

```markdown
<!--
Memória do projeto dono/repo. Objetivos, Arquitetura e Decisões vêm das suas conversas e de você.
Funcionou, Falhou e Precisou de você vêm das tarefas do agente. Vai para as tarefas deste repositório.
-->

## Objetivos

## Arquitetura

## Decisões

## Funcionou

## Falhou

## Precisou de você
```

`iniciativa.json` (ampliado, campos novos opcionais na leitura):

```json
{"ligada": true, "momentos": {"manha": {"ligado": true, "ligadoEm": "…", "ultimaOcorrencia": "…", "tentativas": 0}},
 "preparadas": {"1766926800 Reunião com a Acme": "…"}, "seriesSilenciadas": {"daily": "2027-01-27T…"},
 "padroesSugeridos": ["resuma emails"], "aprendizadoDesde": null,
 "chamadas": [{"conversa": "…", "titulo": "…", "resumo": "…", "quando": "…", "dispensada": false,
   "momento": "livre", "assunto": "reuniao", "aberta": "…", "respondida": null, "avaliacao": true}]}
```

`Mensagem.pendencias` (opcional): `[{"id": "…", "antes": Pendencia?, "depois": Pendencia, "desfeita": false}]`.

## Error Handling

- **`pendencias.json` ou `diario.json` estragado.** O actor recusa gravar por cima e a aba mostra o erro. O Vigia para, e o Consolidador pula só aquela parte e registra em `ultimaFalha`.
- **Procedência estragada.** O arquivo vira `.estragado`, a Procedência é migrada de novo e a aba Revisar avisa. O documento nunca fica bloqueado por ela.
- **Conflito ao gravar o documento.** Recomeça, como hoje, e o Fichario é refeito a cada volta. Uma interrupção entre os passos deixa um estado que a reconciliação corrige (Property 23).
- **Fonte do Vigia falha.** As Pendências dela ficam como estão. O balanço diz qual falhou, e a aba Pendências mostra. Sem token do GitHub, sem permissão de agenda ou sem índice, a fonte conta como não lida.
- **Momento.** Com o Teto do plano, ele fica adiado sem gastar a ocorrência e roda se o plano renovar dentro da Tolerância. Se o app fechar no meio, a ocorrência fica para quando ele voltar. Outra falha permite 2 tentativas por ocorrência e depois a ocorrência é gasta, com a falha na aba Iniciativa. Uma parte do Material que falha fica de fora, com um aviso no Material.
- **Consolidador.** Um JSON inválido não aplica nada, como hoje. Uma parte nova que falha ao gravar não desfaz as outras.
- **Reação de uma conversa que não é Chamada.** É ignorada.
- **Arquivos de versões anteriores.** `iniciativa.json`, `Chamada` e `Mensagem` abrem com os campos novos vazios.
- **Lição ausente ou vazia.** Nada é escrito. A tarefa segue igual.

## Testing Strategy

- **Domínio puro** (Procedência, Pendências, Seguimento, Episódios, Momentos, Preferências, Objetivos, Padrões, validadores, Lição): Swift Testing em `NucleoTests`, a maior parte como propriedades no `verificarPropriedade`, com ao menos 100 iterações e a semente impressa na falha. `Gerador.swift` ganha geradores de Pendências e ações, conversas de e-mail (trechos com etiquetas, datas e pedidos), compromissos (com e sem participantes, de dia inteiro, no fuso de São Paulo), Chamadas com Reações, primeiras mensagens com repetições plantadas, Fichários com edições de fora, Episódios e resumos com e sem "Lição:".
- **Aplicação** (Cadernos, Livro, Vigia, Diario, MemoriaOperacional, Consolidador, Iniciativa, Preparo, Atendente, Agente): falsos novos em `Falsos.swift` (`PendenciasFalsas`, `DiarioFalso`, `FichasFalsas` com falha no meio, `ProjetosFalsos`, fontes do Vigia em memória), com o `MotorDeConversaFalso`, o `MotorFalso` e o `Relogio`, sem `sleep`.
- **Infra** (`AdaptadorTests`): arquivos reais com 0600; fontes do índice passando pelo `Indexador`; `PRsNoGitHub` com JSON gravado; declarações do `ServidorDoChat`; chaves da `Configuracao`; listas de `PastasProtegidas`.
- **Privacidade** (17.2 a 17.4): um marcador único numa Pendência, num Episódio, numa Memória de projeto e nas Preferencias, conferido como ausente no que sai pelo `RevisorGemini` e pela `BuscaCodex` e no prompt de uma tarefa de outro repositório.
- **Interface** (abas Pendências, Memória e Iniciativa, botões da conversa): conferência manual. A lógica por trás (grupos, Itens para revisar, motivos das Preferencias) é testada no Domínio.
- Nada gasta plano nos testes: Claude, Gemini, busca e GitHub entram por falsos ou por JSON gravado.

## Correctness Properties

### Property 1: Ida e volta em JSON
Para toda Pendência, todo Episódio, todo Fichario e toda Chamada gerados, com todos os tipos, Situações, Momentos, Assuntos, origens, datas, textos com acento e campos opcionais vazios, decodificar o JSON codificado devolve um valor igual ao original.
**Validates: Requirements 1.1, 11.1, 14.1, 16.1**

### Property 2: Ciclo de vida da Pendência
Para toda Pendência e toda sequência gerada de ações, cada ação segue a tabela de transições, e as que a tabela não permite lançam `TransicaoInvalida` sem mudar nada. Depois de cada passo, a data de conclusão existe se e só se a Situação é feita, e confirmar ou editar deixa a Confiança alta. Para todo instante `t`, a Pendência é visível em `t` se e só se está aberta e não está adiada para depois de `t`.
**Validates: Requirements 1.4, 1.5, 1.6, 1.7, 1.8**

### Property 3: Todo texto aceito é limpo e cabe
Para todo texto gerado com quebras de linha, links completos, segredos de formato conhecido e marcas de bloco, e para toda lista gerada de propostas de Pendências e Episódios, o que o Livro grava e o que `ValidarPendencias` e `ValidarEpisodios` aceitam cumpre tudo isto: título em uma linha, nenhum endereço completo, estável sob `Segredos.ocultar`, dentro dos tetos (título 160, detalhe 1.000, resumo 1.500, 10 decisões) e com no máximo 10 Pendências e 5 Episódios por Passada.
**Validates: Requirements 1.3, 3.5, 11.4**

### Property 4: A poda guarda só o que deve
Para toda coleção gerada de Pendências e todo instante, podar tira exatamente as feitas ou descartadas há mais de 90 dias e mantém as outras na mesma ordem. Para toda coleção gerada de Episódios, podar deixa no máximo 2.000, todos dos últimos 365 dias, e nenhum Episódio que saiu é mais novo que um que ficou.
**Validates: Requirements 1.10, 11.8**

### Property 5: Os grupos da aba são uma partição
Para toda coleção gerada de Pendências e todo instante, cada Pendência sugerida ou aberta está em exatamente um grupo, cada feita nos últimos 7 dias está só em Feitas, e nenhuma outra aparece.
**Validates: Requirements 1.12**

### Property 6: O seguimento por e-mail segue a regra
Para todo conjunto gerado de conversas de e-mail e todo `seguimentoEmDias` N, as detecções são exatamente as do modelo de referência. Há uma de me devem quando a última mensagem é da pessoa, tem pedido e tem entre N e 30 dias. Há uma de eu devo quando a última é de outra pessoa, tem pedido, tem entre N e 30 dias e a conversa tem ao menos uma mensagem da pessoa. Toda detecção é Pessoal, e embaralhar os trechos de entrada não muda o resultado.
**Validates: Requirements 2.4, 2.5, 2.15**

### Property 7: A resposta fecha o seguimento
Para toda conversa de e-mail com uma Pendência aberta do Vigia, acrescentar uma mensagem mais nova do lado que responde (a outra parte num me devem, a pessoa num eu devo) faz a sincronização seguinte marcar a Pendência como feita, com o motivo certo. Acrescentar uma mensagem mais nova do mesmo lado não a fecha e não abre outra para a mesma conversa.
**Validates: Requirements 2.6, 2.7**

### Property 8: Sincronizar é idempotente e não duplica
Para toda coleção gerada de Pendências e toda leitura de uma fonte, sincronizar a mesma leitura duas vezes dá o mesmo que sincronizar uma vez. Depois de sincronizar, há no máximo uma Pendência por Chave de origem, nenhuma Pendência descartada volta a ficar aberta, e as Pendências das outras fontes ficam iguais.
**Validates: Requirements 2.13, 2.14, 2.16**

### Property 9: O que veio de Leitura entra com desconfiança
Para toda lista gerada de propostas de Pendências e Episódios, toda Pendência aceita com fonte "leitura", ou vinda de conversa Trancada, fica sugerida, Pessoal e com Confiança baixa. Todo Episódio aceito nessas condições fica Pessoal e com Confiança baixa.
**Validates: Requirements 3.4, 11.5**

### Property 10: Cada horário de Momento roda uma vez, na hora
Para todo cron, toda Tolerância e toda sequência crescente de passadas a partir de quando o Momento foi ligado, cada ocorrência roda no máximo uma vez, nunca numa passada antes do horário nem depois da Tolerância. Ela roda exatamente uma vez quando alguma passada cai entre o horário e o fim da Tolerância.
**Validates: Requirements 4.2, 4.3**

### Property 11: Preparação só para quem merece, uma vez
Para todo conjunto gerado de compromissos e toda sequência de passadas, cada ocorrência é preparada no máximo uma vez, e só numa passada entre o início menos a Antecedência e o início. Ela só é preparada se tem participante, não é de dia inteiro e começa dentro da Janela da iniciativa, e nenhum dia passa de `preparacoesPorDia`.
**Validates: Requirements 6.1, 6.2, 6.5**

### Property 12: Objetivos se ligam por palavras em comum
Para todo conjunto gerado de Objetivos, Pendências e Episódios, um item está ligado a um Objetivo se e só se os dois têm ao menos dois termos em comum pelos `Termos` do índice, e embaralhar as listas de entrada não muda as ligações.
**Validates: Requirements 9.2**

### Property 13: As horas por título somam o total
Para toda lista gerada de compromissos e toda semana, a soma das horas por título é igual à soma das durações dos compromissos com hora, cortadas à semana, e os de dia inteiro não entram.
**Validates: Requirements 9.4**

### Property 14: Padrões respeitam o mínimo, a agenda e as rotinas
Para toda lista gerada de primeiras mensagens e todo conjunto de rotinas ativas, todo Padrão devolvido junta ao menos 3 pedidos dos últimos 60 dias, em ao menos 3 dias diferentes. O cron sugerido é válido e cai no dia da semana (ou nos dias úteis) e na hora mais comuns do grupo. Nenhum Padrão é parecido com uma rotina ativa, e embaralhar a entrada não muda o resultado.
**Validates: Requirements 10.1, 10.2, 10.3, 10.4**

### Property 15: Episódio Pessoal só no índice pessoal
Para todo Episódio gerado, o documento indexado tem o tipo `episodioPessoal` e o escopo pessoal se e só se o Episódio é Pessoal. Senão, tem o tipo `episodio` e o escopo do projeto dele, ou o global quando não há projeto.
**Validates: Requirements 11.6, 11.7**

### Property 16: O caminho do projeto não sai da pasta
Para toda string gerada, ou ela não é um `Repositorio` válido, ou o caminho da Memória de projeto dela, resolvido, fica dentro de `conhecimento/projetos`. Dois repositórios que diferem além de maiúsculas e minúsculas nunca dão o mesmo caminho.
**Validates: Requirements 12.1**

### Property 17: O Consolidador só muda projeto com a palavra da pessoa
Para toda lista gerada de propostas de mudança de projeto, toda mudança aceita cumpre tudo isto: é de um projeto enviado na Passada, tem fonte "pessoa", tem ao menos uma palavra das mensagens da pessoa e cai em Objetivos, Arquitetura ou Decisões. Nenhuma cai numa Seção operacional.
**Validates: Requirements 12.6, 12.7, 12.8**

### Property 18: A Memória de projeto não passa do teto
Para toda Memória de projeto e toda lista gerada de mudanças, ou o documento resultante tem até 20.000 caracteres, ou fica byte a byte igual ao de entrada.
**Validates: Requirements 12.9**

### Property 19: Cada tarefa vê só o seu projeto
Para todo conjunto gerado de Memórias de projeto com marcadores únicos e todo repositório R, o prompt da tarefa de R só tem marcadores da Memória de R, e a parte dela cabe em 8.000 caracteres, com Tópicos inteiros.
**Validates: Requirements 12.11, 12.12**

### Property 20: A memória operacional fica no lugar e no tamanho
Para toda Memória de projeto e toda sequência gerada de escritas da MemoriaOperacional, cada Seção operacional fica com no máximo 20 Tópicos, que são os de registro mais novo, e as seções Objetivos, Arquitetura e Decisões ficam byte a byte iguais.
**Validates: Requirements 13.8, 13.10**

### Property 21: A Lição sai limpa ou não sai
Para todo resumo gerado, com e sem linhas "Lição:", com maiúsculas e acentos variados, links, segredos e linhas longas, `Licao.extrair` devolve nada quando não há linha "Lição:" com conteúdo. Senão, devolve o conteúdo da última, em uma linha, com até 300 caracteres, sem endereço completo e estável sob `Segredos.ocultar`.
**Validates: Requirements 13.9**

### Property 22: Reconciliar dá uma Procedência a cada Tópico, sem mexer no texto
Para todo documento com Fichario e toda edição de fora gerada (acrescentar, trocar, apagar e mover Tópicos entre seções), reconciliar dá exatamente uma ficha a cada Tópico do documento editado. Um Tópico com o mesmo texto de antes mantém a Procedência, mesmo em outra seção, e um texto novo ganha origem "você" e Confiança alta. O texto do documento não muda, e reconciliar de novo não muda nada.
**Validates: Requirements 14.2, 14.7**

### Property 23: Uma interrupção não troca a origem
Para todo documento com Fichario e toda lista gerada de mudanças do App, uma interrupção pode deixar dois estados: o documento antigo com o Fichario unido, ou o documento novo com o Fichario unido. Nos dois, reconciliar dá a cada Tópico a mesma Procedência que ele teria sem a interrupção.
**Validates: Requirements 14.8**

### Property 24: Leitura não sobrescreve o que é certo
Para todo documento com Fichario e toda lista gerada de mudanças vindas de Leitura, todo Tópico de Confiança alta que uma delas queria trocar ou apagar fica byte a byte igual, e cada uma dessas mudanças vira exatamente uma Sugestão guardada na ficha dele.
**Validates: Requirements 14.9**

### Property 25: A primeira Procedência respeita o que já está escrito
Para todo MEMORIA.md gerado sem Fichario, com e sem Tópicos que terminam em "Isso veio de …, registrado em …", a migração dá a cada Tópico com esse final a origem "leitura", Confiança baixa e a data do final. A cada um dos outros, dá a origem "sem registro" e Confiança média.
**Validates: Requirements 14.10, 14.11**

### Property 26: Os Itens para revisar são exatamente os que pedem revisão
Para todo documento gerado com Fichario e todo dia, os Itens para revisar são exatamente os Tópicos com Data de revisão até aquele dia, com Confiança baixa ou com Sugestão guardada, cada um uma vez.
**Validates: Requirements 15.4**

### Property 27: O interesse acompanha as reações
Para todo histórico gerado de Chamadas, as Preferencias cumprem cinco regras. Acrescentar uma Chamada com Reação positiva sobre um Assunto nunca baixa o interesse nele. Acrescentar uma com Reação negativa nunca sobe. Chamadas de outro Assunto não mudam o dele. Uma Reação mais antiga pesa no máximo o mesmo que a igual mais nova. As Preferencias depois de Esquecer o que aprendeu no instante t são iguais às calculadas só com as Chamadas depois de t. As cinco valem também para as Faixas do dia e os Momentos.
**Validates: Requirements 16.4, 16.5, 16.6, 16.13**

### Property 28: Silêncio e limite seguem a regra
Para todo histórico gerado e todo instante, um Assunto está silenciado se e só se valem as duas condições. Primeira: nos 30 dias anteriores, ele recebeu ao menos 3 Agora não ou Não ajudou e nenhuma Reação positiva. Segunda: o instante é anterior ao fim do silêncio, 30 dias depois da última dessas respostas. Para toda base, o limite do dia fica entre 1 e a base, e é menor que ela se e só se a regra dos 14 dias vale.
**Validates: Requirements 16.7, 16.9**
