# Design Document

## Overview

O **Feed** é um espaço na janela principal onde o Assistente deixa, uma vez por dia, notícias, achados e promoções que combinam com os gostos da pessoa. A pessoa reage, e o que ela faz com cada Item alimenta, em código, o que o Feed procura na vez seguinte.

O Feed reaproveita o que o app já tem para as sessões que rodam sozinhas:

- **Uma sessão só de leitura, como as rotinas.** A Curadoria usa o mesmo `Preparador`, o mesmo motor com Teto do plano, a mesma vez no ciclo e as mesmas travas de endereço e de Revisor. Ela só pesquisa, lê páginas, consulta o MEMORIA.md e entrega Itens. Não há Terminal, arquivos, Chrome do assistente, e-mail, agenda, pendências nem diário.
- **Decidir em código, escrever com o Claude.** O Claude escreve o título, o resumo e o Porquê e escolhe os Temas. Quem valida cada Item (link visto, sem repetição, sem Tema silenciado), calcula os Interesses e decide quando rodar é código puro no Domínio, testado por propriedades e sem gastar plano.
- **Link conferido contra o que a sessão viu.** Todo Link precisa ser um Endereço visto na mesma Curadoria; uma Promoção precisa de uma Página aberta. Um Link que apareceu num Texto suspeito não entra. Assim nenhum Item aponta para uma página que a sessão não abriu de fato.
- **As mesmas travas de privacidade.** As Reações, os Sinais e o que os Interesses aprenderam ficam só neste Mac, fora do Revisor, da OpenAI e dos prompts das tarefas. À OpenAI vai só o texto das consultas. Os Dados pessoais do App não chegam à Curadoria.

### Decisões principais

1. **Feed em JSON, como as pendências.** Os Itens têm ciclo (Novo, Visto, com Reação), datas, poda e filtros, e a pessoa mexe neles por botões. Então o `Mural` guarda tudo em `feed.json`, como o `Livro` guarda `pendencias.json`, com um actor que poda a cada gravação e recusa gravar por cima de um arquivo estragado.
2. **Interesses como função pura das Reações.** `InteressesDoFeed` espelha o `Preferencias` da Iniciativa: uma conta determinística e explicável sobre os Itens, com decaimento de meia-vida, silêncio por Tema e um corte de "Esquecer o que aprendeu". Não há modelo nem arquivo novo, e cada regra aparece na aba Feed com o motivo.
3. **Triagem dos Itens no Domínio.** `TriagemDoFeed` recebe as propostas do Claude e o contexto da Curadoria (Endereços vistos, Páginas abertas, Links suspeitos, Temas silenciados, Itens já no Mural, removidos recentes) e aceita ou recusa cada uma, acumulando o que já aceitou. É pura, então as regras de aceitação são propriedades. O texto é limpo pelos mesmos utilitários das pendências (`Links.soSite`, `Segredos.ocultar`, `DocumentoMarkdown.removerMarcasDeBloco`).
4. **A Curadoria dentro do Preparo.** `Curadoria` é um `FerramentasDoChat`, como o `Preparo`, com as cinco ferramentas do Feed. Reaproveita o `Navegador` (pesquisa e páginas, com o Porteiro e o Revisor) e o `Consultas` (memória). Ela lembra o que a sessão viu e, ao fechar, devolve os Itens aceitos. O `Curador` a roda pelo `Preparador`, na mesma vez das rotinas e da Iniciativa.
5. **Cinco ferramentas exatas.** Hoje toda sessão do `ServidorDoChat` recebe `buscar_memoria`, `buscar_pessoal` e `ver_agente`. Para o Feed não receber `buscar_pessoal` nem `ver_agente` (Req 5.1, 10.1), essas duas passam a vir das capacidades `.pessoal` e `.agente`, dadas a todas as sessões de hoje (sem mudança de comportamento) e não ao Feed. Uma capacidade nova, `.feed`, traz `publicar_no_feed` e `nada_novo`. `buscar_memoria` continua na base.
6. **Agendar com o que já existe.** O Horário do feed é uma `ExpressaoCron`, e quando rodar sai do `AgendaDosMomentos.devida`, o mesmo dos Momentos, com Tolerância e ocorrência perdida. Não entra agendador novo.
7. **Só texto, sem compra.** A Curadoria lê, mas nunca age: não há ferramenta para preencher, clicar, pagar ou enviar. O Porteiro e as travas de `EnderecoDaWeb` valem como em `abrir_pagina`.
8. **Sem dependências novas.** As propriedades rodam no harness `Gerador`, com RNG semeado e ao menos 100 casos, como nas specs anteriores.

## Architecture

```mermaid
flowchart TD
    subgraph Dominio
        ITEM[ItemDoFeed + Feed\nciclo, poda, filtros, grupos]
        TRI[TriagemDoFeed\naceitar/recusar, limpeza, dedup]
        INT[InteressesDoFeed\ninteresse, silêncio, prompt]
        END[EnderecoDaWeb\nChave do link]
        CRON[ExpressaoCron + AgendaDosMomentos]
    end
    subgraph Aplicacao
        MUR[Mural\nfeed.json]
        CUR[Curador\nquando roda, guarda o resultado]
        CRD[Curadoria\nFerramentasDoChat do Feed]
        PRE[Preparador / Preparo]
        NAV[Navegador]
        CON[Consultas]
        ATE[Atendente]
    end
    subgraph Infra
        ARQ[FeedEmArquivo\n0600, atômico]
        SRV[ServidorDoChat\npublicar_no_feed, .pessoal, .agente]
        CFG[Configuracao\nassistente.feed]
        PROT[PastasProtegidas]
    end
    subgraph App
        FV[FeedView\nbarra lateral + itens]
        AV[FeedAjustesView]
        PAN[Painel\nciclo, reações, notificação]
    end
    MUR --> ITEM
    CRD --> TRI
    TRI --> END
    MUR --> INT
    CUR --> CRON
    CUR --> MUR
    CUR --> PRE
    CRD --> NAV
    CRD --> CON
    CRD --> MUR
    PRE --> CRD
    MUR --> ARQ
    CRD --> SRV
    CUR --> CFG
    MUR --> PROT
    PAN --> MUR
    PAN --> CUR
    PAN --> ATE
    FV --> MUR
    AV --> MUR
```

### Um dia do Feed

```mermaid
sequenceDiagram
    participant R as Relógio (ciclo do app)
    participant C as Curador
    participant P as Preparo + Claude
    participant N as Navegador (pesquisa/páginas)
    participant T as TriagemDoFeed
    participant M as Mural
    participant A as App (notificação)
    R->>C: depois das rotinas e da Iniciativa
    C->>C: 9h devida? ligado, pesquisa e assistente ligados?
    C->>P: sessão só de leitura, intenção fixa
    P->>N: pesquisar / abrir_pagina (Porteiro + Revisor)
    N-->>P: texto marcado como dado (suspeita?)
    P->>T: publicar_no_feed (proposta)
    T-->>P: aceito, ou o motivo da recusa
    P-->>C: Itens aceitos + houve Texto suspeito
    C->>M: guardar Itens como Novos
    M-->>A: notificar: chegaram N itens
```

### Onde o Feed mora

| Parte | Onde | Quem escreve | Quem lê |
| --- | --- | --- | --- |
| Itens e Reações | `conhecimento/feed.json` | Curadoria, a pessoa (Reações), Mural (poda) | FeedView, Interesses, aba Feed |
| Estado do Feed | `feed.json` (ligado, avisar, última Curadoria, aprendizadoDesde, removidos) | Curador, Mural | FeedView, aba Feed |
| Aprendizado | calculado das Reações em `feed.json` | — (função pura) | aba Feed, pedido da Curadoria |
| Horário e quantidade | `config.json` (`assistente.feed`) | a pessoa | Curador, aba Feed |

## Components and Interfaces

### Dominio

**`TipoDeItem`** — `enum: noticia, achado, promocao`, com `titulo` em português. `de(_:)` interpreta o texto do Claude; desconhecido vira `nil` (a proposta é recusada).

**`Reacao`** — `enum: interessa, naoInteressa`.

**`SinalDoFeed`** — `enum: interessa, naoInteressa, conversou, abriu, ignorado`, com `peso` e `ehPositivo`, espelhando `Preferencias.Sinal`. `interessa` +3, `conversou` +2, `abriu` +1; `naoInteressa` −3, `ignorado` −0,5.

**`ItemDoFeed`** — `struct Codable, Hashable, Identifiable, Sendable`:
- `id: UUID`, `tipo: TipoDeItem`, `titulo`, `resumo`, `porque`, `temas: [String]`, `link: String` (`https`), `preco: String?`.
- `chegou: Date`, `curadoria: UUID` (agrupa os da mesma vez e guarda a ordem), `lidoEm: Date?` (quando a Página aberta foi lida, só Promoção).
- `visto: Date?`, `reacao: Reacao?`, `reagiuEm: Date?`, `abertoEm: Date?`, `conversa: Chat.ID?`, `conversaEm: Date?`.
- `chaveDoLink` deriva de `EnderecoDaWeb.chave`. `tituloNormalizado` dobra acento e caixa e junta espaços (como `Preparacoes.serie`).

**`PropostaDeItem`** — o que o Claude mandou em `publicar_no_feed`, antes da limpeza: `tipo: String`, `titulo`, `resumo`, `porque`, `temas: [String]`, `link`, `preco: String?`.

**`TriagemDoFeed`** — pura, acumula o que já aceitou numa Curadoria:
- `struct Contexto`: `itensPorVez`, `silenciados: Set<String>` (Chaves de tema), `noMural: Set<String>` e `titulosRecentes: Set<String>` (dos últimos 30 dias), `removidos: Set<String>` (Chaves de link dos últimos 180 dias), `vistos: Set<String>`, `abertas: Set<String>`, `suspeitos: Set<String>` (Chaves de link vindas de Texto suspeito).
- `enum Recusa` com um motivo legível para cada regra.
- `mutating func aceitar(_ proposta: PropostaDeItem, agora: Date) -> Result<ItemDoFeed, Recusa>`: limpa os textos (`Pendencia.limparTexto` e `Links.soSite`/`Segredos.ocultar` nos campos), confere os tetos e as regras 6.1–6.12 na ordem, e guarda a Chave do link, o título normalizado e a contagem por Tema principal dos aceitos.
- `ChavesDoTema.de(_:)` normaliza um Tema; `chaves(_:)` normaliza uma lista.

**`InteressesDoFeed`** — pura, espelha `Preferencias`:
- `static func calcular(_ itens: [ItemDoFeed], desde: Date?, agora: Date) -> InteressesDoFeed`. `desde` é `aprendizadoDesde`: só contam Itens com `chegou > desde`.
- `sinal(de:em:)` escolhe o Sinal mais forte na ordem de 3.2. Acumula P e N por Tema (pela Chave) e por Tipo, com decaimento `pow(0.5, idade/30d)`; `interesse = (P+1)/(P+N+2)`.
- `interesse(tema:)`, `interesse(tipo:)`, `silenciado(tema:) -> Date?`, `temasEmAlta`, `temasComPoucoInteresse`, `tiposEmAlta`, `tiposBaixos`, `motivos: [String]`, `paraOPrompt: String`.
- Silêncio: Tema com ≥3 `naoInteressa` e nenhum Sinal positivo nos Itens dos últimos 30 dias, até 30 dias depois do último `naoInteressa`.

**`Feed`** — `struct Codable, Hashable, Sendable`, o conteúdo do `feed.json`:
- `ligado = false`, `avisar = true`, `itens: [ItemDoFeed] = []`.
- `ultimaCuradoria: Date?`, `trouxe: Int?`, `motivo: String?`, `falha: String?`, `leuSuspeito = false` (na última Curadoria), `semNotificacao = false`.
- `pedirAgora = false` (Atualizar agora / ligar sem Itens), `ligadoEm: Date?`, `ultimaOcorrencia: Date?`, `tentativas = 0`.
- `aprendizadoDesde: Date?`, `removidos: [String: Date]` (Chave do link → quando saiu).
- `init(from:)` tolera arquivos de versões futuras com campos a mais ausentes.
- `novos: Int` (Itens sem `visto`); `grupos(filtro:)` (Tudo, por Tipo, Me interessaram), uma partição; `visiveis(filtro:)` ordenados por `chegou` e por ordem de chegada na Curadoria.
- `mutating`: `reagir(_:em:agora:)` (alternador, no máximo uma Reação), `verVistos(_:agora:)`, `abriu(_:agora:)`, `ligarConversa(_:conversa:agora:)`, `guardar(_ novos:[ItemDoFeed])`, `podar(em:)`, `esquecer(em:)`.
- `podar`: tira os sem `interessa` com mais de 90 dias e os com `interessa` com mais de 365; acima de 1.000 Itens corta os mais antigos, primeiro os sem `interessa`; de cada Item que sai guarda a Chave do link em `removidos` por 180 dias, e esquece as entradas de `removidos` vencidas.

**`EnderecoDaWeb`** — reaproveitado: `chave` já normaliza `http`/`www`/barra final para a Chave do link.

**`AgendaDosMomentos` / `ExpressaoCron`** — reaproveitados: `devida(cron, desde:, agora:, tolerancia:, fuso:)` dá a ocorrência a rodar ou a perdida.

**`LinkDoApp`** — ganha o host `feed`: `agenteproativo://feed` e `feed(em:) -> Bool`.

### Aplicacao

**`FerramentasDoChat`** — ganha `func publicarNoFeed(_ proposta: PropostaDeItem) async throws -> String`, com impl padrão que lança `FerramentaIndisponivel`. `CapacidadeDoChat` ganha `.feed`, `.pessoal` e `.agente`. As sessões de hoje (chat, rotinas, Iniciativa, Momentos) passam a declarar `.pessoal` e `.agente` para manter `buscar_pessoal` e `ver_agente`; a Curadoria não as declara.

**`Mural`** — `actor`, como o `Livro`:
- `protocol ArquivoDoFeed`: `carregar() throws -> Feed` (vazio quando não existe, lança quando estragado) e `salvar(_:)`.
- `ler()`, `reagir`, `tirarReacao`, `verVistos`, `abriu`, `ligarConversa`, `ligar(_:)`, `avisarItens(_:)`, `esquecerAprendizado`, `pedirAgora`, `guardarCuradoria(_ itens:suspeito:)`, `registrar(ultima:trouxe:motivo:falha:semNotificacao:)`, `interesses()`.
- Poda a cada gravação e recusa gravar por cima de um arquivo estragado. Publica `AsyncStream<Feed>` para a tela.

**`Curadoria`** — `actor FerramentasDoChat`, como o `Preparo`:
- `capacidades`: `[.paginas, .feed]` mais `.pesquisa` quando `navegador.pesquisa`.
- `buscarMemoria` por `Consultas`; `pesquisar`/`abrirPagina` por `Navegador`, guardando em `vistos` os `EnderecoDaWeb.achar` do texto devolvido, em `abertas` a Chave do endereço pedido e a do endereço final, e marcando `suspeito` quando a `Chegada` é suspeita (e os links dela em `suspeitos`).
- Limites: até 12 `pesquisar` e 15 `abrir_pagina`; passar disso devolve um erro ao Claude.
- `publicarNoFeed`: chama `TriagemDoFeed.aceitar`; devolve "guardado" ou o motivo da recusa. Para quando chega aos Itens por vez.
- `nadaNovo`: encerra sem Itens.
- `fechar() -> (itens: [ItemDoFeed], suspeito: Bool)`: os aceitos, na ordem.

**`Curador`** — `actor`, como a `Iniciativa`, mas só para o Feed:
- `init` com o `Mural`, o `Preparador`, a `ExpressaoCron` do Horário do feed, a Tolerância, os Itens por vez, o acesso ao MEMORIA.md (`Caderno`) e à personalidade, `agora`/`fuso`.
- `passar(entregar:) async -> Date?`: se o Feed está ligado, a Pesquisa e o Assistente ligados e (uma ocorrência está devida, ou `pedirAgora`), roda uma Curadoria pelo `Preparador`; guarda os Itens no Mural; devolve quando quer passar de novo. Teto do plano adia dentro da Tolerância; 2 tentativas por ocorrência; Material/cota tratados como na Iniciativa. `entregar` dispara a notificação.
- A intenção fixa ao Revisor: "Procure na internet notícias, achados e promoções que combinem com os meus gostos e os reúna para eu ver depois."

**`Preparador`** — reaproveitado. Abre a sessão da Curadoria como abre a do Preparo, com `alcance: nil` (sem Mac nem Terminal) e o motor com Teto do plano.

**`Instrucoes`** — ganha `daCuradoria(perfil:alma:pesquisa:)` e `pedido(_ contexto:em:fuso:)`: o pedido traz o MEMORIA.md (Gostos, Objetivos, Trabalho), o SOUL.md, os Temas em alta/baixos/silenciados, os Tipos marcantes, os Itens recentes curtidos e descartados, os sites dos Itens dos últimos 30 dias e os Itens por vez, tudo entre marcas, como dado. Pede consultas genéricas, uma Descoberta quando cabem 3+, e proíbe dizer que comprou ou assinou algo.

**`Atendente`** — ganha `conversarSobreItem(_ item: ItemDoFeed) throws -> Chat.ID`: cria uma conversa nova que começa com uma mensagem do Assistente com o título, o resumo, o Porquê e o Link, e devolve o id. A sessão recebe esse texto como contexto, marcado como dado.

### Infra

**`FeedEmArquivo`** — `ArquivoDoFeed` sobre `conhecimento/feed.json`, com `ArquivoSoSeu` (0600, atômico) e `JSONDecoder`/`JSONEncoder`, como `PendenciasEmArquivo`.

**`ServidorDoChat`** — a base vira `[visivel(descricao)]` (só `buscar_memoria`); `descricaoPessoal` e `verAgente` passam para `porCapacidade[.pessoal]` e `porCapacidade[.agente]`. `porCapacidade[.feed] = [visivel(publicarNoFeed), visivel(nadaNovo)]`. `chamar` ganha o caso `"publicar_no_feed"`, que lê os campos e chama `ferramentas.publicarNoFeed(...)`.

**`Configuracao`** — `Assistente` ganha `feed: Feed?` com `horario: String?` e `itensPorVez: Int?`. `ajustesDoFeed()` devolve a `ExpressaoCron` (padrão `0 9 * * *`, cron inválido vira erro mostrado na aba) e os Itens por vez (1 a 10, padrão 5). `arquivoDoFeed` aponta para `feed.json`.

**`PastasProtegidas`** — `conhecimento/feed.json` entra em `daMemoriaQueEvolui` (leitura protegida e escrita negada), já sob a pasta do app.

**`Avisos`** — categoria `feed`, com o botão Abrir que abre `agenteproativo://feed`.

### App

**`FeedView`** — a tela do Feed: a lista de Itens por dia, com os campos, o Porquê, os Temas, o site e, nas Promoções, o preço e a hora de leitura; os botões Me interessa, Não me interessa, Abrir e Conversar sobre isto; o filtro (Tudo, Notícias, Achados, Promoções, Me interessaram); o estado vazio (desligado, ligado-sem-itens, rodando) e Atualizar agora.

**`ConversarView` / `Conversas`** — a barra lateral ganha o Feed acima da lista, com o contador de Novos; escolher o Feed mostra a `FeedView`. `onOpenURL` atende `agenteproativo://feed`.

**`FeedAjustesView`** — a aba Feed dos Ajustes: Montar o feed, Avisar quando chegarem itens, o horário em português, os Itens por vez, a última e a próxima Curadoria, o aviso de Texto suspeito, o erro do arquivo ou do cron, e Esquecer o que aprendeo com os motivos dos Interesses. Entra em `AjustesView` entre Iniciativa e Rotinas.

**`Painel`** — monta o `Mural` e o `Curador` quando o Assistente está ligado; encadeia `curador.passar` depois de `agendador.trabalhar` e `iniciativa.passar`, somando o menor próximo horário; liga as Reações da tela ao Mural; marca Vistos ao abrir o Feed; cria a conversa de um Item; dispara a notificação de Itens novos.

## Data Models

`feed.json` (resumido):

```json
{
  "ligado": true,
  "avisar": true,
  "ligadoEm": 820000000,
  "ultimaOcorrencia": 820000000,
  "ultimaCuradoria": 820003600,
  "trouxe": 4,
  "motivo": null,
  "falha": null,
  "leuSuspeito": false,
  "pedirAgora": false,
  "tentativas": 0,
  "aprendizadoDesde": null,
  "removidos": { "swift.org/blog/x": 820000000 },
  "itens": [
    {
      "id": "…", "tipo": "noticia", "titulo": "…", "resumo": "…", "porque": "…",
      "temas": ["swift", "concorrência"], "link": "https://…", "preco": null,
      "chegou": 820003600, "curadoria": "…", "lidoEm": null,
      "visto": 820010000, "reacao": "interessa", "reagiuEm": 820010500,
      "abertoEm": null, "conversa": null, "conversaEm": null
    }
  ]
}
```

- `Item` em `Mensagem` da conversa de um Item: o texto inicial é `**título**\n\nresumo\n\nPor que: porque\n\nlink`.
- Os Sinais e o aprendizado não são gravados: saem por `InteressesDoFeed.calcular` sobre os `itens`.

## Error Handling

- **`feed.json` estragado.** O `Mural` recusa gravar por cima e a aba Feed mostra o erro. O Curador para até o arquivo voltar.
- **Teto do plano.** A Curadoria fica adiada sem gastar a ocorrência e roda se o plano renovar dentro da Tolerância.
- **App fecha no meio.** A ocorrência fica para quando ele voltar; os Itens de uma Curadoria interrompida sem fechar são descartados. Uma Curadoria que caiu depois de aceitar Itens guarda os aceitos.
- **Cota da Pesquisa esgotada.** Sem Item aceito, a ocorrência é dada por encerrada, com o motivo; o Claude já foi usado.
- **Falha da Curadoria.** Sem Item aceito, 2 tentativas por ocorrência; depois a ocorrência é gasta, com a falha na aba Feed.
- **Texto suspeito.** Os Links que apareceram nele são recusados (Property 6), e a aba Feed avisa que um texto da internet parecia dar ordens ao Assistente.
- **Pesquisa ou Assistente desligados.** O Curador não roda, e a aba Feed diz onde ligar. Cron inválido no `config.json` também para o Curador, com o erro na aba.
- **Notificação barrada pelo macOS.** Os Itens ficam no Feed, e a aba avisa que as notificações do app estão desligadas nos Ajustes do Sistema.
- **Arquivos de versões anteriores.** `feed.json` abre com os campos novos vazios e o Feed desligado.

## Testing Strategy

- **Domínio puro** (`ItemDoFeed`, `Feed`, `TriagemDoFeed`, `InteressesDoFeed`, Chave do tema): Swift Testing em `NucleoTests`, a maior parte como propriedades no `verificarPropriedade`, com ao menos 100 iterações e a semente impressa na falha. `Gerador.swift` ganha geradores de Itens (com Reações, datas e Temas), propostas de Item (textos com acento, links completos, segredos, marcas, Temas repetidos), contextos de Curadoria (Endereços vistos, Páginas abertas, suspeitos, silenciados, removidos) e históricos de Feed para os Interesses.
- **Aplicação** (`Mural`, `Curador`, `Curadoria`, `Atendente`): falsos novos em `Falsos.swift` (`FeedFalso: ArquivoDoFeed`, com falha no meio), com `MotorDeConversaFalso`, `BuscaFalsa`, `LeitorFalso`, `RevisorFalso` e o `Relogio`, sem `sleep`. Casos: ferramenta fora da lista recusada, limite de pesquisas/páginas, link não visto ou Promoção sem Página aberta recusados pela Curadoria de ponta a ponta, queda após aceitar, app fechando no meio, ordem no ciclo, Teto do plano, cota da pesquisa e as 2 tentativas.
- **Infra** (`AdaptadorTests`): `feed.json` real com 0600 e arquivo estragado; as declarações do `ServidorDoChat` (o Feed oferece só as cinco ferramentas; as sessões de hoje mantêm `buscar_pessoal` e `ver_agente`); as chaves da `Configuracao` (`assistente.feed`, cron inválido); `feed.json` nas listas protegidas de leitura e de escrita; `agenteproativo://feed` no `LinkDoApp`.
- **Privacidade** (10.2 a 10.4): um marcador único numa Reação e no que os Interesses aprenderam, conferido como ausente no que sai pelo `RevisorGemini` e pela `BuscaCodex` e nos prompts de chat, rotina, Iniciativa e tarefa; a Curadoria não tem `buscar_pessoal`, `ver_agente` nem agenda.
- **Interface** (FeedView, aba Feed, botões): conferência manual. A lógica por trás (grupos, filtros, motivos dos Interesses, contagem de Novos) é testada no Domínio.
- Nada gasta plano nos testes: Claude, Gemini, busca e páginas entram por falsos ou por JSON gravado.

## Correctness Properties

### Property 1: Ida e volta em JSON
Para todo `ItemDoFeed` e todo `Feed` gerados, com todos os Tipos, Reações, datas, textos com acento, Temas e campos opcionais vazios, decodificar o JSON codificado devolve um valor igual ao original, e um `feed.json` sem os campos novos abre com eles vazios e o Feed desligado.
**Validates: Requirements 7.1**

### Property 2: A Reação é um alternador com no máximo uma marca
Para todo `ItemDoFeed` e toda sequência gerada de toques em Me interessa e Não me interessa, depois de cada toque o Item tem no máximo uma Reação, igual à do último toque, e `reagiuEm` existe se e só se há Reação. Tocar na Reação que o Item já tem tira-a; tocar na outra troca-a.
**Validates: Requirements 2.2, 2.3, 2.4, 2.5**

### Property 3: O interesse acompanha os Sinais
Para todo histórico gerado de Itens, os Interesses cumprem seis regras. Acrescentar um Item com Sinal positivo sobre um Tema (ou Tipo) nunca baixa o interesse nele; com Sinal negativo nunca sobe. Itens de outro Tema não mudam o interesse de um Tema. Um Sinal mais antigo pesa no máximo o mesmo que o igual mais novo. Os Temas com a mesma Chave do tema contam juntos. Os Interesses depois de Esquecer o que aprendeu no instante t são iguais aos calculados só com os Itens que chegaram depois de t. As regras valem para Temas e para Tipos.
**Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.10**

### Property 4: O silêncio de um Tema segue a regra
Para todo histórico gerado e todo instante, um Tema está silenciado se e só se, nos Itens dos últimos 30 dias, ele recebeu ao menos 3 Não me interessa e nenhum Sinal positivo, e o instante é anterior a 30 dias depois do último Não me interessa.
**Validates: Requirements 3.7**

### Property 5: Todo Item aceito é limpo e cabe
Para toda lista gerada de propostas de Item, com quebras de linha, links completos, segredos de formato conhecido e marcas de bloco, cada Item que a `TriagemDoFeed` aceita cumpre tudo isto: Tipo conhecido; título em uma linha; nenhum endereço completo em nenhum campo; estável sob `Segredos.ocultar`; dentro dos tetos (título 120, resumo 500, Porquê 200, Tema 40, preço 40); de 1 a 3 Temas; preço só em Promoção; e no máximo Itens por vez aceitos por Curadoria.
**Validates: Requirements 6.1, 6.2, 6.3, 6.4, 6.5**

### Property 6: O Link veio de uma página vista
Para toda proposta gerada e todo contexto gerado de Curadoria, a `TriagemDoFeed` só aceita um Item se o Link, depois das travas de `EnderecoDaWeb`, é um Endereço visto, não apareceu em Texto suspeito e, sendo Promoção, é o de uma Página aberta. Quando qualquer uma dessas condições falha, o Item é recusado com o motivo.
**Validates: Requirements 6.6, 6.7, 6.8**

### Property 7: A Curadoria não repete nem amontoa
Para toda sequência gerada de propostas numa Curadoria, a `TriagemDoFeed` recusa o Item cuja Chave do link já está no Mural, entre os aceitos ou nos removidos recentes, e o Item cujo título normalizado repete um dos últimos 30 dias ou um já aceito. Entre os aceitos de uma Curadoria, nenhum Tema aparece como primeiro Tema de mais de dois Itens.
**Validates: Requirements 6.9, 6.10, 6.12**

### Property 8: O Tema silenciado não entra
Para todo contexto gerado com um conjunto de Temas silenciados e toda proposta gerada, a `TriagemDoFeed` recusa o Item que tem algum Tema cuja Chave do tema está silenciada, e aceita, quanto a essa regra, o que não tem.
**Validates: Requirements 6.11**

### Property 9: Os filtros do Feed são uma partição
Para toda coleção gerada de Itens, cada Item aparece no filtro Tudo e em exatamente um filtro de Tipo (Notícias, Achados ou Promoções); o filtro Me interessaram tem exatamente os Itens com a Reação Me interessa; e a contagem de Novos é o número de Itens sem Visto.
**Validates: Requirements 1.9**

### Property 10: Cada ocorrência do feed roda uma vez, na hora
Para todo Horário do feed, toda Tolerância e toda sequência crescente de passadas a partir de quando o Feed foi ligado, cada ocorrência roda no máximo uma vez, nunca numa passada antes do horário nem depois da Tolerância, e roda exatamente uma vez quando alguma passada cai entre o horário e o fim da Tolerância.
**Validates: Requirements 4.1, 4.2**

### Property 11: A poda guarda só o que deve e lembra o que saiu
Para toda coleção gerada de Itens e todo instante, podar tira exatamente os sem Me interessa com mais de 90 dias e os com Me interessa com mais de 365 dias; acima de 1.000 Itens, corta os mais antigos começando pelos sem Me interessa; a Chave do link de todo Item que saiu fica em `removidos` por 180 dias, e nenhuma entrada de `removidos` mais velha que isso permanece.
**Validates: Requirements 7.4, 7.5, 7.6, 7.7**
