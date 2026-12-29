# Implementation Plan

## Overview

As tarefas constroem o Feed de baixo para cima: o Domínio puro primeiro (tipos, Interesses, Triagem, com as propriedades), depois a Aplicação (Mural, Curadoria, Curador), a Infra (arquivo, servidor, configuração, proteções) e o App (tela, barra lateral, aba Feed). As tarefas 5, 9 e 15 são checkpoints de integração.

## Tasks

- [x] 1. Tipos do Feed e o ciclo no Domínio
  - [x] 1.1 Tipos e `Feed`
    - `Sources/Dominio/ItemDoFeed.swift`: `TipoDeItem`, `Reacao`, `SinalDoFeed` (pesos e `ehPositivo`), `PropostaDeItem` e `ItemDoFeed` (campos, `chaveDoLink` por `EnderecoDaWeb.chave`, `tituloNormalizado`).
    - `Sources/Dominio/Feed.swift`: o struct `Feed` com `init(from:)` tolerante, `novos`, `grupos(filtro:)`, `visiveis(filtro:)`, `reagir`, `verVistos`, `abriu`, `ligarConversa`, `guardar`, `podar(em:)` e `esquecer(em:)`.
    - `LinkDoApp` ganha o host `feed` (`agenteproativo://feed`) e `feed(em:)`.
    - _Requirements: 1.3, 1.4, 1.8, 1.9, 1.14, 2.2, 2.3, 2.4, 2.5, 2.7, 2.9, 7.4, 7.5, 7.6, 7.7_
  - [x] 1.2 Property 1: ida e volta em JSON
    - Em `NucleoTests/FeedDominioTests.swift`, com `Gerador` gerando `ItemDoFeed` e `Feed` variados: codificar e decodificar devolve igual, e um `feed.json` sem os campos novos abre com eles vazios e o Feed desligado.
    - _Requirements: 7.1_
  - [x] 1.3 Property 2: a Reação é um alternador com no máximo uma marca
    - Sequência gerada de toques: no máximo uma Reação, igual à do último toque, `reagiuEm` existe se e só se há Reação, tocar na atual tira-a.
    - _Requirements: 2.2, 2.3, 2.4, 2.5_
  - [x] 1.4 Property 9: os filtros do Feed são uma partição
    - Cada Item no filtro Tudo e em exatamente um filtro de Tipo; Me interessaram tem exatamente os curtidos; `novos` conta os sem Visto.
    - _Requirements: 1.9_
  - [x] 1.5 Property 11: a poda guarda só o que deve e lembra o que saiu
    - Tira os sem Me interessa com mais de 90 dias e os com Me interessa com mais de 365; acima de 1.000 corta os mais antigos, primeiro os sem Me interessa; a Chave do link do que saiu fica em `removidos` por 180 dias.
    - _Requirements: 7.4, 7.5, 7.6, 7.7_

- [x] 2. Interesses no Domínio
  - [x] 2.1 `InteressesDoFeed`
    - `Sources/Dominio/InteressesDoFeed.swift`: `ChavesDoTema.de(_:)`, `sinal(de:em:)` na ordem de 3.2, acúmulo por Tema e por Tipo com meia-vida de 30 dias, `interesse`, `silenciado`, `temasEmAlta`, `temasComPoucoInteresse`, `tiposEmAlta`, `tiposBaixos`, `motivos` e `paraOPrompt`.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.8, 3.11, 3.12, 3.13_
  - [x] 2.2 Property 3: o interesse acompanha os Sinais
    - As seis regras (positiva não baixa, negativa não sobe, outro Tema não muda, antiga pesa ≤ nova, Chave do tema junta, Esquecer == só depois do corte), para Temas e Tipos.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.10_
  - [x] 2.3 Property 4: o silêncio de um Tema segue a regra
    - Silenciado se e só se ≥3 Não me interessa e nenhum positivo nos últimos 30 dias, antes de 30 dias após o último.
    - _Requirements: 3.7_

- [x] 3. Triagem dos Itens no Domínio
  - [x] 3.1 `TriagemDoFeed`
    - `Sources/Dominio/TriagemDoFeed.swift`: `Contexto`, `Recusa` e `aceitar(_:agora:)`, com a limpeza dos campos (`Pendencia.limparTexto`, `Links.soSite`, `Segredos.ocultar`, `DocumentoMarkdown.removerMarcasDeBloco`), os tetos, a normalização do Link por `EnderecoDaWeb`, e as regras 6.1–6.13 na ordem, acumulando os aceitos.
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9, 6.10, 6.11, 6.12, 6.13_
  - [x] 3.2 Property 5: todo Item aceito é limpo e cabe
    - Tipo conhecido, título em uma linha, sem endereço completo, estável sob `Segredos.ocultar`, nos tetos, 1 a 3 Temas, preço só em Promoção, até Itens por vez por Curadoria.
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5_
  - [x] 3.3 Property 6: o Link veio de uma página vista
    - Aceita só com Link que é Endereço visto, fora de Texto suspeito e, sendo Promoção, Página aberta; senão recusa com motivo.
    - _Requirements: 6.6, 6.7, 6.8_
  - [x] 3.4 Property 7: a Curadoria não repete nem amontoa
    - Recusa Chave do link repetida (Mural, aceitos, removidos recentes) e título normalizado repetido; no máximo dois Itens por primeiro Tema na mesma Curadoria.
    - _Requirements: 6.9, 6.10, 6.12_
  - [x] 3.5 Property 8: o Tema silenciado não entra
    - Recusa o Item com algum Tema silenciado e aceita, quanto a isso, o que não tem.
    - _Requirements: 6.11_

- [x] 4. Agendamento do Feed no Domínio
  - [x] 4.1 Property 10: cada ocorrência do feed roda uma vez, na hora
    - Sobre `AgendaDosMomentos.devida` com o Horário do feed e a Tolerância, numa sequência crescente de passadas: cada ocorrência roda no máximo uma vez, nunca antes do horário nem depois da Tolerância, e exatamente uma vez quando uma passada cai na janela.
    - _Requirements: 4.1, 4.2_

- [x] 5. Checkpoint: Domínio
  - Rodar `swift build` e `swift test`. Conferir que as propriedades do Feed passam com ao menos 100 iterações e que nada novo entrou no `Package.swift`.
  - _Requirements: 1.9, 3.1, 6.1, 7.4_

- [x] 6. Mural na Aplicação
  - [x] 6.1 `Mural` e `ArquivoDoFeed`
    - `Sources/Aplicacao/Mural.swift`: o `protocol ArquivoDoFeed` e o `actor Mural` (`ler`, `reagir`, `tirarReacao`, `verVistos`, `abriu`, `ligarConversa`, `ligar`, `avisarItens`, `esquecerAprendizado`, `pedirAgora`, `guardarCuradoria(_:suspeito:)`, `registrar(...)`, `interesses()`), que poda a cada gravação, recusa gravar por cima de arquivo estragado e publica `AsyncStream<Feed>`.
    - _Requirements: 2.2, 2.3, 2.4, 2.6, 2.7, 3.9, 3.10, 7.2, 8.8, 8.9_
  - [x] 6.2 Testes do Mural
    - Em `NucleoTests/MuralTests.swift`, com `FeedFalso`: Reações, Vistos, aberto, conversa ligada, guardar Curadoria, Esquecer, poda na gravação e recusa de arquivo estragado.
    - _Requirements: 2.2, 2.4, 2.7, 3.9, 7.2, 8.9_

- [x] 7. Curadoria e ferramentas na Aplicação
  - [x] 7.1 Ferramenta e capacidades
    - `FerramentasDoChat` ganha `publicarNoFeed(_:)` com impl padrão que lança. `CapacidadeDoChat` ganha `.feed`, `.pessoal` e `.agente`. As sessões de hoje (chat, rotina, Iniciativa, Momentos) passam a declarar `.pessoal` e `.agente`.
    - _Requirements: 5.1, 5.2, 10.1_
  - [x] 7.2 `Curadoria`
    - `Sources/Aplicacao/Curadoria.swift`: o `actor Curadoria: FerramentasDoChat` com `capacidades`, `buscarMemoria`, `pesquisar`/`abrirPagina` (guardando `vistos`, `abertas` e `suspeitos`), `publicarNoFeed` pela `TriagemDoFeed`, `nadaNovo`, os limites de 12 pesquisas e 15 páginas, e `fechar()` com os Itens aceitos e a marca de suspeita.
    - _Requirements: 5.1, 5.2, 5.3, 5.5, 5.10, 5.11, 6.13_
  - [x] 7.3 Instruções e `Navegador.Chegada`
    - `Instrucoes.daCuradoria` e `pedido(_:em:fuso:)` com memória, alma, aprendizado, Itens recentes, sites dos últimos 30 dias, Itens por vez, consulta genérica, uma Descoberta e a proibição de dizer que comprou. `Navegador.Chegada` ganha o endereço final (aditivo), usado pela Curadoria como Página aberta.
    - _Requirements: 3.12, 3.13, 5.4, 5.6, 5.7, 5.8, 5.9, 6.7_
  - [x] 7.4 Conversa de um Item no `Atendente`
    - `Atendente.conversarSobreItem(_:)`: cria a conversa nova que começa com a mensagem do Assistente (título, resumo, Porquê, Link) e devolve o id.
    - _Requirements: 2.8, 2.9, 2.10_
  - [x] 7.5 Testes da Curadoria
    - Em `NucleoTests/CuradoriaTests.swift`, com `MotorDeConversaFalso`, `BuscaFalsa`, `LeitorFalso` e `RevisorFalso`: ferramenta fora da lista recusada, limites de pesquisa/página, Link não visto e Promoção sem Página aberta recusados de ponta a ponta, Texto suspeito marcado, e a intenção fixa chegando ao Porteiro.
    - _Requirements: 5.2, 5.3, 5.5, 5.13, 6.6, 6.7, 6.8_

- [x] 8. Curador na Aplicação
  - [x] 8.1 `Curador`
    - `Sources/Aplicacao/Curador.swift`: o `actor Curador` com `passar(entregar:)`, usando `AgendaDosMomentos.devida`, `pedirAgora`, o Teto do plano, as 2 tentativas por ocorrência, a cota da pesquisa e as guardas de Feed ligado, Pesquisa e Assistente ligados; guarda os Itens no Mural e registra a última Curadoria.
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.6, 4.7, 4.8, 4.9, 4.10, 4.11, 5.12, 8.13_
  - [x] 8.2 Testes do Curador
    - Em `NucleoTests/CuradorTests.swift`, com o `Relogio`: ocorrência devida e perdida, Atualizar agora e ligar sem Itens, Teto do plano, cota, 2 tentativas, guardas de Pesquisa/Assistente e os Itens guardados no Mural.
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.6, 4.7, 4.8, 4.9, 4.10, 5.12_

- [x] 9. Checkpoint: Aplicação
  - Rodar `swift build` e `swift test`. Com os falsos, conferir uma Curadoria de ponta a ponta: pesquisa, abre página, publica Itens válidos, recusa os inválidos, guarda no Mural e registra a última Curadoria.
  - _Requirements: 4.1, 5.10, 6.6, 7.2_

- [x] 10. Infra
  - [x] 10.1 `FeedEmArquivo`
    - `Sources/Infra/Local/FeedEmArquivo.swift`: `ArquivoDoFeed` sobre `conhecimento/feed.json`, com `ArquivoSoSeu` (0600, atômico) e o arquivo estragado como erro.
    - _Requirements: 7.1, 7.2_
  - [x] 10.2 `ServidorDoChat`
    - A base passa a ser só `buscar_memoria`; `buscar_pessoal` e `ver_agente` vão para `.pessoal` e `.agente`; `.feed` traz `publicar_no_feed` e `nada_novo`; o `chamar` ganha `publicar_no_feed`.
    - _Requirements: 5.1, 5.2_
  - [x] 10.3 Configuração, proteções, notificação e link
    - `Configuracao`: `assistente.feed` (`horario`, `itensPorVez`), `ajustesDoFeed()` (cron padrão `0 9 * * *`, cron inválido vira erro; Itens por vez de 1 a 10, padrão 5) e `arquivoDoFeed`. `PastasProtegidas.daMemoriaQueEvolui` ganha `feed.json`. `Avisos` ganha a categoria `feed` que abre `agenteproativo://feed`.
    - _Requirements: 7.8, 8.10, 8.11, 8.12, 8.13, 9.2, 9.3_
  - [x] 10.4 Testes de adaptador e privacidade
    - Disco com 0600 e arquivo estragado; as declarações do `ServidorDoChat` (o Feed oferece só as cinco; as sessões de hoje mantêm `buscar_pessoal` e `ver_agente`); as chaves da `Configuracao` e o cron inválido; `feed.json` nas listas protegidas; `agenteproativo://feed`; e os marcadores de Reação e de aprendizado ausentes no que sai pelo `RevisorGemini` e pela `BuscaCodex`.
    - _Requirements: 5.1, 7.8, 8.10, 8.12, 10.2, 10.3, 10.4_

- [x] 11. App
  - [x] 11.1 Ligar no `Painel`
    - Montar o `Mural` e o `Curador` quando o Assistente está ligado; encadear `curador.passar` depois das rotinas e da Iniciativa, somando o menor próximo horário; ligar as Reações da tela, marcar Vistos ao abrir o Feed, criar a conversa de um Item e disparar a notificação de Itens novos (com a marca de "sem notificação").
    - _Requirements: 2.6, 2.8, 4.5, 8.8, 9.2, 9.4_
  - [x] 11.2 `FeedView` e a barra lateral
    - `Sources/App/FeedView.swift`: a lista por dia, os campos, o Porquê, os Temas, o site, o preço e a hora nas Promoções, os botões Me interessa, Não me interessa, Abrir e Conversar sobre isto, os filtros e os estados vazios/rodando com Atualizar agora. `ConversarView`/`Conversas`: o Feed acima da lista com o contador de Novos, e `onOpenURL` para `agenteproativo://feed`.
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.10, 1.11, 1.12, 1.13, 1.14, 2.1, 2.10, 2.11, 9.3_
  - [x] 11.3 Aba Feed nos Ajustes
    - `Sources/App/FeedAjustesView.swift` em `AjustesView`: Montar o feed, Avisar quando chegarem itens, o horário em português, os Itens por vez e o custo, a última e a próxima Curadoria, o aviso de Texto suspeito, o erro do arquivo ou do cron, Atualizar agora, e "O que ele aprendeu" com Esquecer o que aprendeu.
    - _Requirements: 3.11, 5.13, 7.3, 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 9.1, 9.4_

- [ ] 12. Fechamento
  - Atualizar o `README.md`: a seção do Feed, a aba Feed, os ajustes `assistente.feed`, a tabela "O que vai para fora" (à OpenAI só as consultas; Reações e aprendizado não saem) e como desligar. Atualizar o `CHANGELOG.md`.
  - Escrever o teste que garante o `feed.json` nas listas protegidas de leitura e de escrita.
  - Rodar `swift test` e `scripts/testar-adaptador.sh` completos, e conferir à mão a aba Feed e uma Curadoria com o Feed ligado.
  - _Requirements: 7.8, 10.2, 10.3, 10.4_

## Notes

- As propriedades (tarefas "Property N") usam `verificarPropriedade`, com RNG semeado e ao menos 100 iterações. Não entra dependência nova no `Package.swift`.
- `NucleoTests` depende só de Domínio e Aplicação. O que fala com disco, rede, busca ou ACP vai para `AdaptadorTests`.
- Nada gasta plano nos testes: Claude, Gemini, busca e páginas entram por falsos ou por JSON gravado.
- O Feed e a notificação nascem conforme o Req: Montar o feed desligado, Avisar quando chegarem itens ligado.
- As tarefas 5, 9 e 12 são checkpoints. Rode `swift test` depois de cada tarefa.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2", "1.3", "1.4", "1.5", "2.1", "3.1", "4.1"] },
    { "id": 2, "tasks": ["2.2", "2.3", "3.2", "3.3", "3.4", "3.5"] },
    { "id": 3, "tasks": ["5"] },
    { "id": 4, "tasks": ["6.1", "7.1"] },
    { "id": 5, "tasks": ["6.2", "7.2", "7.3", "7.4"] },
    { "id": 6, "tasks": ["7.5", "8.1"] },
    { "id": 7, "tasks": ["8.2"] },
    { "id": 8, "tasks": ["9"] },
    { "id": 9, "tasks": ["10.1", "10.2", "10.3"] },
    { "id": 10, "tasks": ["10.4", "11.1"] },
    { "id": 11, "tasks": ["11.2", "11.3"] },
    { "id": 12, "tasks": ["12"] }
  ]
}
```
