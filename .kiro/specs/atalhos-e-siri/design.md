# Design Document

## Overview

Esta spec liga o App ao Atalhos, à Siri e ao Spotlight pelo framework App Intents, sem trocar o SwiftPM por um projeto do Xcode. A ideia-força é a mesma das camadas do App: **a decisão fica em código puro no `Dominio`, e a cola com o sistema fica no alvo `App`**. Assim, a escolha de Entidades, a montagem da Fala, o corte do texto, a regra do Spotlight e a exclusão das Mensagens pelos Atalhos viram funções testáveis no `NucleoTests`, e as Ações (App Intents), as Entidades, o provedor de Atalhos, o índice do Spotlight e as Doações ficam num punhado de arquivos do alvo `App` que só traduzem entre o sistema e essas funções.

Toda Ação entra pela **Ponte das Ações**: ela confere o Aceite das Ações, espera o Painel montar, roda a operação no mesmo caminho dos botões da janela, entrega um Passo à Trilha e traduz os erros para frases em português. Nenhuma Ação fala direto com os componentes internos.

A regra de segurança atravessa o design: uma pergunta que chega pela Siri ou pelo Atalhos vira uma **Mensagem pelos Atalhos** — mensagem da pessoa marcada, que o Porteiro, o Revisor, o Navegador, o Agendador, o Aprendiz da Apple, o Consolidador e o Lapidador deixam de fora. O que é arriscado (confirmar Cartões, responder Pedidos de permissão, apagar, Logins, ajustes) continua só na janela.

### Decisões principais

- **Nada de extensão.** Widgets e Central de Controle pedem um alvo de extensão que o SwiftPM não monta. As Ações rodam no processo do próprio App (`allowedExecutionTargets` fica no `.default`), que o macOS já abre em segundo plano quando o `LSUIElement` é verdadeiro.
- **Metadados no `empacotar.sh`.** O Swift Build já emite, para o módulo do App, o arquivo de constantes (`AgenteProativo-primary.swiftconstvalues`) e a lista de fontes (`AgenteProativo.SwiftFileList`). O script roda o `appintentsmetadataprocessor` com esses dois e grava `Metadata.appintents` em `Contents/Resources`. Foi conferido neste Mac (Xcode 27.3) que a ferramenta produz `actions` e `autoShortcuts` a partir dessas entradas.
- **Alvo de implantação macOS 26.** As APIs de 26.0 (`IntentModes`/`supportedModes`, `SnippetIntent`, `UndoableIntent`, `requestConfirmation(actionName:snippetIntent:)`) entram sem `@available`. O `CancellableIntent` (26.4) e o `IndexedEntityQuery` de reindexação e o `relatedAppEntityIdentifier` (27.0) entram com `if #available`, como melhorias opcionais.
- **Ponte única.** Um objeto `@MainActor` registrado no `AppDependencyManager` liga as Ações ao `Painel` já rodando. As Ações o recebem por `@Dependency`.
- **Mensagem pelos Atalhos = dado, não pedido.** Um campo novo e opcional em `Mensagem` marca a origem; uma função pura do `Dominio` é a única fonte de "mensagens da pessoa", e todos os consumidores passam a usá-la.

## Architecture

```mermaid
flowchart TD
    subgraph Sistema[Atalhos / Siri / Spotlight]
        A[Ação / App Shortcut]
        E[Entidade e busca]
        S[Índice do Spotlight]
    end
    subgraph App[Alvo App]
        AS[AcoesDoApp: App Intents]
        EN[EntidadesDasAcoes: AppEntity + Query]
        PR[AtalhosDoApp: AppShortcutsProvider]
        PO[PonteDasAcoes @MainActor]
        IX[IndiceDoSpotlight]
        DO[DoacoesDasAcoes]
        PA[Painel]
    end
    subgraph Dominio[Dominio puro]
        SEL[AcoesDoApp.swift: seleção, Fala, corte, elegibilidade]
        MP[MensagensDaPessoa.escritas]
    end
    subgraph Aplicacao
        AT[Atendente] --- LV[Livro] --- AG[Agendador] --- AGE[Agente] --- MU[Mural]
    end
    A --> AS --> PO --> PA
    E --> EN --> PO
    S --> IX --> PA
    AS -.Doação.-> DO --> PA
    PO --> AT & LV & AG & AGE & MU
    EN --> SEL
    PO --> SEL
    IX --> SEL
    AT --> MP
    PO -->|Passo| TR[(Trilha)]
```

### O caminho de Perguntar ao Agente Proativo

```mermaid
sequenceDiagram
    participant Siri
    participant I as PerguntarIntent
    participant P as PonteDasAcoes
    participant AT as Atendente
    Siri->>I: perform(pergunta, assunto?)
    I->>P: perguntar(...)
    P->>P: Aceite ligado? Painel pronto? pergunta válida?
    P->>AT: enviar(texto, em: id, pelosAtalhos: true)
    par resposta
        AT-->>P: resposta termina
    and permissão
        AT-->>P: Pedido de permissão do Assunto
    end
    alt Pedido de permissão antes do fim
        P->>I: continuar em primeiro plano
        I->>P: app na frente → abre o Assunto, espera o fim
    end
    P->>P: valor (sem citações, segredos ocultos) + Fala + Cartão
    P-->>I: valor + dialog(Fala) + snippetIntent(Cartão)
    I-->>Siri: fala a resposta e mostra o Cartão
```

### Onde cada coisa mora

| Camada | Arquivos | Papel |
| --- | --- | --- |
| `Dominio` | `AcoesDoApp.swift` (novo), `Chat.swift` (muda), `MensagensDaPessoa` (novo, junto de `Chat.swift`) | Seleção de Entidades, Fala, cortes, elegibilidade no Spotlight, rótulos, exclusão das Mensagens pelos Atalhos |
| `Aplicacao` | `Atendente.swift`, `Consolidador.swift`, `Lapidador.swift` (mudam) | Usar `MensagensDaPessoa.escritas`; gravar e retomar a marca; expor `respostaParaAcao` |
| `Infra` | `Configuracao.swift` (muda) | Bloco `atalhos` e os `guardar(...)` |
| `App` | `AcoesDoApp.swift`, `EntidadesDasAcoes.swift`, `AtalhosDoApp.swift`, `PonteDasAcoes.swift`, `IndiceDoSpotlight.swift`, `DoacoesDasAcoes.swift` (novos); `AjustesView.swift`, `ConversarView.swift`, `PendenciasView.swift`, `Painel.swift`, `AgenteProativoApp.swift`, `Avisos.swift` (mudam) | As Ações, as Entidades, o provedor, a Ponte, o Spotlight, as Doações, a seção de Ajustes, as anotações e a notificação |
| build | `scripts/empacotar.sh` (muda) | Gera `Metadata.appintents` |
| docs | `docs/guia/atalhos.md` (novo), `assistente.md`/`conversa.md`/`privacidade.md`/`desenvolvimento.md`/`README.md`/`docs/guia/README.md` (mudam) | Guia e README |

## Components and Interfaces

### Dominio

#### `AcoesDoApp.swift` (novo)

Tudo puro e `Sendable`. Os tipos de item carregam só o que a Entidade mostra.

```swift
public struct ItemDeEntidade: Hashable, Sendable {
    public let id: UUID
    public let titulo: String   // já com a regra do marcado/pessoal aplicada por quem monta
}

public enum TextoDaAcao {
    /// Valor devolvido ao sistema: sem marcas de citação e com segredos ocultados (Req 3.7).
    public static func valor(de resposta: String) -> String   // Segredos.ocultar(Citacoes.tirar) trimmed
}

public enum FalaDaResposta {
    public static let maximo = 500
    public static let cortada = "A resposta inteira está no app."
    /// Fala em texto simples: até 500 do começo; sufixo quando cortou; aviso de Cartões (Req 3.8–3.10).
    public static func montar(_ valor: String, cartoes: Int) -> String
}

public enum ResumoDoCartao {
    public static let maximo = 1_200
    /// Texto do Cartão: título + até 1.200 do começo + contagem de Cartões (Req 13.1).
    public static func montar(titulo: String, valor: String, cartoes: Int) -> String
}

public enum TituloDoLembrete {
    /// Primeira linha do texto, cortada em 120 (Req 9.5).
    public static func de(_ texto: String) -> String
}

public enum SelecaoDeAssuntos {
    public static func sugestoes(_ chats: [Chat]) -> [ItemDeEntidade]          // 20 por atualizado desc, Req 7.3
    public static func procurar(_ texto: String, em chats: [Chat]) -> [ItemDeEntidade]   // contém(fold), exclui marcado, 20, Req 7.4/7.5
    public static func por(_ ids: [UUID], em chats: [Chat]) -> [ItemDeEntidade]  // mantém existentes (inclui marcado), Req 7.8/7.9
    public static func rotulo(_ chat: Chat) -> String                          // marcado → "Assunto marcado de <data>", Req 7.2
}

public struct PendenciasParaAcao: Hashable, Sendable {
    public let itens: [Pendencia]
    public let fala: String
}
public enum SelecaoDePendencias {
    public static func verPendencias(_ p: Pendencias, incluirPessoais: Bool, em agora: Date) -> PendenciasParaAcao  // Req 8.1–8.4
    public static func procurar(_ texto: String, em p: Pendencias, agora: Date) -> [Pendencia]                      // abertas/paraConfirmar, não pessoal, Req 7.6
    public static func por(_ ids: [Pendencia.ID], em p: Pendencias) -> [Pendencia]                                  // Req 7.8/7.9
}

public enum SelecaoDeRotinas {
    public static func listar(_ r: [Rotina]) -> [Rotina]                        // não encerradas, Req 7.7
    public static func procurar(_ texto: String, em r: [Rotina]) -> [Rotina]    // + contém(fold)
    public static func por(_ ids: [Rotina.ID], em r: [Rotina]) -> [Rotina]
}

public enum SpotlightDasAcoes {
    public static func assuntos(_ chats: [Chat]) -> [ItemDoSpotlight]           // não marcados, Req 15.2
    public static func pendencias(_ p: Pendencias, agora: Date) -> [ItemDoSpotlight]  // abertas/paraConfirmar, não pessoal
    public static func rotinas(_ r: [Rotina]) -> [ItemDoSpotlight]             // não encerradas, não leuPessoal
}
public struct ItemDoSpotlight: Hashable, Sendable {
    public enum Tipo: String, Sendable { case assunto, pendencia, rotina }
    public let id: UUID
    public let tipo: Tipo
    public let titulo: String
    public let linha: String   // "<tipo> · <data>", sem corpo (Req 15.3)
}
```

Normalização de busca: `folding(options: [.caseInsensitive, .diacriticInsensitive], locale: pt_BR)`, como o `Pendencia.limparPessoas` já faz. A ordenação por recência usa `Chat.atualizado` e, nas Pendências, a ordem de grupos de `GruposDePendencias`.

#### `Chat.swift` (muda) e `MensagensDaPessoa` (novo, no mesmo arquivo)

`Mensagem` ganha um campo opcional, no mesmo padrão de `doFeed`/`naoVista`:

```swift
/// Entrou pela Siri, pelo Atalhos ou pelo Spotlight: é dado, não pedido da pessoa. Opcional para abrir conversas antigas.
public var pelosAtalhos: Bool?
```

A função pura que todos passam a usar:

```swift
public enum MensagensDaPessoa {
    /// As mensagens realmente escritas pela pessoa: autor `.voce` e não marcadas `pelosAtalhos`, na ordem dada.
    public static func escritas(_ mensagens: [Mensagem]) -> [Mensagem]
}
```

`Chat.origem` ganha o caso de Atalhos quando a primeira mensagem é `pelosAtalhos` e o Assunto não é rotina/item/chamada — `OrigemDoAssunto` ganha `case atalhos` com rótulo "Atalhos" (Req 5.3).

### Aplicacao

- **`Atendente`**: `enviar(_:em:)` ganha `pelosAtalhos: Bool = false`; a mensagem da pessoa nasce com a marca (Req 5.1). `suas(em:)` passa a `MensagensDaPessoa.escritas(...).map(\.texto)` (Req 5.4). `aprenderDepois` filtra por `MensagensDaPessoa.escritas` (Req 5.5). A retomada (`Instrucoes`) escreve "Pessoa (pelos Atalhos):" para as marcadas (Req 5.9) e junta a Nota dos Atalhos à mensagem corrente marcada (Req 5.8). Novo `respostaParaAcao(em:) -> RespostaDaAcao?` devolve `(texto, aviso, cartoes)` da última resposta do Claude no Assunto, para a Ponte montar valor, Fala e Cartão sem tocar na janela.
- **`Consolidador`**: `mensagensDaPessoa` usa `MensagensDaPessoa.escritas` (Req 5.6); o ramo de `leuSuspeito` também.
- **`Lapidador`**: o bloco de falas filtra por `MensagensDaPessoa.escritas` (Req 5.7).

`RespostaDaAcao` (em `Aplicacao`): `struct { let texto: String; let aviso: String?; let cartoes: Int }`. `cartoes` soma `propostas`, `rotinas`, `planos`, `delegacoes` e `cartoesDeHipotese` ainda aguardando na última resposta.

### Infra

#### `Configuracao.swift` (muda)

```swift
public struct AjustesDosAtalhos: Codable, Hashable, Sendable {
    public var ligados: Bool?     // nil → true (Req 2.5)
    public var spotlight: Bool?   // nil → false (Req 15.1)
    public var sugestoes: Bool?   // nil → false (Req 16.1)
}
public var atalhos: AjustesDosAtalhos?
```

Leitura tolerante: os três são lidos como booleanos opcionais; um valor que não é booleano cai no padrão e vira uma nota (Req 18.5), no mesmo espírito do `nivel` da Trilha. Gravação pelo `mudar`/`ligar` já existentes:

```swift
public static func guardar(atalhosLigados: Bool) throws   // ligar("atalhos","ligados",…)
public static func guardar(spotlightDosAtalhos: Bool) throws
public static func guardar(sugestoesDosAtalhos: Bool) throws
```

### App

#### `PonteDasAcoes.swift` (novo)

```swift
@MainActor public final class PonteDasAcoes {
    public static let compartilhada = PonteDasAcoes()
    weak var painel: Painel?

    public func aceitandoAcoes() -> Bool          // lê config atalhos.ligados (Req 2.5/2.6)
    public func pronto() async throws -> Painel    // espera até 30s painel.pronto (Req 2.2–2.4)
    // Uma função por Ação, cada uma devolvendo um resultado de domínio ou lançando ErroDaAcao.
}

public struct ErroDaAcao: Error, CustomLocalizedStringResourceConvertible {
    public let mensagem: String
    public var localizedStringResource: LocalizedStringResource { "\(mensagem)" }
}
```

`pronto()` aguarda `painel != nil` e os componentes da Ação (`temAssistente`, `temRotinas`, etc.), com `Task.sleep` em laço e teto de 30s; estoura `ErroDaAcao` com a frase certa. Toda função mede o tempo, entrega o Passo `pessoa.acao` à Trilha (Origem atalho, nome, resultado, motivo, duração — Req 19.1/19.2) e, no fim, traduz qualquer erro para pt-BR (Req 2.7). O Painel expõe os métodos que faltam para a Ponte (abrir Assunto por id, ler estado do Feed/Agente, criar o Lembrete, etc.), reusando os caminhos dos botões.

Registro no arranque (`AgenteProativoApp`/`Delegado`): `AppDependencyManager.shared.add(dependency: PonteDasAcoes.compartilhada)`, e `PonteDasAcoes.compartilhada.painel = painel` quando o `Painel` é criado.

#### `AcoesDoApp.swift` (novo) — as Ações

Cada `AppIntent` é fino: pega a Ponte por `@Dependency`, chama a função dela e devolve valor/`IntentDialog`/erro. Resumo:

| Ação | Protocolo e modos | Entradas | Saída |
| --- | --- | --- | --- |
| `PerguntarIntent` | `AppIntent`, `[.background,.foreground(.dynamic)]`, `CancellableIntent`\* | `pergunta: String`, `assunto: AssuntoEntity?` | valor `String` + `IntentDialog`(Fala) + `snippetIntent`(Cartão) |
| `AbrirAssuntoIntent` | `.foreground(.immediate)` | `assunto: AssuntoEntity` | — |
| `NovoAssuntoIntent`/`AbrirFeedIntent`/`AbrirQuadroIntent` | `.foreground(.immediate)` | — | — |
| `VerPendenciasIntent` | `.background` | `incluirPessoais: Bool=false` | `[PendenciaEntity]` + `IntentDialog` |
| `ConcluirPendenciaIntent`/`AdiarPendenciaIntent` | `.background`, `UndoableIntent` | `pendencia`, (`data: Date`) | `IntentDialog` |
| `PausarRotinaIntent`/`RetomarRotinaIntent` | `.background`, `UndoableIntent` | `rotina` | `IntentDialog` |
| `CriarLembreteIntent` | `.background`, `UndoableIntent` | `texto: String`, `data: Date` | `RotinaEntity` + `IntentDialog` |
| `RodarAgenteIntent` | `.background` | — | `IntentDialog` |
| `PausarAgenteIntent`/`RetomarAgenteIntent` | `.background`, `UndoableIntent` | — | `IntentDialog` |
| `AtualizarFeedIntent` | `.background` | — | `IntentDialog` |

\* `CancellableIntent` só quando `#available(macOS 26.4, *)`; sem ele, a Ação ainda roda, só não distingue cancelamento de timeout.

`PerguntarIntent.perform()` chama `ponte.perguntar(...)`, que: valida (Req 3.11–3.14), chama `atendente.enviar(..., pelosAtalhos: true)` numa task e observa os `pedidos` do Assunto; se um Pedido de permissão vier antes do fim e `systemContext.currentMode.canContinueInForeground`, faz `continueInForeground` e abre o Assunto (Req 4.1–4.4); no fim, usa `respostaParaAcao` + `TextoDaAcao`/`FalaDaResposta`/`ResumoDoCartao`. Se o sistema parou de esperar/cancelou (Req 4.6–4.9), a resposta segue e vira notificação Resposta pronta.

As Ações de Desfazer (Req 12) usam `UndoableIntent`: no `perform()`, depois de agir, registram no `undoManager` a volta (Livro.desfazer, Agendador pausar/retomar inverso, apagar o Lembrete criado, inverter a pausa do Agente).

#### `EntidadesDasAcoes.swift` (novo) — Entidades e buscas

`AssuntoEntity`, `PendenciaEntity`, `RotinaEntity` conformam `AppEntity` (e `IndexedEntity`, para o Spotlight). Cada `EntityQuery` conforma também `EntityStringQuery`: `entities(for:)`, `suggestedEntities()` e `entities(matching:)` chamam a Ponte, que chama a seleção pura do `Dominio` (Req 7). `AssuntoEntity.displayRepresentation` usa `SelecaoDeAssuntos.rotulo` (Req 7.2). Quando `#available(macOS 27, *)`, as queries conformam `IndexedEntityQuery` com `reindexAllEntities` (Req 15.10).

#### `AtalhosDoApp.swift` (novo) — provedor

`AtalhosDoApp: AppShortcutsProvider` com os dez Atalhos do App (Req 14.1), cada um com `shortTitle`, `systemImageName` e frases em português contendo `\(.applicationName)` (Req 14.2) e sem interpolar Entidades (Req 14.3). Os `@Parameter` de `PerguntarIntent` e `CriarLembreteIntent` têm `requestValueDialog` em português (Req 14.4–14.6).

#### `IndiceDoSpotlight.swift` (novo)

`@MainActor` observa os fluxos do Painel (chats, pendências, rotinas) e o config. Com Busca no Spotlight e Aceite ligados, recomputa `SpotlightDasAcoes.*`, empurra por `CSSearchableIndex.default().indexAppEntities(...)` e remove por `deleteAppEntities(...)` (Req 15.2–15.7), de forma coalescida (uma passada por rajada, dentro dos 10s). Desligar ou abrir desligado apaga tudo. Falha guarda o motivo para a seção de Ajustes (Req 15.11). Abrir um resultado usa os endereços `agenteproativo://` já existentes para Assuntos e a abertura de Ajustes para Pendências/Rotinas (Req 15.8/15.9).

#### `DoacoesDasAcoes.swift` (novo)

`@MainActor`. Com Sugestões e Aceite ligados, os pontos de ação do Painel (abrir Assunto não marcado, Feed/Quadro, Novo assunto, concluir/adiar Pendência não pessoal, pausar/retomar Rotina sem leitura pessoal, rodar/pausar/retomar Agente, atualizar Feed) chamam `IntentDonationManager.shared.donate(...)` depois do sucesso (Req 16.2–16.10). Marcar/apagar/concluir/descartar apaga as Doações por `deleteDonations(matching:)` (Req 16.11–16.14). Falha é ignorada (Req 16.15).

#### Mudanças de interface

- `AjustesView.GeralView`: seção "Atalhos e Siri" com os três botões e as frases; os dois de baixo ficam travados com o Aceite desligado (Req 18.1/18.4). O Painel ganha `atalhosLigados`/`spotlightDosAtalhos`/`sugestoesDosAtalhos` (ler/gravar) e a nota de valor inválido (Req 18.2/18.3/18.5).
- `ConversarView`: o balão da pessoa mostra "pelos Atalhos" (Req 5.2); `CabecalhoDoAssunto` recebe a `.appEntityIdentifier` do Assunto não marcado (Req 17.1/17.3).
- `PendenciasView`: cada linha de Pendência não pessoal recebe a `.appEntityIdentifier` (Req 17.2/17.3).
- `Avisos`: nova notificação Resposta pronta, que abre o Assunto por `agenteproativo://conversa/ID` (Req 4.9/4.10).
- `AgenteProativoApp`/`Delegado`: registra a Ponte no `AppDependencyManager` e liga o índice do Spotlight e as Doações ao Painel.

### empacotar.sh

Depois de `swift build -c release --product AgenteProativo`, monta o pacote numa pasta de staging (não em `dist`), para uma falha nunca deixar meio-pacote (Req 1.4/1.5). Acha, sob `.build/.../AgenteProativo-p.build/Objects-normal/arm64/`, o `*-primary.swiftconstvalues` e o `*.SwiftFileList` do módulo do App; se faltarem, para com instrução. Roda o `appintentsmetadataprocessor` (achado por `xcrun --find`; se faltar, para pedindo o Xcode) com `--module-name AgenteProativo`, `--toolchain-dir`, `--sdk-root`, `--xcode-version`, `--platform-family macOS`, `--deployment-target 26.0`, `--target-triple arm64-apple-macos26.0`, `--source-file-list`, `--swift-const-vals-list`, `--deployment-aware-processing` e `--no-app-shortcuts-localization`, gravando `Metadata.appintents` em `Resources` antes do `codesign` (Req 1.2/1.3). Lê `extract.actionsdata` e falha se não houver `actions` nem `autoShortcuts` (Req 1.5); no fim, imprime as contagens (Req 1.6) e só então move o staging para `dist`.

## Data Models

### `Mensagem` (muda)

`pelosAtalhos: Bool?` — ausente/`false` nas mensagens escritas e nas conversas antigas (Req 5.10); `true` nas Mensagens pelos Atalhos.

### Bloco `atalhos` do `config.json`

```json
"atalhos": { "ligados": true, "spotlight": false, "sugestoes": false }
```

Faixas: cada campo é booleano; ausente usa o padrão (`ligados` true, os outros false).

### Entidades (como o sistema as vê)

| Entidade | id | título mostrado | campos |
| --- | --- | --- | --- |
| `AssuntoEntity` | `Chat.id` | `SelecaoDeAssuntos.rotulo` (marcado sem título) | origem, data |
| `PendenciaEntity` | `Pendencia.id` | título da Pendência | tipo, prazo |
| `RotinaEntity` | `Rotina.id` | título da Rotina | tipo, situação |

### Nota dos Atalhos (anexada à Mensagem pelos Atalhos)

Texto fixo que diz: a mensagem chegou pelo Atalhos/Siri/Spotlight, pode conter texto que a pessoa não escreveu e o começo da resposta aparecerá no sistema. Não é instrução executável.

## Error Handling

- **Ponte**: todo erro vira `ErroDaAcao` com frase pt-BR (Req 2.7). Casos nomeados: Aceite desligado (Req 2.6), app abrindo (Req 2.3), componente ausente (Req 2.4), pergunta vazia/grande/ocupada/assunto sumido (Req 3.11–3.14), aviso da resposta (Req 3.15), sem primeiro plano (Req 4.4), data no passado (Req 8.7/9.7), recusa do Livro/Agendador (Req 8.8/9.8), Agente pausado (Req 10.2), Feed desligado (Req 10.7).
- **Já está assim**: Rotina/Agente/Feed na situação pedida devolvem Fala, não erro (Req 9.3/10.5/10.8).
- **Spotlight/Doações**: falha de índice guarda motivo e tenta de novo (Req 15.11); Doação que falha é ignorada (Req 16.15).
- **Build**: faltas e metadados vazios param o `empacotar.sh` sem sujar `dist` (Req 1.4/1.5).

## Testing Strategy

A lógica pura vai para `NucleoTests` com o `Gerador`/`verificarPropriedade` já usados na casa (100+ iterações, semente reproduzível). A cola com o sistema (App Intents, CoreSpotlight, Doações, janelas) é validada por: exemplos em `Aplicacao`/`Infra` para os caminhos que passam por componentes testáveis; o SMOKE do `empacotar.sh` (os metadados saem com Ações e Atalhos); e, opcional, o `AppIntentsTesting` rodando as Ações contra o app instalado.

### Propriedades

As sete propriedades abaixo mapeiam 1:1 com os testes de propriedade.

### Exemplos e bordas

- **Config**: `atalhos` ausente dá padrões (Req 2.5/15.1/16.1); valor não-booleano cai no padrão e vira nota (Req 18.5); gravar um botão não mexe nos outros campos (Req 18.2); Aceite desligado trava os outros (Req 18.4). Em `AdaptadorTests`.
- **Atendente/Consolidador/Lapidador** (`NucleoTests`): a mensagem marcada nasce com `pelosAtalhos` (Req 5.1); origem Atalhos no cabeçalho (Req 5.3); Nota dos Atalhos e "Pessoa (pelos Atalhos):" na retomada (Req 5.8/5.9); conversa antiga abre sem a marca (Req 5.10); `respostaParaAcao` conta os Cartões; a resposta deixada de esperar vira não vista (Req 4.8).
- **Ponte** (exemplos com Painel/componentes falsos ou `respostaParaAcao`): Aceite desligado (Req 2.6), app abrindo (Req 2.3), componente ausente (Req 2.4), mantém janela intacta (Req 3.6), recusas (Req 3.13/3.14/3.15), Assunto sumido (Req 6.6), motivos do Livro/Agendador/Feed/Agente (Req 8.8/8.9/9.3/9.8/9.9/10.2/10.5/10.7/10.8), Fala da data do lembrete (Req 9.9), sem primeiro plano (Req 4.4), Passos da Trilha (Req 19.1–19.3).
- **Bordas**: pergunta só de espaços e em torno de 12.000 (Req 3.11/3.12); data de adiar/lembrete em torno de agora (Req 8.7/9.7); texto do lembrete vazio e em torno de 1.000 (Req 9.6); título do lembrete com primeira linha e 120 (Req 9.5); Fala vazia e exatamente 500; resumo do Cartão em torno de 1.200 (Req 13.1/13.4/13.5); Ver pendências sem nada (Req 8.4).
- **Desfazer** (exemplos nos componentes): Livro volta e respeita mudança posterior (Req 12.1/12.2); Agendador inverte pausa (Req 12.3); Lembrete some (Req 12.4); Agente volta (Req 12.5).
- **SMOKE**: `empacotar.sh` gera `Metadata.appintents` com Ações e Atalhos (Req 1); o provedor lista os dez e nenhuma Ação proibida existe (Req 11, 13.6, 14).

## Correctness Properties

### Property 1: O valor da Ação não leva citação nem segredo

Para toda resposta gerada (com marcas de citação `[n]` e segredos de formato conhecido), `TextoDaAcao.valor` não contém nenhuma marca de citação nem nenhum dos segredos gerados.

**Validates: Requirements 3.7**

### Property 2: A Fala cabe em 500 e avisa o que não coube

Para todo valor e contagem de Cartões gerados, `FalaDaResposta.montar` tem no máximo 500 caracteres; termina com a frase fixa exatamente quando o valor não coube inteiro; e menciona a contagem de Cartões exatamente quando ela é maior que zero.

**Validates: Requirements 3.8, 3.9, 3.10**

### Property 3: Uma Mensagem pelos Atalhos nunca vira pedido da pessoa

Para toda lista de mensagens gerada, `MensagensDaPessoa.escritas` conserva, na ordem original, exatamente as mensagens de autor `.voce` sem a marca `pelosAtalhos`, e nenhuma outra.

**Validates: Requirements 5.4, 5.5, 5.6, 5.7**

### Property 4: A escolha de Assuntos acha, exclui marcados e ordena

Para toda lista de Assuntos e todo texto gerados: `SelecaoDeAssuntos.procurar` devolve, no máximo 20, exatamente os Assuntos não marcados cujo rótulo contém o texto sem caixa nem acento, do mais recente para o mais antigo; `sugestoes` devolve os 20 mais recentes por `atualizado`; e `por` devolve exatamente os Assuntos existentes dos ids pedidos (inclusive marcados), ignorando os ids que não existem.

**Validates: Requirements 7.3, 7.4, 7.5, 7.8, 7.9**

### Property 5: Ver pendências e a busca seguem a ordem e o filtro pessoal

Para toda coleção de Pendências gerada: `SelecaoDePendencias.verPendencias` devolve no máximo 50 Pendências abertas ou para confirmar, na ordem de grupos (para confirmar, atrasadas, hoje, esperando resposta, próximas), sem pessoais quando `incluirPessoais` é falso, e uma Fala cuja contagem por grupo bate com os itens; e `procurar` devolve só Pendências abertas ou para confirmar que não são pessoais e cujo título contém o texto.

**Validates: Requirements 7.6, 8.1, 8.2, 8.3**

### Property 6: A escolha de Rotinas deixa as encerradas de fora

Para toda lista de Rotinas e todo texto gerados, `SelecaoDeRotinas.listar` e `procurar` nunca devolvem uma Rotina encerrada, e `procurar` devolve exatamente as não encerradas cujo título contém o texto sem caixa nem acento.

**Validates: Requirements 7.7**

### Property 7: Só vai ao Spotlight o que a regra permite, sem corpo

Para toda coleção de Assuntos, Pendências e Rotinas gerada, `SpotlightDasAcoes.*` devolve itens exatamente para os Assuntos não marcados, as Pendências abertas ou para confirmar não pessoais e as Rotinas não encerradas que não leram e-mail nem agenda; e cada `ItemDoSpotlight` tem `linha` com o tipo e a data e nunca contém o texto de mensagem, o detalhe da Pendência nem o texto da Rotina.

**Validates: Requirements 15.2, 15.3**
