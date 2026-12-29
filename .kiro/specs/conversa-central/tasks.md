# Implementation Plan

## Overview

As tarefas constroem a Conversa central de baixo para cima: o Domínio puro primeiro (Assuntos, Destino, Linha do tempo, orçamento da sessão, com as propriedades), depois a Aplicação (Instrucoes da Retomada e do Índice, Portas e Atendente), a Infra (Motor, servidor do chat e configuração) e o App (Conversas, a janela, o Painel). As tarefas 3, 6 e 9 são checkpoints.

## Tasks

- [x] 1. Domínio: Assuntos, Linha do tempo e orçamento
  - [x] 1.1 `Chat`, `Mensagem` e `OrigemDoAssunto`
    - Em `Sources/Dominio/Chat.swift`: `Mensagem.naoVista: Bool?`; em `Chat`, `origem` (Rotina se há `rotina`, Item se a primeira mensagem tem `doFeed`, Chamada se há `nome`, senão a pessoa), `suspeito`, `marcado`, `primeira` e `mutating func marcarVistos(_:) -> Bool`, que tira o `naoVista` das mensagens pedidas.
    - Em `Sources/Dominio/Assuntos.swift` (novo): `OrigemDoAssunto` (`pessoa`, `chamada`, `rotina`, `item`) com `rotulo` ("Você", "Chamada", "Rotina", "Feed").
    - _Requirements: 1.5, 1.13, 3.3, 4.1_
  - [x] 1.2 `Destino`, `Assuntos` e `AjustesDaConversa`
    - Em `Sources/Dominio/Assuntos.swift`: `Destino` (`automatico`, `novo`, `assunto(Chat.ID)`); `Assuntos.atual` (mensagem mais nova, empate pelo maior `id.uuidString`, sem contar Assuntos vazios), `Assuntos.destino(_:em:agora:tempoParaNovo:)` na ordem do design e `Assuntos.naoVistos`.
    - `AjustesDaConversa` com `padrao`, `init(novoAssuntoEmMinutos:caracteresAoRetomar:tokensPorSessao:)` que limita a 10…1.440 minutos (padrão 60), 2.000…24.000 caracteres (padrão 12.000) e 20.000…150.000 tokens (padrão 60.000), e `orcamento`.
    - _Requirements: 1.12, 2.5, 2.6, 2.7, 2.8, 2.9, 2.10, 11.1, 11.2, 11.3_
  - [x] 1.3 `LinhaDoTempo`
    - Em `Sources/Dominio/LinhaDoTempo.swift` (novo): `Item` (`anteriores`, `dia`, `cabecalho`, `mensagem`), `porVez = 150`, `montar(_:mostrar:fuso:)` com a hora efetiva por Assunto, a ordem (hora efetiva, `criado`, `id`, posição), a janela no fim da ordem, `.anteriores(n)`, `.dia` antes de `.cabecalho`, e `quantas(ate:em:)`.
    - _Requirements: 1.2, 1.3, 1.4, 1.6, 1.7, 1.8, 3.12_
  - [x] 1.4 `OrcamentoDaSessao`
    - Em `Sources/Dominio/OrcamentoDaSessao.swift` (novo): `teto`, `estimar(caracteres:)` (um token a cada 3 caracteres, para cima, nunca negativo) e `trocar(respostas:atual:inicial:)`.
    - _Requirements: 7.2, 7.4, 7.5, 7.6_
  - [x] 1.5 Geradores da Conversa central
    - Em `Tests/NucleoTests/Gerador.swift`: `assuntos(...)` (0 a 12 Assuntos, 0 a 30 mensagens cada, das duas autorias, horas às vezes fora de ordem dentro do Assunto, dias variados, as quatro Origens, marcas pessoal e suspeita, títulos únicos e textos com marcas de bloco) e `mensagensDaRetomada(...)` (vazias, curtas, maiores que o limite, com cartões de tarefa e de Rotina e com `</conversa>`).
    - _Requirements: 1.2, 2.8, 6.2, 6.4_

- [x] 2. Propriedades e exemplos do Domínio
  - [x] 2.1 Property 1: a lista é cronológica, completa e termina na mensagem mais nova
    - Em `Tests/NucleoTests/LinhaDoTempoTests.swift`: compara `montar` com uma ordenação de referência feita no teste; cada mensagem uma vez, posições de um Assunto crescentes, hora efetiva sem diminuir, `.anteriores` só com mensagens de fora e `mostrar + 150` acrescentando as anteriores.
    - _Requirements: 1.2, 1.3, 1.7, 1.8_
  - [x] 2.2 Property 2: cabeçalhos e dias aparecem só onde devem
    - Em `Tests/NucleoTests/SeparadoresTests.swift`, com fusos gerados: `.cabecalho` exatamente na primeira mensagem e a cada troca de Assunto; `.dia` exatamente na primeira e a cada troca de dia, com o começo do dia e antes do `.cabecalho`.
    - _Requirements: 1.4, 1.6_
  - [x] 2.3 Property 3: o Destino segue a escolha e o Tempo para novo assunto
    - Em `Tests/NucleoTests/DestinoTests.swift`: `.novo` é nulo; `.assunto` devolve o id presente e nulo para o ausente; `.automatico` devolve o Assunto atual só dentro do tempo; sem mensagens, nulo; nunca um id fora da lista.
    - _Requirements: 2.5, 2.6, 2.7, 2.8, 2.9, 2.10_
  - [x] 2.4 Property 4: estender a janela alcança a mensagem pedida
    - Em `Tests/NucleoTests/JanelaDeMensagensTests.swift`: com `quantas(ate: m)` a janela inclui `m`, com uma a menos não inclui, e um id que não existe dá nulo.
    - _Requirements: 3.12_
  - [x] 2.5 Property 8: a Sessão só é trocada quando vale a pena
    - Em `Tests/NucleoTests/OrcamentoDaSessaoTests.swift`, com valores perto dos limites: nunca sem resposta, abaixo do Teto ou com crescimento menor que um quarto; sempre com as três condições; nunca sem crescimento; monótona em `atual`.
    - _Requirements: 7.4, 7.5, 7.6_
  - [x] 2.6 Exemplos do Domínio
    - Em `Tests/NucleoTests/AssuntosTests.swift`: `origem` nos quatro casos (inclusive o Feed, que também tem `nome`), uma conversa gravada sem `naoVista` abre vista, `naoVistos`, `marcarVistos` (muda e não muda), `estimar` e os limites de `AjustesDaConversa` abaixo, dentro e acima da faixa.
    - _Requirements: 1.5, 1.12, 4.1, 7.2, 11.1, 11.2, 11.3_

- [x] 3. Checkpoint: Domínio
  - Rodar `swift build` e `swift test`. Conferir que as propriedades 1, 2, 3, 4 e 8 passam com ao menos 100 iterações e que nada novo entrou no `Package.swift`.
  - _Requirements: 1.2, 2.8, 3.12, 7.4_

- [x] 4. Instruções da Retomada e do Índice
  - [x] 4.1 `Instrucoes`
    - Em `Sources/Aplicacao/Instrucoes.swift`: separar `partes(_:maximo:)` de `retomar`, sem mudar o que ele devolve; `indice(_:fora:fuso:)` com até 10 linhas `[A1] dd/MM HH:mm · Origem · título`, "(marcado)" no lugar do título de um Assunto marcado, até 1.500 caracteres e os `codigos`; `assunto(_:codigo:maximo:)` num bloco `<assunto>`, com o aviso de Texto suspeito num Assunto suspeito; e o trecho fixo `blocoDosAssuntos` em `doChat` e `doAssistente`.
    - _Requirements: 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 6.8, 6.9, 8.3_
  - [x] 4.2 Property 5: a Retomada cabe no Limite e é o fim do Assunto
    - Em `Tests/NucleoTests/RetomadaTests.swift`, com `mensagensDaRetomada`: partes contíguas do fim, somando no máximo o limite; só o fim da mais nova quando nenhuma cabe; `omitiu` exato; um só `</conversa>`.
    - _Requirements: 6.2, 6.3, 6.8_
  - [x] 4.3 Property 6: o Índice de assuntos tem a forma e os limites combinados
    - Em `Tests/NucleoTests/IndiceDeAssuntosTests.swift`: sem o Assunto da Sessão nem vazios, até 10 linhas e 1.500 caracteres, prefixo da ordem pela mensagem mais nova, código, data, hora e Origem em cada linha, `codigos` coerentes, títulos limpos dos não marcados, um só `</assuntos>` e texto vazio sem outros Assuntos.
    - _Requirements: 6.4, 6.5, 6.6, 6.8_
  - [x] 4.4 Property 7: nenhum título de Assunto marcado entra no Índice
    - Em `Tests/NucleoTests/IndiceMarcadoTests.swift`, com títulos únicos e marcas geradas: nenhum título de Assunto pessoal ou suspeito aparece no texto, e a linha dele mostra "(marcado)".
    - _Requirements: 6.7_

- [x] 5. Portas e Atendente
  - [x] 5.1 Portas e o motor falso
    - Em `Sources/Aplicacao/Portas.swift`: `UsoDoContexto`, `MotorDeConversa.contexto(_:)` com padrão nulo, `CapacidadeDoChat.assuntos`, `FerramentasDoChat.verAssunto(_:)` (padrão lança `FerramentaIndisponivel`) e `entregou(_:)` (padrão não faz nada).
    - Em `Tests/NucleoTests/Falsos.swift`: o `MotorDeConversaFalso` ganha um Contexto da sessão ajustável por sessão e devolve ele em `contexto(_:)`.
    - _Requirements: 7.1, 7.2, 8.1, 8.2_
  - [x] 5.2 Avisos do app e Não visto no `Atendente`
    - Em `Sources/Aplicacao/Atendente.swift`: `avisar(_:de:)` cria sempre um `Chat` novo com a `rotina` e o nome "Rotina: …"; `publicar` marca pessoal e suspeito pelo aviso, põe `naoVista = true` e grava, sem a inserção antes da pergunta em andamento e sem o recado para a Sessão; `chamar` e `conversarSobreItem` seguem criando um `Chat` novo, e só a Chamada ganha `naoVista`; `marcarVistos(_:em:)` tira o Não visto e grava.
    - _Requirements: 1.13, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6_
  - [x] 5.3 Retomada enxuta e Teto da sessão no `Atendente`
    - `init` ganha `conversa: AjustesDaConversa = .padrao`. A `Sessao` ganha `respostas`, `inicial`, `caracteres` e `indice`. O `dizer` lê o Contexto da sessão (motor ou Estimativa), guarda o Contexto inicial antes da segunda mensagem, troca a Sessão quando `orcamento.trocar` diz sim, guardando recados, Vestígios e `pendenciasNumeradas` até a próxima Sessão abrir, e abre com `retomar(anteriores, maximo: conversa.limiteDaRetomada)` mais `indice(...)`. A Estimativa soma instruções, mensagem, pedaços da resposta e o `entregou` do `Balcao`. `capacidades` passa a ter `.assuntos`.
    - _Requirements: 6.1, 6.4, 7.2, 7.3, 7.4, 7.5, 7.6, 8.1_
  - [x] 5.4 `ver_assunto` no `Atendente`
    - O `Balcao` ganha `verAssunto` e `entregou`. `verAssunto(_:em:)` confere a vez, acha o código (sem diferenciar maiúsculas) no `indice` da Sessão e o Assunto no retrato, recusa com os códigos que valem, marca pessoal e suspeito pelo `trancar` antes de entregar, guarda nos Vestígios as respostas do Assistente de um Assunto pessoal e devolve `Instrucoes.assunto(...)` com o Limite da retomada, sem registrar Leitura.
    - _Requirements: 8.3, 8.4, 8.5, 8.6, 8.7, 8.8, 8.9_
  - [x] 5.5 Ajustar os testes de hoje do chat
    - Em `Tests/NucleoTests/ChatTests.swift`: `cadaRotinaTemAConversaDelaEOsAvisosSeguemANumeracao`, `umAvisoQueLeuEmailOuTextoSuspeitoTrancaAConversa`, `semConseguirGravarOAvisoNaoAparece` e `umAvisoNoMeioDaRespostaNaoSeMisturaComEla` passam a esperar um Assunto por aviso, cada um com as próprias marcas, e nenhum recado na Sessão aberta.
    - _Requirements: 3.2, 3.4, 3.5_
  - [x] 5.6 Exemplos dos avisos e das marcas
    - Em `Tests/NucleoTests/AssuntosNoAtendenteTests.swift`: Chamada e Rotina começam Assuntos novos, inclusive com uma conversa antiga da Rotina guardada; só os Avisos do app nascem Não vistos; Conversar sobre isto começa um Assunto com o Item; `marcarVistos` grava; e-mail ou página suspeita marcam só o Assunto da Sessão; o `RevisorFalso` recebe só as mensagens do Assunto; o Consolidador separa as marcas de dois Assuntos; `apagar` fecha a Sessão e esquece as Leituras; ilegíveis aparecem no erro com os outros Assuntos; a avaliação de uma Chamada pelo id do Assunto que `chamar` devolveu.
    - _Requirements: 1.13, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 4.3, 5.2, 9.1, 9.2, 9.3, 9.4, 9.5, 10.3_
  - [x] 5.7 Exemplos da Retomada e do Teto
    - Em `Tests/NucleoTests/TetoDaSessaoTests.swift`: a Retomada da primeira mensagem não tem o texto do outro Assunto e tem o Índice; o prompt de sistema tem o trecho dos Assuntos e é igual entre duas Sessões; com o contexto do motor falso acima do Teto e crescimento suficiente, a mensagem vai numa Sessão nova, com a Retomada, os recados e os Vestígios; a segunda mensagem não troca mesmo com contexto alto desde o começo; sem `contexto`, a Estimativa troca uma Sessão longa; crescimento pequeno não troca.
    - _Requirements: 6.1, 6.9, 7.2, 7.3, 7.4, 7.5, 7.6_
  - [x] 5.8 Exemplos do `ver_assunto`
    - Em `Tests/NucleoTests/VerAssuntoTests.swift`, com um passo do roteiro chamando `verAssunto`: A1 volta como dado e até o limite; código errado e Assunto apagado listam os que valem; Assunto pessoal ou suspeito marca o atual e grava antes; com o arquivo quebrado, recusa sem entregar; um endereço com 12 letras de uma resposta do Assunto lido passa a perguntar; `leituras(de:)` não muda; `Preparo` e `Curadoria` não têm `.assuntos`.
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 8.8, 8.9_

- [x] 6. Checkpoint: Aplicação
  - Rodar `swift build` e `swift test`. Com os falsos, conferir de ponta a ponta: um aviso começa um Assunto Não visto, a resposta da pessoa abre a Sessão com só aquele Assunto e o Índice, e uma conversa longa troca de Sessão sem perder recados nem Vestígios.
  - _Requirements: 3.1, 6.1, 7.4, 8.5_

- [x] 7. Infra
  - [x] 7.1 `usage_update` no `MotorACP`
    - Em `Sources/Infra/ACP/MotorACP.swift`: a `Sessao` interna ganha `contexto: UsoDoContexto?`; o `anotar` trata `sessionUpdate == "usage_update"`, guardando `used` e `size` quando `used` é número e ignorando o resto; `contexto(_:)` devolve o guardado.
    - _Requirements: 7.1_
  - [x] 7.2 `ver_assunto` no `ServidorDoChat`
    - Em `Sources/Infra/ACP/ServidorDoChat.swift`: `porCapacidade[.assuntos]` com a declaração de `ver_assunto` (`codigo`, texto, obrigatório), o caso no `chamar` e `ferramentas.entregou(_:)` com o tamanho do texto de cada ferramenta.
    - _Requirements: 8.1, 8.2_
  - [x] 7.3 Bloco `conversa` na `Configuracao`
    - Em `Sources/Infra/Configuracao.swift`: `AjustesDaConversaNoArquivo` (opcionais `novoAssuntoEmMinutos`, `caracteresAoRetomar`, `tokensPorSessao`), a chave `conversa` nas `CodingKeys` e no `init(from:)`, e `ajustesDaConversa`, que devolve o `AjustesDaConversa` do Domínio.
    - _Requirements: 11.1, 11.2, 11.3_
  - [x] 7.4 Testes de adaptador
    - `Tests/AdaptadorTests/servidor-falso.mjs` aceita `"uso": N` num passo, como `input_tokens` da resposta. Em `AdaptadorTests`: o `MotorACP` guarda o `used` que o Adaptador manda; as declarações do `ServidorDoChat` trazem `ver_assunto` só com `.assuntos`; a `Configuracao` lê e limita `conversa`; um `ChatsEmArquivo` numa pasta temporária mantém os bytes das conversas depois de um `Atendente` abri-las.
    - _Requirements: 4.2, 7.1, 8.1, 8.2, 11.1, 11.2, 11.3_

- [x] 8. App
  - [x] 8.1 `Conversas`
    - Em `Sources/App/Conversas.swift`: trocar `escolhida` por `destino`, `ancora`, `mostrar`, `tempoParaNovoAssunto`, `aoVer`, `linha` (guardada até o conjunto de mensagens mudar), `naoVistos` e `assuntoDoDestino`; `enviar` pelo `Assuntos.destino`, voltando o Destino ao automático; `novoAssunto`, `responder`, `mostrarAnteriores`, `viu`, `abrir(_:)` com o endereço guardado até o Atendente ligar, e `apagar` voltando o Destino quando era ele; as ações dos cartões recebem o id do Assunto.
    - _Requirements: 2.5, 2.6, 2.7, 2.8, 2.9, 2.10, 2.11, 2.12, 3.8, 3.9, 3.12, 10.4_
  - [x] 8.2 Sugestões em `EstiloDaConversa`
    - Em `Sources/App/EstiloDaConversa.swift`: as três Sugestões numa lista só, usada pelo `InicioDaConversa` e por uma fileira compacta para ficar acima do campo.
    - _Requirements: 1.10, 2.4_
  - [x] 8.3 `ConversarView`
    - Em `Sources/App/ConversarView.swift`: barra lateral com Feed e Conversa, com o contador de Não vistos; Novo assunto com ⌘N; a lista da `linha` em `ScrollViewReader` e `LazyVStack`, com Mostrar anteriores, os separadores de dia, a rolagem até a `ancora` e o fim por padrão; `CabecalhoDoAssunto` com o ícone da Origem, título, data e hora, Responder, Útil e Não ajudou numa Chamada, o aviso de Texto suspeito e Apagar assunto… com confirmação, desabilitado enquanto responde; atividade e pedidos de permissão no fim; `InicioDaConversa` sem mensagens; o Não visto marcado com `controlActiveState == .key`, também quando a janela volta para a frente; o Destino junto do campo, com o botão de tirar, e as Sugestões com Novo assunto e o campo vazio; o título "Conversa".
    - _Requirements: 1.1, 1.2, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 1.10, 1.11, 1.12, 1.13, 2.1, 2.2, 2.3, 2.4, 2.12, 5.1, 9.6, 10.1, 10.2_
  - [x] 8.4 `Painel` e `IniciativaView`
    - Em `Sources/App/Painel.swift`: `conversas.aoVer` marca a Chamada como aberta no lugar de `aoEscolher`; `aoEnviar` segue marcando a respondida; `conversar(sobre:)` usa `conversas.responder` com o Assunto que existe ou com o novo; o `Atendente` recebe `configuracao.ajustesDaConversa`, e as `Conversas`, o Tempo para novo assunto. Em `Sources/App/IniciativaView.swift`: Abrir chama `painel.conversas.responder(chamada.conversa)` e abre a Janela principal.
    - _Requirements: 3.7, 3.10, 3.11, 5.3, 5.4, 11.1, 11.2, 11.3_

- [x] 9. Fechamento
  - Atualizar o `README.md`: Conversar (Conversa central, Assuntos, Destino, Novo assunto, Responder, Mostrar anteriores), O que fica guardado (cada Assunto em `chats/`, Apagar assunto…), as menções a "conversa nova" na Iniciativa, nas Rotinas, no Feed e nas Preferências (Útil e Não ajudou no cabeçalho), uma seção sobre o consumo de tokens (Retomada, Índice de assuntos, `ver_assunto`, Teto da sessão) e o bloco `conversa` do `config.json`. Atualizar o `CHANGELOG.md`.
  - Rodar `swift test` e `scripts/testar-adaptador.sh` completos.
  - _Requirements: 1.1, 2.1, 6.9, 7.4, 11.1, 11.2, 11.3_

## Notes

- As tarefas "Property N" usam `verificarPropriedade`, com RNG semeado e ao menos 100 iterações. Não entra dependência nova no `Package.swift`.
- Cada teste novo fica no seu arquivo, para as tarefas de uma mesma onda não mexerem no mesmo lugar.
- `NucleoTests` depende só de Domínio e Aplicação. O que fala com disco, ACP ou o servidor falso vai para `AdaptadorTests`.
- Nada gasta plano nos testes: o Claude, o Gemini e as páginas entram por falsos ou pelo servidor falso.
- O App não tem alvo de testes. Depois da tarefa 8, confira no app empacotado a barra lateral, os cabeçalhos, o Destino, as Sugestões, Mostrar anteriores, a notificação, o Abrir da aba Iniciativa, Conversar sobre isto e Apagar assunto….
- As tarefas 3 e 6 são checkpoints, e a 9 fecha a spec. Rode `swift test` depois de cada tarefa.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.4"] },
    { "id": 1, "tasks": ["1.2", "1.3", "1.5"] },
    { "id": 2, "tasks": ["2.1", "2.2", "2.3", "2.4", "2.5", "2.6"] },
    { "id": 3, "tasks": ["3"] },
    { "id": 4, "tasks": ["4.1", "5.1"] },
    { "id": 5, "tasks": ["4.2", "4.3", "4.4", "5.2"] },
    { "id": 6, "tasks": ["5.3"] },
    { "id": 7, "tasks": ["5.4"] },
    { "id": 8, "tasks": ["5.5", "5.6", "5.7", "5.8"] },
    { "id": 9, "tasks": ["6"] },
    { "id": 10, "tasks": ["7.1", "7.2", "7.3"] },
    { "id": 11, "tasks": ["7.4", "8.1", "8.2"] },
    { "id": 12, "tasks": ["8.3", "8.4"] },
    { "id": 13, "tasks": ["9"] }
  ]
}
```
