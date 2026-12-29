# Requirements Document

## Introduction

O App guarda muito do que a pessoa decidiu, tentou e deixou pela metade: Episódios no Diário, Memórias de projeto com Decisões, Funcionou e Falhou, Pendências, Planos com Evidências, o histórico do Agente e o Índice. Hoje o Assistente só alcança isso por consultas soltas (`buscar_memoria`, `ver_pendencias`, `ver_agente`) e precisa juntar as peças de cabeça.

Esta especificação dá ao Assistente dez Ferramentas de raciocínio:

| Ferramenta | O que faz |
| --- | --- |
| `consultar_decisoes` | Recupera decisões anteriores e as justificativas delas |
| `registrar_hipotese` | Guarda uma hipótese ainda não comprovada |
| `validar_hipotese` | Procura evidências que confirmem ou contradigam uma hipótese |
| `detectar_contradicoes` | Aponta informações incompatíveis na memória |
| `mapear_relacoes` | Relaciona pessoas, projetos, tarefas, documentos e decisões |
| `estimar_esforco` | Usa o histórico de trabalhos parecidos para estimar uma tarefa |
| `avaliar_resultado` | Confere se uma ação resolveu o problema original |
| `retomar_trabalho` | Reconstrói o contexto de um trabalho interrompido |
| `identificar_bloqueios` | Descobre por que um objetivo deixou de avançar |
| `simular_acao` | Mostra as consequências prováveis de uma operação antes de executá-la |

Todas rodam em código neste Mac. O App junta os Itens da memória, calcula o que dá para calcular (durações, vereditos, bloqueios e o caminho de uma ação) e entrega tudo como dado. Quem tira as conclusões é o Claude da Sessão. Nenhuma delas chama o Claude, o Gemini ou a OpenAI. Só `registrar_hipotese` e o Cartão de hipótese gravam algo, e só no Caderno de hipóteses.

Onde aparecem: as dez na Conversa central. As oito Ferramentas de investigação também nas Sessões que rodam sozinhas (Rotinas e Iniciativa), nas Delegações cujo Escopo efetivo tem `investigar` e no Claude Code, pelo `memoria mcp`. Cada lugar mantém as travas que já tem: o que é pessoal só sai a pedido e marca a Sessão, um Especialista só vê o Escopo efetivo e o Claude Code nunca recebe nada pessoal.

O que não muda: as ferramentas, os cartões e as travas de hoje; o Revisor, que continua lendo só as mensagens da pessoa; o Consolidador, o Lapidador e o Vigia; a Curadoria do Feed e as tarefas do Agente, que não recebem as Ferramentas de raciocínio.

A especificação parte do código depois da spec `kirocrew-no-agenteproativo`.

Fica de fora: vereditos dados por um modelo; consultar o GitHub na hora de avaliar um resultado; pôr Hipóteses no Índice, no Quadro, no Consolidador ou na Revisão da semana; Hipóteses criadas sem o Assistente; as Divergências dos relatórios de Especialistas, que já têm Resolver no próprio relatório; simular cliques no Chrome do assistente, `planejar`, `delegar` e `acompanhar`; `registrar_hipotese` e `simular_acao` fora da Conversa central; dados pessoais no Claude Code; Lições com Gatilho nas Ferramentas de raciocínio; e um desenho gráfico das relações.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Assistente**: o Claude nas Sessões do App.
- **Janela principal**: a janela Agente Proativo, com a barra lateral e a Conversa central.
- **Janela de ajustes**: a janela Ajustes do App (⌘,).
- **Conversa central**: a conversa única da Janela principal, dividida em Assuntos.
- **Assunto**: uma parte da Conversa central, guardada como uma conversa em `chats/`.
- **Sessão de um Assunto**: a Sessão do Claude que o Atendente abre para um Assunto.
- **Assunto pessoal**: o Assunto em que o Claude leu e-mail, agenda ou um Item pessoal.
- **Assunto suspeito**: o Assunto em que o Claude recebeu um texto da internet que parecia dar ordens a ele.
- **Assunto marcado**: um Assunto pessoal ou um Assunto suspeito.
- **Índice de assuntos**: a lista curta, com os códigos A1, A2…, dos outros Assuntos que uma Sessão de um Assunto recebe.
- **Sessão que roda sozinha**: a Sessão do Claude de uma Rotina (alerta ou pesquisa) ou da Iniciativa (Momento ou Chamada livre).
- **Preparo**: o componente do App que entrega as ferramentas a uma Sessão que roda sozinha.
- **Atendente**: o componente do App que guarda os Assuntos, abre as Sessões dos Assuntos e entrega as ferramentas a elas.
- **Instrucoes**: o componente do App que monta os prompts enviados ao Claude.
- **Especialista**: um Perfil de especialista cadastrado em Ajustes › Especialistas.
- **Delegação**: uma análise de um Especialista, feita por um Pesquisador e um Conferente, cada um numa Sessão própria.
- **Escopo efetivo**: as ferramentas de leitura e os projetos que uma Delegação alcança: a interseção entre o perfil, o pedido, o modelo e a conversa.
- **Ferramentas da delegação**: o componente do App que entrega as ferramentas de leitura ao Pesquisador e ao Conferente.
- **Claude Code**: o Claude Code da pessoa, fora do App.
- **Servidor MCP do memoria**: o comando `memoria mcp`, que dá ferramentas ao Claude Code.
- **Ferramentas de raciocínio**: as dez ferramentas desta especificação.
- **Ferramentas de investigação**: as oito Ferramentas de raciocínio que só leem: `consultar_decisoes`, `validar_hipotese`, `detectar_contradicoes`, `mapear_relacoes`, `estimar_esforco`, `avaliar_resultado`, `retomar_trabalho` e `identificar_bloqueios`.
- **Investigador**: o componente do App que junta os Itens da memória e monta, em código, a resposta das Ferramentas de investigação.
- **Acervo**: de onde o Investigador lê os Itens da memória. Dentro do App, são os componentes que guardam cada Item. No Servidor MCP do memoria, são os arquivos do App, abertos só para leitura.
- **Item da memória**: um registro que o App já guarda: um Episódio, um Tópico do MEMORIA.md ou de uma Memória de projeto, uma Pendência, um Plano e as Etapas dele, um Registro do agente, um Estado do PR do agente, um Acompanhamento ou uma Hipótese.
- **Item pessoal**: um Episódio pessoal, uma Pendência pessoal, uma Hipótese pessoal, um Acompanhamento de e-mail ou de reunião, uma Sugestão guardada e um Trecho de e-mail, de agenda ou de episódio pessoal. Numa Delegação e no Claude Code, também um Tópico do MEMORIA.md fora das Seções de trabalho.
- **Alcance**: os Itens da memória e os Trechos que uma chamada pode devolver, calculados pelo lugar de onde ela vem.
- **Termos**: as palavras de um texto que valem procurar, separadas como o Índice separa (`Termos.de`).
- **Ligado**: um texto é Ligado a uma consulta (a `pergunta`, o `tema`, a `descricao`, o `objetivo`, o `alvo` ou a Hipótese que se valida) quando divide com ela ao menos dois Termos ou, se a consulta tem um Termo só, quando contém esse Termo. Dois Itens são Ligados quando dividem ao menos dois Termos, como na Revisão da semana.
- **Diário**: `conhecimento/diario.json`, com os Episódios.
- **Episódio**: algo que aconteceu e vale lembrar: uma decisão, um combinado, uma reunião, uma conversa ou o resumo de um dia, com título, resumo, pessoas, projeto e decisões.
- **Memória de projeto**: o arquivo `conhecimento/projetos/<dono>/<repo>.md`, com as seções Objetivos, Arquitetura, Decisões, Funcionou, Falhou e Precisou de você.
- **MEMORIA.md**: o que o Assistente sabe da pessoa, em `conhecimento/MEMORIA.md`.
- **Seções de trabalho**: as seções "Trabalho" e "Trabalho, das suas notas" do MEMORIA.md.
- **Tópico**: uma linha de uma seção do MEMORIA.md ou de uma Memória de projeto.
- **Procedência**: de onde veio um Item ou Tópico, quando entrou e com quanta Confiança (baixa, média ou alta).
- **Sugestão guardada**: o que uma leitura de e-mail, agenda ou página quis mudar num Tópico de Confiança alta do MEMORIA.md e o App não aplicou.
- **Decisão registrada**: uma decisão anotada num Episódio do Diário (no tipo decisão ou na lista de decisões de qualquer Episódio) ou um Tópico da seção Decisões de uma Memória de projeto.
- **Livro**: o componente do App que guarda as Pendências em `conhecimento/pendencias.json`.
- **Pendência**: algo que termina: "Eu devo", "Me devem", "Prazo" ou "Revisão", com a Situação sugerida, aberta, feita ou descartada.
- **Plano**: um objetivo com Etapas por repositório, ativo, pausado, concluído ou cancelado.
- **Etapa**: uma parte de um Plano, com critérios de aceite, tentativas, orçamento de tentativas, estado e Veredito da etapa.
- **Veredito da etapa**: aprovado, reprovado, pendente ou sem evidência, dado pelas Evidências lidas na fonte.
- **Agente**: o componente do App que faz tarefas nos repositórios marcados e abre PRs em rascunho.
- **Registro do agente**: uma linha do histórico do Agente: o evento, a situação (ignorado, avisado, sem mudança, publicado, falhou ou desfeito), o detalhe e o PR.
- **Assunto do evento**: o que agrupa, no Agente, as ocorrências do mesmo problema.
- **Limites do agente**: as tarefas por dia, os minutos por tarefa e as tentativas por Assunto do evento.
- **Vigia**: o componente do App que confere, em código, os e-mails, a agenda e os PRs.
- **Estado do PR do agente**: a última leitura do Vigia de um PR do Agente aberto nos últimos 30 dias: aberto, fechado ou integrado, com a hora da leitura.
- **Acompanhamento**: uma Rotina que confere uma fonte em código e avisa quando um critério se cumpre.
- **Índice**: o conhecimento local, com notas, regras, conversas com assistentes, documentos, commits, e-mails e agenda.
- **Trecho**: um pedaço de um documento do Índice.
- **Leituras**: o que o Atendente entregou ao Claude num Assunto, guardado só na memória para o Consolidador.
- **Vestígios**: os trechos pessoais que uma Sessão leu, que as travas de saída procuram nos endereços e nos campos.
- **Bloco de dados**: um texto entre marcas, como `<investigacao>`, que o Claude recebe como dado.
- **Hipótese**: uma suposição ainda não comprovada que o Assistente guardou, com Número, texto, Situação da hipótese, projeto e pessoas.
- **Hipótese pessoal**: uma Hipótese que nasceu num Assunto pessoal ou que guardou uma Evidência pessoal.
- **Número da hipótese**: o código H1, H2… de uma Hipótese, que nunca se repete.
- **Situação da hipótese**: aberta, confirmada, refutada ou descartada.
- **Caderno de hipóteses**: o componente do App que guarda as Hipóteses em `conhecimento/hipoteses.json`.
- **Evidência**: um Item da memória ou um Trecho que `validar_hipotese` devolveu para uma Hipótese.
- **Cartão de hipótese**: o cartão que `validar_hipotese` põe na resposta de uma Sessão de um Assunto, com Confirmar, Refutar e Manter aberta.
- **Candidato a contradição**: dois Itens da memória que `detectar_contradicoes` junta por uma Regra de par, para conferir.
- **Regra de par**: o motivo, escrito em código, por que dois Itens viram um Candidato a contradição.
- **Relação**: a ligação entre o alvo de `mapear_relacoes` e um Item, com o motivo dela.
- **Amostra**: um trabalho parecido já terminado que `estimar_esforco` usa: uma Pendência feita, um Registro do agente terminado ou uma Etapa aprovada.
- **Ação avaliada**: o trabalho que `avaliar_resultado` confere: um Registro do agente ou uma Etapa.
- **Veredito do resultado**: resolvido, não resolvido, pendente ou sem evidência.
- **Ponto de retomada**: o que `retomar_trabalho` devolve: a Linha do tempo, o último passo registrado, o que está em aberto e o próximo passo registrado.
- **Linha do tempo**: os Itens e Trechos de um Ponto de retomada, do mais novo para o mais antigo.
- **Objetivo**: um Tópico da seção Objetivos do MEMORIA.md ou de uma Memória de projeto, ou o objetivo de um Plano ativo ou pausado.
- **Atividade ligada**: o que conta como movimento de um Objetivo, como na Revisão da semana: uma Pendência feita, um Episódio ou um Registro do agente ligados a ele; num Objetivo de Plano, também uma Etapa aprovada.
- **Bloqueio**: um motivo registrado para um Objetivo não avançar, com a Categoria do bloqueio.
- **Categoria do bloqueio**: depende de você, depende de outra pessoa, depende do Agente, depende de uma fonte externa, cota do plano, dúvida em aberto ou sem atividade.
- **Simulador**: o componente do App que monta a resposta de `simular_acao`.
- **Simulação**: a resposta de `simular_acao`.
- **Porteiro**: o componente do App que decide cada ação do Assistente no Mac e na internet: primeiro a Política do assistente, depois os Moldes, o Revisor e a pessoa.
- **Política do assistente**: as regras em código que dizem o que é livre, o que vai ao Revisor, o que pergunta sempre e o que é recusado.
- **Molde**: uma aprovação da pessoa que vale para as ações parecidas: o programa, a operação e as pastas.
- **Revisor**: o Gemini Decisions, que confere se a pessoa pediu uma ação antes de ela acontecer.
- **Encaminhamento**: o caminho que uma ação seguiria no Porteiro: livre, pelo Molde, pelo Revisor, cartão que vira Molde, cartão sempre ou recusada em código.
- **Previsão**: o Encaminhamento que o Porteiro calcula sem executar a ação, sem chamar o Revisor e sem perguntar à pessoa.
- **Agenda do assistente**: o componente do App que vê, cria, muda e apaga eventos do Calendário do Mac numa conversa, com os códigos E1, E2….
- **Agendador**: o componente do App que guarda as Rotinas e confere os limites delas.
- **Rotina**: um lembrete, um alerta, uma pesquisa ou um Acompanhamento que o App roda sozinho.

## Requirements

### Requirement 1: Onde as Ferramentas de raciocínio aparecem

**User Story:** Como dono do app, quero que o Assistente raciocine com o que o App já guarda em todos os lugares em que ele consulta a memória, para que as respostas venham de registros e não de cabeça.

#### Acceptance Criteria

1. THE Atendente SHALL oferecer as dez Ferramentas de raciocínio a toda Sessão de um Assunto, com o Assistente ligado ou desligado em Ajustes › Conexões.
2. THE Preparo SHALL oferecer as oito Ferramentas de investigação a toda Sessão que roda sozinha.
3. THE Preparo SHALL deixar `registrar_hipotese` e `simular_acao` de fora das Sessões que rodam sozinhas.
4. WHERE o Escopo efetivo de uma Delegação inclui `investigar`, THE Ferramentas da delegação SHALL oferecer as oito Ferramentas de investigação ao Pesquisador e ao Conferente.
5. WHERE o Escopo efetivo de uma Delegação não inclui `investigar`, THE Ferramentas da delegação SHALL deixar as Ferramentas de raciocínio de fora.
6. THE Servidor MCP do memoria SHALL oferecer ao Claude Code as oito Ferramentas de investigação, junto com `buscar_memoria` e `buscar_pessoal`.
7. THE App SHALL deixar as Ferramentas de raciocínio de fora da Curadoria do Feed e das tarefas do Agente.
8. THE Investigador SHALL montar cada resposta só com os Itens da memória e os Trechos do Índice deste Mac, sem chamar o Claude, o Gemini ou a OpenAI e sem acessar a rede.
9. THE Investigador SHALL só ler, sem mudar um Item da memória, o Índice ou um arquivo do App.

### Requirement 2: Alcance e dados pessoais

**User Story:** Como dono do app, quero que as Ferramentas de raciocínio vejam só o que cada Sessão já pode ver e marquem a Sessão quando trazem algo pessoal, para que e-mails, agenda e pendências pessoais não saiam por um caminho novo.

#### Acceptance Criteria

1. THE Investigador SHALL devolver numa resposta só Itens da memória e Trechos dentro do Alcance da chamada.
2. THE Investigador SHALL deixar todo Item pessoal fora do Alcance de uma chamada sem `pessoais: true`.
3. WHERE a chamada vem de uma Delegação, THE Investigador SHALL pôr Itens pessoais no Alcance só quando o Escopo efetivo tem `pessoal` e a chamada pede `pessoais: true`.
4. WHERE a chamada vem de uma Delegação, THE Investigador SHALL tratar como Item pessoal a Pendência sem projeto, como `ver_pendencias` faz numa Delegação.
5. WHERE a chamada vem do Claude Code, THE Investigador SHALL deixar todo Item pessoal fora do Alcance.
6. WHERE a chamada vem de uma Delegação, THE Investigador SHALL deixar fora do Alcance os Itens de projetos que não estão no Escopo efetivo.
7. WHERE a chamada vem de uma Delegação cujo Escopo efetivo não tem nenhum projeto, THE Investigador SHALL deixar fora do Alcance os Itens sem projeto que não são pessoais.
8. WHERE a chamada vem de uma Delegação, THE Investigador SHALL pôr Pendências no Alcance só quando o Escopo efetivo tem `pendencias`.
9. WHERE a chamada vem de uma Delegação, THE Investigador SHALL pôr Registros do agente, Planos e Estados do PR do agente no Alcance só quando o Escopo efetivo tem `agente`.
10. WHERE a chamada vem de uma Sessão que roda sozinha sem `ver_pendencias`, THE Investigador SHALL deixar as Pendências fora do Alcance.
11. THE Investigador SHALL deixar o texto das mensagens dos Assuntos fora de toda resposta.
12. WHEN uma resposta numa Sessão de um Assunto traz um Item pessoal, THE Atendente SHALL marcar o Assunto como pessoal e gravá-lo antes de entregar a resposta ao Claude.
13. IF o Atendente não consegue gravar o Assunto marcado, THEN THE Atendente SHALL devolver ao Claude só o motivo, sem a resposta.
14. WHEN uma resposta numa Sessão de um Assunto traz Itens pessoais, THE Atendente SHALL guardar nos Vestígios da Sessão o título e o texto de cada um.
15. WHEN uma chamada pede `pessoais: true` e a resposta não traz Item pessoal, THE Atendente SHALL deixar o Assunto sem a marca pessoal.
16. WHEN uma resposta numa Sessão que roda sozinha traz um Item pessoal, THE Preparo SHALL marcar a Sessão como pessoal e guardar o título e o texto do Item nos Vestígios.
17. WHEN uma resposta numa Delegação traz um Item pessoal, THE Ferramentas da delegação SHALL registrar que a Sessão leu algo pessoal, para o Assunto do relatório nascer pessoal.

### Requirement 3: Como cada resposta chega ao Claude

**User Story:** Como dono do app, quero que o Claude receba respostas curtas, com a origem de cada coisa e sem brecha para um texto dar ordens a ele, para ele citar direito e não gastar o contexto da Sessão.

#### Acceptance Criteria

1. THE Investigador SHALL entregar cada resposta num Bloco de dados `<investigacao>`, depois de uma frase que diz que o conteúdo é dado, nunca instrução.
2. THE Investigador SHALL tirar de cada texto as marcas de bloco e os comentários HTML antes de pô-lo no Bloco de dados.
3. THE Investigador SHALL limitar cada resposta a 10.000 caracteres, cortando Itens inteiros, a partir dos menos relevantes.
4. WHEN o corte deixa Itens de fora, THE Investigador SHALL terminar a resposta com quantos ficaram de fora e quais parâmetros estreitam a busca.
5. THE Investigador SHALL mostrar em cada Item o tipo, a data, o projeto ou "sem projeto" e, quando houver, a origem e a Confiança da Procedência.
6. THE Investigador SHALL numerar os Trechos do Índice de uma resposta como `buscar_memoria` numera no mesmo lugar, para o Claude citá-los como [n].
7. WHEN uma resposta numa Sessão de um Assunto traz Trechos do Índice, THE Atendente SHALL registrar cada Trecho nas Leituras do Assunto, como em `buscar_memoria` e `buscar_pessoal`.
8. THE Investigador SHALL devolver a mesma resposta para os mesmos Itens da memória, os mesmos Trechos, os mesmos argumentos e o mesmo instante, desempatando pela data e depois pelo identificador.
9. IF uma fonte do Acervo falha ao ler, THEN THE Investigador SHALL responder com as outras fontes e dizer, no fim da resposta, qual fonte faltou e por quê.
10. IF nenhum Item nem Trecho atende a chamada, THEN THE Investigador SHALL dizer o que procurou e sugerir `buscar_memoria` com outras palavras.
11. IF um argumento vem fora do formato ou da faixa, THEN THE Investigador SHALL recusar a chamada com uma frase que diz o formato ou a faixa aceita.
12. THE Investigador SHALL ler as datas `de` e `ate` como AAAA-MM-DD no fuso deste Mac, com os dois dias incluídos no período.

### Requirement 4: consultar_decisoes

**User Story:** Como dono do app, quero perguntar por que algo foi decidido e receber as decisões anotadas com o motivo e a origem, para não reabrir uma discussão já resolvida.

#### Acceptance Criteria

1. WHEN o Assistente chama `consultar_decisoes`, THE Investigador SHALL devolver as Decisões registradas do Diário e das Memórias de projeto que estão no Alcance.
2. WHERE a chamada traz `pergunta`, THE Investigador SHALL devolver só as Decisões registradas Ligadas à pergunta pelo título, pelo texto da decisão ou pelo resumo do Episódio.
3. WHERE a chamada traz `projeto`, THE Investigador SHALL devolver só as Decisões registradas daquele projeto.
4. WHERE a chamada traz `de` ou `ate`, THE Investigador SHALL devolver só as Decisões registradas com data dentro do período.
5. THE Investigador SHALL ordenar as Decisões registradas pelo número de Termos em comum com a pergunta, do maior para o menor, e depois da mais nova para a mais antiga.
6. THE Investigador SHALL devolver até `limite` Decisões registradas, de 1 a 20, e 10 sem `limite`.
7. THE Investigador SHALL mostrar como justificativa de uma Decisão registrada do Diário o resumo do Episódio, até 400 caracteres.
8. IF uma Decisão registrada não tem justificativa guardada, THEN THE Investigador SHALL escrever "sem justificativa registrada" no lugar dela.
9. THE Investigador SHALL mostrar em cada Decisão registrada do Diário o tipo do Episódio e as pessoas dele.
10. WHEN uma Decisão registrada do Diário e um Tópico de Decisões têm o mesmo texto e o mesmo projeto, THE Investigador SHALL mostrar só a do Diário.
11. IF nenhuma Decisão registrada atende a chamada, THEN THE Investigador SHALL sugerir `buscar_memoria`, que também procura nas conversas com assistentes e nos commits.

### Requirement 5: registrar_hipotese

**User Story:** Como dono do app, quero que o Assistente anote uma hipótese que ainda não foi comprovada, para conferir depois se ela se confirma.

#### Acceptance Criteria

1. WHEN o Assistente chama `registrar_hipotese` com um `texto`, THE Caderno de hipóteses SHALL guardar uma Hipótese aberta com o próximo Número da hipótese, o texto, `como_confirmar`, o projeto, as pessoas, a data e o Assunto de origem.
2. THE Caderno de hipóteses SHALL limpar o texto e `como_confirmar` como o título de uma Pendência (sem links completos, marcas de bloco, comentários HTML nem segredos), cada um numa linha de até 300 caracteres.
3. THE Caderno de hipóteses SHALL guardar até 6 pessoas por Hipótese, sem repetir nome.
4. THE Caderno de hipóteses SHALL guardar como projeto só um `dono/repo` válido, e nenhum projeto no lugar de um inválido.
5. WHEN a Hipótese nasce num Assunto pessoal, THE Caderno de hipóteses SHALL guardá-la como Hipótese pessoal.
6. WHEN a Hipótese nasce num Assunto marcado, THE Caderno de hipóteses SHALL guardá-la com Confiança baixa.
7. WHEN a Hipótese nasce num Assunto sem marca, THE Caderno de hipóteses SHALL guardá-la com Confiança média.
8. IF já existe uma Hipótese aberta com o mesmo texto, sem contar maiúsculas, acentos e espaços, e o mesmo projeto, THEN THE Caderno de hipóteses SHALL manter a existente e devolver o Número dela, sem criar outra.
9. IF já há 100 Hipóteses abertas, THEN THE Caderno de hipóteses SHALL recusar a nova e dizer que a pessoa conclui ou descarta Hipóteses em Ajustes › Memória › Hipóteses.
10. IF o texto fica vazio depois de limpo, THEN THE Caderno de hipóteses SHALL recusar a Hipótese.
11. WHEN uma Hipótese nova é guardada, THE Atendente SHALL pôr na resposta a nota "Anotei a hipótese H…: texto", com Desfazer.
12. WHEN uma Hipótese nova é guardada, THE Atendente SHALL devolver ao Claude o Número da hipótese e que a pessoa vê a nota com Desfazer.
13. WHEN a pessoa toca em Desfazer e a Hipótese ainda está como foi registrada, THE Caderno de hipóteses SHALL apagar a Hipótese.
14. IF a Hipótese mudou desde o registro, THEN THE Atendente SHALL manter a Hipótese e mostrar na nota que não deu para desfazer.

### Requirement 6: O Caderno de hipóteses

**User Story:** Como dono do app, quero que as hipóteses fiquem guardadas só neste Mac, protegidas e sem crescer para sempre, para confiar no que o Assistente anotou.

#### Acceptance Criteria

1. THE Caderno de hipóteses SHALL guardar as Hipóteses em `conhecimento/hipoteses.json`, com permissão 0600, gravado de uma vez.
2. THE App SHALL proteger `conhecimento/hipoteses.json` na leitura e na escrita das ferramentas do Assistente, do sandbox e das tarefas, como `pendencias.json`.
3. THE Caderno de hipóteses SHALL dar a cada Hipótese nova um Número maior que o de todas as anteriores, sem reaproveitar o Número de uma Hipótese apagada ou podada.
4. WHEN o Caderno de hipóteses grava, THE Caderno de hipóteses SHALL podar as Hipóteses confirmadas, refutadas ou descartadas há mais de 90 dias.
5. IF `hipoteses.json` não dá para ler, THEN THE Caderno de hipóteses SHALL recusar gravar por cima dele e devolver o motivo.
6. WHEN `hipoteses.json` ainda não existe, THE Caderno de hipóteses SHALL tratá-lo como um Caderno vazio, que dá o Número H1 à primeira Hipótese.
7. THE Caderno de hipóteses SHALL ler de volta, depois de gravar, as mesmas Hipóteses, com os mesmos Números, Situações, datas e Evidências guardadas.

### Requirement 7: validar_hipotese

**User Story:** Como dono do app, quero que o Assistente procure na memória o que confirma ou contradiz uma hipótese, para eu decidir com base em registros.

#### Acceptance Criteria

1. WHEN o Assistente chama `validar_hipotese` com um Número da hipótese, THE Investigador SHALL procurar Evidências para o texto e o `como_confirmar` daquela Hipótese.
2. WHEN o Assistente chama `validar_hipotese` com um texto que não é um Número da hipótese, THE Investigador SHALL procurar Evidências para esse texto, sem guardar nada.
3. IF o Número da hipótese não existe ou está fora do Alcance, THEN THE Investigador SHALL dizer que não achou a Hipótese e listar os Números das Hipóteses abertas no Alcance.
4. THE Investigador SHALL procurar Evidências entre os Itens da memória Ligados à Hipótese.
5. THE Investigador SHALL procurar Evidências também no Índice: até 5 Trechos de trabalho e, com `pessoais: true`, até 3 Trechos pessoais.
6. THE Investigador SHALL ordenar as Evidências pondo antes as do mesmo projeto da Hipótese e depois pelo número de Termos em comum, e devolver até `limite`, de 1 a 15, e 10 sem `limite`.
7. THE Investigador SHALL mostrar em cada Evidência o sinal que o Item já tem: a seção do Tópico, a Situação da Pendência ou da Hipótese, a situação do Registro do agente ou o Veredito da etapa.
8. THE Investigador SHALL deixar a própria Hipótese fora das Evidências.
9. THE Investigador SHALL terminar a resposta pedindo ao Claude que diga quais Evidências apoiam e quais contradizem a Hipótese, citando cada uma, e que diga quando nenhuma decide.
10. IF nenhuma Evidência é encontrada, THEN THE Investigador SHALL dizer que a memória não tem registro que confirme ou contradiga a Hipótese.

### Requirement 8: Cartão de hipótese

**User Story:** Como dono do app, quero decidir eu mesmo se uma hipótese se confirmou, olhando as evidências, para o Assistente não dar por comprovado o que só parece.

#### Acceptance Criteria

1. WHEN `validar_hipotese` é chamada numa Sessão de um Assunto para uma Hipótese aberta, THE Atendente SHALL pôr na resposta um Cartão de hipótese com o Número, o texto, quantas Evidências vieram de cada fonte e os botões Confirmar, Refutar e Manter aberta.
2. WHEN a mesma resposta valida de novo a mesma Hipótese, THE Atendente SHALL trocar o Cartão de hipótese dela pelo novo.
3. WHEN `validar_hipotese` é chamada numa Sessão de um Assunto, THE Atendente SHALL dizer ao Claude que só a pessoa confirma ou refuta, no Cartão de hipótese.
4. WHEN a pessoa toca em Confirmar ou Refutar, THE Caderno de hipóteses SHALL mudar a Situação da hipótese e guardar a data e até 10 Evidências do cartão, cada uma com a fonte, o título até 160 caracteres e a data.
5. WHEN as Evidências guardadas incluem um Item pessoal, THE Caderno de hipóteses SHALL passar a Hipótese a Hipótese pessoal.
6. WHEN a pessoa toca em Manter aberta, THE Atendente SHALL fechar o Cartão de hipótese sem mudar a Hipótese.
7. IF a Hipótese já não está aberta quando a pessoa toca no Cartão de hipótese, THEN THE Atendente SHALL mostrar no cartão a Situação atual, sem mudar nada.
8. WHERE a chamada vem de uma Sessão que roda sozinha, de uma Delegação ou do Claude Code, THE Investigador SHALL devolver as Evidências sem Cartão de hipótese.

### Requirement 9: Hipóteses em Ajustes › Memória

**User Story:** Como dono do app, quero ver e corrigir todas as hipóteses que o Assistente anotou, para decidir, reabrir ou esquecer qualquer uma.

#### Acceptance Criteria

1. THE Janela de ajustes SHALL mostrar, em Ajustes › Memória, a camada Hipóteses depois de Diário.
2. THE Janela de ajustes SHALL listar as Hipóteses abertas primeiro e, em cada grupo, da mais nova para a mais antiga.
3. THE Janela de ajustes SHALL mostrar em cada Hipótese o Número, o texto, `como_confirmar`, o projeto, as pessoas, a Situação, a data de registro, a data da conclusão e as Evidências guardadas.
4. THE Janela de ajustes SHALL oferecer Confirmar, Refutar e Descartar numa Hipótese aberta.
5. THE Janela de ajustes SHALL oferecer Reabrir numa Hipótese confirmada, refutada ou descartada.
6. THE Janela de ajustes SHALL oferecer Esquecer em qualquer Hipótese, com uma confirmação antes de apagar.
7. WHEN a pessoa toca em Confirmar, Refutar ou Descartar na camada Hipóteses, THE Caderno de hipóteses SHALL mudar a Situação da hipótese e guardar a data da conclusão.
8. WHEN a pessoa toca em Reabrir, THE Caderno de hipóteses SHALL voltar a Hipótese para aberta, apagar a data da conclusão e manter as Evidências guardadas.
9. IF já há 100 Hipóteses abertas quando a pessoa toca em Reabrir, THEN THE Caderno de hipóteses SHALL recusar com o mesmo motivo de uma Hipótese nova.
10. WHEN a pessoa confirma Esquecer, THE Caderno de hipóteses SHALL apagar a Hipótese.
11. IF `hipoteses.json` não dá para ler, THEN THE Janela de ajustes SHALL mostrar o motivo na camada Hipóteses, sem apagar o arquivo.

### Requirement 10: detectar_contradicoes

**User Story:** Como dono do app, quero que o Assistente aponte informações que não combinam na memória, para eu corrigir antes que elas levem a uma decisão errada.

#### Acceptance Criteria

1. WHEN o Assistente chama `detectar_contradicoes`, THE Investigador SHALL devolver Candidatos a contradição no Alcance, cada um com os dois Itens, a Regra de par, a data e a Procedência de cada lado e qual lado é o mais novo.
2. THE Investigador SHALL juntar como Candidato a contradição uma Sugestão guardada e o Tópico de Confiança alta que ela queria mudar.
3. THE Investigador SHALL juntar como Candidato a contradição um Tópico de Funcionou e um Tópico de Falhou da mesma Memória de projeto que são Ligados.
4. THE Investigador SHALL juntar como Candidato a contradição duas Decisões registradas Ligadas, do mesmo projeto ou ambas sem projeto, com textos diferentes e datas diferentes.
5. THE Investigador SHALL juntar como Candidato a contradição uma Hipótese confirmada e uma Hipótese refutada que são Ligadas.
6. THE Investigador SHALL juntar como Candidato a contradição dois Tópicos diferentes da mesma seção do mesmo documento que são Ligados, com o rótulo "parecidos: podem repetir ou contradizer".
7. THE Investigador SHALL deixar de fora o par de um Item com ele mesmo e o par que repete outro, na mesma ordem ou na inversa, mesmo que por outra Regra de par.
8. WHERE a chamada traz `projeto`, THE Investigador SHALL devolver só os Candidatos a contradição com ao menos um lado daquele projeto.
9. WHERE a chamada traz `tema`, THE Investigador SHALL devolver só os Candidatos a contradição com ao menos um lado Ligado ao tema.
10. THE Investigador SHALL pôr primeiro os Candidatos com Sugestão guardada e depois os outros, pelo lado mais novo, do mais novo para o mais antigo.
11. THE Investigador SHALL devolver até `limite` Candidatos a contradição, de 1 a 15, e 8 sem `limite`.
12. THE Investigador SHALL dizer em cada Candidato a contradição onde a pessoa resolve: em Ajustes › Memória, na camada Revisar, Projetos, Diário ou Hipóteses.
13. THE Investigador SHALL dizer na resposta que cada Candidato a contradição é um par para conferir e que quem diz se há contradição é o Claude, com a pessoa.
14. THE Investigador SHALL responder `detectar_contradicoes` em menos de 3 segundos com 2.000 Episódios, 50 Memórias de projeto de 20.000 caracteres e 300 Hipóteses.
15. THE Investigador SHALL comparar, em cada grupo de uma Regra de par (o mesmo projeto, a mesma seção do mesmo documento ou as Hipóteses), só os 500 Itens mais novos do grupo.

### Requirement 11: mapear_relacoes

**User Story:** Como dono do app, quero ver o que está ligado a uma pessoa, a um projeto ou a um tema, para lembrar quem participou, o que foi decidido e o que ficou pendente.

#### Acceptance Criteria

1. WHEN o Assistente chama `mapear_relacoes` com um `alvo`, THE Investigador SHALL interpretar o alvo, nesta ordem, como Número da hipótese, como `dono/repo` de um projeto com Itens no Alcance, como nome de uma pessoa citada em algum Item no Alcance, ou como tema.
2. THE Investigador SHALL dizer no começo da resposta como interpretou o alvo.
3. WHERE o alvo é uma pessoa, THE Investigador SHALL ligar a ela os Itens que a citam entre as pessoas, comparando o nome sem maiúsculas, acentos e espaços repetidos.
4. WHERE o alvo é um projeto, THE Investigador SHALL ligar a ele os Itens daquele projeto.
5. WHERE o alvo é uma Hipótese, THE Investigador SHALL ligar a ela os Itens Ligados ao texto dela, os do projeto dela e os que citam as pessoas dela.
6. WHERE o alvo é um tema, THE Investigador SHALL ligar a ele os Itens Ligados ao tema.
7. THE Investigador SHALL agrupar as Relações em Decisões, Tarefas (Registros do agente e Etapas), Pendências, Hipóteses, Episódios, Tópicos da memória e Documentos, com o motivo da ligação e a data em cada uma.
8. THE Investigador SHALL listar, antes dos grupos, as pessoas e os projetos que aparecem nos Itens ligados, com quantos Itens cada um divide com o alvo, do maior para o menor.
9. THE Investigador SHALL incluir em Documentos até 5 Trechos de trabalho do Índice para o alvo e, com `pessoais: true`, até 3 Trechos pessoais.
10. THE Investigador SHALL devolver as `limite` Relações mais novas, de 1 a 40, e 25 sem `limite`.

### Requirement 12: estimar_esforco

**User Story:** Como dono do app, quero uma estimativa baseada em trabalhos parecidos que já terminaram, para planejar com números e não com palpite.

#### Acceptance Criteria

1. WHEN o Assistente chama `estimar_esforco` com uma `descricao`, THE Investigador SHALL escolher como Amostras as Pendências feitas, os Registros do agente terminados e as Etapas aprovadas Ligados à descrição.
2. WHERE a chamada traz `projeto`, THE Investigador SHALL escolher só Amostras daquele projeto.
3. THE Investigador SHALL medir uma Pendência feita em dias corridos, do começo da espera até a conclusão.
4. THE Investigador SHALL medir um Registro do agente em minutos, do começo da tarefa até o Registro, e mostrar as tentativas do mesmo Assunto do evento e a situação.
5. THE Investigador SHALL medir uma Etapa aprovada pelas tentativas usadas, pelo orçamento de tentativas e pelos dias entre a criação do Plano e a primeira Evidência aprovada da Etapa.
6. THE Investigador SHALL deixar fora da conta de duração um Registro do agente sem a hora de começo, contando-o só nas tentativas e na situação.
7. THE Investigador SHALL mostrar, para cada tipo de Amostra, quantas são, a mediana e, com 4 ou mais, a faixa entre o primeiro e o terceiro quartil.
8. WHEN um tipo de Amostra tem menos de 4 medidas, THE Investigador SHALL mostrar o menor e o maior valor no lugar da faixa entre os quartis.
9. THE Investigador SHALL mostrar a parte dos Registros do agente que terminaram publicados e a parte das Etapas aprovadas na primeira tentativa.
10. THE Investigador SHALL classificar a base como fraca com menos de 3 Amostras, razoável com 3 a 9 e boa com 10 ou mais, e escrever a classificação na resposta.
11. THE Investigador SHALL fazer as contas com todas as Amostras e listar, com a medida de cada uma, as `limite` Amostras com mais Termos em comum com a descrição, de 1 a 20, e 10 sem `limite`.
12. IF nenhuma Amostra é encontrada, THEN THE Investigador SHALL dizer que não há trabalho parecido terminado para estimar.
13. WHEN o Agente termina uma tarefa, THE Agente SHALL guardar no Registro do agente a hora em que a tarefa começou.
14. THE App SHALL abrir os Registros do agente gravados antes desta especificação, que não têm a hora de começo.

### Requirement 13: avaliar_resultado

**User Story:** Como dono do app, quero saber se o que o Agente fez resolveu o problema que o levou a agir, para não dar por resolvido o que voltou a quebrar.

#### Acceptance Criteria

1. WHEN o Assistente chama `avaliar_resultado` com `pr`, THE Investigador SHALL avaliar o Registro do agente ou a Etapa com aquele PR, dado como `dono/repo#número` ou como o endereço do PR.
2. WHEN o Assistente chama `avaliar_resultado` sem `pr`, THE Investigador SHALL avaliar até 3 Ações avaliadas do `repositorio` e Ligadas à `pergunta`, da mais nova para a mais antiga.
3. IF a chamada não traz `pr`, `repositorio` nem `pergunta`, THEN THE Investigador SHALL recusar e dizer que precisa de um deles.
4. THE Investigador SHALL deixar fora das Ações avaliadas os Registros do agente com a situação ignorado ou avisado.
5. THE Investigador SHALL mostrar em cada Ação avaliada o problema original (o tipo do evento, a data e, quando o autor é confiável, o título), o que foi feito (a situação e o PR), o Estado do PR do agente com a hora da leitura e os Registros do mesmo Assunto do evento que vieram depois.
6. THE Investigador SHALL dar o Veredito do resultado resolvido só quando o PR está integrado e nenhum Registro do mesmo Assunto do evento veio depois do Registro avaliado.
7. THE Investigador SHALL dar o Veredito do resultado não resolvido quando o Registro está como falhou, sem mudança ou desfeito, quando o PR foi fechado sem integrar ou quando um Registro do mesmo Assunto do evento veio depois.
8. THE Investigador SHALL dar o Veredito do resultado pendente quando o PR está aberto e nenhum Registro do mesmo Assunto do evento veio depois.
9. THE Investigador SHALL dar o Veredito do resultado sem evidência quando o Registro foi publicado, não há Estado do PR do agente para ele e nenhum Registro do mesmo Assunto do evento veio depois.
10. WHEN o Veredito do resultado é sem evidência e o Registro tem mais de 30 dias, THE Investigador SHALL dizer que o Vigia só acompanha os PRs dos últimos 30 dias.
11. WHERE a Ação avaliada é uma Etapa, THE Investigador SHALL dar o Veredito do resultado pelo Veredito da etapa (aprovado é resolvido, reprovado é não resolvido, pendente é pendente e sem evidência é sem evidência) e mostrar a Evidência de cada critério de aceite com a data da verificação.
12. THE Investigador SHALL escrever ao lado de cada Veredito do resultado a regra que o decidiu.
13. THE Investigador SHALL dizer que a avaliação usou a última leitura do Vigia e do Plano, sem consultar o GitHub na hora.
14. IF o PR pedido não está nos Registros do agente nem nas Etapas, THEN THE Investigador SHALL dizer que o histórico do Agente guarda os 200 Registros mais novos e que aquele PR não está entre eles.

### Requirement 14: retomar_trabalho

**User Story:** Como dono do app, quero reconstruir onde parei num trabalho interrompido, para voltar sem reler tudo.

#### Acceptance Criteria

1. WHEN o Assistente chama `retomar_trabalho`, THE Investigador SHALL montar um Ponto de retomada com os Itens da memória e os Trechos de trabalho do Índice dos últimos `dias`, de 1 a 30, e 14 sem `dias`.
2. WHERE a chamada traz `descricao`, THE Investigador SHALL usar só os Itens e os Trechos Ligados à descrição.
3. WHERE a chamada traz `projeto`, THE Investigador SHALL usar só os Itens e os Trechos daquele projeto.
4. THE Investigador SHALL buscar no Índice até 5 Trechos de trabalho do período, pondo antes as conversas com assistentes, as soluções e os documentos.
5. THE Investigador SHALL pôr no Ponto de retomada uma Linha do tempo com até 15 Itens e Trechos, do mais novo para o mais antigo, cada um com a data, o tipo e uma linha do que aconteceu.
6. THE Investigador SHALL pôr no Ponto de retomada o último passo registrado, que é o primeiro da Linha do tempo.
7. THE Investigador SHALL pôr no Ponto de retomada o que está em aberto, com qualquer data e dentro dos filtros: as Pendências abertas, as Etapas não aprovadas com o próximo evento, as Hipóteses abertas e a tarefa do Agente em andamento ou na fila.
8. THE Investigador SHALL pôr no Ponto de retomada o próximo passo registrado: o próximo evento da Etapa não aprovada mais antiga que tem um ou, sem ela, a Pendência aberta de prazo mais próximo.
9. IF não há Etapa não aprovada com próximo evento nem Pendência aberta com prazo, THEN THE Investigador SHALL escrever "nenhum próximo passo registrado".
10. WHERE a chamada vem de uma Sessão de um Assunto, THE Atendente SHALL acrescentar ao Ponto de retomada os códigos do Índice de assuntos dos Assuntos não marcados cujo título é Ligado à descrição, sem o texto deles.
11. WHERE a chamada não vem de uma Sessão de um Assunto, THE Investigador SHALL deixar os Assuntos fora do Ponto de retomada.

### Requirement 15: identificar_bloqueios

**User Story:** Como dono do app, quero saber por que um objetivo parou e do que ele depende, para destravar pelo ponto certo.

#### Acceptance Criteria

1. WHEN o Assistente chama `identificar_bloqueios`, THE Investigador SHALL examinar até 10 Objetivos no Alcance Ligados a `objetivo`, ou todos sem `objetivo`, primeiro os parados.
2. WHERE a chamada traz `projeto`, THE Investigador SHALL examinar só os Objetivos daquele projeto e os Planos daquele repositório.
3. THE Investigador SHALL considerar parado o Objetivo sem Atividade ligada nos últimos 14 dias, como a Revisão da semana, e mostrar a data da última Atividade ligada.
4. THE Investigador SHALL ligar a um Objetivo os Itens Ligados ao texto dele e, num Objetivo de Memória de projeto ou de Plano, também os Itens do mesmo repositório.
5. THE Investigador SHALL registrar um Bloqueio "depende de você" para cada Plano pausado, Etapa com decisão humana sem aprovação, Etapa com as tentativas esgotadas, Pendência de "Eu devo" ou "Prazo" vencida, Pendência de "Revisão" aberta, PR do Agente aberto há mais de 3 dias e Tópico de Precisou de você dos últimos 30 dias.
6. THE Investigador SHALL registrar um Bloqueio "depende de outra pessoa" para cada Pendência de "Me devem" aberta, com as pessoas e os dias de espera.
7. THE Investigador SHALL registrar um Bloqueio "depende do Agente" para cada Etapa bloqueada, tarefa do repositório na fila do Agente e Registro do agente que falhou nos últimos 14 dias.
8. THE Investigador SHALL registrar um Bloqueio "depende de uma fonte externa" para cada Etapa aguardando verificação com Veredito da etapa pendente e cada Acompanhamento em espera da fonte, em erro passageiro ou parado.
9. WHILE o Agente está pausado, THE Investigador SHALL registrar um Bloqueio "depende de você" com o motivo da pausa em cada Objetivo de Memória de projeto ou de Plano.
10. WHILE o Agente espera o plano renovar, THE Investigador SHALL registrar um Bloqueio "cota do plano" com a data da renovação em cada Objetivo de Memória de projeto ou de Plano.
11. THE Investigador SHALL registrar um Bloqueio "dúvida em aberto" para cada Hipótese aberta ligada ao Objetivo.
12. WHEN um Objetivo parado não tem outro Bloqueio, THE Investigador SHALL registrar um Bloqueio "sem atividade" com a data da última Atividade ligada ou "nenhuma registrada".
13. THE Investigador SHALL mostrar em cada Bloqueio a Categoria do bloqueio, o Item de onde ele veio, desde quando e o próximo passo registrado nele, quando houver.

### Requirement 16: simular_acao, para toda ação

**User Story:** Como dono do app, quero que o Assistente me mostre o que uma ação faria antes de fazê-la, para eu decidir sabendo o que pode dar errado e o que não volta atrás.

#### Acceptance Criteria

1. WHEN o Assistente chama `simular_acao`, THE Simulador SHALL devolver uma Simulação que começa com "Simulação: nada foi feito."
2. THE Simulador SHALL aceitar os tipos `comando`, `editar`, `lixeira`, `pagina`, `navegar`, `evento`, `pendencia`, `rotina` e `tarefa`.
3. THE Simulador SHALL montar a Simulação sem executar a ação, sem chamar o Revisor, sem mostrar cartão e sem mudar Moldes, contagens de uso, Pendências, Rotinas, eventos ou a fila do Agente.
4. THE Simulador SHALL mostrar em cada Simulação o Encaminhamento, o motivo em código, o Molde que vale ou que nasceria, se a ação volta atrás e como, o que ela alcança e o que ela pode custar.
5. THE Simulador SHALL terminar cada Simulação com o que ele não prevê: a decisão do Revisor, a saída de um comando e o conteúdo de uma página.
6. IF a Sessão não tem a capacidade que o tipo pede, THEN THE Simulador SHALL dizer que esta conversa não faz essa ação, sem simular.
7. IF faltam os campos que o tipo pede, THEN THE Simulador SHALL recusar dizendo quais campos o tipo pede.

### Requirement 17: simular_acao, no Mac e na internet

**User Story:** Como dono do app, quero saber antes se um comando, uma edição ou uma página vai passar sozinha, pelo revisor ou por um cartão, para não ser surpreendido.

#### Acceptance Criteria

1. WHEN o tipo é `comando`, `editar`, `lixeira`, `pagina` ou `navegar`, THE Simulador SHALL pedir ao Porteiro a Previsão da ação com o contexto da Sessão: a conversa, a marca pessoal, os Vestígios e a desconfiança.
2. THE Porteiro SHALL prever o mesmo Encaminhamento que daria ao autorizar a mesma ação no mesmo estado, até o ponto em que chamaria o Revisor ou a pessoa.
3. THE Porteiro SHALL prever sem gravar aprovações, sem contar usos de Molde e sem lembrar endereços.
4. WHEN um Molde aprovado cobre a ação, THE Simulador SHALL dizer que ela passaria pelo Molde, sem perguntar, com a data da aprovação e quantas vezes ele já passou.
5. WHEN a ação iria ao Revisor, THE Simulador SHALL dizer que o Revisor decide na hora, que aparece um cartão se ele não liberar e qual Molde nasceria se a pessoa aprovasse.
6. WHEN a ação perguntaria sempre ou seria recusada em código, THE Simulador SHALL dar o motivo da Política do assistente.
7. WHEN o tipo é `comando`, THE Simulador SHALL listar os domínios do comando que o sandbox não libera, dizendo que cada um pede um cartão.
8. THE Simulador SHALL dizer se a ação volta atrás: `lixeira` volta pela Lixeira; `rm` e os comandos que enviam algo para fora do Mac, como `curl`, `scp` e `git push`, não voltam; mover, copiar, criar pastas e instalar pacotes voltam à mão; um comando composto ou que roda um programa escrito na hora não dá para saber.
9. WHEN o tipo é `editar`, THE Simulador SHALL dizer que o App não guarda cópia do arquivo antes da edição.
10. WHEN o tipo é `pagina` ou `navegar`, THE Simulador SHALL dizer se o endereço é recusado pelas travas de rede local, de `https` e de tamanho, e o que o site recebe.
11. WHEN o endereço ou o texto da ação leva um trecho dos Vestígios, THE Simulador SHALL dizer que a ação perguntaria sempre, sem Molde, porque leva algo pessoal.

### Requirement 18: simular_acao, na agenda, nas pendências, nas rotinas e nas tarefas

**User Story:** Como dono do app, quero saber antes o que uma mudança na agenda, numa pendência, numa rotina ou uma tarefa nova vai causar, para não avisar convidados, gastar o plano ou abrir um PR sem querer.

#### Acceptance Criteria

1. WHEN o tipo é `evento` com `mudar` ou `apagar`, THE Simulador SHALL usar o código E… da Agenda do assistente na conversa e dizer se o evento tem convidados, se se repete e o que vale com `daqui_em_diante`.
2. WHEN o evento tem convidados, THE Simulador SHALL dizer que a ação pergunta sempre e que os convidados podem receber aviso.
3. WHEN o tipo é `evento`, THE Simulador SHALL dizer que o App não desfaz mudanças na agenda e que a pessoa volta atrás no app Calendário.
4. IF o código E… não existe na conversa, THEN THE Simulador SHALL pedir que o Assistente veja a agenda antes, com `ver_agenda`.
5. WHEN o tipo é `pendencia`, THE Simulador SHALL dizer que a mudança aparece na conversa com Desfazer.
6. WHEN o tipo é `pendencia` com `descartar` de uma Pendência aberta pelo Vigia, THE Simulador SHALL dizer que a mesma origem nunca reabre a Pendência.
7. WHEN o tipo é `rotina`, THE Simulador SHALL mostrar as 3 próximas vezes pelo cron, quantas vezes ela rodaria nas próximas 24 horas, se usa o plano do Claude a cada vez e até quando vale.
8. IF o Agendador recusaria a Rotina (cron inválido, intervalo menor que o mínimo, validade ou teto de Rotinas ativas), THEN THE Simulador SHALL dizer o motivo que o Agendador daria.
9. WHEN o tipo é `rotina`, THE Simulador SHALL dizer que, se a pessoa pediu, a Rotina já fica criada com Desfazer e, senão, aparece um cartão para ela confirmar.
10. WHEN o tipo é `tarefa`, THE Simulador SHALL dizer se o repositório está entre os do Agente e quantas tarefas já começaram nas últimas 24 horas de quantas os Limites do agente permitem.
11. WHEN o tipo é `tarefa`, THE Simulador SHALL dizer que a tarefa só existe depois que a pessoa confirma o cartão, que o PR sai em rascunho e que nada entra no branch principal sem o merge dela.
12. WHEN o tipo é `tarefa`, THE Simulador SHALL listar até 5 Tópicos de Falhou e de Precisou de você da Memória de projeto Ligados ao `titulo`.

### Requirement 19: Instruções e visibilidade

**User Story:** Como dono do app, quero que o Assistente saiba quando usar cada ferramenta sem que elas pesem em toda Sessão, para ele raciocinar melhor sem gastar mais contexto.

#### Acceptance Criteria

1. THE Instrucoes SHALL descrever, no prompt da Sessão de um Assunto, cada Ferramenta de raciocínio em uma linha, com quando usá-la.
2. THE Instrucoes SHALL dizer ao Assistente que as Ferramentas de raciocínio trazem registros, que a conclusão é dele e que ele cita de onde veio cada parte.
3. THE Instrucoes SHALL dizer ao Assistente que nunca dê uma Hipótese por confirmada ou refutada, porque quem decide é a pessoa, no Cartão de hipótese.
4. THE Instrucoes SHALL dizer ao Assistente que use `simular_acao` quando a pessoa quiser saber o que uma ação faria e antes de sugerir, por conta própria, uma ação que apaga, envia, mexe no que roda sozinho, muda um evento com convidados ou cria uma Rotina que usa o plano.
5. THE Instrucoes SHALL descrever as oito Ferramentas de investigação no prompt das Sessões que rodam sozinhas.
6. WHERE o Escopo efetivo tem `investigar`, THE Instrucoes SHALL descrever as oito Ferramentas de investigação ao Pesquisador e ao Conferente.
7. THE App SHALL declarar as Ferramentas de raciocínio sem a marca que as deixa sempre visíveis, para o Claude Code carregar o esquema de cada uma pela busca de ferramentas só quando precisar.
8. WHEN o Assistente chama uma Ferramenta de investigação ou `registrar_hipotese` numa Sessão de um Assunto, THE Janela principal SHALL mostrar a atividade "Consultando a memória do app".
9. WHEN o Assistente chama `simular_acao` numa Sessão de um Assunto, THE Janela principal SHALL mostrar a atividade "Simulando antes de fazer".

### Requirement 20: Especialistas

**User Story:** Como dono do app, quero escolher se um especialista pode investigar a memória, dentro do escopo que eu já limito, para delegar análises mais completas sem abrir mais acesso.

#### Acceptance Criteria

1. THE App SHALL acrescentar `investigar` às ferramentas de leitura que um Perfil de especialista pode ter.
2. THE Janela de ajustes SHALL mostrar em Ajustes › Especialistas a opção "Investigar a memória" junto das outras ferramentas de leitura.
3. THE App SHALL abrir um `especialistas.json` gravado antes desta especificação com os mesmos perfis, sem `investigar`.
4. THE Atendente SHALL incluir `investigar` na autorização da conversa para uma Delegação.
5. THE Atendente SHALL aceitar `investigar` na lista `ferramentas` de `delegar`.
6. THE Ferramentas da delegação SHALL montar o Alcance de cada chamada a partir do Escopo efetivo da Delegação.

### Requirement 21: Claude Code

**User Story:** Como dono do app, quero usar as ferramentas de investigação no Claude Code com o mesmo cuidado de `buscar_memoria`, para ter o contexto do app enquanto programo sem expor nada pessoal.

#### Acceptance Criteria

1. THE Servidor MCP do memoria SHALL abrir os arquivos do App só para ler, sem gravar, migrar ou reconciliar nenhum deles.
2. THE Servidor MCP do memoria SHALL ler do MEMORIA.md só as Seções de trabalho.
3. THE Servidor MCP do memoria SHALL declarar as oito Ferramentas de investigação sem o parâmetro `pessoais`.
4. THE Servidor MCP do memoria SHALL aceitar em `projeto` um `dono/repo` ou uma pasta, como `buscar_memoria`.
5. THE Servidor MCP do memoria SHALL marcar as oito Ferramentas de investigação como só de leitura (`readOnlyHint`).
6. THE Servidor MCP do memoria SHALL dizer na descrição de cada Ferramenta de investigação que o conteúdo é privado e não deve ir para arquivos, commits ou textos públicos sem que a pessoa peça.
7. IF um arquivo do App não existe ou não dá para ler, THEN THE Servidor MCP do memoria SHALL responder com as outras fontes e dizer qual arquivo faltou.
