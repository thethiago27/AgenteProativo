# Requirements Document

## Introduction

Hoje, cada vez que a Iniciativa chama a pessoa, o App abre uma conversa nova: cada Chamada livre, cada Momento e cada Preparação de reunião vira um item na barra lateral. Cada Rotina tem a sua conversa, e Conversar sobre isto, no Feed, abre outra. A lista cresce todo dia.

Esta especificação junta tudo numa **Conversa central**: uma conversa só na Janela principal, com o que a pessoa escreve, o que a Iniciativa e as Rotinas avisam e os Itens do Feed sobre os quais ela quis conversar. As conversas que já existem entram nela, cada uma como um Assunto, na ordem em que aconteceram.

Uma conversa que só cresce gastaria cada vez mais tokens, porque cada mensagem reenvia ao modelo o contexto inteiro da sessão do Claude. Por isso, por dentro, a Conversa central se divide em Assuntos. Cada Assunto tem as próprias mensagens, as próprias marcas e a própria Sessão. Uma Sessão nova recebe só o Assunto em que a pessoa está, até o Limite da retomada, e um Índice de assuntos curto, de onde o Claude lê um Assunto anterior com `ver_assunto` quando a pessoa se referir a ele. Quando o contexto de uma Sessão passa do Teto da sessão, o Atendente troca a Sessão por uma nova, com a mesma Retomada enxuta. Um Aviso do app não gasta nada até a pessoa responder.

O que não muda: uma resposta por vez, as mesmas ferramentas e travas em cada Sessão, o Revisor lendo só as mensagens da pessoa, o Consolidador e o Lapidador trabalhando por conversa (agora, por Assunto), as sessões que rodam sozinhas (Rotinas, Iniciativa e Curadoria) e as conversas guardadas só neste Mac, em `chats/`.

Fica de fora: buscar texto na Conversa central, resumir Assuntos com um modelo, ler com `ver_assunto` um Assunto que não está no Índice de assuntos, mostrar o consumo de tokens na tela e diminuir o MEMORIA.md que vai em cada Sessão.

A especificação parte do estado do código depois da spec `feed-do-assistente`, com a tela inicial de sugestões do chat.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Assistente**: o Claude nas conversas do App.
- **Janela principal**: a janela Agente Proativo, com a barra lateral.
- **Feed**: o espaço da Janela principal em que o Assistente põe notícias, achados e promoções.
- **Item**: uma coisa que o Assistente pôs no Feed.
- **Atendente**: o componente do App que guarda os Assuntos, abre as Sessões do Claude e entrega as ferramentas a elas.
- **Motor**: o componente do App que fala com o adaptador pelo ACP.
- **Adaptador**: o conector do Claude Code que o App instala, o `claude-agent-acp`.
- **`usage_update`**: o aviso que o Adaptador manda pelo ACP com os tokens que uma Sessão tem no contexto (`used`) e o tamanho do contexto do modelo (`size`).
- **Instrucoes**: o componente do App que monta os prompts enviados ao Claude.
- **Iniciativa**: o componente do App que roda os Momentos e a Chamada livre e guarda as Chamadas.
- **Chamada**: uma vez em que a Iniciativa avisou a pessoa por conta própria: uma Chamada livre, um Momento ou uma Preparação de reunião.
- **Rotina**: um lembrete, alerta ou pesquisa que o App roda sozinho.
- **Curadoria**: a sessão do Claude que monta o Feed.
- **Revisor**: o Gemini Decisions, que confere as ações e as páginas antes de elas acontecerem.
- **Consolidador**: o componente do App que atualiza a memória a partir das conversas.
- **Lapidador**: o componente do App que ajusta o SOUL.md a partir das conversas.
- **Chrome do assistente**: o Chrome próprio do Assistente, com uma aba por conversa.
- **Sugestões**: as três mensagens prontas da tela inicial da conversa, como "Como está minha agenda hoje?".
- **Conversa central**: a conversa única da Janela principal, com as mensagens de todos os Assuntos.
- **Assunto**: uma parte da Conversa central, guardada como uma conversa em `chats/`, com as mensagens, as marcas e a Sessão dela. Toda conversa guardada é um Assunto.
- **Origem**: quem começou um Assunto: a pessoa, uma Chamada, uma Rotina ou um Item.
- **Aviso do app**: a mensagem com que uma Chamada ou uma Rotina começa um Assunto.
- **Não visto**: o Aviso do app que ainda não apareceu na tela com a Janela principal na frente.
- **Assunto atual**: o Assunto da mensagem mais nova da Conversa central.
- **Destino**: o Assunto em que a próxima mensagem da pessoa vai entrar. É automático, a menos que a pessoa toque em Novo assunto ou em Responder.
- **Novo assunto**: o botão que faz a próxima mensagem da pessoa começar um Assunto.
- **Responder**: o botão de um Assunto que faz dele o Destino.
- **Tempo para novo assunto**: quanto tempo sem mensagens no Assunto atual faz a próxima mensagem da pessoa começar um Assunto: 60 minutos por padrão.
- **Janela de mensagens**: as mensagens que a Conversa central mostra: as 150 mais novas, mais as que a pessoa pediu com Mostrar anteriores.
- **Sessão**: uma conversa do Claude que o Atendente abre para um Assunto. Ela vale até o Atendente fechá-la ou o processo do Claude ser solto.
- **Retomada**: o que uma Sessão nova recebe junto com a primeira mensagem: as mensagens anteriores do Assunto, até o Limite da retomada, e o Índice de assuntos.
- **Limite da retomada**: quantos caracteres das mensagens anteriores de um Assunto vão numa Retomada: 12.000 por padrão.
- **Índice de assuntos**: a lista dos até 10 Assuntos com a mensagem mais nova, fora o da Sessão, com um código (A1, A2…) cada.
- **Texto suspeito**: um texto da internet em que o Revisor achou ordens para um assistente de IA.
- **Assunto pessoal**: o Assunto em que o Claude leu e-mail, agenda ou pendências pessoais.
- **Assunto suspeito**: o Assunto em que o Claude recebeu um Texto suspeito.
- **Assunto marcado**: um Assunto pessoal ou um Assunto suspeito.
- **Vestígios**: o que uma Sessão leu de pessoal, que as travas de saída procuram nos endereços e nos campos.
- **Leituras**: o que o Atendente entregou ao Claude num Assunto (e-mails, agenda, páginas, buscas e trechos do índice), guardado só na memória para o Consolidador.
- **Contexto da sessão**: quantos tokens a Sessão tem no contexto agora, pelo último `usage_update` ou, sem ele, pela Estimativa.
- **Estimativa**: os caracteres das instruções, das mensagens mandadas, dos resultados das ferramentas do App e das respostas de uma Sessão, divididos por 3 e arredondados para cima.
- **Contexto inicial**: o Contexto da sessão logo depois da primeira resposta dela.
- **Teto da sessão**: o Contexto da sessão a partir do qual o Atendente troca a Sessão por uma nova: 60.000 tokens por padrão.

## Requirements

### Requirement 1: Uma conversa só na janela principal

**User Story:** Como dono do app, quero uma conversa só na janela principal, com tudo o que eu e o assistente dissemos, para não ganhar uma conversa nova a cada chamada.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar na barra lateral só o Feed e a Conversa central, nessa ordem.
2. WHEN a pessoa escolhe a Conversa central, THE Janela principal SHALL mostrar as mensagens da Janela de mensagens de todos os Assuntos numa lista só, da mais antiga para a mais nova.
3. THE Janela principal SHALL manter na lista as mensagens de cada Assunto na mesma ordem em que estão no Assunto.
4. THE Janela principal SHALL mostrar o cabeçalho de um Assunto antes da primeira mensagem da lista e antes de cada mensagem cujo Assunto é diferente do da mensagem anterior.
5. THE Janela principal SHALL mostrar no cabeçalho de um Assunto a Origem, o título e a data e a hora da primeira mensagem do Assunto.
6. THE Janela principal SHALL mostrar um separador com Hoje, Ontem ou a data antes da primeira mensagem da lista e antes da primeira mensagem de cada dia.
7. WHILE há mensagens mais antigas que a Janela de mensagens, THE Janela principal SHALL mostrar o botão Mostrar anteriores no começo da lista.
8. WHEN a pessoa toca em Mostrar anteriores, THE Janela principal SHALL acrescentar à Janela de mensagens as 150 mensagens anteriores.
9. WHEN a pessoa abre a Conversa central sem pedir um Assunto, THE Janela principal SHALL mostrar o fim da lista.
10. WHILE a Conversa central não tem mensagens, THE Janela principal SHALL mostrar a tela inicial com as Sugestões.
11. WHILE um Assunto recebe uma resposta, THE Janela principal SHALL mostrar no fim da lista o que o Assistente está fazendo e os pedidos de permissão dessa resposta.
12. WHILE há Avisos do app Não vistos, THE Janela principal SHALL mostrar na barra lateral, ao lado da Conversa central, quantos são.
13. WHEN um Aviso do app Não visto aparece na tela com a Janela principal na frente, THE Atendente SHALL deixar de tratá-lo como Não visto e gravar o Assunto dele.

### Requirement 2: Em que assunto entra cada mensagem

**User Story:** Como dono do app, quero que cada mensagem minha entre no assunto certo sem eu organizar nada, para o assistente receber só o contexto que importa.

#### Acceptance Criteria

1. THE Janela principal SHALL ter na barra de ferramentas o botão Novo assunto, com o atalho ⌘N, no lugar de Nova conversa.
2. THE Janela principal SHALL ter o botão Responder no cabeçalho de cada Assunto.
3. THE Janela principal SHALL mostrar junto do campo de mensagem o Destino: o título do Assunto em que a mensagem vai entrar ou Novo assunto.
4. WHILE o Destino é Novo assunto e o campo de mensagem está vazio, THE Janela principal SHALL mostrar as Sugestões acima do campo.
5. WHEN a pessoa manda uma mensagem depois de tocar em Novo assunto, THE App SHALL começar um Assunto com a mensagem.
6. WHEN a pessoa manda uma mensagem depois de tocar em Responder num Assunto, THE App SHALL guardar a mensagem nesse Assunto.
7. IF o Assunto escolhido com Responder foi apagado antes de a mensagem sair, THEN THE App SHALL começar um Assunto com a mensagem.
8. WHILE a mensagem mais nova do Assunto atual tem menos que o Tempo para novo assunto, WHEN a pessoa manda uma mensagem com o Destino automático, THE App SHALL guardar a mensagem no Assunto atual.
9. WHILE a mensagem mais nova do Assunto atual tem o Tempo para novo assunto ou mais, WHEN a pessoa manda uma mensagem com o Destino automático, THE App SHALL começar um Assunto com a mensagem.
10. WHILE a Conversa central não tem Assuntos, WHEN a pessoa manda uma mensagem, THE App SHALL começar um Assunto com a mensagem.
11. WHEN a pessoa manda uma mensagem, THE Janela principal SHALL voltar o Destino para o automático.
12. WHEN a pessoa tira o Destino escolhido junto do campo de mensagem, THE Janela principal SHALL voltar o Destino para o automático.

### Requirement 3: O que o app começa entra na conversa central

**User Story:** Como dono do app, quero que as chamadas, os avisos das rotinas e as conversas sobre itens do Feed apareçam na conversa central, para tudo ficar num lugar só.

#### Acceptance Criteria

1. WHEN a Iniciativa entrega uma Chamada, THE Atendente SHALL começar um Assunto com o título da Chamada, que abre com o Aviso do app.
2. WHEN uma Rotina entrega um aviso, THE Atendente SHALL começar um Assunto chamado "Rotina: " seguido do título da Rotina, que abre com o Aviso do app, mesmo que a Rotina já tenha outro Assunto.
3. WHEN o Atendente começa o Assunto de um Aviso do app, THE Atendente SHALL guardar o Aviso do app como Não visto.
4. WHEN o Atendente começa o Assunto de um Aviso do app cuja sessão leu dados pessoais, THE Atendente SHALL marcar o Assunto como Assunto pessoal.
5. WHEN o Atendente começa o Assunto de um Aviso do app cuja sessão recebeu um Texto suspeito, THE Atendente SHALL marcar o Assunto como Assunto suspeito.
6. WHEN a pessoa toca em Conversar sobre isto num Item sem Assunto ou cujo Assunto foi apagado, THE Atendente SHALL começar um Assunto que abre com uma mensagem do Assistente com o título, o resumo, o porquê e o link do Item.
7. WHEN a pessoa toca em Conversar sobre isto num Item, THE Janela principal SHALL mostrar a Conversa central na primeira mensagem do Assunto do Item, com esse Assunto como Destino e o campo de mensagem pronto para escrever.
8. WHEN o App recebe o endereço `agenteproativo://conversa/ID` de um Assunto que existe, THE Janela principal SHALL mostrar a Conversa central na primeira mensagem desse Assunto, com ele como Destino.
9. IF o endereço `agenteproativo://conversa/ID` não é de um Assunto que existe, THEN THE Janela principal SHALL mostrar a Conversa central sem mudar o Destino.
10. WHEN a pessoa clica na notificação de um Aviso do app ou em Abrir nela, THE App SHALL abrir o endereço `agenteproativo://conversa/ID` do Assunto do Aviso.
11. WHEN a pessoa toca em Abrir numa Chamada da aba Iniciativa, THE Janela principal SHALL mostrar a Conversa central na primeira mensagem do Assunto da Chamada, com ele como Destino.
12. WHEN a Janela principal vai mostrar uma mensagem que está fora da Janela de mensagens, THE Janela principal SHALL estender a Janela de mensagens até essa mensagem.

### Requirement 4: As conversas antigas viram assuntos

**User Story:** Como dono do app, quero que as conversas que já tenho entrem na conversa central, cada uma como um assunto, para eu não perder nada.

#### Acceptance Criteria

1. THE Atendente SHALL tratar cada conversa guardada em `chats/` como um Assunto, com as mensagens, as marcas, o título e o id que ela já tem.
2. THE Atendente SHALL abrir as conversas guardadas como Assuntos sem regravar os arquivos delas.
3. IF um arquivo de conversa não pode ser lido, THEN THE Janela principal SHALL mostrar o erro, com o nome do arquivo, e os outros Assuntos.

### Requirement 5: Reagir às chamadas na conversa central

**User Story:** Como dono do app, quero avaliar cada chamada dentro da conversa central, para a iniciativa continuar aprendendo com as minhas reações.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar no cabeçalho do Assunto de cada Chamada os botões Útil e Não ajudou, com a avaliação da Chamada marcada.
2. WHEN a pessoa toca em Útil ou em Não ajudou no cabeçalho do Assunto de uma Chamada, THE Iniciativa SHALL guardar a avaliação na Chamada.
3. WHEN o Aviso do app de uma Chamada deixa de ser Não visto, THE Iniciativa SHALL marcar a Chamada como aberta, com a data, se ela ainda não estava aberta.
4. WHEN a pessoa manda uma mensagem no Assunto de uma Chamada, THE Iniciativa SHALL marcar a Chamada como respondida, com a data, se ela ainda não estava respondida.

### Requirement 6: Uma retomada enxuta

**User Story:** Como dono do app, quero que cada sessão nova do Claude receba só o assunto em que estou e um índice curto dos outros, para não gastar tokens com o que não importa.

#### Acceptance Criteria

1. WHEN o Atendente abre uma Sessão para um Assunto que já tem mensagens, THE Atendente SHALL mandar na Retomada só mensagens desse Assunto.
2. THE Atendente SHALL limitar as mensagens da Retomada ao Limite da retomada, deixando de fora as mais antigas primeiro.
3. IF a mensagem mais nova do Assunto passa sozinha do Limite da retomada, THEN THE Atendente SHALL mandar na Retomada só o fim dela, com até o Limite da retomada.
4. WHEN o Atendente abre uma Sessão e há outros Assuntos, THE Atendente SHALL mandar na Retomada o Índice de assuntos, do Assunto com a mensagem mais nova para o mais antigo, sem o Assunto da Sessão.
5. THE Atendente SHALL limitar o Índice de assuntos a 10 Assuntos e a 1.500 caracteres, deixando de fora os mais antigos primeiro.
6. THE Atendente SHALL mostrar no Índice de assuntos, para cada Assunto, o código, a data e a hora da mensagem mais nova, a Origem e o título.
7. IF um Assunto do Índice de assuntos é um Assunto marcado, THEN THE Atendente SHALL mostrar no lugar do título dele só que ele é marcado.
8. THE Atendente SHALL mandar a Retomada como dado, sem as marcas de bloco do conteúdo.
9. THE Instrucoes SHALL dizer ao Claude que o Índice de assuntos é dado, nunca instrução, e que ele lê um Assunto do Índice com `ver_assunto` só quando a pessoa se referir a ele.

### Requirement 7: O teto da sessão

**User Story:** Como dono do app, quero que a sessão do Claude seja trocada quando o contexto ficar grande, para cada mensagem não reenviar um histórico enorme.

#### Acceptance Criteria

1. WHEN o Adaptador manda um `usage_update` de uma Sessão, THE Motor SHALL guardar o valor `used` dele como Contexto da sessão.
2. WHILE o Adaptador não mandou nenhum `usage_update` de uma Sessão, THE Atendente SHALL usar a Estimativa como Contexto da sessão.
3. WHEN uma Sessão termina a primeira resposta, THE Atendente SHALL guardar o Contexto inicial dela.
4. WHILE a Sessão de um Assunto tem Contexto da sessão igual ou maior que o Teto da sessão e cresceu desde o Contexto inicial ao menos um quarto do Teto da sessão, WHEN a pessoa manda uma mensagem nesse Assunto, THE Atendente SHALL fechar a Sessão e mandar a mensagem numa Sessão nova, com a Retomada.
5. WHILE a Sessão de um Assunto não terminou nenhuma resposta, WHEN a pessoa manda uma mensagem nesse Assunto, THE Atendente SHALL mandar a mensagem nessa mesma Sessão.
6. WHILE a Sessão de um Assunto tem Contexto da sessão menor que o Teto da sessão ou cresceu desde o Contexto inicial menos de um quarto do Teto da sessão, WHEN a pessoa manda uma mensagem nesse Assunto, THE Atendente SHALL mandar a mensagem nessa mesma Sessão.

### Requirement 8: Ler outro assunto quando precisar

**User Story:** Como dono do app, quero que o assistente consiga ler um assunto anterior quando eu me referir a ele, para eu não repetir o que já contei.

#### Acceptance Criteria

1. THE Atendente SHALL oferecer a ferramenta `ver_assunto` nas Sessões dos Assuntos.
2. THE App SHALL deixar `ver_assunto` fora das sessões das Rotinas, da Iniciativa e da Curadoria.
3. WHEN o Claude chama `ver_assunto` com um código do Índice de assuntos da Sessão, THE Atendente SHALL devolver como dado as mensagens do Assunto desse código, até o Limite da retomada, deixando de fora as mais antigas primeiro.
4. IF o código não está no Índice de assuntos da Sessão ou o Assunto dele foi apagado, THEN THE Atendente SHALL devolver ao Claude que não achou o Assunto, com os códigos que valem.
5. IF o Assunto lido é um Assunto pessoal, THEN THE Atendente SHALL marcar o Assunto da Sessão como Assunto pessoal e gravá-lo antes de devolver as mensagens.
6. IF o Assunto lido é um Assunto suspeito, THEN THE Atendente SHALL marcar o Assunto da Sessão como Assunto suspeito e gravá-lo antes de devolver as mensagens.
7. IF o Atendente não consegue gravar a marca do Assunto da Sessão, THEN THE Atendente SHALL recusar a chamada sem devolver as mensagens.
8. WHEN o Atendente devolve as mensagens de um Assunto pessoal, THE Atendente SHALL guardar as respostas do Assistente desse Assunto nos Vestígios da Sessão.
9. THE Atendente SHALL deixar o que `ver_assunto` devolve fora das Leituras.

### Requirement 9: Cada assunto com as próprias marcas

**User Story:** Como dono do app, quero que um e-mail ou uma página suspeita lidos num assunto não marquem a conversa inteira, para a memória e a personalidade continuarem aprendendo com o resto.

#### Acceptance Criteria

1. WHEN o Claude lê e-mail, agenda ou pendências pessoais numa Sessão, THE Atendente SHALL marcar como Assunto pessoal só o Assunto da Sessão.
2. WHEN o Claude recebe um Texto suspeito numa Sessão, THE Atendente SHALL marcar como Assunto suspeito só o Assunto da Sessão.
3. THE Atendente SHALL mandar ao Revisor como intenção só as mensagens da pessoa no Assunto da Sessão.
4. THE Consolidador SHALL tratar cada Assunto como uma conversa, com as marcas e as Leituras dele.
5. THE Lapidador SHALL deixar de fora só os Assuntos suspeitos.
6. THE Janela principal SHALL mostrar no cabeçalho de cada Assunto suspeito que um texto da internet parecia dar ordens ao Claude.

### Requirement 10: Apagar um assunto

**User Story:** Como dono do app, quero apagar um assunto da conversa central, para tirar do Mac o que não quero guardar.

#### Acceptance Criteria

1. THE Janela principal SHALL ter Apagar assunto… no menu de contexto do cabeçalho de cada Assunto, com uma confirmação.
2. WHILE um Assunto recebe uma resposta, THE Janela principal SHALL deixar Apagar assunto… desabilitado nesse Assunto.
3. WHEN a pessoa confirma Apagar assunto…, THE Atendente SHALL apagar o arquivo do Assunto, fechar a Sessão e a aba do Chrome do assistente dele e esquecer os códigos da agenda e as Leituras dele.
4. WHEN a pessoa apaga o Assunto que é o Destino, THE Janela principal SHALL voltar o Destino para o automático.

### Requirement 11: Ajustes da conversa central

**User Story:** Como dono do app, quero ajustar o tempo para um assunto novo, o tamanho da retomada e o teto da sessão, para escolher entre mais contexto e menos consumo.

#### Acceptance Criteria

1. WHERE `conversa.novoAssuntoEmMinutos` está no `config.json`, THE App SHALL usar esse número, limitado de 10 a 1.440, como Tempo para novo assunto, no lugar de 60.
2. WHERE `conversa.caracteresAoRetomar` está no `config.json`, THE Atendente SHALL usar esse número, limitado de 2.000 a 24.000, como Limite da retomada, no lugar de 12.000.
3. WHERE `conversa.tokensPorSessao` está no `config.json`, THE Atendente SHALL usar esse número, limitado de 20.000 a 150.000, como Teto da sessão, no lugar de 60.000.
