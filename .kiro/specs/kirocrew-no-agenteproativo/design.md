# Design Document

## Overview

Esta spec acrescenta ao App o monitoramento inteligente do KiroCrew e as fases que dependem dele, sem trocar o motor de IA nem afrouxar as travas. A ideia central é a mesma do guia: **decidir em código, neste Mac, se vale a pena gastar uma sessão do Claude**.

O trabalho se divide em seis blocos que compartilham poucas peças novas de Domínio puro:

- **Acompanhamento (M1, M2, M3 e A1).** Um `tipo` novo de `Rotina`, o `.acompanhamento`, guarda agendamento e validade como as outras. O estado pesado (Referência, Condições, Entregas, Histórico) fica num arquivo próprio por monitor, gravado de forma atômica. Um ator novo, o `Acompanhador`, faz a Verificação em código, compara pela `Impressao` e pelas Chaves da condição e só então cria uma Entrega. A Entrega vira um Assunto "Rotina: título" pelo caminho que a spec `conversa-central` já abriu.
- **Memória contextual (L1, L2, L3).** Cada Tópico de uma Memória de projeto ganha `idDaLicao`, `revisao`, `aplicacao` e um `gatilho` opcional, guardados ao lado da Procedência. Um `SeletorDeLicoes` puro escolhe o que entra em cada Tarefa; a `GuardaDeLicoes` apresenta uma Lição antes de uma Ferramenta do app; o `RegistroDeExposicoes` anota quando cada Lição passou.
- **Objetivos (O1).** Um `Condutor` grava `Plano`s de Etapas e as entrega ao `Agente`; um `Verificador` dá o Veredito de cada Etapa só com Evidência lida na Fonte.
- **Proativo (I1).** As Sugestões da Revisão da semana reaproveitam o Cartão de rotina, agora com justificativa, custo e frequência.
- **Painéis (P1).** O `Quadro` monta, só do que está no disco, as Seções Projetos, PRs, Pendências e Objetivos.
- **Especialistas (P2).** Um `Delegador` roda duas Sessões (Pesquisador e Conferente) com Permissões efetivas, e monta um Relatório com as Divergências.

O princípio que amarra tudo: **nenhuma leitura externa, memória, lição ou acompanhamento concede acesso ou aprova uma ação.** As travas, o Revisor, o sandbox das tarefas e a fila de aprovações continuam sendo a única porta para efeitos externos.

| Onde o custo vai | Hoje | Com esta spec |
| --- | --- | --- |
| Um alerta de PR | uma sessão do Claude a cada conferência | Verificação em código; sessão só se a pessoa pedir Análise e algo mudou |
| Checks do CI | um aviso por etapa, sem estado | um aviso por problema novo, com Ocorrências e silêncio nas leituras iguais |
| Queda entre perceber e avisar | o aviso pode se perder ou repetir | Entrega gravada antes de sair, despachada uma vez ao reabrir |
| Memória de projeto numa tarefa | o texto inteiro, sem identidade | Lições por escopo e orçamento, com ID, Revisão e registro de exposição |

### Decisões principais

1. **Acompanhamento é um `tipo` de `Rotina`, com arquivo próprio para o estado.** As alternativas eram guardar tudo dentro do `rotinas.json` (um arquivo gigante, gravado a cada Verificação, difícil de recuperar parcialmente) ou criar uma entidade totalmente fora das Rotinas (duplicando agendamento, validade, pausa e a aba Rotinas). Com `Rotina.Tipo.acompanhamento`, o `Agendador` reaproveita cron, validade, pausa, limites e a aba; o `Acompanhador` grava só o estado do monitor em `acompanhamentos/<id>.json`, uma gravação atômica por Verificação (Req 6.1, 11.4). O `rotinas.json` antigo abre igual, sem Acompanhamentos (Req 11.1, 11.2).
2. **A Verificação roda num ciclo próprio, sem o Claude.** O `Painel` já tem dois ciclos (lembretes e sessões do Claude). Entra um terceiro, o do `Acompanhador`, que confere as Fontes em código (Req 7.1, 7.2). As Verificações ficam fora do Teto de execuções; só a Análise, que é opcional, entra nele (Req 8.2, 9.7).
3. **A comparação é pura e separada da leitura.** A Infra faz HTTP e decodifica para `FatosDoPR` (e análogos). O Domínio normaliza para `Leitura`, calcula a `Impressao` e, no `Comparador`, decide o que abre e o que resolve. Assim 100 leituras equivalentes são silenciosas num teste sem rede (Req 3.9), e a ordem de páginas e de itens não muda nada (Req 4.5).
4. **A identidade separa decisão de ruído.** Uma `ChaveDaCondicao` estável decide o que abre e resolve, nunca a `Impressao` (Req 3.8). A Chave de um check inclui o Commit atual e a variante da matriz; a de um conflito ou de uma revisão, não (Req 5.1–5.4). A `Impressao` detecta que algo mudou; as Chaves dizem o quê.
5. **A Referência só avança com Leitura completa da mesma Geração.** Erro, falta de acesso ou Faceta incompleta preservam a Referência (Req 2.3, 3.5). Trocar Conta, Alvo, Critério ou Versão do extrator começa uma Geração nova, cuja primeira Leitura completa vira Referência sem avisar o que já estava lá (Req 2.6). Resultado de Geração antiga é descartado (Req 2.7).
6. **A Entrega é gravada antes de sair e despachada uma vez.** A Verificação grava Referência, Condições, Execução e Entregas juntas (Req 6.1). Só Entregas gravadas são despachadas (Req 6.2), e cada uma carrega uma identidade que o `Atendente` reconhece para não criar dois Assuntos (Req 6.4, 6.5). Ao reabrir, as Entregas gravadas e não entregues saem antes da próxima Verificação (Req 6.9).
7. **A Análise é opt-in e tem orçamento.** Só os Acompanhamentos que pedem Análise gastam o Claude, com um Máximo de análises e a espera de cota; esgotado o orçamento ou a cota, a Entrega sai com texto escrito em código (Req 9.4, 9.6). Os outros sempre saem com texto em código (Req 6.12).
8. **Lição é Tópico com identidade, sem migração do Markdown.** O `idDaLicao`, a `revisao`, a `aplicacao` e o `gatilho` entram no arquivo de Procedência (`<repo>.procedencia.json`), não no Markdown. Um arquivo sem IDs ganha IDs ao abrir, com Aplicação não classificada, preservando o Markdown byte a byte (Req 12.6). Reaproveita o `Fichario`, que já reconcilia Procedência com o documento.
9. **A seleção e o gatilho são puros; só o acompanhamento de "já apresentou" é estado.** O `SeletorDeLicoes` e a comparação do `GatilhoDaLicao` são funções puras, testáveis por propriedade. A `GuardaDeLicoes` guarda em memória, por Sessão ou Tarefa, quais Lições já apresentou, para apresentar no máximo uma vez (Req 15.10, 15.11).
10. **A exposição é registro, não causa.** O `RegistroDeExposicoes` separa correspondência, inclusão, envio confirmado, reensino e resultado, e nunca guarda o texto enviado (Req 16.9). A aba Memória mostra o resultado como relação a investigar (Req 16.12). Uma Lição removida da memória perde as Exposições (Req 14.7).
11. **O Agente ganha Etapas e Marca, sem novo caminho de PR.** O `Condutor` entrega Etapas pelo `Agente.pedir`, que já existe, com a Marca da etapa no corpo do PR para recuperar depois de um reinício (Req 20.5–20.8). O Agente continua abrindo PR em rascunho e não publica (Req 20.14).
12. **O Quadro só lê o disco.** Abrir o Quadro nunca consulta Fonte nem Claude (Req 23.3); cada Seção mostra a data da última atualização válida e, se a Fonte falhou depois, marca os dados como atrasados (Req 23.4, 23.5). Atualizar uma Seção delega a quem já cuida da Fonte.
13. **A Delegação roda só leitura, no escopo da interseção.** O `Delegador` calcula Permissões efetivas pela interseção de Perfil, pedido, modelo e autorização (Req 25.2), e recalcula antes de começar (Req 25.5, 25.6). Os projetos de fora não entram em consulta, contexto, lição nem relatório (Req 25.8).
14. **Sem dependências novas.** Reaproveita o SHA-256 do CryptoKit (já em `IndiceSQLite`), o harness `verificarPropriedade` do `Gerador` (RNG semeado, ≥100 casos) e a gravação atômica do `ArquivoSoSeu`. Nada entra no `Package.swift`.

## Architecture

```mermaid
flowchart TD
    subgraph Dominio
        ACO[Acompanhamento\nAlvo, Geração, Referência]
        LEI[Leitura e Faceta\nFatosDoPR, FatosDeRelease…]
        FOR[FormaCanonica e Impressao]
        CMP[Comparador\nCondições, Pendentes, Critério]
        CHV[ChaveDaCondicao]
        ESP[EsperaDoAcompanhamento]
        LIC[Licao, Aplicacao, Gatilho]
        SEL[SeletorDeLicoes]
        EXP[Exposicao, Sinal, Canal]
        PLA[Plano, Etapa, Veredito]
        PERF[PerfilDeEspecialista\nPermissoesEfetivas]
        QUA[Quadro]
    end
    subgraph Aplicacao
        ACT[Acompanhador]
        GUA[GuardaDeLicoes]
        REX[RegistroDeExposicoes]
        CON[Condutor e Verificador]
        DEL[Delegador]
        ATE[Atendente]
        AGD[Agendador]
        AGT[Agente]
        VIG[Vigia]
        CAD[CadernoDeProjetos]
        INS[Instrucoes]
        POR[Portas]
    end
    subgraph Infra
        GH[ClienteGitHub\nLeitorDePR, If-None-Match]
        WEB[LeitorHTTP\nTrecho, preço, RSS]
        ARQ[Acompanhamentos/Planos/Especialistas em arquivo]
        CFG[Configuracao]
        MOT[MotorACP]
        SRV[ServidorDoChat]
    end
    subgraph App
        ROT[RotinasView\nTestar, Executar agora, Histórico]
        FEED[FeedView\nAcompanhar]
        MEM[MemoriaView\nLições, Exposições]
        QV[QuadroView]
        ESV[EspecialistasView]
        PAN[Painel]
    end
    AGD -->|vencendo| ACT
    ACT --> CMP
    ACT --> LEI
    ACT --> ESP
    ACT --> GH
    ACT --> WEB
    ACT --> ARQ
    CMP --> CHV
    LEI --> FOR
    ACT -->|Entrega| ATE
    AGT --> SEL
    SEL --> LIC
    AGT --> GUA
    GUA --> REX
    CAD --> LIC
    CON --> AGT
    CON --> PLA
    CON -->|Veredito| CON
    DEL --> PERF
    DEL --> ATE
    PAN --> QUA
    QV --> QUA
    ROT --> AGD
    FEED --> ACT
    MEM --> CAD
    MEM --> REX
    GUA --> MOT
    MOT --> REX
```

### Uma Verificação de PR, do ciclo à Entrega

```mermaid
sequenceDiagram
    participant AG as Agendador (ciclo próprio)
    participant AC as Acompanhador
    participant GH as LeitorDePR (GitHub)
    participant CP as Comparador
    participant AR as acompanhamentos/<id>.json
    participant AT as Atendente
    AG->>AC: está na hora de verificar <id>
    AC->>AC: confere Geração e estado
    AC->>GH: PR, checks, revisões, comentários (If-None-Match)
    GH-->>AC: Leitura (Facetas completas/incompletas)
    alt Leitura incompleta ou erro
        AC->>AR: grava Execução, mantém Referência
    else Leitura completa, mesma Impressão
        AC->>AR: grava Execução (silêncio)
    else Leitura completa, Impressão nova
        AC->>CP: comparar(critério, condições, leitura)
        CP-->>AC: abertas, resolvidas, pendentes, cumprido
        AC->>AR: grava Referência + Condições + Execução + Entregas (atômico)
        AC->>AT: despacha cada Entrega gravada
        AT-->>AC: Assunto do aviso
        AC->>AR: marca a Entrega como entregue
    end
```

### Quando a Sessão de Análise roda

```mermaid
flowchart TD
    E[Entrega gravada] --> P{O Acompanhamento pede Análise?}
    P -- não --> T[Texto em código] --> D[Despachar]
    P -- sim --> V{Há vaga no Máximo de análises?}
    V -- não --> TM[Texto em código: acabaram as análises] --> D
    V -- sim --> C{Teto de execuções e Teto do plano deixam?}
    C -- não, há menos de 6h --> W[Entrega espera cota] --> C
    C -- não, passou 6h --> TC[Texto em código: sem cota] --> D
    C -- sim --> S[Sessão do Claude explica a mudança] --> R{Deu certo?}
    R -- sim --> DA[Texto da Análise] --> D
    R -- não --> TF[Texto em código: a análise falhou] --> D
```

### Onde cada coisa mora

| Parte | Onde | Quem escreve | Quem lê |
| --- | --- | --- | --- |
| Agendamento do Acompanhamento | `rotinas.json`, como as outras Rotinas | Agendador | Agendador, aba Rotinas |
| Estado do monitor (Referência, Condições, Entregas, Histórico) | `acompanhamentos/<id>.json`, um por monitor | Acompanhador | Acompanhador, aba Rotinas, Quadro |
| ETags e respostas das consultas | só na memória do Acompanhador | LeitorDePR / LeitorDePáginas | o próprio leitor |
| Identidade das Lições (ID, revisão, aplicação, gatilho) | `conhecimento/projetos/<dono>/<repo>.procedencia.json` | Caderno de projetos | Seletor de lições, Guarda de lições, aba Memória |
| Exposições | `conhecimento/exposicoes.json` | Registro de exposições | aba Memória |
| Planos | `conhecimento/planos/<id>.json` | Condutor | Condutor, Verificador, Quadro |
| Perfis de especialista | `conhecimento/especialistas.json` | aba Especialistas | Delegador |
| Datas das Fontes do Quadro | `estado.json` do Agente e os arquivos de monitor | Vigia, Acompanhador, Condutor | Quadro |

## Components and Interfaces

### Dominio

Tudo aqui é puro e sem I/O. É onde moram as decisões e as propriedades.

**Alvo, Leitura e Impressão** (`Sources/Dominio/Acompanhamento.swift`, novo):

```swift
public enum AlvoDeAcompanhamento: Hashable, Sendable {
    case pr(Repositorio, numero: Int)
    case release(Repositorio)
    case rss(url: String)
    case pagina(url: String, titulo: String)            // Trecho
    case preco(url: String, produto: String, variante: String?, moeda: String, limiteEmCentavos: Int)
    case email(conta: String, conversa: String, participante: String)
    case reuniao(calendario: String, evento: String, ocorrencia: Date)
    /// O texto curto para o cartão e a aba Rotinas.
    public var descricao: String { get }
    /// As Fontes pessoais, que só valem nas Sessões que leem e-mail e agenda.
    public var pessoal: Bool { get }
}

public enum Faceta: String, Hashable, Sendable, CaseIterable { case pr, checks, revisoes, comentarios, principal }
public enum EstadoDaFaceta: Hashable, Sendable { case completa, incompleta(motivo: String) }

public struct Leitura: Hashable, Sendable {
    public let conta: String
    public let facetas: [Faceta: EstadoDaFaceta]
    /// Os campos já normalizados que entram na Forma canônica e na comparação.
    public let campos: FatosDaLeitura
    public var completa: Bool { facetas.values.allSatisfy { $0 == .completa } }
}
```

`FatosDaLeitura` é uma união dos fatos por tipo de Alvo (`FatosDoPR`, `FatosDeRelease`, `FatosDeRSS`, `FatosDaPagina`, `FatosDePreco`, `FatosDeEmail`, `FatosDeReuniao`), todos com `Hashable` e campos estáveis. A normalização (ordenar coleções, descartar voláteis) acontece no construtor de cada um, não na Infra.

**Forma canônica e Impressão** (`Sources/Dominio/Impressao.swift`, novo):

```swift
public enum FormaCanonica {
    /// JSON com chaves ordenadas recursivamente, arrays sem ordem semântica ordenados, mais o tipo e a Versão do extrator.
    public static func json(_ fatos: FatosDaLeitura, versao: Int) -> String
}
public enum Impressao {
    /// SHA-256 da Forma canônica, em hexadecimal. CryptoKit, como no IndiceSQLite.
    public static func de(_ fatos: FatosDaLeitura, versao: Int) -> String
}
```

**Condições e Comparador** (`Sources/Dominio/Comparador.swift`, novo):

```swift
public struct ChaveDaCondicao: Hashable, Sendable, Codable { public let valor: String }

public enum TipoDaCondicao: Hashable, Sendable { case bloqueio, novidade }

public struct Condicao: Hashable, Sendable, Codable {
    public let chave: ChaveDaCondicao
    public let tipo: TipoDaCondicao
    public var estado: Estado          // aberta ou resolvida
    public var ocorrencia: Int
    public var revisaoObservada: String?
}

public struct ResultadoDaComparacao: Hashable, Sendable {
    public var condicoes: [Condicao]       // o conjunto novo
    public var abriu: [Condicao]           // viram Entrega
    public var resolveu: [ChaveDaCondicao]
    public var pendentes: [String]         // motivos de Pendente, sem abrir Condição
    public var desfecho: Desfecho?         // concluído, integrado, fechado, cancelado
    public enum Desfecho: Hashable, Sendable { case prontoParaRevisao(rascunho: Bool), integrado, fechado, respondido, cancelado }
}

public enum Comparador {
    /// Pura. Recebe as Condições de antes e a Leitura nova (de Facetas completas); devolve o conjunto novo,
    /// o que abriu (com Ocorrência), o que resolveu, os Pendentes e o desfecho. Facetas incompletas não mexem
    /// nas Condições que elas cobrem (Req 3.5).
    public static func comparar(
        criterio: Criterio, anteriores: [Condicao], leitura: Leitura, geracaoNova: Bool,
        esperaPelosChecks: TimeInterval, agora: Date
    ) -> ResultadoDaComparacao
}
```

O `Criterio` guarda o que o tipo de Alvo precisa para decidir (para `preco`, o limite; para `pagina`, o título do Trecho). As regras de PR (Req 5) vivem numa função por tipo, chamada pelo `comparar`. As Chaves: um check é `conta|repo|pr|commit|identidadeDoTrabalho`; conflito, branch atrasado e mudanças pedidas não levam o commit; um comentário leva o id estável do comentário; um item de RSS, o guid ou o link; um Trecho, a url mais o título.

**Espera** (`Sources/Dominio/Acompanhamento.swift`): `EsperaDoAcompanhamento.proxima(errosSeguidos:base:esperaDaFonte:agora:)` devolve a próxima Verificação com Espera progressiva (cresce por erro, teto de algumas horas) e respeita a Espera da Fonte (Req 8.3–8.5).

**Lições** (`Sources/Dominio/Licao.swift`, estendido): o `enum Licao` de hoje vira também o lar de:

```swift
public enum Aplicacao: String, Codable, Sendable { case permanente, contextual, naoClassificada }

public struct IdentidadeDaLicao: Hashable, Sendable, Codable {
    public let id: UUID
    public let revisao: Int
}

public enum ModoDoGatilho: String, Codable, Sendable { case desligado, observacao, apresentacao }

public struct GatilhoDaLicao: Hashable, Sendable, Codable {
    public enum Comparacao: String, Codable, Sendable { case prefixo, conteudo }
    public let ferramenta: String
    public let campo: String
    public let comparacao: Comparacao
    public let texto: String       // até 120, nunca vazio
    public var modo: ModoDoGatilho
    public static let maximoDoTexto = 120
    /// Nulo quando vale; o motivo quando a ferramenta ou o campo deixou de existir.
    public func invalidez(ferramentas: [String: Set<String>]) -> String?
    /// Sem diferenciar maiúsculas nem acentos; prefixo ou conteúdo.
    public func combina(valor: String) -> Bool
}

public struct Licao: Hashable, Sendable {            // nome reaproveitado para o Tópico com identidade
    public let identidade: IdentidadeDaLicao
    public let projeto: Repositorio
    public let secao: String
    public let texto: String
    public let aplicacao: Aplicacao
    public let gatilho: GatilhoDaLicao?
    public let confianca: Confianca
    public let aceita: Bool        // false numa Sugestão guardada ainda não aceita
}
```

Os helpers atuais `Licao.extrair` e `Operacional` continuam onde estão, renomeando o `enum` de helpers se precisar para não colidir — a decisão fica para as tasks.

**Seletor de lições** (`Sources/Dominio/SeletorDeLicoes.swift`, novo):

```swift
public struct LicaoEscolhida: Hashable, Sendable {
    public let identidade: IdentidadeDaLicao
    public let texto: String
    public let motivo: String      // "permanente", "contexto: termos X, Y", "cortada pelo orçamento"
    public let incluida: Bool
}
public enum SeletorDeLicoes {
    /// Puro. Só Lições do projeto da tarefa (quem chama filtra), ordenadas permanente › contextual › não classificada,
    /// contextual só com ≥2 termos em comum com o Assunto da tarefa, cabendo no Orçamento com Lições inteiras,
    /// cortando do fim. Devolve incluídas e cortadas, com motivo. Vazio quando o Destino do modelo é a OpenAI.
    public static func escolher(
        _ licoes: [Licao], assunto: String, orcamento: Int, destino: DestinoDoModelo
    ) -> [LicaoEscolhida]
}
public enum DestinoDoModelo: Sendable { case anthropic, openai }
```

**Exposição** (`Sources/Dominio/Exposicao.swift`, novo): `Sinal` (correspondencia, inclusao, envioConfirmado, reensino, resultado), `Canal` (tarefa, equipe, sessaoDeAssunto, sessaoDeRotina, delegacao), `Exposicao` (identidade, projeto, sinal, canal, turno, motivo, data, registro?, situacao?). A dedupe por (identidade, sinal, turno) é pura (Req 16.10).

**Plano e Veredito** (`Sources/Dominio/Plano.swift`, novo):

```swift
public enum CriterioDeAceite: Hashable, Sendable, Codable { case testesPassaram, prEmRascunho, ciAprovado, decisaoHumana }
public enum Veredito: String, Hashable, Sendable, Codable { case aprovado, reprovado, pendente, semEvidencia }

public struct Etapa: Hashable, Sendable, Codable {
    public let id: UUID
    public let repositorio: Repositorio
    public let resultadoEsperado: String
    public let criterios: [CriterioDeAceite]
    public let dependeDe: [UUID]
    public var tentativas: Int
    public let orcamentoDeTentativas: Int
    public var veredito: Veredito?
    public var motivo: String?
    public var proximoEvento: String?
    public var pr: PullRequest?
}

public struct Plano: Hashable, Sendable, Codable {
    public let id: UUID
    public let versao: Int
    public let objetivo: String
    public var etapas: [Etapa]
    /// As Etapas prontas: dependências com Veredito aprovado e sem Veredito aprovado próprio.
    public func prontas() -> [Etapa]
    /// As Etapas de um ciclo de dependências, vazio quando não há.
    public func ciclo() -> [UUID]
}
public enum Vereditos {
    /// aprovado só com todos; reprovado se algum reprovado; pendente se nenhum reprovado e algum pendente; senão semEvidencia.
    public static func combinar(_ criterios: [Veredito]) -> Veredito
}
```

**Especialista** (`Sources/Dominio/Especialista.swift`, novo): `PerfilDeEspecialista` (nome, objetivo, ferramentas: Set<CapacidadeDoChat>, projetos: [Repositorio], orcamento), `PermissoesEfetivas.interseccao(perfil:pedido:modelo:autorizadas:)` pura (Req 25.2), `Parecer`/`Afirmacao`/`Relatorio`/`Divergencia`.

**Quadro** (`Sources/Dominio/Quadro.swift`, novo): `Quadro.montar(...)` recebe os dados já lidos do disco (PRs acompanhados, PRs do Agente, Pendências, Planos, datas de Fonte) e devolve Seções com itens e marca de atraso. Puro.

### Aplicacao

**`Acompanhador`** (`Sources/Aplicacao/Acompanhador.swift`, novo): um actor, como o `Vigia`. Guarda os monitores por `Rotina.ID`, cada um num `ArquivoDeAcompanhamento`.

```swift
public protocol FontesDeAcompanhamento: Sendable {
    func lerPR(_ repo: Repositorio, numero: Int, cache: inout CacheDeLeitura) async throws -> Leitura
    func lerRelease(_ repo: Repositorio, cache: inout CacheDeLeitura) async throws -> Leitura
    func lerRSS(url: String, cache: inout CacheDeLeitura) async throws -> Leitura
    func lerPagina(url: String, titulo: String) async throws -> Leitura
    func lerPreco(url: String, produto: String, variante: String?, moeda: String) async throws -> Leitura
    func lerEmail(conta: String, conversa: String, desde: Date) async throws -> Leitura
    func lerReuniao(calendario: String, evento: String, ocorrencia: Date) async throws -> Leitura
    func conta(de alvo: AlvoDeAcompanhamento) async throws -> String
}

public actor Acompanhador {
    public init(arquivos: any ArquivosDeAcompanhamento, fontes: FontesDeAcompanhamento,
                limites: LimitesDoAcompanhamento = .init(), agora: @Sendable () -> Date = { .now }, fuso: ...)
    /// Cria o monitor depois da primeira Verificação; a Leitura completa vira Referência (Req 1.4, 1.10, 1.11).
    public func criar(_ rotina: Rotina, alvo: AlvoDeAcompanhamento, criterio: Criterio) async throws
    /// A Verificação automática ou manual. Devolve as Entregas a despachar (Req 7).
    public func verificar(_ id: Rotina.ID, origem: OrigemDaExecucao) async -> [Entrega]
    /// Só mostra o que abriria/resolveria, sem gravar (Req 7.8).
    public func testar(_ id: Rotina.ID) async -> PreviaDaVerificacao
    public func retrato(_ id: Rotina.ID) async -> RetratoDoAcompanhamento?
    public func pendentesParaDespachar() async -> [(Rotina.ID, Entrega)]   // Req 6.9
    public func marcarEntregue(_ id: Rotina.ID, entrega: Entrega.ID, assunto: Chat.ID, notificou: Bool) async
    public func recomecar(_ id: Rotina.ID) async    // conta mudou (Req 2.9)
    public func tentarDeNovo(_ id: Rotina.ID) async // erros/acesso (Req 8.9)
    public func apagar(_ id: Rotina.ID) async       // Req 8.11
}
```

O `verificar` segue o fluxo do diagrama: confere Geração/estado antes de gravar (Req 7.4, 7.5), chama a Fonte, trata incompleto/erro mantendo a Referência, compara, grava de forma atômica e devolve as Entregas. Deixa a Análise a cargo do `Painel` (abaixo): uma Entrega que pede Análise sai do `verificar` com `estado = aguardandoAnalise`, e o ciclo do Claude a completa.

**`Agendador`** (`Sources/Aplicacao/Agendador.swift`, estendido): `Rotina.Tipo` ganha `.acompanhamento`. O `vencendo(comClaude:)` passa a separar três grupos: lembretes, sessões do Claude e Acompanhamentos. Entra `verificar(acompanhar:entregar:)`, análogo ao `trabalhar`, que roda uma Verificação por Acompanhamento vencido, uma de cada vez por monitor (o `Acompanhador` recusa a segunda — Req 7.3), e devolve quando voltar. Pausa, validade, edição e apagar continuam no `Agendador`, que avisa o `Acompanhador`.

**`ExecutorDeRotina`** (estendido) ou **`ExecutorDeAnalise`** (novo): recebe uma Entrega que pede Análise e roda um `Preparador` com as mudanças da Entrega como dado, devolvendo o texto. Reaproveita o `Preparador`, sem ferramentas que mudam nada.

**`GuardaDeLicoes`** (`Sources/Aplicacao/GuardaDeLicoes.swift`, novo): recebe cada Chamada de ferramenta antes de o `ServidorDoChat`/Equipe executá-la. Para uma Ferramenta do app em apresentação, devolve a Orientação no lugar do resultado e marca a Lição como apresentada na Sessão/Tarefa (Req 15.10, 15.11). Para observação ou Ferramenta nativa, só registra correspondência (Req 15.9, 15.12). Pula campo com segredo (Req 15.13). Chama o `RegistroDeExposicoes`.

**`RegistroDeExposicoes`** (`Sources/Aplicacao/RegistroDeExposicoes.swift`, novo): um actor sobre `exposicoes.json`. Registra os Sinais, deduplica por (identidade, sinal, turno), poda 90 dias e apaga por ID da lição quando a Lição some (Req 14.7, 16.*).

**`Condutor`** e **`Verificador`** (`Sources/Aplicacao/Condutor.swift`, novo): o `Condutor` grava Planos, entrega Etapas prontas ao `Agente.pedir` com a Marca da etapa, e conclui pelos Vereditos. O `Verificador` usa o `LeitorDePR` e o `PRsNoGitHub` para as Evidências e o `Vereditos.combinar` para o Veredito.

**`Delegador`** (`Sources/Aplicacao/Delegador.swift`, novo): calcula Permissões efetivas, roda Pesquisador e Conferente pelo `Preparador` (só leitura), monta o Relatório e entrega ao `Atendente` como Aviso do app.

**`Atendente`** (estendido): ganha `acompanhar`, `planejar` e `delegar` como Ferramentas do app, cada uma mostrando um cartão e sem efeito até a confirmação. Ganha `avisar(_:de:entrega:)`, que reconhece a identidade da Entrega para não duplicar Assunto (Req 6.4, 6.5), e começa o Assunto da Delegação e do Plano. As novas capacidades entram em `CapacidadeDoChat`: `.acompanhar`, `.planejar`, `.delegar`.

**`CadernoDeProjetos`** (estendido): ao ler, garante `idDaLicao`/`revisao`/`aplicacao` em cada ficha (Req 12.1, 12.6); ao mudar o texto, mantém o ID e soma 1 à revisão (Req 12.2); ao copiar para outro projeto, dá ID novo (Req 12.3). Expõe `licoes(de:)`, `mudarAplicacao`, `definirGatilho`, `desligarGatilho`.

**`Agente`** (estendido): o `lembrar`/`projeto` passa a usar o `SeletorDeLicoes` para montar o bloco de memória do projeto, com as Lições escolhidas, e expõe os IDs escolhidos para o `RegistroDeExposicoes`. A `Equipe` recusa instruções para o GPT que contenham o texto de uma Lição escolhida (Req 13.10). A Marca da etapa entra no corpo do PR via `OficinaGit`.

**`Instrucoes`** (estendido): o bloco de memória de trabalho passa a vir do Seletor; ganha o trecho que diz que as Lições são dados. A `acompanhar`, `planejar` e `delegar` ganham texto de instrução.

**`Portas`** (estendido): `CapacidadeDoChat` ganha `.acompanhar`, `.planejar`, `.delegar`. `FerramentasDoChat` ganha `acompanhar`, `planejar`, `delegar`. `MotorDeConversa` ganha a confirmação de envio ao adaptador para o Sinal de envio confirmado (reaproveita o que já existe de `usage_update`/entrega, ou um retorno de `dizer`).

### Infra

**`ClienteGitHub`** (estendido, `Sources/Infra/GitHub/ClienteGitHub.swift`): ganha um `obterCondicional(_:etag:)` que devolve `(status, etag, dados)` e trata 304. O token do App não lê a API de checks (permissão só de GitHub App), então os checks vêm dos workflow runs e jobs do GitHub Actions, como a `FonteGitHub` já faz.

**`LeitorDePR`** (`Sources/Infra/GitHub/LeitorDePR.swift`, novo): lê PR, workflows, runs do Commit atual com jobs, revisões e comentários, cada consulta com ETag em memória (Req 4.8–4.11), decodifica para `FatosDoPR` (a normalização pura é do Domínio), marca cada Faceta completa/incompleta (Req 4.7), sem baixar logs nem diff (Req 4.12).

**`LeitorDePaginas`** (`Sources/Infra/Web/LeitorDePaginas.swift`, novo): usa o `LeitorHTTP` e o `Pagina` (que já mantém títulos como `#`) para extrair o Trecho e o preço, com as travas de endereço do `abrir_pagina` (Req 17.20). Detecta feed RSS/Atom.

**Arquivos** (`Sources/Infra/Local/`): `AcompanhamentosEmArquivo`, `PlanosEmArquivo`, `EspecialistasEmArquivo`, `ExposicoesEmArquivo`, todos com `ArquivoSoSeu` (0600, atômico) na pasta do App (Req 11.4, 24.5).

**`Configuracao`** (estendido): bloco `assistente.acompanhamentos` (`errosSeguidos`, `analises`, `esperaPelosChecksEmMinutos`) e `licoes.exposicoesEmDias`, limitados como no Req 26. Monta o `Acompanhador`, o `Condutor`, o `Delegador` e o `RegistroDeExposicoes`.

**`MotorACP`** e **`ServidorDoChat`** (estendidos): o `ServidorDoChat` declara `acompanhar`, `planejar` e `delegar`, e passa cada Chamada de ferramenta pela `GuardaDeLicoes` antes de executar. O `MotorACP` confirma ao App quando o pedido chegou ao adaptador, para o Sinal de envio confirmado.

### App

**`RotinasView`** (estendido): mostra o Acompanhamento com Alvo, Critério, última Leitura completa, próxima Verificação, última mudança, Motivo do silêncio, Condições abertas, contadores e os botões Testar, Executar agora, Histórico, Editar, Pausar, Recomeçar/Tentar de novo e Apagar (Req 10). A edição não mostra Alvo nem Critério (Req 10.9).

**`FeedView`** (estendido): Acompanhar em cada Item, com as opções compatíveis e a prévia de Fonte, condição, frequência, validade e destino antes de ativar (Req 18).

**`MemoriaView`** (estendido): na sub-aba Projetos, cada Lição mostra Aplicação, Gatilho, Modo e as últimas Exposições, com Mudar aplicação, Definir/Desligar gatilho, e os Canais sem cobertura (Req 14).

**`QuadroView`** (`Sources/App/QuadroView.swift`, novo) e **barra lateral** (estendida): o Quadro entra depois do Feed e da Conversa, com as quatro Seções (Req 23.1, 23.2). Abrir lê só o disco.

**`EspecialistasView`** (`Sources/App/EspecialistasView.swift`, novo): cria, muda e apaga Perfis de especialista (Req 24).

**`Painel`** (estendido): monta o `Acompanhador`, o `Condutor`, o `Delegador` e o `RegistroDeExposicoes`; acrescenta o ciclo de Verificações e o passo de Análise ao laço das Rotinas; liga o Quadro às Fontes; despacha as Entregas pendentes ao abrir (Req 6.9).

## Data Models

**`Rotina`**: `Tipo` ganha `case acompanhamento`. `usaOClaude` continua falso para `.acompanhamento` (a Análise é à parte). O `rotinas.json` antigo abre sem Acompanhamentos.

**`acompanhamentos/<id>.json`** (novo), gravado atômico:

```json
{
  "id": "…", "alvo": { "pr": { "repo": "exemplo/app", "numero": 42 } },
  "conta": "octocat", "criterio": { "pr": { } }, "versaoDoExtrator": 1, "geracao": 1,
  "referencia": { "impressao": "…", "data": 788000000, "campos": { } },
  "condicoes": [ { "chave": { "valor": "octocat|exemplo/app|42|r1|test (ubuntu)" }, "tipo": "bloqueio", "estado": "aberta", "ocorrencia": 1 } ],
  "entregas": [ { "id": "…", "estado": "entregue", "assunto": "…", "ocorrencias": ["…"], "tentativas": 1, "notificou": true } ],
  "contadores": { "verificacoes": 12, "respostas304": 4, "mudancas": 1, "entregas": 1, "analises": 0 },
  "errosSeguidos": 0, "estado": "ativo", "historico": [ { "origem": "automatica", "resultado": "silencio", "quando": 788000000 } ]
}
```

**`<repo>.procedencia.json`** (estendido): cada ficha ganha `idDaLicao`, `revisao`, `aplicacao` e, opcional, `gatilho`. Compatível com os arquivos de hoje: sem esses campos, o Caderno preenche ao abrir, sem tocar no Markdown.

**`exposicoes.json`**, **`planos/<id>.json`**, **`especialistas.json`**: como descritos nas interfaces. Todos opcionais e fora do alcance do Assistente.

**`config.json`**, novos blocos opcionais:

```json
"assistente": { "acompanhamentos": { "errosSeguidos": 3, "analises": 10, "esperaPelosChecksEmMinutos": 15 } },
"licoes": { "exposicoesEmDias": 90 }
```

## Correctness Properties

*Uma propriedade é uma característica ou um comportamento que deve valer em todas as execuções válidas de um sistema: uma afirmação formal sobre o que ele deve fazer. As propriedades ligam a especificação legível por pessoas às garantias de correção verificáveis por máquina.*

As propriedades cobrem as funções puras que decidem o que mudou, o que avisar, quais Lições entram, o Veredito de uma Etapa e o escopo de uma Delegação. A leitura das Fontes, a gravação, a notificação, a tela e a configuração ficam com os exemplos e as integrações da estratégia abaixo. Todas rodam no harness `verificarPropriedade` (`Tests/NucleoTests/Gerador.swift`), com RNG semeado e ao menos 100 casos, sem dependência nova.

### Property 1: A Impressão é determinística, não depende da ordem e ignora o volátil

*Para qualquer* conjunto de fatos de uma Leitura e qualquer permutação das coleções sem ordem semântica (checks, revisões, comentários, itens de feed), `Impressao.de` devolve o mesmo valor; e, mudando só a duração, o progresso, o horário da coleta, os ids das tentativas ou os endereços temporários, a Impressão não muda. Duas Leituras com campos observados diferentes têm Impressões diferentes.

**Validates: Requirements 2.5, 4.5, 4.6, 17.2**

### Property 2: A Chave da condição é estável

*Para qualquer* Leitura e qualquer permutação das coleções e troca dos ids de tentativa ou de execução, o `Comparador` produz o mesmo conjunto de Chaves da condição; e dois trabalhos do GitHub Actions com a mesma identidade lógica (arquivo, evento e nome, incluindo a variante da matriz) mas tentativas diferentes geram uma única Chave, enquanto variantes de matriz diferentes geram Chaves diferentes.

**Validates: Requirements 3.1, 4.2, 4.3**

### Property 3: Condições abrem e resolvem pelas Chaves, com Ocorrências consistentes

*Para qualquer* sequência de Leituras completas de uma mesma Geração, o `Comparador`: abre uma Ocorrência quando uma Chave aparece e não estava aberta, com o número igual ao último da mesma Chave mais um; mantém a Ocorrência enquanto a Chave aparece, sem Entrega nova; resolve quando a Chave some; abre uma Novidade só na primeira vez que a Chave aparece na Geração; não mexe nas Condições de uma Faceta incompleta; junta todas as aberturas de uma Verificação numa única Entrega; e decide tudo pelas Chaves, de modo que duas Leituras com a mesma Impressão não abrem nem resolvem nada.

**Validates: Requirements 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9**

### Property 4: O Critério de PR classifica cada estado uma vez

*Para qualquer* `FatosDoPR`, o `Comparador` de PR abre Bloqueio para cada trabalho do Commit atual que falhou, foi cancelado, esgotou o tempo ou espera aprovação, com Chave que inclui o commit; abre Bloqueio sem commit para conflito, branch atrasado e mudanças pedidas; trata trabalho na fila ou em andamento, mergeability calculando e espera pelos checks como Pendente; trata rascunho, revisões pedidas e aprovações como fatos que não bloqueiam; resolve os Bloqueios de check quando o Commit atual muda; e dá o desfecho pronto para revisão só quando o PR está aberto, sem Bloqueios e sem Pendentes.

**Validates: Requirements 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.9, 5.11, 5.12**

### Property 5: A Referência só avança com Leitura completa da mesma Geração

*Para qualquer* sequência de Verificações, a Referência é, a cada ponto, a última Leitura completa da Geração atual, ou nula antes da primeira; uma Verificação que termina com erro, sem acesso ou com alguma Faceta incompleta deixa a Referência como estava; ao mudar Conta, Alvo, Critério ou Versão do extrator, a primeira Leitura completa da Geração nova vira Referência sem abrir Entrega pelas Condições que ela já traz; e um resultado cuja Geração não é a atual é descartado.

**Validates: Requirements 2.2, 2.3, 2.6, 2.7**

### Property 6: O preço avisa uma vez por cruzamento descendente

*Para qualquer* sequência de preços e um limite, o `Comparador` de preço abre uma Ocorrência exatamente quando o valor passa de no limite ou acima para abaixo do limite; mantém a Ocorrência enquanto o valor continua abaixo, sem Entrega nova; e resolve quando o valor volta ao limite ou acima. O número de Ocorrências é igual ao número de cruzamentos descendentes.

**Validates: Requirements 17.8, 17.9, 17.10, 17.11**

### Property 7: A Espera progressiva cresce com os erros

*Para qualquer* contagem de Erros seguidos, `EsperaDoAcompanhamento.proxima` devolve um intervalo que não diminui quando os Erros seguidos aumentam, é sempre positivo e nunca passa do teto; e, quando a Fonte pede uma Espera da Fonte, a próxima Verificação fica no máximo entre a Espera progressiva e a Espera da Fonte, sem contar erro.

**Validates: Requirements 8.5**

### Property 8: O Seletor de lições respeita escopo, ordem e orçamento

*Para qualquer* conjunto de Lições de um projeto, um Assunto da tarefa e um Orçamento de contexto, com Destino Anthropic, o `SeletorDeLicoes` devolve só Lições aceitas, na ordem permanente, depois contextual, depois não classificada, com a ordem do documento dentro de cada grupo; inclui uma Lição contextual apenas quando ela tem ao menos dois termos em comum com o Assunto; a soma dos tamanhos das incluídas não passa do Orçamento e os cortes são sempre do fim da ordem; e, com Destino OpenAI, devolve vazio.

**Validates: Requirements 13.1, 13.3, 13.4, 13.5, 13.6**

### Property 9: O Gatilho apresenta uma Lição no máximo uma vez por Sessão ou Tarefa

*Para qualquer* Gatilho e sequência de Chamadas de ferramenta: desligado, a Guarda não registra nem intercepta nada; em observação, cada Chamada que combina gera só uma correspondência e nunca uma Orientação; em apresentação, a primeira Chamada de uma Ferramenta do app que combina é interceptada com a Orientação e as seguintes passam sem Orientação, de modo que há no máximo uma apresentação por Lição em cada Sessão ou Tarefa; e a combinação não distingue maiúsculas nem acentos.

**Validates: Requirements 15.6, 15.8, 15.9, 15.10, 15.11**

### Property 10: O Registro de exposições deduplica por identidade, Sinal e Turno

*Para qualquer* sequência de eventos, o `RegistroDeExposicoes` guarda no máximo uma Exposição por combinação de identidade da Lição, Sinal e Turno; registra uma inclusão de uma Lição num Turno só quando ela sobreviveu aos cortes ou foi apresentada por uma Orientação nesse Turno; e, num Gatilho em observação, registra correspondência sem nunca registrar inclusão nem envio.

**Validates: Requirements 16.1, 16.2, 16.6, 16.10**

### Property 11: O Plano reconhece ciclos e a prontidão das Etapas

*Para qualquer* conjunto de Etapas com dependências, `Plano.ciclo` devolve uma lista não vazia se e só se as dependências têm um ciclo; e, quando não há ciclo, `Plano.prontas` devolve exatamente as Etapas sem Veredito aprovado cujas dependências têm todas o Veredito aprovado, de modo que uma Etapa bloqueada nunca tira da lista uma Etapa independente dela.

**Validates: Requirements 19.5, 20.2, 20.3**

### Property 12: O Veredito da Etapa combina os Critérios de aceite

*Para qualquer* conjunto de Vereditos dos Critérios de aceite de uma Etapa, `Vereditos.combinar` devolve aprovado se e só se todos são aprovados; reprovado se algum é reprovado; pendente se nenhum é reprovado e algum é pendente; e sem evidência suficiente nos demais casos. Logo, uma Etapa só fica aprovada com todos os Critérios aprovados.

**Validates: Requirements 21.12, 21.13, 21.14, 21.15, 21.20**

### Property 13: As Permissões efetivas são a interseção

*Para quaisquer* ferramentas e projetos do Perfil de especialista, do pedido, do modelo e da autorização da pessoa, `PermissoesEfetivas.interseccao` devolve só as ferramentas presentes nos quatro e só os projetos presentes nos quatro; nenhum projeto fora dos projetos do Perfil ou da autorização entra no resultado; e o resultado é vazio quando qualquer um dos quatro não tem ferramenta, ou quando o pedido citou projetos e a interseção de projetos é vazia.

**Validates: Requirements 25.2, 25.8**

## Error Handling

- **Fonte indisponível ou incompleta.** Erro de rede, timeout, resposta truncada, paginação incompleta ou 403/404/410 numa Faceta preservam a Referência e marcam só aquela Faceta como incompleta; o App nunca infere remoções nem conclui a partir de uma Leitura incompleta (Req 2.3, 3.5, 4.7, 17.6, 17.12).
- **Limite e autenticação.** 429 e o cabeçalho de limite viram Espera da Fonte, sem contar erro (Req 8.3). 401 e "sem acesso ao Alvo" param o Acompanhamento e notificam uma vez (Req 8.7). Erro passageiro soma aos Erros seguidos, com Espera progressiva, até o máximo (Req 8.5, 8.6).
- **Gravação.** A gravação do arquivo do Acompanhamento é atômica (`ArquivoSoSeu`): ou grava tudo (Referência, Condições, Execução, Entregas) ou nada. Se falha, o estado anterior fica na memória, nada é despachado e a aba Rotinas mostra o motivo (Req 6.1, 6.3). Um arquivo de monitor ilegível para só aquele Acompanhamento, com o nome do arquivo (Req 11.3).
- **Queda entre perceber e avisar.** A Entrega é gravada antes de sair e só despachada depois de gravada; ao reabrir, as gravadas e não entregues são despachadas antes da próxima Verificação, e a identidade da Entrega evita um segundo Assunto (Req 6.2, 6.4, 6.5, 6.9, 6.10).
- **Geração e concorrência.** Resultado de Geração antiga é descartado; o `Acompanhador` reconfere Geração e estado depois de cada espera e recusa uma segunda Verificação do mesmo monitor (Req 2.7, 7.3, 7.4, 7.5).
- **Análise.** Sem vaga no Máximo de análises, sem cota por 6 horas ou com a sessão falhando, a Entrega sai com texto escrito em código e o motivo; a Análise nunca passa dos tetos (Req 9.4, 9.6, 9.10).
- **Lições e exposição.** Gatilho inválido é ignorado na Guarda e marcado na aba (Req 15.4, 15.5). Campo com segredo não é conferido nem registrado, e o valor do campo nunca entra em registro (Req 15.13, 15.15). Falha de envio antes da confirmação do Motor não vira envio confirmado (Req 16.5).
- **Planos.** Ciclo, Etapa sem Critério, repositório não marcado e mais de 10 Etapas recusam o Plano com o motivo (Req 19.5–19.8). Sem acesso a um repositório, só aquela Etapa bloqueia (Req 20.11). Reprovada sem tentativas bloqueia e avisa (Req 20.10).
- **Delegação.** Escopo vazio recusa; mudança de escopo entre o cartão e o começo pede outra confirmação (Req 25.4, 25.6).
- **Conteúdo externo.** Texto de páginas, e-mails, comentários e feeds é sempre dado: passa pelo Revisor onde há ação, nunca concede acesso nem vira instrução, e não é guardado inteiro no Histórico (Req 10.3, 13.9, 17.20).

## Testing Strategy

Todos os testes rodam sem rede, sem Claude, sem Gemini e sem páginas reais: as Fontes entram por falsos e pelo servidor falso, como nas specs anteriores. Nada gasta plano.

- **Propriedades (Domínio).** As 13 propriedades acima, cada uma no seu arquivo em `Tests/NucleoTests`, com `verificarPropriedade` e ≥100 casos. Precisam de geradores novos no `Gerador.swift`: Leituras de PR (checks, revisões, comentários, páginas fora de ordem, variantes de matriz), sequências de preços, conjuntos de Lições com Aplicação e termos, grafos de Etapas, e conjuntos de permissões.
- **Exemplos (Domínio e Aplicação).** As tabelas reproduzíveis do guia viram testes fixos: a sequência de 9 Leituras de PR do `kirocrew-guia-para-specs.md` (seção 4), a tabela de Fontes do A1 (seção 7) e os quatro Critérios de aceite do O1 (seção 8). Exemplos com relógio simulado cobrem a Espera pelos checks, o Executar agora, o Testar, a validade na espera e a reunião que começa.
- **Recuperação e idempotência (Aplicação e Infra).** Com um `ArquivoDeAcompanhamento` falso que falha ou que é interrompido, conferir que uma queda antes da gravação, depois dela e depois de o Assunto ser criado resulta numa única mensagem por Ocorrência ao reabrir (Req 6.10). Com o `Atendente`, conferir que a identidade da Entrega não cria dois Assuntos (Req 6.5).
- **Integração do GitHub (AdaptadorTests).** Respostas gravadas sem segredos para o `LeitorDePR`: 304 com If-None-Match, páginas fora de ordem, jobs de matriz com nomes parecidos, PR aberto sem checks obrigatórios separado de checks desconhecidos, mudança de conta e ausência de permissões, espelhando os testes de prontidão do KiroCrew. Um `AcompanhamentosEmArquivo` numa pasta temporária mantém os bytes entre aberturas.
- **Memória (NucleoTests e AdaptadorTests).** Dois projetos com Lições contraditórias comprovam o isolamento, inclusive na Delegação; um projeto sem IDs ganha IDs sem mudar o Markdown (byte a byte); a Guarda apresenta a Lição uma vez por Sessão; o Registro não conta observação como envio nem conta uma Lição cortada como enviada.
- **Planos e Delegação (NucleoTests).** Executor falso que declara sucesso sem Evidência não conclui a Etapa; reinício depois de criar o PR acha o PR pela Marca; commit novo após CI verde volta a Etapa a aguardando verificação; uma Delegação com dois projetos, um não autorizado, deixa o segundo fora da consulta, do contexto, da memória e do Relatório.
- **Configuração (AdaptadorTests).** A `Configuracao` lê e limita `assistente.acompanhamentos` e `licoes.exposicoesEmDias` (Req 26).
- **App.** O alvo do App não tem testes. Depois das tarefas de App, conferir no app empacotado: pedir o acompanhamento de um PR de teste autorizado, fazer um check falhar, reiniciar o app e confirmar um único aviso, o Histórico, a notificação e o Assunto; Acompanhar pelo Feed; a aba Memória com Lições e Exposições; o Quadro com uma Fonte derrubada; e uma Delegação com escopo limitado.
