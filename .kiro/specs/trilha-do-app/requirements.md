# Requirements Document

## Introduction

Hoje o App guarda pedaços do que faz em lugares diferentes: o histórico do Agente em `estado.json`, as conversas em `chats/`, as mudanças da memória no Histórico, as Exposições das Lições e, nos arquivos `*.log`, só a saída de erro dos processos. Não há um lugar onde dê para ver, numa ordem só, o que entrou em cada modelo, o que ele devolveu, que ferramentas usou e por que o App decidiu o que decidiu.

Esta especificação cria a Trilha: o log do App. Ela grava, num arquivo por dia, neste Mac:

| O quê | De onde |
| --- | --- |
| O que entra e sai dos modelos | Sessões do Claude e do Codex, chamadas ao Gemini e aos modelos da Apple |
| Cada ferramenta | Ferramentas nativas (`Bash`, `Read`, `Edit`…) e do App, com entrada, saída, situação e duração |
| Cada permissão | O pedido do Adaptador ou do Codex e a resposta do App |
| Cada decisão | Triagem, autonomia e publicação do Agente, o caminho do Porteiro, a escolha de modelo, o Assunto, o Teto da sessão, Rotinas, Iniciativa, Feed, Planos, Acompanhamentos, Navegador e Guarda de lições |
| O que a pessoa faz | Mensagens, respostas aos Pedidos de permissão, ações nos Cartões e reações |
| O que sai para a internet | Páginas, API do GitHub, git e Gmail, só com o que identifica cada pedido |
| O próprio App | Abertura, montagem, processos, falhas e notificações |

A Trilha nasce no Nível Resumo: grava o que aconteceu, quando, quanto tempo levou e por quê, sem os textos inteiros. No Nível Completa, grava também o Conteúdo: os pedidos, as respostas, o pensamento, a entrada e a saída das ferramentas e as mensagens. Em qualquer Nível, os segredos saem ocultados, e senhas, chaves, a imagem e o título das janelas nunca entram. A pasta fica dentro das Pastas protegidas e guarda 7 dias, até 500 MB.

Para ler, há a Janela da Trilha, com os Fios do dia, filtros, busca e o detalhe de cada Passo, e o Comando trilha, que segue a Trilha ao vivo e mostra tudo de um Assunto, tarefa, Sessão ou Turno. Para depuração profunda, o Rastro do protocolo, ligado só pelo `config.json`, guarda cada mensagem JSON-RPC trocada com o Adaptador e o Codex.

O que não muda: o histórico do Agente, o Histórico da memória, as Exposições e os `*.log` dos processos continuam como estão. A Trilha não muda nenhuma decisão do App: ela só grava.

Fica de fora: os comandos `memoria` e `diagnostico` e o servidor `memoria mcp`, que rodam em outros processos; o tráfego com o Chrome do assistente; mandar a Trilha para fora do Mac ou para o Console do macOS; gravar cada mudança nos Ajustes, além do retrato da montagem; e refazer uma Sessão a partir da Trilha.

A especificação parte do código depois da spec `ferramentas-de-raciocinio`.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Painel**: o componente do App que monta os outros e liga a interface a eles.
- **Pasta do App**: `~/Library/Application Support/AgenteProativo`, ou a pasta de `AGENTE_PASTA` quando essa variável existe.
- **Pastas protegidas**: as pastas que o Claude, o Codex e os comandos do assistente não leem nem gravam. A Pasta do App é uma delas.
- **config.json**: o arquivo de ajustes opcional da Pasta do App.
- **Ajustes › Geral**: a aba Geral da janela Ajustes do App.
- **Guia**: os documentos de `docs/guia`.
- **Ocultação de segredos**: a troca, por `[segredo]`, do que parece credencial num texto (`Segredos.ocultar`).
- **Trilha**: o log do App: o componente que recebe os Passos e os grava nos arquivos `trilha/AAAA-MM-DD.jsonl` da Pasta do App.
- **Passo**: uma linha da Trilha: algo que aconteceu no App, com Tipo do Passo, Rastro, Descrição, Campos, duração, marca de falha e Conteúdo.
- **Tipo do Passo**: o que o Passo conta, como `modelo.pedido`, `ferramenta.fim` ou `decisao`.
- **Categoria do Passo**: o grupo do Tipo do Passo: Modelos, Ferramentas, Decisões, Trabalho, Pessoa, Internet e GitHub, ou App.
- **Descrição**: a frase de uma linha que diz o que o Passo conta.
- **Campos**: os dados curtos de um Passo, como o nome da ferramenta, o modelo, o veredito ou o motivo.
- **Conteúdo**: os textos inteiros de um Passo: o pedido, a resposta, o pensamento, as instruções de sistema, a entrada e a saída de uma ferramenta, uma mensagem, o corpo de um pedido ou de uma resposta.
- **Nível da Trilha**: quanto a Trilha grava: Desligada (nada), Resumo (os Passos sem o Conteúdo) ou Completa (os Passos com o Conteúdo).
- **Rastro**: o que liga um Passo ao trabalho em que ele aconteceu: a Origem, o Assunto, a tarefa, o Plano, a Rotina, a Sessão, o Turno, a chamada de ferramenta, o motor e quem fez.
- **Origem**: o trabalho de onde veio um Passo: conversa, tarefa, subagente, rotina, acompanhamento, iniciativa, feed, delegação, plano, consolidador, lapidador, vigia, índice, tela, avulso ou app.
- **Sessão**: uma conversa do App com o Claude, pelo Adaptador, ou com o Codex.
- **Turno**: um pedido a uma Sessão e tudo o que acontece até a resposta dele terminar.
- **Ponto de decisão**: o nome do lugar do App onde uma escolha foi feita, gravado no Passo `decisao`, como `triagem`, `porteiro` ou `roteador`.
- **Fio**: os Passos de um mesmo dia que dividem a mesma chave: o Assunto; sem ele, a tarefa; sem ela, o Plano; sem ele, a Rotina; sem nenhum, a Origem.
- **Rastro do protocolo**: a cópia opcional de cada mensagem JSON-RPC trocada com o Adaptador e o Codex, nos arquivos `trilha/protocolo/AAAA-MM-DD.jsonl`.
- **Janela da Trilha**: a janela do App que mostra a Trilha.
- **Comando trilha**: o programa `trilha` da linha de comando, rodado por `scripts/trilha.sh`.
- **Adaptador**: o `claude-agent-acp`, o programa por onde o App fala com o Claude.
- **Processo do Adaptador**: cada cópia do Adaptador que o App abre: a das conversas, a das tarefas, a do assistente e a da personalidade.
- **Motor do Claude**: o componente do App que abre Sessões do Claude pelo Adaptador e conversa com elas (`MotorACP`).
- **Motor do Codex**: o componente do App que abre Sessões do Codex para pesquisar na internet e para os Subagentes do GPT (`MotorCodex`).
- **Ferramenta nativa**: uma ferramenta do Claude Code ou do Codex, como `Bash`, `Read` ou `Edit`.
- **Ferramenta do App**: uma ferramenta que o App entrega a uma Sessão, como `buscar_memoria` ou `abrir_pagina`.
- **Cliente do Gemini**: o componente do App que manda pedidos à Decisions API do Gemini para o Revisor e para o Decisor de modelo.
- **Revisor**: o componente que confere, pelo Gemini, se uma ação é segura, se a pessoa pediu uma Rotina e se um texto da internet dá ordens a um assistente.
- **Decisor de modelo**: o componente que opina, pelo Gemini, sobre o modelo de uma subtarefa.
- **Triador da Apple**: o componente que tria Eventos com o modelo da Apple neste Mac.
- **Aprendiz da Apple**: o componente que tira das falas da pessoa, com o modelo da Apple, o que ela contou sobre ela.
- **Diário da tela**: o que o App lembra da tela da pessoa, em `conhecimento/tela.json`.
- **Olho da tela**: o componente que descreve a janela da frente com o modelo da Apple, para o Diário da tela.
- **Agente**: o componente do App que tria Eventos, faz tarefas nos repositórios marcados e abre PRs em rascunho.
- **Evento**: algo que chegou ao Agente: um CI que falhou, uma issue, uma dependência vulnerável ou um pedido da pessoa.
- **Política de autonomia**: as regras em código que dizem se o Agente faz uma ação sozinho, nunca ou só perguntando.
- **Equipe**: o componente que divide uma tarefa do Agente em subtarefas e as despacha a Subagentes.
- **Subagente**: uma Sessão que faz uma subtarefa de uma tarefa do Agente, com o modelo que o Roteador escolheu.
- **Roteador**: o componente que escolhe o modelo de cada subtarefa.
- **Porteiro**: o componente que decide cada ação do assistente no Mac: a política em código, os Moldes aprovados, o Revisor e, por fim, a pessoa.
- **Molde**: uma ação que a pessoa aprovou e que libera as parecidas.
- **Chrome do assistente**: a janela própria do Google Chrome que o assistente controla.
- **Login**: um site, um e-mail e uma senha guardados no Keychain para o Chrome do assistente.
- **Atendente**: o componente que guarda os Assuntos, abre as Sessões dos Assuntos e entrega as ferramentas a elas.
- **Conversa central**: a conversa única da janela principal, dividida em Assuntos.
- **Assunto**: uma parte da Conversa central, guardada como uma conversa em `chats/`.
- **Índice de assuntos**: a lista curta, com os códigos A1, A2…, dos outros Assuntos que a Sessão de um Assunto recebe.
- **Teto da sessão**: o tamanho de contexto a partir do qual o Atendente troca a Sessão de um Assunto.
- **Cartão**: um pedido de confirmação numa mensagem da Conversa central, como o de uma tarefa, uma Rotina, um Plano, uma Delegação ou uma Hipótese.
- **Pedido de permissão**: o cartão em que a pessoa aprova ou recusa uma ação.
- **Fila de aprovações**: o componente que guarda os Pedidos de permissão até a resposta ou o prazo.
- **Pendência**: algo que termina: o que a pessoa deve, o que devem a ela, um prazo ou uma revisão.
- **Hipótese**: uma suspeita ainda não comprovada, guardada pelo assistente.
- **Iniciativa**: o componente que roda os Momentos e a Chamada livre.
- **Momento**: o Resumo da manhã, a Preparação de reunião, o Fechamento do dia ou a Revisão da semana.
- **Chamada livre**: a Sessão da Iniciativa que olha o que chegou e só chama a pessoa quando preparou algo.
- **Agendador**: o componente que guarda as Rotinas e decide quando cada uma roda.
- **Rotina**: um lembrete, um alerta, uma pesquisa agendada ou um Acompanhamento.
- **Acompanhador**: o componente que verifica os Acompanhamentos em código.
- **Acompanhamento**: uma Rotina que confere uma fonte (PR, release, feed, página, preço, e-mail ou reunião) sem gastar o plano.
- **Feed**: a lista de notícias, achados e promoções que o assistente monta.
- **Item do Feed**: uma notícia, um achado ou uma promoção do Feed.
- **Curador**: o componente que monta o Feed numa Sessão do Claude.
- **Curadoria**: a Sessão que procura Itens do Feed e o componente que confere em código cada Item proposto.
- **Especialista**: um perfil de especialista de Ajustes › Especialistas.
- **Delegação**: uma análise de um Especialista, feita por um Pesquisador e um Conferente, cada um numa Sessão.
- **Divergência**: um ponto em que o Conferente discorda do Pesquisador.
- **Delegador**: o componente que roda as Delegações.
- **Plano**: um objetivo com Etapas por repositório.
- **Etapa**: uma parte de um Plano, com critérios de aceite.
- **Condutor**: o componente que verifica as Etapas dos Planos e as entrega ao Agente.
- **Consolidador**: o componente que atualiza o `MEMORIA.md` com as conversas.
- **Lapidador**: o componente que ajusta o `SOUL.md`.
- **Vigia**: o componente que confere e-mails, agenda e GitHub para as Pendências.
- **Índice**: o índice de busca do conhecimento local, neste Mac.
- **Indexador**: o componente que atualiza o Índice.
- **Navegador**: o componente que abre páginas e faz pesquisas para o Claude, com as travas em código e o Revisor.
- **Leitor de páginas**: o componente que baixa páginas da internet, sem cookies nem login.
- **Cliente do GitHub**: o componente que fala com a API do GitHub.
- **Oficina**: o componente que prepara a cópia do repositório de uma tarefa, roda o git e publica o PR.
- **Lição**: uma orientação guardada na Memória de projeto de um repositório.
- **Gatilho**: a regra de uma Lição que a faz aparecer quando uma Ferramenta do App é chamada.
- **Guarda de lições**: o componente que pode responder no lugar de uma Ferramenta do App com a orientação de uma Lição.

## Requirements

### Requirement 1: Uma Trilha no Mac, uma linha por Passo

**User Story:** Como dono do app, quero que tudo o que o app faz fique gravado num lugar só deste Mac, para investigar depois o que aconteceu sem depender da memória nem de um print.

#### Acceptance Criteria

1. THE Trilha SHALL gravar cada Passo como uma linha JSON no arquivo `trilha/AAAA-MM-DD.jsonl` da Pasta do App, pelo dia, no fuso do Mac, em que o Passo aconteceu.
2. THE Trilha SHALL gravar em cada Passo o identificador, a data e a hora com milissegundos, a ordem de chegada, o Tipo do Passo, o Rastro, a Descrição, os Campos, a duração quando há, a marca de falha e o Conteúdo.
3. THE Trilha SHALL criar a pasta `trilha` com permissão 0700 e cada arquivo dela com permissão 0600.
4. THE Trilha SHALL receber um Passo e devolver o controle a quem o entregou sem esperar a gravação no disco.
5. THE Trilha SHALL gravar os Passos na ordem em que os recebeu, com a ordem de chegada crescente dentro de cada abertura do App.
6. IF o arquivo do dia some do disco enquanto o App está aberto, THEN THE Trilha SHALL criar o arquivo de novo e seguir gravando nele.
7. IF a última linha de um arquivo da Trilha ficou incompleta, THEN THE Trilha SHALL gravar o próximo Passo numa linha nova, sem juntá-lo à linha incompleta.
8. IF gravar um Passo falha, THEN THE Trilha SHALL guardar o motivo da falha.
9. IF gravar um Passo falha, THEN THE Trilha SHALL seguir recebendo e gravando os Passos seguintes.
10. WHILE há 10.000 Passos esperando gravação, THE Trilha SHALL deixar de fora os Passos que chegarem.
11. WHEN a Trilha deixa um Passo de fora, THE Trilha SHALL somar um à conta dos Passos deixados de fora.
12. WHEN a Trilha grava o primeiro Passo depois de deixar Passos de fora, THE Trilha SHALL gravar antes dele um Passo `trilha.perdas` com quantos ficaram de fora.
13. WHEN o App vai fechar, THE Painel SHALL esperar até 2 segundos a Trilha gravar os Passos que estão esperando.
14. WHILE houve falha de gravação ou Passo deixado de fora desde que o App abriu, THE App SHALL mostrar na seção Trilha de Ajustes › Geral a última falha e quantos Passos ficaram de fora.

### Requirement 2: Os Níveis da Trilha

**User Story:** Como dono do app, quero escolher quanto a Trilha grava, para guardar só o resumo no dia a dia e os textos inteiros quando eu for investigar.

#### Acceptance Criteria

1. WHERE o `config.json` não tem `trilha.nivel`, THE Trilha SHALL usar o Nível Resumo.
2. WHILE o Nível da Trilha é Desligada, THE Trilha SHALL deixar de gravar Passos.
3. WHILE o Nível da Trilha é Resumo, THE Trilha SHALL gravar os Passos sem o Conteúdo.
4. WHILE o Nível da Trilha é Completa, THE Trilha SHALL gravar os Passos com o Conteúdo.
5. THE App SHALL mostrar na seção Trilha de Ajustes › Geral a escolha entre Desligada, Resumo e Completa, com o que cada Nível grava.
6. WHEN a pessoa escolhe um Nível em Ajustes › Geral, THE App SHALL gravar a escolha em `trilha.nivel` no `config.json`, sem mudar os outros campos do arquivo.
7. WHEN o Nível da Trilha muda, THE Trilha SHALL aplicar o Nível novo a todo Passo recebido depois da mudança, sem reabrir o App.
8. IF o `config.json` tem em `trilha.nivel` um valor que não é um Nível da Trilha, THEN THE App SHALL usar o Nível Resumo e dizer na seção Trilha de Ajustes › Geral que o valor não vale.
9. THE App SHALL mostrar na seção Trilha de Ajustes › Geral os botões Abrir a Trilha, Mostrar no Finder e Apagar a Trilha….

### Requirement 3: O que nunca entra na Trilha

**User Story:** Como dono do app, quero que a Trilha nunca guarde senhas, chaves nem o que o app promete não guardar, para ela não virar o arquivo mais perigoso do meu Mac.

#### Acceptance Criteria

1. THE Trilha SHALL passar a Descrição, cada Campo e cada texto do Conteúdo pela Ocultação de segredos antes de gravar o Passo.
2. THE App SHALL deixar fora da Trilha o token do GitHub, a chave do Gemini, as senhas dos Logins, os cabeçalhos dos pedidos HTTP e as variáveis de ambiente dos processos que ele abre.
3. THE App SHALL deixar fora da Trilha as mensagens trocadas com o Chrome do assistente.
4. THE Trilha SHALL gravar a Descrição numa linha só, com até 300 caracteres.
5. THE Trilha SHALL cortar cada Campo em 2.000 caracteres.
6. THE Trilha SHALL cortar cada texto do Conteúdo em 100.000 caracteres.
7. WHEN a Trilha corta um Campo ou um texto do Conteúdo, THE Trilha SHALL guardar no Passo quantos caracteres ficaram de fora dele.
8. THE App SHALL manter a pasta `trilha` dentro das Pastas protegidas.
9. THE App SHALL deixar a Trilha fora do Índice e de tudo o que vai para o Claude, o Codex e o Gemini.

### Requirement 4: Quanto tempo e quanto espaço

**User Story:** Como dono do app, quero que a Trilha se limpe sozinha, para ela não encher o disco nem guardar o meu dia por meses.

#### Acceptance Criteria

1. WHERE o `config.json` não tem `trilha.dias`, THE Trilha SHALL guardar os arquivos da Trilha e do Rastro do protocolo dos últimos 7 dias, contando hoje.
2. WHERE o `config.json` tem `trilha.dias`, THE Trilha SHALL guardar os arquivos desse número de dias, levado ao limite mais próximo entre 1 e 30.
3. WHERE o `config.json` não tem `trilha.maximoEmMB`, THE Trilha SHALL usar o limite de 500 MB para a soma dos arquivos da Trilha e do Rastro do protocolo.
4. WHERE o `config.json` tem `trilha.maximoEmMB`, THE Trilha SHALL usar esse limite, levado ao mais próximo entre 50 e 5.000 MB.
5. WHEN o App abre, o dia vira ou a Trilha grava mais 10 MB desde a última limpeza, THE Trilha SHALL apagar os arquivos dos dias fora do prazo.
6. WHILE a soma dos arquivos passa do limite, WHEN o App abre, o dia vira ou a Trilha grava mais 10 MB desde a última limpeza, THE Trilha SHALL apagar os arquivos do dia mais antigo, um dia de cada vez, até a soma caber no limite.
7. THE Trilha SHALL manter os arquivos de hoje ao apagar por prazo ou por limite.
8. IF os arquivos de hoje, sozinhos, passam do limite, THEN THE Trilha SHALL gravar o resto do dia sem o Conteúdo.
9. IF os arquivos de hoje, sozinhos, passam do limite, THEN THE Trilha SHALL gravar um Passo `trilha.cheia` uma vez nesse dia.
10. THE App SHALL mostrar na seção Trilha de Ajustes › Geral o prazo, o limite e quanto a Trilha ocupa.

### Requirement 5: Apagar a Trilha ou um Assunto

**User Story:** Como dono do app, quero apagar a Trilha inteira ou o que for de um Assunto, para o que eu apago no app não continuar guardado nela.

#### Acceptance Criteria

1. WHEN a pessoa confirma Apagar a Trilha em Ajustes › Geral ou na Janela da Trilha, THE Trilha SHALL apagar todos os arquivos da Trilha e do Rastro do protocolo, inclusive os Passos que esperavam gravação.
2. WHEN a Trilha termina de apagar tudo, THE Trilha SHALL gravar um Passo `trilha.apagada` como o primeiro do arquivo de hoje.
3. WHEN a pessoa apaga um Assunto, THE Trilha SHALL tirar de todos os arquivos guardados os Passos que têm esse Assunto no Rastro e manter os outros na mesma ordem.
4. WHEN a pessoa apaga um Assunto, THE Trilha SHALL tirar do Rastro do protocolo as mensagens das Sessões desse Assunto.
5. WHEN a pessoa apaga um Assunto, THE Trilha SHALL deixar de gravar os Passos com esse Assunto no Rastro, inclusive os que esperavam gravação e os que chegarem depois.
6. IF apagar ou reescrever um arquivo da Trilha falha, THEN THE Trilha SHALL manter o arquivo como estava e mostrar o motivo na seção Trilha de Ajustes › Geral.

### Requirement 6: O Rastro de cada Passo

**User Story:** Como dono do app, quero seguir o fio de uma conversa, tarefa ou rotina, para ver numa ordem só o que entrou, o que o modelo fez e o que o app decidiu.

#### Acceptance Criteria

1. THE Trilha SHALL gravar em cada Passo a Origem e, quando existem, o Assunto, a tarefa, o Plano, a Rotina, a Sessão, o Turno, a chamada de ferramenta, o motor (Claude, Codex, Gemini ou Apple) e quem fez.
2. THE App SHALL dar o mesmo Turno a todos os Passos de um Turno, do pedido ou da mensagem que o começa até o fim dele.
3. WHEN o Adaptador ou o Codex pede uma permissão ou chama uma Ferramenta do App, THE App SHALL gravar os Passos dessa chamada, e os dos componentes que ela aciona, com o Rastro da Sessão e do Turno que pediram.
4. WHILE um Subagente trabalha, THE App SHALL gravar os Passos dele com a Origem subagente, a tarefa do Agente e o rótulo do Subagente.
5. WHILE uma Delegação roda, THE App SHALL gravar os Passos dela com a Origem delegação e o papel da Sessão, Pesquisador ou Conferente.
6. IF um componente entrega um Passo sem Rastro, THEN THE Trilha SHALL usar o Rastro do trabalho em que o componente está ou, sem nenhum, a Origem app.

### Requirement 7: As Sessões do Claude

**User Story:** Como dono do app, quero ver tudo o que cada Sessão do Claude recebeu e devolveu, para entender por que ele respondeu ou agiu daquele jeito.

#### Acceptance Criteria

1. WHEN o Motor do Claude abre uma Sessão, THE Motor do Claude SHALL entregar à Trilha um Passo `sessao.aberta` com o Processo do Adaptador, o modelo, o esforço, as Ferramentas nativas, as Ferramentas do App, o sandbox, os domínios liberados e, no Conteúdo, as instruções de sistema, quando a Sessão tem.
2. WHEN o Motor do Claude manda um pedido a uma Sessão, THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.pedido` com o tamanho do pedido e, no Conteúdo, o texto inteiro do pedido.
3. WHEN uma chamada de ferramenta começa ou o Turno termina depois de chegar texto da resposta, THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.texto` com o tamanho e, no Conteúdo, o texto que chegou desde o `modelo.texto` anterior do mesmo Turno.
4. WHEN uma chamada de ferramenta começa ou o Turno termina depois de chegar pensamento do Claude, THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.pensamento` com o tamanho e, no Conteúdo, o pensamento que chegou desde o `modelo.pensamento` anterior do mesmo Turno.
5. WHEN o Adaptador manda o plano de uma Sessão, THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.plano` com cada entrada do plano e a situação dela.
6. WHEN um Turno termina, THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.fim` com o motivo do fim, a duração, os caracteres de texto e de pensamento, quantas ferramentas foram chamadas e o último uso do contexto que o Adaptador informou.
7. IF um Turno termina com erro do Adaptador, THEN THE Motor do Claude SHALL entregar à Trilha um Passo `modelo.falha` com o código, a mensagem do Adaptador e o erro que o App passou adiante.
8. WHEN um Turno termina depois de o Adaptador mandar avisos de Sessão que não viram outro Passo, THE Motor do Claude SHALL entregar à Trilha um Passo `adaptador.aviso` por tipo de aviso, com o tipo e quantas vezes ele chegou no Turno.
9. WHEN uma Sessão fecha, THE Motor do Claude SHALL entregar à Trilha um Passo `sessao.fechada` com a duração da Sessão e quantos Turnos ela teve.
10. IF o Processo do Adaptador encerra com Sessões abertas, THEN THE Motor do Claude SHALL entregar à Trilha um Passo `sessao.perdida` para cada uma delas.
11. IF a conferência da conta ou do uso do plano impede uma Sessão, THEN THE Motor do Claude SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `cota`, o motivo e, quando se sabe, até quando o plano fica no teto.

### Requirement 8: As ferramentas

**User Story:** Como dono do app, quero ver cada ferramenta que o modelo chamou, com o que ele mandou e o que voltou, para saber o que de fato aconteceu no meu Mac e nos repositórios.

#### Acceptance Criteria

1. WHEN uma chamada de ferramenta começa numa Sessão do Claude, THE Motor do Claude SHALL entregar à Trilha um Passo `ferramenta.inicio` com o identificador da chamada, o nome curto, se é Ferramenta nativa ou do App, o tipo que o Adaptador informou e o título.
2. WHEN uma chamada de ferramenta termina numa Sessão do Claude, THE Motor do Claude SHALL entregar à Trilha um Passo `ferramenta.fim` com o identificador da chamada, o nome, a situação (concluída ou falhou), a duração e, no Conteúdo, a entrada e a saída da ferramenta.
3. IF um Turno termina com chamadas de ferramenta sem fim, THEN THE Motor do Claude SHALL entregar à Trilha um Passo `ferramenta.fim` com a situação interrompida para cada uma delas.
4. THE Motor do Claude SHALL entregar um só `ferramenta.inicio` e um só `ferramenta.fim` por chamada de ferramenta, mesmo quando o Adaptador manda várias atualizações da mesma chamada.
5. WHEN a Guarda de lições responde no lugar de uma Ferramenta do App, THE Guarda de lições SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `guarda`, a ferramenta, a Lição, o modo do Gatilho e, no Conteúdo, a orientação entregue ao modelo.

### Requirement 9: As permissões pedidas pelos motores

**User Story:** Como dono do app, quero ver cada permissão que o Claude ou o Codex pediu e a resposta que o app deu, para conferir que nada passou sem a política.

#### Acceptance Criteria

1. WHEN o Adaptador pede permissão para uma ferramenta, THE Motor do Claude SHALL entregar à Trilha um Passo `ferramenta.permissao` com o identificador da chamada, a ferramenta, a ação como o App a entendeu, quem decidiu (a Ferramenta do App liberada, quem autoriza a Sessão ou ninguém), a resposta dada ao Adaptador e quanto tempo a decisão levou.
2. IF o pedido de permissão do Adaptador não traz a opção de permitir ou de recusar uma vez, THEN THE Motor do Claude SHALL entregar à Trilha um Passo `ferramenta.permissao` com a resposta cancelada e as opções que vieram.
3. WHEN o Codex pede aprovação de um comando ou de uma mudança de arquivo, THE Motor do Codex SHALL entregar à Trilha um Passo `ferramenta.permissao` com as ações como o App as entendeu, a resposta dada ao Codex e quanto tempo a decisão levou.

### Requirement 10: As Sessões do Codex

**User Story:** Como dono do app, quero ver as pesquisas e o trabalho dos Subagentes do GPT como vejo os do Claude, para comparar o que cada um fez.

#### Acceptance Criteria

1. WHEN o Motor do Codex começa um Turno, THE Motor do Codex SHALL entregar à Trilha um Passo `modelo.pedido` com o uso (pesquisa ou Subagente), o modelo, o perfil do sandbox, o tamanho do pedido e, no Conteúdo, o texto do pedido.
2. WHEN o Codex termina uma mensagem, THE Motor do Codex SHALL entregar à Trilha um Passo `modelo.texto` com o tamanho e, no Conteúdo, o texto.
3. WHEN o Codex termina um raciocínio, THE Motor do Codex SHALL entregar à Trilha um Passo `modelo.pensamento` com o tamanho e, no Conteúdo, o resumo do raciocínio.
4. WHEN o Codex começa um comando, uma mudança de arquivo ou uma busca na internet, THE Motor do Codex SHALL entregar à Trilha um Passo `ferramenta.inicio` com o identificador do item, o tipo e o comando, os arquivos ou a consulta.
5. WHEN o Codex termina um comando, uma mudança de arquivo ou uma busca na internet, THE Motor do Codex SHALL entregar à Trilha um Passo `ferramenta.fim` com a situação, o código de saída quando há, a duração e, no Conteúdo, a saída do comando, as mudanças ou os resultados da busca.
6. WHEN um Turno do Codex termina, THE Motor do Codex SHALL entregar à Trilha um Passo `modelo.fim` com a situação, a duração e, quando o Codex informa, o uso de tokens.
7. IF um Turno do Codex termina com erro, THEN THE Motor do Codex SHALL entregar à Trilha um Passo `modelo.falha` com o tipo do erro e a mensagem.

### Requirement 11: O Gemini

**User Story:** Como dono do app, quero ver o que foi ao Gemini e o que ele respondeu, para entender cada veredito do Revisor e cada escolha de modelo.

#### Acceptance Criteria

1. WHEN o Cliente do Gemini recebe a resposta de um pedido, THE Cliente do Gemini SHALL entregar à Trilha um Passo `modelo.chamada` com o motor Gemini, o uso (o que o Revisor confere, ou o Decisor de modelo), o modelo, a situação HTTP, a duração e, no Conteúdo, o corpo do pedido e o da resposta.
2. IF um pedido ao Gemini falha, é bloqueado ou fica sem conexão, THEN THE Cliente do Gemini SHALL entregar à Trilha um Passo `modelo.chamada` com a marca de falha, o motivo, a duração e, no Conteúdo, o corpo do pedido.

### Requirement 12: Os modelos da Apple

**User Story:** Como dono do app, quero ver o que os modelos da Apple receberam e devolveram, para saber por que uma issue virou aviso ou por que um fato entrou no meu perfil.

#### Acceptance Criteria

1. WHEN o Triador da Apple tria um Evento, THE App SHALL entregar à Trilha um Passo `modelo.chamada` com o motor Apple, o uso triagem, a decisão, o motivo, a duração e, no Conteúdo, o título e o texto do Evento.
2. WHEN o Aprendiz da Apple lê uma fala, THE App SHALL entregar à Trilha um Passo `modelo.chamada` com o motor Apple, o uso aprendiz, quantos fatos ele tirou, a duração e, no Conteúdo, a fala e os fatos.
3. IF um modelo da Apple está indisponível ou falha, THEN THE App SHALL entregar à Trilha um Passo `modelo.chamada` com a marca de falha e o motivo.

### Requirement 13: O que a pessoa faz e o que o App mostra a ela

**User Story:** Como dono do app, quero ver na mesma linha do tempo o que eu pedi, aprovei e recusei, para saber o que foi decisão minha e o que foi do app.

#### Acceptance Criteria

1. WHEN a pessoa manda uma mensagem na Conversa central, THE Atendente SHALL entregar à Trilha um Passo `pessoa.mensagem` com o Assunto, o tamanho e, no Conteúdo, o texto com os segredos já ocultados.
2. WHEN a Fila de aprovações recebe um Pedido de permissão, THE Fila de aprovações SHALL entregar à Trilha um Passo `pessoa.pedido` com a ação, o motivo, a tarefa ou o Assunto, quem pediu, o tipo do Pedido de permissão e o prazo.
3. WHEN um Pedido de permissão recebe resposta ou o prazo dele acaba, THE Fila de aprovações SHALL entregar à Trilha um Passo `pessoa.resposta` com a ação, a resposta (aprovado, recusado ou sem resposta) e quanto tempo o Pedido de permissão esperou.
4. WHEN a pessoa confirma, descarta ou edita um Cartão, THE Atendente SHALL entregar à Trilha um Passo `pessoa.acao` com a ação, o Assunto e o identificador do que o Cartão muda.
5. WHEN a pessoa desfaz uma anotação, uma Rotina, uma Pendência ou uma Hipótese, THE Atendente SHALL entregar à Trilha um Passo `pessoa.acao` com o que foi desfeito e o Assunto.
6. WHEN a pessoa interrompe uma resposta, THE App SHALL entregar à Trilha um Passo `pessoa.acao` com a interrupção e o Assunto.
7. WHEN a pessoa responde a uma chamada da Iniciativa com Agora não, Útil ou Não ajudou, THE Iniciativa SHALL entregar à Trilha um Passo `pessoa.acao` com a reação e o Assunto.
8. WHEN a pessoa reage a um Item do Feed, abre um Item ou conversa sobre ele, THE App SHALL entregar à Trilha um Passo `pessoa.acao` com a reação e o Item.
9. WHEN a pessoa apaga um Assunto, THE Atendente SHALL entregar à Trilha um Passo `pessoa.acao` que diz que um Assunto foi apagado, sem o Assunto no Rastro e sem nada dele.
10. WHEN o App mostra uma notificação, THE App SHALL entregar à Trilha um Passo `pessoa.notificacao` com o título, a categoria e, no Conteúdo, o texto.

### Requirement 14: As decisões do Agente

**User Story:** Como dono do app, quero ver por que o Agente agiu, avisou ou ignorou cada Evento e o que ele fez em cada tarefa, para confiar nas travas sem ler o código.

#### Acceptance Criteria

1. WHEN o Agente decide o que fazer com um Evento, THE Agente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `triagem`, o repositório, o tipo, o título e o assunto do Evento, a decisão (ignorar, avisar ou agir), o motivo e a trava que decidiu (autor de fora, já na fila, tentativas esgotadas, Triador ou falha do Triador).
2. WHEN um ciclo do Agente termina com Eventos na fila e nenhuma tarefa começou, THE Agente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `fila`, quantos Eventos esperam e o motivo (pausa, adiado até uma data ou o limite de tarefas por dia).
3. WHEN o Agente começa uma tarefa, THE Agente SHALL entregar à Trilha um Passo `trabalho.inicio` com o Evento, a tentativa, o limite de tentativas e quantas Lições e lembranças do Índice a tarefa recebeu.
4. WHEN o Agente avalia uma ação de uma tarefa, THE Agente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `autonomia`, a ação, o veredito da Política de autonomia e o motivo dele, quantas aprovações a ação já tinha, a resposta da pessoa quando houve Pedido de permissão e se a ação foi permitida.
5. THE Agente SHALL gravar no Passo `decisao` de `autonomia` a mesma permissão que devolveu ao motor.
6. WHEN o Agente decide publicar ou não as mudanças de uma tarefa, THE Agente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `publicacao`, os arquivos alterados, o veredito e, quando publicou, o número e o endereço do PR.
7. WHEN uma tarefa do Agente termina, THE Agente SHALL entregar à Trilha um Passo `trabalho.fim` com a situação (publicado, sem mudança, falhou, adiado pelo plano, pausado ou retirado), o detalhe, o PR e a duração.
8. WHEN o Agente recebe um pedido para pôr um Evento na fila, retirar Eventos, pausar, retomar ou desfazer um PR, THE Agente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `controle`, o pedido e o efeito.

### Requirement 15: As decisões do Porteiro

**User Story:** Como dono do app, quero ver o caminho de cada ação do assistente no Mac, da política até a minha resposta, para saber quem liberou ou barrou cada uma.

#### Acceptance Criteria

1. WHEN o Porteiro decide uma ação, THE Porteiro SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `porteiro`, a ação, o caminho da decisão na ordem em que rodou (a política e o veredito dela, a desconfiança, o Molde aprovado, o endereço liberado, o Revisor e o Pedido de permissão), o motivo de cada etapa do caminho e se a ação foi liberada.
2. THE Porteiro SHALL entregar um só Passo `decisao` por ação decidida, com a liberação igual à que ele devolveu.
3. WHEN o Porteiro decide várias ações com um Pedido de permissão só, THE Porteiro SHALL dar o mesmo identificador de grupo aos Passos dessas ações.
4. IF a decisão do Porteiro é cancelada no meio, THEN THE Porteiro SHALL entregar à Trilha o Passo `decisao` com o caminho até o cancelamento e a ação recusada.
5. WHEN o Porteiro confere se a pessoa pediu uma Rotina, THE Porteiro SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `rotinaPedida`, o resultado do Revisor ou a falha dele e o motivo devolvido.
6. WHEN o Porteiro passa o Chrome do assistente à pessoa, THE Porteiro SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `chrome`, o site, o motivo e a resposta da pessoa.

### Requirement 16: A escolha de modelo e os Subagentes

**User Story:** Como dono do app, quero ver por que cada subtarefa foi para um modelo, para ajustar o corte de confiança e a lista de modelos com dados.

#### Acceptance Criteria

1. WHEN o Roteador escolhe o modelo de uma subtarefa, THE Roteador SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `roteador`, o papel e o resumo da subtarefa, os candidatos livres, o parecer do Decisor de modelo (modelo, confiança e dificuldade) ou a falha dele, o modelo escolhido e o motivo da escolha.
2. IF nenhum modelo está livre para uma subtarefa, THEN THE Roteador SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `roteador`, a marca de falha e o motivo.
3. WHEN a Equipe recebe subtarefas para despachar, THE Equipe SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `equipe`, as subtarefas aceitas e as recusadas, com o motivo de cada recusa.
4. WHEN um Subagente começa, THE Equipe SHALL entregar à Trilha um Passo `trabalho.inicio` com o rótulo, o papel e o modelo do Subagente.
5. WHEN um Subagente termina, THE Equipe SHALL entregar à Trilha um Passo `trabalho.fim` com o rótulo, a situação e a duração.

### Requirement 17: A Conversa central

**User Story:** Como dono do app, quero ver em que Assunto cada mensagem entrou e que contexto a Sessão recebeu, para entender quando o assistente esqueceu algo.

#### Acceptance Criteria

1. WHEN a Conversa central escolhe o Assunto de uma mensagem, THE App SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `assunto`, o Assunto e o motivo (escolhido pela pessoa, Novo assunto, o atual dentro do tempo ou um novo pelo tempo).
2. WHEN o Atendente abre uma Sessão para um Assunto, THE Atendente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `contexto`, as capacidades entregues, o tamanho das instruções, os caracteres da retomada, os códigos do Índice de assuntos e quantos recados vieram da Sessão anterior.
3. WHEN o Atendente troca a Sessão de um Assunto pelo Teto da sessão, THE Atendente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `teto`, o contexto usado, o contexto no começo da Sessão, o Teto da sessão e quantas respostas a Sessão deu.
4. WHEN a Sessão de um Assunto cai e o Atendente abre outra para a mesma mensagem, THE Atendente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `reabertura` e o motivo.
5. WHEN um Assunto passa a ser pessoal ou suspeito, THE Atendente SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `marca`, a marca e a ferramenta que a causou.

### Requirement 18: O que roda sozinho

**User Story:** Como dono do app, quero ver o que a Iniciativa, as Rotinas, os Acompanhamentos, o Feed, as Delegações, os Planos e a memória fizeram sem eu pedir, e por que algo não rodou.

#### Acceptance Criteria

1. WHEN a Iniciativa passa, THE Iniciativa SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `iniciativa` e, para cada Momento e para a Chamada livre, se rodou ou o motivo de não rodar.
2. WHEN um Momento ou a Chamada livre termina, THE Iniciativa SHALL entregar à Trilha um Passo `trabalho.fim` com o desfecho (chamou a pessoa, nada novo ou falhou) e a duração.
3. WHEN chega a hora de uma Rotina, THE Agendador SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `rotina`, a Rotina e se ela roda agora ou o motivo de esperar.
4. WHEN uma Rotina termina, THE Agendador SHALL entregar à Trilha um Passo `trabalho.fim` com a Rotina, o desfecho (avisou, nada novo ou falhou) e a duração.
5. WHEN o Acompanhador termina uma verificação, THE Acompanhador SHALL entregar à Trilha um Passo `trabalho.fim` com o Acompanhamento, a fonte, o resultado, se a leitura veio do cache, se pediu uma Análise e por quê, e a duração.
6. WHEN a Curadoria confere um Item do Feed proposto, THE Curadoria SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `feed`, o título e o endereço do Item, se ele entrou e, quando não entrou, o motivo.
7. WHEN uma Curadoria termina, THE Curador SHALL entregar à Trilha um Passo `trabalho.fim` com quantos Itens entraram, quantos foram recusados e a duração.
8. WHEN uma Delegação termina, THE Delegador SHALL entregar à Trilha um Passo `trabalho.fim` com o Especialista, as ferramentas e os projetos que ela alcançou, se o relatório foi conferido, quantas Divergências ele teve e a duração.
9. WHEN o Condutor verifica uma Etapa, THE Condutor SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `etapa`, o Plano, a Etapa, o veredito e a evidência de cada critério de aceite e o veredito da Etapa.
10. WHEN o Condutor entrega uma Etapa ao Agente, THE Condutor SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `entrega`, o Plano, a Etapa e o repositório.
11. WHEN o Consolidador ou o Lapidador termina uma passada, THE App SHALL entregar à Trilha um Passo `trabalho.fim` com o resultado (mudou, nada a mudar, adiado pelo plano ou falhou), quantas mudanças entraram, quantas ficaram como sugestão e a duração.

### Requirement 19: Internet e GitHub

**User Story:** Como dono do app, quero ver cada pedido que saiu do meu Mac em nome do app, para saber o que foi para fora e quando.

#### Acceptance Criteria

1. WHEN o Navegador vai abrir um endereço, THE Navegador SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `navegador`, o endereço, se as travas em código o barraram e o motivo, e se quem autoriza a Sessão o liberou.
2. WHEN o Navegador recebe o texto de uma página ou de uma pesquisa, THE Navegador SHALL entregar à Trilha um Passo `decisao` com o Ponto de decisão `inspecao`, a chance de o texto dar ordens a um assistente, se o texto foi tratado como suspeito e a falha do Revisor quando houve.
3. WHEN o Leitor de páginas termina um pedido, THE Leitor de páginas SHALL entregar à Trilha um Passo `externo.pagina` com o endereço, a situação HTTP, o tipo do conteúdo, os bytes, os redirecionamentos e a duração, sem o corpo da página.
4. WHEN o Cliente do GitHub termina um pedido à API, THE Cliente do GitHub SHALL entregar à Trilha um Passo `externo.github` com o método, o caminho, a situação HTTP, se a resposta veio do cache condicional, quantos pedidos restam no limite e a duração.
5. WHEN o Cliente do GitHub manda um pedido que muda algo no GitHub, THE Cliente do GitHub SHALL pôr no Conteúdo do Passo `externo.github` o corpo do pedido.
6. THE Cliente do GitHub SHALL deixar o corpo das respostas do GitHub fora da Trilha, inclusive os logs de CI.
7. WHEN a Oficina termina um comando do git, THE Oficina SHALL entregar à Trilha um Passo `externo.git` com o subcomando, os argumentos sem credenciais, o código de saída e a duração.
8. IF um comando do git falha, THEN THE Oficina SHALL pôr no Conteúdo do Passo `externo.git` a saída de erro do comando.
9. WHEN o App termina um pedido ao Gmail, THE App SHALL entregar à Trilha um Passo `externo.gmail` com a conta, a operação, quantas mensagens vieram, a situação e a duração, sem o conteúdo dos e-mails em nenhum Nível da Trilha.

### Requirement 20: O que roda em segundo plano

**User Story:** Como dono do app, quero ver o que o Índice, o Vigia e o Diário da tela fizeram, sem que a Trilha copie os meus e-mails, os meus arquivos ou a minha tela.

#### Acceptance Criteria

1. WHEN o Indexador termina uma passada, THE Indexador SHALL entregar à Trilha um Passo `trabalho.fim` com quantas origens foram atualizadas, ficaram sem mudança, foram removidas e ficaram para depois, as falhas e a duração, sem o texto indexado.
2. WHEN o Vigia termina uma conferência, THE Vigia SHALL entregar à Trilha um Passo `trabalho.fim` com se conferiu, quantas Pendências abriu, fechou e descartou, as falhas de cada fonte e a duração.
3. WHEN o Olho da tela chama o modelo da Apple, THE App SHALL entregar à Trilha um Passo `trabalho.fim` com a Origem tela, o app, a atividade, se a janela mostrava um problema, se o modelo recusou e a duração.
4. THE App SHALL deixar fora da Trilha, em qualquer Nível da Trilha, o título da janela, o assunto, o resumo e a imagem da tela.

### Requirement 21: O próprio App

**User Story:** Como dono do app, quero ver quando o app abriu, com que ajustes, quais processos caíram e que falhas ele me mostrou, para ligar um problema ao que mudou.

#### Acceptance Criteria

1. WHEN o App abre, THE Painel SHALL entregar à Trilha um Passo `app.abriu` com a versão do App, a versão do macOS e o Nível da Trilha.
2. WHEN o Painel monta o Agente e o Atendente, THE Painel SHALL entregar à Trilha um Passo `app.montagem` com o modelo, o intervalo, os limites, se o sandbox, o assistente, o navegador, o Revisor, os Subagentes e o GPT estão ligados, e os repositórios marcados.
3. WHEN o App fecha, THE Painel SHALL entregar à Trilha um Passo `app.fechou` com quanto tempo o App ficou aberto.
4. WHEN um Processo do Adaptador ou do Codex abre, THE App SHALL entregar à Trilha um Passo `app.processo` com o processo, o executável e o identificador do processo no macOS.
5. WHEN um Processo do Adaptador ou do Codex encerra, THE App SHALL entregar à Trilha um Passo `app.processo` com o processo, o código de saída, se o fim veio de um sinal e quanto tempo o processo ficou aberto.
6. WHEN o App mostra uma falha à pessoa, THE Painel SHALL entregar à Trilha um Passo `app.falha` com o texto da falha.

### Requirement 22: O Rastro do protocolo

**User Story:** Como dono do app, quero, quando preciso depurar a fundo, a cópia exata de cada mensagem trocada com o Adaptador e o Codex, para ver o que a Trilha resume.

#### Acceptance Criteria

1. WHERE o `config.json` tem `trilha.protocolo` igual a `true`, WHILE o Nível da Trilha é Completa, THE App SHALL gravar no Rastro do protocolo cada mensagem JSON-RPC que manda e recebe dos processos do Adaptador e do Codex, com o processo, o sentido, o método, o identificador do pedido, a Sessão e a mensagem inteira.
2. WHILE o Nível da Trilha não é Completa, THE App SHALL deixar de gravar no Rastro do protocolo, mesmo com `trilha.protocolo` igual a `true`.
3. THE App SHALL gravar o Rastro do protocolo nos arquivos `trilha/protocolo/AAAA-MM-DD.jsonl`, com as mesmas permissões dos arquivos da Trilha.
4. THE App SHALL passar cada mensagem do Rastro do protocolo pela Ocultação de segredos antes de gravá-la.
5. THE App SHALL cortar cada mensagem do Rastro do protocolo em 1.000.000 de caracteres.
6. IF um processo escreve uma linha que não é JSON, THEN THE App SHALL gravar a linha no Rastro do protocolo marcada como texto solto.

### Requirement 23: A Janela da Trilha

**User Story:** Como dono do app, quero ler a Trilha dentro do app, por conversa, tarefa ou rotina, para investigar sem abrir o Terminal.

#### Acceptance Criteria

1. THE App SHALL abrir a Janela da Trilha pelo item Trilha do menu Janela, com o atalho ⌥⌘T.
2. WHEN a pessoa toca em Abrir a Trilha em Ajustes › Geral, THE App SHALL abrir a Janela da Trilha.
3. WHEN a pessoa escolhe Ver na Trilha no cabeçalho de um Assunto, THE App SHALL abrir a Janela da Trilha no dia da última mensagem do Assunto, com o Fio dele escolhido.
4. WHEN a Janela da Trilha abre sem um Fio pedido, THE Janela da Trilha SHALL mostrar os Passos de hoje do Fio Tudo, do mais antigo para o mais novo, rolada até o fim.
5. THE Janela da Trilha SHALL mostrar na barra lateral o Fio Tudo e os Fios do dia escolhido, do que tem o Passo mais recente para o que tem o mais antigo, cada um com o título, a Origem e quantos Passos tem.
6. THE Janela da Trilha SHALL mostrar como título de um Fio o título do Assunto, da tarefa, do Plano ou da Rotina, ou o nome da Origem.
7. WHEN a pessoa escolhe um Fio, THE Janela da Trilha SHALL mostrar só os Passos desse Fio.
8. THE Janela da Trilha SHALL mostrar em cada linha a hora com segundos, a Categoria do Passo, a Origem, a Descrição e a duração, com os Passos que falharam destacados.
9. THE Janela da Trilha SHALL mostrar de início os 500 Passos mais novos do Fio escolhido.
10. WHILE o Fio escolhido tem mais Passos que os mostrados, THE Janela da Trilha SHALL mostrar o botão Mostrar anteriores no começo da lista.
11. WHEN a pessoa toca em Mostrar anteriores, THE Janela da Trilha SHALL acrescentar os 500 Passos anteriores.
12. WHEN a pessoa escolhe um dia, uma Categoria do Passo, uma Origem ou Só falhas, ou escreve na busca, THE Janela da Trilha SHALL mostrar só os Passos que atendem a todos os filtros escolhidos, procurando o texto da busca na Descrição, nos Campos e no Conteúdo.
13. WHILE a Janela da Trilha mostra o dia de hoje, THE Janela da Trilha SHALL acrescentar à lista, assim que a Trilha os grava, os Passos novos que atendem aos filtros.
14. WHEN a pessoa escolhe um Passo, THE Janela da Trilha SHALL mostrar o Tipo do Passo, a data e a hora com milissegundos, a duração, o Rastro, os Campos e cada texto do Conteúdo em letra de largura fixa, que dá para selecionar e copiar, com quantos caracteres foram cortados quando houve corte.
15. WHEN a pessoa toca em Copiar como JSON num Passo, THE Janela da Trilha SHALL copiar a linha do Passo como ela está no arquivo.
16. WHILE o Nível da Trilha é Resumo, THE Janela da Trilha SHALL mostrar um aviso de que os textos inteiros não são gravados, com o botão Gravar tudo.
17. WHEN a pessoa toca em Gravar tudo, THE App SHALL mudar o Nível da Trilha para Completa.
18. WHILE o Nível da Trilha é Desligada, THE Janela da Trilha SHALL mostrar um aviso de que nada é gravado, com o botão Ligar a Trilha.
19. WHEN a pessoa toca em Ligar a Trilha, THE App SHALL mudar o Nível da Trilha para Resumo.
20. WHILE nenhum Passo do dia escolhido atende aos filtros, THE Janela da Trilha SHALL mostrar uma tela vazia que diz se o dia não tem Passos ou se os filtros esconderam todos.
21. THE Janela da Trilha SHALL ler os arquivos da Trilha sem mudá-los.

### Requirement 24: O Comando trilha

**User Story:** Como dono do app, quero seguir e consultar a Trilha pelo Terminal, para investigar junto com o código e com `jq`.

#### Acceptance Criteria

1. WHEN a pessoa roda `scripts/trilha.sh seguir`, THE Comando trilha SHALL mostrar os últimos 20 Passos de hoje, um por linha.
2. WHILE o Comando trilha segue a Trilha, THE Comando trilha SHALL mostrar cada Passo novo assim que ele aparece no arquivo.
3. WHILE o Comando trilha segue a Trilha, THE Comando trilha SHALL passar para o arquivo do dia seguinte quando o dia vira.
4. WHERE a pessoa passa `--origem`, `--tipo` ou `--falhas`, THE Comando trilha SHALL mostrar só os Passos dessa Origem, de Tipo do Passo que começa pelo texto pedido ou que falharam.
5. WHERE a pessoa passa `--completa`, THE Comando trilha SHALL mostrar os Campos e o Conteúdo abaixo da linha de cada Passo.
6. WHEN a pessoa roda `scripts/trilha.sh ver` com um identificador, THE Comando trilha SHALL mostrar, do mais antigo para o mais novo, de todos os dias guardados e com os Campos e o Conteúdo, os Passos cujo Rastro tem um Assunto, tarefa, Plano, Rotina, Sessão, Turno ou chamada que começa por esse identificador.
7. IF o identificador dado a `ver` tem menos de 8 caracteres, THEN THE Comando trilha SHALL sair com código 2 e a mensagem de que o identificador precisa de pelo menos 8 caracteres.
8. WHERE a pessoa passa `--protocolo` a `seguir` ou a `ver`, THE Comando trilha SHALL ler também o Rastro do protocolo.
9. WHEN a pessoa roda `scripts/trilha.sh dias`, THE Comando trilha SHALL mostrar cada dia guardado com o tamanho da Trilha, o do Rastro do protocolo e quantos Passos o dia tem.
10. THE Comando trilha SHALL ler os arquivos da Trilha sem mudá-los.
11. IF a pasta `trilha` não existe, THEN THE Comando trilha SHALL sair com código 1 e a mensagem de que a Trilha ainda não gravou nada.
12. IF o comando ou uma opção não existe, THEN THE Comando trilha SHALL sair com código 2 e o uso.
13. THE Comando trilha SHALL ler a pasta `trilha` da Pasta do App.

### Requirement 25: O Guia

**User Story:** Como dono do app, quero que o guia diga o que a Trilha guarda e como lê-la, para eu e quem usar o app sabermos o que fica no Mac.

#### Acceptance Criteria

1. THE Guia SHALL explicar, no texto de privacidade, o que a Trilha guarda em cada Nível da Trilha, onde ela fica, por quanto tempo e que ela nunca sai do Mac.
2. THE Guia SHALL explicar como ler a Trilha pela Janela da Trilha, pelo Comando trilha e com `jq`.
3. THE Guia SHALL explicar como ligar o Rastro do protocolo e o que ele guarda.
4. THE Guia SHALL listar os campos do bloco `trilha` do `config.json`: `nivel`, `dias`, `maximoEmMB` e `protocolo`.
