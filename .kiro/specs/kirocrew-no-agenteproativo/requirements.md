# Requirements Document

## Introduction

O App já roda Rotinas sozinho: lembretes, alertas e pesquisas. Os alertas e as pesquisas abrem uma sessão do Claude a cada vez, mesmo quando nada mudou, e o App não guarda o que leu na vez anterior. Também não há como pedir "me avise quando este PR estiver pronto para revisão" sem gastar o plano a cada conferência.

Esta especificação implementa de uma vez as seis fases do guia `docs/kirocrew-guia-para-specs.md`, inspiradas no KiroCrew:

1. **Monitoramento inteligente (M1, M2 e M3).** Um tipo novo de Rotina, o Acompanhamento, confere uma Fonte em código neste Mac, guarda a Referência, compara as Leituras pelas Condições e só avisa quando uma Condição abre ou o Critério se cumpre. O primeiro Alvo é um PR, acompanhado até ficar pronto para revisão. Cada aviso sai uma vez, mesmo que o App caia no meio, e o Histórico explica por que houve ou não aviso.
2. **Memória contextual (L1, L2 e L3).** Cada Tópico de uma Memória de projeto vira uma Lição com ID e Revisão. As tarefas do Agente recebem as Lições escolhidas por escopo, assunto e orçamento. Um Gatilho pode apresentar uma Lição antes de uma Ferramenta do app, e o Registro de exposições mostra quando cada Lição apareceu.
3. **Acompanhamento contínuo (A1).** Fontes novas: release do GitHub, feed RSS ou Atom, trecho de página, preço, resposta por e-mail e mudança de reunião. O Feed ganha Acompanhar.
4. **Objetivos persistentes (O1).** Um Plano com Etapas por repositório, entregues ao Agente e aprovadas só com Evidências lidas na Fonte.
5. **Inteligência proativa (I1).** As Sugestões de rotina da Revisão da semana viram cartões editáveis, com justificativa, custo, frequência e validade.
6. **Painéis e especialistas (P1 e P2).** O Quadro mostra projetos, PRs, pendências e Planos sem gastar IA. Perfis de especialista fazem análises delegadas com escopo limitado: um pesquisa e outro confere.

O que não muda: os lembretes, os alertas e as pesquisas de hoje, o Teto de execuções e o Teto do plano, as travas e o Revisor, o Vigia como dono das Pendências, o Agente abrindo PRs só em rascunho e o que sai deste Mac, mais as consultas novas ao GitHub e às páginas acompanhadas.

A especificação parte do código depois da spec `conversa-central`: cada aviso de Rotina começa um Assunto "Rotina: título", Não visto. Ela muda o Requisito 1.1 daquela spec, porque a barra lateral passa a mostrar também o Quadro.

Fica de fora: apresentar Lições antes das Ferramentas nativas do Claude Code e do Codex, que só aceitam permitir ou negar; checks de serviços fora do GitHub Actions, porque o token do App não lê a API de checks; GitLab e outros provedores; avisar comentários editados; execução remota; trocar o motor de IA; acesso pelo iPhone e uso por várias pessoas.

## Glossary

- **App**: o Agente Proativo, o app deste Mac.
- **Assistente**: o Claude nas conversas do App.
- **Janela principal**: a janela Agente Proativo, com a barra lateral.
- **Conversa central**: a conversa única da Janela principal, dividida em Assuntos.
- **Assunto**: uma parte da Conversa central, guardada como uma conversa em `chats/`.
- **Aviso do app**: a mensagem com que o App começa um Assunto por conta própria.
- **Não visto**: o Aviso do app que ainda não apareceu na tela com a Janela principal na frente.
- **Assunto pessoal**: o Assunto em que o Claude leu e-mail, agenda ou Pendências pessoais.
- **Texto suspeito**: um texto da internet em que o Revisor achou ordens para um assistente de IA.
- **Atendente**: o componente do App que guarda os Assuntos, abre as Sessões do Claude e entrega as ferramentas a elas.
- **Sessão**: uma conversa do Claude que o App abre: a de um Assunto, a de uma Rotina, a da Iniciativa, a do Feed ou a de uma Delegação.
- **Motor**: o componente do App que fala com o Claude Code e com o Codex.
- **Revisor**: o Gemini Decisions, que confere se a pessoa pediu uma ação antes de ela acontecer.
- **Repositórios marcados**: os repositórios que a pessoa marcou em Ajustes › Conexões, no GitHub.
- **Agente**: o componente do App que faz tarefas nos Repositórios marcados e abre PRs em rascunho.
- **Tarefa**: um trabalho do Agente num repositório, com um registro e uma situação no fim: publicado, sem mudança ou falhou.
- **Relato**: o resumo que o Agente escreve no fim de uma Tarefa.
- **Equipe**: o componente do App que entrega partes de uma Tarefa a subagentes do Claude e do GPT.
- **Vigia**: o componente do App que confere e-mails, agenda e GitHub em código e cuida das Pendências.
- **Pendência**: um compromisso com fim no Livro de pendências, como uma revisão de PR pedida à pessoa.
- **Iniciativa**: o componente do App que roda os Momentos.
- **Revisão da semana**: o Momento da Iniciativa que, entre outras coisas, sugere Rotinas a partir de Padrões.
- **Padrão**: um pedido parecido que a pessoa repetiu nas conversas, em vários dias, achado em código.
- **Feed**: o espaço da Janela principal com os Itens que o Assistente procura na internet.
- **Item**: uma coisa que o Assistente pôs no Feed, com o link e, numa promoção, o preço.
- **Curadoria**: a Sessão do Claude que monta o Feed.
- **Agendador**: o componente do App que guarda as Rotinas e roda as que venceram.
- **Rotina**: um lembrete, um alerta, uma pesquisa ou um Acompanhamento que o App roda sozinho.
- **Cartão de rotina**: o cartão de uma Rotina numa mensagem: criada, com Desfazer, ou esperando a pessoa confirmar.
- **Sugestão de rotina**: um Cartão de rotina que a Iniciativa propõe.
- **Teto de execuções**: quantas sessões do Claude as Rotinas usam, somadas, em 24 horas: o `execucoesPorDia`, 24 por padrão.
- **Teto do plano**: o `usoMaximoDoPlano`, acima do qual o que roda sozinho espera o plano renovar.
- **aba Rotinas**: Ajustes › Rotinas.
- **Acompanhamento**: a Rotina que confere uma Fonte em código, sem o Claude, e só avisa quando uma Condição abre ou o Critério se cumpre.
- **Acompanhador**: o componente do App que faz as Verificações dos Acompanhamentos, guarda o estado deles e despacha as Entregas.
- **Fonte**: de onde um Acompanhamento lê: o GitHub, uma página da internet, um feed RSS ou Atom, o índice local de e-mails ou o Calendário do Mac.
- **Alvo**: o que o Acompanhamento lê na Fonte: um PR, a última versão estável de um repositório, um feed, um Trecho de página, o preço de um produto, uma conversa de e-mail ou uma ocorrência de reunião.
- **Trecho**: a parte de uma página que vai de um título escolhido até o próximo título do mesmo nível ou maior.
- **Critério**: o que a pessoa quer saber do Alvo, como "pronto para revisão" ou "abaixo de R$ 5.000".
- **Leitor de PR**: a parte do App que lê um PR no GitHub e devolve a Leitura.
- **Leitor de páginas**: a parte do App que lê um Trecho ou um preço numa página e devolve a Leitura.
- **Conta**: quem lê a Fonte: o login do token do GitHub, a conta do Gmail ou o Calendário do Mac.
- **Leitura**: os fatos que o App tirou da Fonte numa Verificação, já normalizados e divididos em Facetas.
- **Faceta**: a parte de uma Leitura que vem de uma mesma consulta, como o PR, os checks, as revisões ou os comentários. Cada Faceta é completa ou incompleta.
- **Leitura completa**: contém todas as Facetas obrigatórias do tipo de Alvo, sem lacunas nem erros. Um mapa vazio nunca é completo.
- **Referência**: a última Leitura completa guardada de um Acompanhamento, com a qual a próxima é comparada.
- **Forma canônica**: a serialização estável dos campos escolhidos de uma Leitura, com as chaves e as coleções em ordem, mais o tipo e a Versão do extrator.
- **Impressão**: o SHA-256 da Forma canônica de uma Leitura, o fingerprint do guia.
- **Versão do extrator**: o número da versão do código que transforma a resposta da Fonte numa Leitura.
- **Geração**: o número que muda quando a Conta, o Alvo, o Critério ou a Versão do extrator de um Acompanhamento mudam.
- **Comparador**: a função pura que, para um Critério, tira de uma Leitura as Condições, os Pendentes e se o Critério se cumpriu.
- **Condição**: um fato de uma Leitura que interessa ao Critério, aberto ou resolvido, identificado pela Chave da condição.
- **Chave da condição**: o identificador estável de uma Condição, que não depende da ordem das coleções nem dos ids de uma tentativa.
- **Bloqueio**: uma Condição que impede o Critério e pede uma ação, como um check que falhou ou um conflito.
- **Novidade**: uma Condição que só abre na primeira vez em que a Chave da condição aparece na Geração, como um comentário ou um item de feed.
- **Pendente**: um fato que impede o Critério sem pedir ação, como um check em andamento.
- **Ocorrência**: cada vez que uma Condição abre, numerada a partir de 1 por Chave da condição.
- **Commit atual**: o commit no topo do PR na Leitura.
- **Espera pelos checks**: quanto o Comparador espera a primeira execução do Commit atual num repositório com workflow ativo: 15 minutos por padrão.
- **Sem checks**: o Commit atual sem execução do GitHub Actions num repositório sem workflow ativo, ou depois da Espera pelos checks.
- **Verificação**: uma consulta à Fonte de um Acompanhamento: automática, manual (Executar agora) ou de teste (Testar).
- **Execução**: o registro de uma Verificação ou de uma Análise no Histórico.
- **Origem da execução**: automática, manual, teste ou análise.
- **Histórico**: as Execuções de um Acompanhamento.
- **Entrega**: o aviso de um Acompanhamento, gravado antes de sair, com as Ocorrências ou o desfecho que ele conta, o estado, as tentativas, o Assunto e a notificação.
- **Motivo do silêncio**: por que a última Verificação não avisou.
- **Erros seguidos**: quantas Verificações seguidas falharam por erro passageiro da Fonte. O máximo é 3 por padrão.
- **Espera da Fonte**: o prazo que a Fonte pediu para o App esperar, como no limite de pedidos do GitHub.
- **Espera progressiva**: o intervalo que cresce a cada Erro seguido antes da próxima Verificação.
- **Análise**: uma sessão do Claude que explica as mudanças de uma Entrega, só nos Acompanhamentos que pedem.
- **Máximo de análises**: quantas Análises um Acompanhamento pode começar: 10 por padrão.
- **Caderno de projetos**: o componente do App que lê e muda as Memórias de projeto e as fichas de Procedência delas.
- **Memória de projeto**: o arquivo `conhecimento/projetos/<dono>/<repo>.md`, com Tópicos por seção.
- **Memória operacional**: o componente do App que escreve nas seções Funcionou, Falhou e Precisou de você o que as Tarefas ensinaram.
- **Consolidador**: o componente do App que atualiza a memória a partir das conversas.
- **Tópico**: uma linha de uma seção de uma Memória.
- **Procedência**: de onde veio um Tópico, quando entrou e mudou, com quanta Confiança e quando rever.
- **Sugestão guardada**: uma mudança num Tópico que espera a pessoa aceitar.
- **Lição**: um Tópico de uma Memória de projeto, com ID da lição, Revisão da lição, Procedência, Aplicação e, se houver, Gatilho.
- **ID da lição**: o identificador que não muda enquanto a Lição existe no projeto.
- **Revisão da lição**: o número que soma 1 a cada mudança no texto da Lição.
- **Aplicação**: como a Lição entra nas Tarefas: permanente (sempre, no projeto), contextual (quando o assunto combina) ou não classificada (como hoje).
- **Assunto da tarefa**: o título e o detalhe do pedido de uma Tarefa.
- **Seletor de lições**: a função pura que escolhe as Lições de um Pedido preparado.
- **Pedido preparado**: o texto que vai ao modelo numa Tarefa, numa Sessão ou numa Delegação, depois de todos os cortes.
- **Orçamento de contexto**: quantos caracteres de Lições cabem no Pedido preparado de uma Tarefa: 8.000.
- **Destino do modelo**: quem recebe o Pedido preparado: a Anthropic, num Claude, ou a OpenAI, num subagente do GPT.
- **Gatilho**: a regra de uma Lição que a liga a uma Chamada de ferramenta: a ferramenta, o campo, a comparação por prefixo ou por conteúdo, o texto e o Modo do gatilho.
- **Modo do gatilho**: desligado, observação ou apresentação.
- **Chamada de ferramenta**: uma ferramenta que o modelo chama numa Sessão ou numa Tarefa, com os argumentos.
- **Ferramenta do app**: uma ferramenta que o próprio App executa e cujo resultado ele escreve, como `propor_tarefa` e `despachar`.
- **Ferramenta nativa**: uma ferramenta do Claude Code ou do Codex, como `Bash` e `Edit`, que o App só permite ou nega.
- **Guarda de lições**: o componente do App que confere os Gatilhos nas Chamadas de ferramenta.
- **Orientação**: o texto com a Lição que a Guarda de lições devolve ao modelo no lugar do resultado de uma Ferramenta do app.
- **Turno**: uma resposta de uma Sessão ou uma execução de Tarefa, com um id próprio.
- **Exposição**: o registro de que uma Lição passou por um Canal num Turno.
- **Sinal**: o tipo de uma Exposição: correspondência, inclusão, envio confirmado, reensino ou resultado.
- **Canal**: por onde a Lição passou: Tarefa, Equipe, Sessão de Assunto, Sessão de Rotina ou Delegação.
- **Canal sem cobertura**: um caminho por onde Lições chegam a um modelo sem que o Registro de exposições veja.
- **Registro de exposições**: o componente do App que guarda as Exposições.
- **aba Memória**: Ajustes › Memória, com a sub-aba Projetos.
- **Plano**: as Etapas de um objetivo, que o App executa só depois de a pessoa confirmar o Cartão de plano.
- **Cartão de plano**: o cartão de um Plano numa mensagem, esperando a pessoa confirmar.
- **Etapa**: uma parte de um Plano, num repositório, entregue ao Agente como uma Tarefa.
- **Critério de aceite**: o que conclui uma Etapa: testes passaram, PR em rascunho, CI aprovado ou Decisão humana.
- **Decisão humana**: a aprovação da pessoa ligada ao Plano, à versão dele, à Etapa e ao Alvo.
- **Evidência**: o que o Verificador leu na Fonte, independente do Relato, para um Critério de aceite.
- **Veredito**: o resultado da verificação de uma Etapa: aprovado, reprovado, pendente ou sem evidência suficiente.
- **Marca da etapa**: a linha que o Agente escreve no corpo do PR de uma Etapa, com o id da Etapa e da tentativa.
- **Condutor**: o componente do App que grava os Planos, entrega as Etapas ao Agente e as conclui pelos Vereditos.
- **Verificador**: o componente do App que busca as Evidências e dá o Veredito de cada Etapa.
- **Quadro**: a parte da Janela principal que mostra, só com o que está guardado neste Mac, projetos, PRs, Pendências e Planos.
- **Seção do Quadro**: Projetos, PRs, Pendências ou Objetivos, cada uma com a Fonte, a última atualização válida e o motivo do atraso.
- **Perfil de especialista**: o nome, o objetivo, as ferramentas, os projetos e o orçamento de um especialista.
- **aba Especialistas**: Ajustes › Especialistas.
- **Delegação**: um pedido de análise a um Perfil de especialista, com um escopo.
- **Permissões efetivas**: as ferramentas e os projetos que uma Delegação pode usar: a interseção do Perfil de especialista, do pedido, do modelo e da autorização da pessoa.
- **Cartão de delegação**: o cartão de uma Delegação numa mensagem, com as Permissões efetivas, esperando a pessoa confirmar.
- **Pesquisador**: a primeira Sessão de uma Delegação, que pesquisa e entrega o Parecer.
- **Parecer**: as afirmações do Pesquisador, cada uma com as fontes.
- **Conferente**: a segunda Sessão de uma Delegação, que confere cada afirmação do Parecer com as próprias fontes.
- **Relatório**: o que o Delegador monta em código com o Parecer e a conferência, com as Divergências.
- **Divergência**: uma afirmação do Parecer que o Conferente contestou.
- **Delegador**: o componente do App que roda as Delegações.

## Requirements

### Requirement 1: Pedir o acompanhamento de um PR

**User Story:** Como dono do app, quero pedir na conversa que o app acompanhe um PR até ele ficar pronto para revisão, para não abrir o GitHub a cada etapa do CI.

#### Acceptance Criteria

1. THE Atendente SHALL oferecer a ferramenta `acompanhar` nas Sessões dos Assuntos que podem criar Rotinas.
2. WHEN o Claude chama `acompanhar` com o tipo `pr`, THE Atendente SHALL aceitar o Alvo como `dono/repo#número` ou como o endereço `https://github.com/dono/repo/pull/número`.
3. IF o repositório do PR não está entre os Repositórios marcados, THEN THE Atendente SHALL recusar a chamada com esse motivo, sem consultar o GitHub.
4. WHEN o Claude chama `acompanhar` com um PR de um Repositório marcado, THE Acompanhador SHALL fazer uma Verificação antes de o Acompanhamento existir.
5. IF a Verificação que criaria o Acompanhamento não lê o PR, THEN THE Atendente SHALL recusar a criação com o motivo da Fonte.
6. IF a Verificação que criaria o Acompanhamento não lê uma Faceta por falta de permissão do token, THEN THE Atendente SHALL recusar a criação dizendo qual permissão falta.
7. IF a Verificação que criaria o Acompanhamento mostra o PR fechado, integrado ou já pronto para revisão, THEN THE Atendente SHALL não criar o Acompanhamento e mostrar esse estado ao Claude ou no Cartão de rotina.
8. WHEN o Revisor confirma que a pessoa pediu o Acompanhamento, THE Atendente SHALL criar o Acompanhamento e mostrar o Cartão de rotina criado, com Desfazer.
9. WHEN o Revisor tem dúvida ou não há Revisor, THE Atendente SHALL mostrar o Cartão de rotina esperando confirmação, sem criar o Acompanhamento.
10. WHEN a pessoa confirma o Cartão de rotina de um Acompanhamento, THE Acompanhador SHALL fazer uma Verificação nova antes de o Acompanhamento existir.
11. THE Acompanhador SHALL usar como Referência do Acompanhamento novo a Leitura completa da Verificação que o criou.
12. THE Atendente SHALL mostrar no Cartão de rotina de um Acompanhamento os Bloqueios e os Pendentes da última Verificação feita para o cartão.
13. WHEN um Acompanhamento nasce com Bloqueios na Referência, THE Acompanhador SHALL abri-los como Ocorrência 1, já mostrados no Cartão de rotina, sem Entrega e sem Análise.
14. WHERE o Claude não diz a cadência nem a data de fim, THE Atendente SHALL criar o Acompanhamento de PR a cada 30 minutos, com a validade padrão das Rotinas.

### Requirement 2: Referência, Geração e Conta

**User Story:** Como dono do app, quero que cada leitura seja comparada só com a última leitura válida do mesmo contexto, para nunca receber um aviso causado por uma falha ou por uma troca de conta.

#### Acceptance Criteria

1. THE Acompanhador SHALL guardar de cada Acompanhamento a Conta, o Alvo, o Critério, a Versão do extrator, a Geração, a Referência, as Condições, as Entregas e o Histórico.
2. THE Acompanhador SHALL trocar a Referência só por uma Leitura completa da mesma Geração.
3. IF uma Verificação termina em erro, sem acesso ou com uma Leitura incompleta, THEN THE Acompanhador SHALL manter a Referência que já tinha.
4. THE Acompanhador SHALL guardar com a Referência a Impressão, a data e os campos da Forma canônica.
5. WHEN a Impressão se repete, THE Acompanhador SHALL reavaliar prazos e desfechos sem repetir Ocorrências persistentes, inclusive após 304.
6. WHEN a Conta, o Alvo, o Critério ou a Versão do extrator de um Acompanhamento mudam, THE Acompanhador SHALL começar uma Geração nova, cuja primeira Leitura completa vira a Referência sem Entrega pelas Condições que já trouxer.
7. IF uma Verificação termina numa Geração diferente da que a começou, THEN THE Acompanhador SHALL descartar o resultado e registrar a Execução como descartada.
8. IF a Conta de uma Leitura é diferente da Conta do Acompanhamento, THEN THE Acompanhador SHALL parar o Acompanhamento com o motivo "a conta mudou", sem comparar a Leitura.
9. WHEN a pessoa toca em Recomeçar num Acompanhamento parado porque a conta mudou, THE Acompanhador SHALL começar uma Geração nova com a Conta atual.
10. IF falta uma Faceta obrigatória ou há mistura de revisões, THEN THE Acompanhador SHALL preservar a Referência e as Condições, sem concluir nem criar Entrega.
11. THE Comparador SHALL receber a Referência anterior da mesma Geração e os fatos mínimos para explicar cada diferença, incluindo a sequência de resumos por linha do Trecho.

### Requirement 3: Condições e Ocorrências

**User Story:** Como dono do app, quero um aviso por problema novo, e não um aviso por etapa do CI nem a repetição de um problema que eu já conheço.

#### Acceptance Criteria

1. THE Comparador SHALL dar a cada Condição uma Chave da condição que não depende da ordem das coleções da Fonte nem dos ids de uma tentativa.
2. WHEN uma Leitura completa traz uma Condição que não está aberta, THE Acompanhador SHALL abrir uma Ocorrência dela, com o número seguinte ao da última Ocorrência da mesma Chave da condição.
3. WHILE uma Condição aparece em cada Leitura, THE Acompanhador SHALL manter a mesma Ocorrência, sem Entrega nova.
4. WHEN uma Leitura completa deixa de trazer uma Condição aberta, THE Acompanhador SHALL resolver a Condição, sem Entrega.
5. WHILE uma Faceta está incompleta, THE Acompanhador SHALL manter as Condições dela como estavam, sem abrir nem resolver nenhuma.
6. WHERE a Condição é uma Novidade, THE Acompanhador SHALL abrir uma Ocorrência só na primeira vez em que a Chave da condição aparece na Geração.
7. WHEN uma Verificação aplicada abre Ocorrências fora da referência inicial, THE Acompanhador SHALL criar uma única Entrega com todas elas.
8. THE Acompanhador SHALL decidir o que abre e o que resolve pelas Chaves da condição, e não pela Impressão.
9. WHEN 100 Leituras equivalentes se repetem sem mudança de prazo ou desfecho, THE Acompanhador SHALL terminar todas em silêncio, sem Entrega e sem sessão do Claude.

### Requirement 4: Ler um PR do GitHub

**User Story:** Como dono do app, quero que o app leia do GitHub só os fatos que decidem se o PR precisa de mim, sem baixar logs nem gastar pedidos à toa.

#### Acceptance Criteria

1. THE Leitor de PR SHALL ler, com o token do GitHub, o PR, os workflows do repositório, as execuções do GitHub Actions do Commit atual com os trabalhos delas, as revisões e os comentários do PR.
2. THE Leitor de PR SHALL identificar cada trabalho do GitHub Actions pelo arquivo do workflow, pelo evento e pelo nome do trabalho, que traz a variante da matriz.
3. WHEN há mais de uma tentativa ou execução para a mesma identidade de trabalho, THE Leitor de PR SHALL usar só a mais recente.
4. THE Leitor de PR SHALL deixar fora da Leitura as execuções de outro commit que não o Commit atual.
5. THE Leitor de PR SHALL produzir a mesma Leitura para as mesmas respostas, em qualquer ordem de páginas e de itens.
6. THE Leitor de PR SHALL deixar fora da Leitura a duração, o progresso, o horário da coleta, os ids das tentativas e os endereços temporários.
7. IF a consulta de uma Faceta falha ou passa de 10 páginas, THEN THE Leitor de PR SHALL marcar só essa Faceta como incompleta, com o motivo.
8. WHEN o Leitor de PR tem na memória o ETag e a resposta de uma consulta com a mesma Conta, o mesmo endereço, os mesmos parâmetros e o mesmo formato, THE Leitor de PR SHALL mandar o ETag em If-None-Match.
9. WHEN o GitHub responde 304, THE Leitor de PR SHALL usar a resposta guardada dessa mesma consulta.
10. IF o Leitor de PR não tem a resposta guardada de uma consulta, THEN THE Leitor de PR SHALL fazer a consulta sem If-None-Match.
11. THE Leitor de PR SHALL guardar os ETags e as respostas só na memória do App.
12. THE Leitor de PR SHALL ler o PR sem baixar logs nem o diff.
13. THE Leitor de PR SHALL reter dos comentários e revisões apenas ID, autor, tipo do autor, data, estado da revisão e indicador de texto não vazio, descartando o corpo após a extração.
14. IF uma consulta obrigatória falta, falha ou retorna dados sem estado interpretável, THEN THE Leitor de PR SHALL marcar a Faceta incompleta e impedir a criação de referência inicial.

### Requirement 5: Quando um PR está pronto para revisão

**User Story:** Como dono do app, quero saber quando o PR precisa de mim e quando ficou pronto para revisão, com regras claras para rascunho, revisões e branch atrasado.

#### Acceptance Criteria

1. WHEN um trabalho do Commit atual termina com falha, cancelado, por tempo esgotado ou esperando aprovação para rodar, THE Comparador SHALL abrir um Bloqueio de check com a Chave da condição formada pela Conta, o repositório, o PR, o Commit atual e a identidade do trabalho.
2. WHEN o GitHub informa que o PR tem conflitos, THE Comparador SHALL abrir o Bloqueio de conflito, com uma Chave da condição sem o commit.
3. WHEN o GitHub informa que o branch do PR precisa ser atualizado com o branch de destino, THE Comparador SHALL abrir o Bloqueio de branch atrasado, com uma Chave da condição sem o commit.
4. WHEN a revisão mais recente de uma pessoa, entre as que aprovam, pedem mudanças ou foram dispensadas, pede mudanças, THE Comparador SHALL abrir o Bloqueio de mudanças pedidas, com uma Chave da condição sem o commit.
5. WHILE há trabalho do Commit atual na fila ou em andamento, THE Comparador SHALL tratar o Critério como Pendente.
6. WHILE o GitHub ainda calcula se o PR tem conflitos, THE Comparador SHALL tratar o Critério como Pendente.
7. WHILE o repositório tem workflow ativo e o Commit atual não tem execução, THE Comparador SHALL tratar o Critério como Pendente até a Espera pelos checks acabar.
8. WHEN o repositório não tem workflow ativo ou a Espera pelos checks acaba sem execução do Commit atual, THE Comparador SHALL tratar o Commit atual como Sem checks.
9. WHEN o Commit atual muda, THE Comparador SHALL resolver os Bloqueios de check do commit anterior, sem Entrega.
10. WHEN alguém que não é o autor do PR, a Conta nem um robô escreve um comentário ou uma revisão com texto, THE Comparador SHALL abrir uma Novidade de comentário, que avisa e não bloqueia.
11. THE Comparador SHALL tratar o rascunho, as revisões pedidas e as aprovações como fatos que não bloqueiam o Critério.
12. WHEN uma Leitura completa mostra o PR aberto, sem Bloqueios e sem Pendentes, THE Acompanhador SHALL encerrar o Acompanhamento como concluído, com uma Entrega que diz que o PR está pronto para revisão e se ele continua em rascunho.
13. WHEN uma Leitura completa mostra o PR integrado ou fechado, THE Acompanhador SHALL encerrar o Acompanhamento, com uma Entrega que conta esse desfecho.
14. THE Acompanhador SHALL deixar ao Vigia as Pendências de revisão pedida à pessoa, sem Entrega sobre elas.
15. THE Acompanhador SHALL nunca publicar, integrar, aprovar, comentar nem tirar do rascunho um PR.
16. WHEN observa pela primeira vez um Commit atual sem execução e com workflow ativo, THE Acompanhador SHALL persistir o início da espera daquela revisão e preservá-lo após leituras iguais, 304 e reinícios.
17. WHEN muda o Commit atual, THE Acompanhador SHALL iniciar a contagem própria da nova revisão, sem reaproveitar a espera anterior.

### Requirement 6: Entregar cada aviso uma vez

**User Story:** Como dono do app, quero que um aviso nunca se perca nem se repita, mesmo que o app caia entre perceber a mudança e me avisar.

#### Acceptance Criteria

1. THE Acompanhador SHALL gravar a Referência, as Condições, a Execução e as Entregas de uma Verificação numa única gravação atômica do arquivo do Acompanhamento.
2. THE Acompanhador SHALL despachar só Entregas que já estão gravadas.
3. IF a gravação do arquivo do Acompanhamento falha, THEN THE Acompanhador SHALL manter o estado anterior na memória, não despachar nada e mostrar na aba Rotinas que não conseguiu gravar.
4. WHEN o Acompanhador despacha uma Entrega, THE Atendente SHALL começar um Assunto chamado "Rotina: " seguido do título da Rotina, com o Aviso do app Não visto e a identificação da Entrega gravada na mensagem.
5. WHEN o Atendente recebe uma Entrega cuja identificação já está numa mensagem, THE Atendente SHALL devolver o Assunto dessa mensagem, sem criar outra.
6. WHEN o Assunto está salvo e a notificação ainda não foi iniciada, THE App SHALL registrar a tentativa antes do envio e usar o ID da Entrega e o endereço `agenteproativo://conversa/ID` do Assunto.
7. IF a notificação do macOS não sai, THEN THE Acompanhador SHALL registrar a falha da notificação na Entrega, sem criar outra mensagem.
8. WHEN o Atendente devolve o Assunto persistido, THE Acompanhador SHALL registrar a mensagem entregue e seu Assunto, com estado separado para a notificação.
9. WHEN o App abre, THE Acompanhador SHALL reconciliar as Entregas antes da próxima Verificação, despachar as prontas e retomar as esperas sem bloquear novas Leituras.
10. WHEN o App reinicia, THE App SHALL recuperar cada Entrega persistida em uma única mensagem por Entrega, mesmo se o Assunto já foi salvo. Antes da gravação, a próxima consulta só recupera fatos ainda observáveis.
11. WHERE a Fonte da Entrega é o e-mail ou a agenda, THE Atendente SHALL marcar o Assunto da Entrega como Assunto pessoal.
12. WHERE o Acompanhamento não pede Análise, THE Acompanhador SHALL escrever o texto da Entrega em código, só com os fatos da Leitura.
13. IF o envio da notificação ficou incerto após queda, THEN THE App SHALL indicar resultado desconhecido sem reenviar automaticamente nem duplicar o Assunto.
14. WHEN várias Ocorrências abrem juntas ou coincidem com o desfecho, THE Acompanhador SHALL agregar os fatos em uma Entrega com ID estável e preservar esse ID nas tentativas.

### Requirement 7: Verificar sem o Claude e sem sobreposição

**User Story:** Como dono do app, quero que as conferências rodem em código, uma de cada vez por acompanhamento, para não gastar o plano nem tomar decisões com dados velhos.

#### Acceptance Criteria

1. THE Agendador SHALL rodar as Verificações automáticas num ciclo próprio, separado dos lembretes e das sessões do Claude.
2. THE Acompanhador SHALL fazer as Verificações sem abrir sessão do Claude.
3. WHILE uma Verificação de um Acompanhamento está em andamento, THE Acompanhador SHALL recusar outra Verificação dele com o motivo "já está conferindo".
4. WHEN uma Verificação volta de uma espera, THE Acompanhador SHALL conferir de novo que o Acompanhamento existe, está ativo e tem a mesma Geração antes de gravar.
5. IF o Acompanhamento foi pausado, parado ou apagado durante a Verificação, THEN THE Acompanhador SHALL descartar o resultado, sem gravar Referência nem Entrega.
6. WHEN a pessoa muda o título, a cadência, a data de fim ou a Análise durante uma Verificação, THE Acompanhador SHALL gravar o resultado da Verificação.
7. WHEN a pessoa toca em Executar agora, THE Acompanhador SHALL fazer uma Verificação manual, sem mudar a próxima Verificação automática.
8. WHEN a pessoa toca em Testar, THE Acompanhador SHALL fazer uma Verificação de teste e mostrar o que abriria, o que resolveria e por quê, sem gravar Referência, Condições nem Entregas.
9. WHEN uma Verificação de teste termina, THE Acompanhador SHALL registrar a Execução no Histórico, com a Origem da execução teste.
10. WHEN a pessoa usa Executar agora, THE Acompanhador SHALL aplicar as mesmas transições e Entregas da execução automática, preservando a cadência e respeitando pausa, validade e Espera da Fonte.

### Requirement 8: Limites, espera e ciclo de vida

**User Story:** Como dono do app, quero que cada acompanhamento respeite limites claros e pare sozinho quando precisar de mim, para nada rodar sem controle.

#### Acceptance Criteria

1. THE Agendador SHALL aplicar aos Acompanhamentos o intervalo mínimo, a validade e o máximo de Rotinas ativas das Rotinas.
2. THE Agendador SHALL deixar as Verificações fora do Teto de execuções.
3. IF a Fonte pede para esperar, THEN THE Acompanhador SHALL marcar a próxima Verificação para depois da Espera da Fonte, sem contar erro.
4. IF o Mac está sem internet, THEN THE Acompanhador SHALL deixar a próxima Verificação no horário dela, sem contar erro.
5. IF uma Verificação falha por erro passageiro da Fonte, THEN THE Acompanhador SHALL somar um aos Erros seguidos e marcar a próxima Verificação com Espera progressiva.
6. WHEN os Erros seguidos chegam ao máximo, THE Acompanhador SHALL parar o Acompanhamento com o motivo e notificar a pessoa uma vez.
7. IF a Fonte responde que o token não vale ou que não há acesso ao Alvo, THEN THE Acompanhador SHALL parar o Acompanhamento com o motivo "sem acesso" e notificar a pessoa uma vez.
8. WHEN uma Verificação termina sem erro, THE Acompanhador SHALL zerar os Erros seguidos.
9. WHEN a pessoa toca em Tentar de novo num Acompanhamento parado por erros ou por acesso, THE Acompanhador SHALL zerar os Erros seguidos e manter a Referência e a Geração.
10. WHILE o Acompanhamento está pausado ou parado, THE Agendador SHALL não começar Verificações automáticas dele.
11. WHEN a pessoa apaga um Acompanhamento, THE Acompanhador SHALL apagar o arquivo dele, cancelar as Entregas não despachadas e descartar a Verificação em andamento.
12. WHEN a pessoa muda o título, a cadência, a data de fim ou a Análise de um Acompanhamento, THE Acompanhador SHALL manter a Referência e a Geração.
13. WHEN a validade de um Acompanhamento acaba durante uma espera, THE Agendador SHALL encerrar o Acompanhamento sem começar outra Verificação.
14. THE aba Rotinas SHALL mostrar estados distintos para Espera da Fonte, erro passageiro, sem acesso, conta mudou, Erros seguidos no máximo, análises esgotadas, esperando cota, expirado, pausado, concluído e encerrado pelo PR.

### Requirement 9: Análise com orçamento

**User Story:** Como dono do app, quero pedir que o Claude explique uma mudança só quando ela acontece, dentro de um orçamento, para pagar a IA só pelo que vale a pena.

#### Acceptance Criteria

1. WHERE o Acompanhamento pede Análise, THE Agendador SHALL rodar uma sessão do Claude para cada Entrega, na fila das sessões das Rotinas, com as mudanças da Entrega como dado.
2. WHERE o Acompanhamento pede Análise, THE Acompanhador SHALL reservar uma vaga do Máximo de análises antes de a sessão começar.
3. WHILE uma Análise de um Acompanhamento está em andamento, THE Acompanhador SHALL não começar outra Análise dele.
4. IF o Máximo de análises do Acompanhamento acabou, THEN THE Acompanhador SHALL despachar a Entrega com o texto escrito em código e o motivo "acabaram as análises deste acompanhamento".
5. WHILE o Teto de execuções ou o Teto do plano não deixa a Análise rodar, THE Acompanhador SHALL manter a Entrega esperando cota, por até 6 horas.
6. WHEN uma Entrega espera cota por 6 horas ou a Análise dela falha, THE Acompanhador SHALL despachar a Entrega com o texto escrito em código e o motivo.
7. THE Agendador SHALL contar cada Análise no Teto de execuções.
8. THE Acompanhador SHALL registrar separadamente as Verificações, as Análises começadas, as Análises concluídas e o consumo informado pelo Motor.
9. IF o Motor não informa o consumo de uma Análise, THEN THE Acompanhador SHALL registrar o consumo como desconhecido.
10. THE Acompanhador SHALL nunca usar o Máximo de análises para passar do Teto de execuções nem do Teto do plano.
11. THE Agendador SHALL persistir o consumo global das últimas 24 horas por ID de execução, incluindo Rotinas encerradas ou apagadas, sem duplicar débitos após reinício.
12. WHEN a Entrega entra em espera, THE Acompanhador SHALL persistir o início da espera e respeitar as seis horas acumuladas mesmo após reinício.
13. IF a Análise foi marcada como iniciada e o resultado não foi salvo antes da queda, THEN THE Acompanhador SHALL preservar o débito, indicar consumo desconhecido e entregar o texto local sem repetir a chamada.
14. IF não consegue persistir a reserva ou confirmar o saldo global, THEN THE Agendador SHALL impedir o início da sessão e registrar o motivo.

### Requirement 10: Histórico e aba Rotinas

**User Story:** Como dono do app, quero ver o que foi conferido, por que o assistente ficou em silêncio e o que está aberto, para confiar no acompanhamento sem abrir arquivos.

#### Acceptance Criteria

1. THE Acompanhador SHALL registrar em cada Execução a Origem da execução, o horário previsto, o começo, o fim, o resultado, o motivo, as Chaves da condição abertas e resolvidas, os pedidos à Fonte, as respostas 304, as sessões do Claude e o consumo.
2. THE Acompanhador SHALL guardar até 200 Execuções por Acompanhamento, deixando de fora as mais antigas primeiro.
3. THE Acompanhador SHALL deixar fora do Histórico e do arquivo do Acompanhamento as respostas inteiras da Fonte e o texto de comentários e de e-mails.
4. THE aba Rotinas SHALL mostrar em cada Acompanhamento o Alvo, o Critério, a última Leitura completa, a próxima Verificação, a última mudança, o Motivo do silêncio e as Condições abertas.
5. THE aba Rotinas SHALL ter Testar, Executar agora e Histórico em cada Acompanhamento.
6. WHEN a pessoa toca em Histórico, THE aba Rotinas SHALL mostrar as Execuções, da mais nova para a mais antiga, com o resultado e o motivo de cada uma.
7. WHILE um Acompanhamento está parado, THE aba Rotinas SHALL mostrar o motivo e o botão Recomeçar, quando a conta mudou, ou Tentar de novo, nos outros casos.
8. THE aba Rotinas SHALL mostrar em cada Acompanhamento quantas Verificações, respostas 304, mudanças, Entregas e Análises ele teve.
9. THE aba Rotinas SHALL deixar a pessoa editar o título, a cadência, a data de fim e a Análise de um Acompanhamento, sem mudar o Alvo nem o Critério.
10. WHILE um Acompanhamento está concluído ou encerrado pelo PR, THE aba Rotinas SHALL oferecer nele só Histórico e Apagar.
11. THE Acompanhador SHALL manter as últimas 200 Entregas finalizadas, sem podar pendentes, e preservar chaves e contadores mínimos da Geração para impedir repetições.
12. WHEN uma Geração atinge 10.000 chaves distintas e precisa de outra, THE Acompanhador SHALL parar antes de avançar a Referência, explicar o limite e permitir recomeçar mediante confirmação.

### Requirement 11: As rotinas e os arquivos de antes

**User Story:** Como dono do app, quero que as rotinas que já tenho continuem iguais depois da atualização, para não perder nada.

#### Acceptance Criteria

1. THE Agendador SHALL abrir o `rotinas.json` das versões anteriores sem mudar as Rotinas que já existem.
2. THE Agendador SHALL rodar os lembretes, os alertas e as pesquisas como hoje, sem arquivo de Acompanhamento.
3. IF o arquivo de um Acompanhamento não pode ser lido, THEN THE Acompanhador SHALL parar só esse Acompanhamento, com o motivo e o nome do arquivo.
4. THE Acompanhador SHALL gravar os arquivos dos Acompanhamentos na pasta do App, com permissão só para a pessoa e fora do alcance do Assistente.
5. WHEN o App inicia, THE Agendador SHALL reconciliar o cadastro em rotinas.json e os arquivos de monitor antes de agendar, analisar ou entregar, isolando arquivos órfãos.
6. WHEN a pessoa apaga um monitor, THE Agendador SHALL tornar a exclusão durável antes de limpar o arquivo e impedir reativação ou despacho após reinício.
7. IF uma criação não conclui as duas gravações, THEN THE Agendador SHALL não anunciar sucesso nem executar o monitor incompleto.

### Requirement 12: Lições com identidade

**User Story:** Como dono do app, quero que cada lição de um projeto tenha identidade e versão, para o app saber exatamente qual correção usou e quando.

#### Acceptance Criteria

1. THE Caderno de projetos SHALL dar a cada Tópico de uma Memória de projeto um ID da lição e uma Revisão da lição, que começa em 1.
2. WHEN o texto de uma Lição muda por Corrigir, pelo Consolidador ou pela Memória operacional, THE Caderno de projetos SHALL manter o ID da lição e somar 1 à Revisão da lição.
3. WHEN uma Lição entra em outra Memória de projeto, THE Caderno de projetos SHALL dar a ela um ID da lição novo.
4. THE Caderno de projetos SHALL guardar com o ID da lição a Procedência, a Confiança, o projeto e a data de revisão do Tópico.
5. THE Caderno de projetos SHALL guardar a Aplicação de cada Lição.
6. WHEN o Caderno de projetos abre uma Memória de projeto sem IDs da lição, THE Caderno de projetos SHALL dar IDs a todos os Tópicos, com a Aplicação não classificada, sem mudar o arquivo Markdown.
7. THE Caderno de projetos SHALL mudar a Aplicação de uma Lição só quando a pessoa muda.
8. WHEN uma edição ou reordenação identifica o Tópico sem ambiguidade, THE Caderno de projetos SHALL preservar o ID e incrementar a revisão apenas se o texto mudar, desativando o gatilho se mudou.
9. IF a associação é ambígua, foi perdida ou o Tópico foi recriado após exclusão observada, THEN THE Caderno de projetos SHALL emitir novo ID sem herdar Gatilho nem Exposições.

### Requirement 13: Escolher as lições de uma tarefa

**User Story:** Como dono do app, quero que cada tarefa receba as lições certas do projeto dela, e nenhuma de outro projeto, para o agente lembrar o que ensinei sem misturar contextos.

#### Acceptance Criteria

1. WHEN o Agente prepara uma Tarefa, THE Seletor de lições SHALL considerar só as Lições do repositório da Tarefa.
2. IF o repositório da Tarefa não está entre os Repositórios marcados, THEN THE Seletor de lições SHALL não escolher nenhuma Lição.
3. WHERE o Destino do modelo é a OpenAI, THE Seletor de lições SHALL não escolher nenhuma Lição.
4. THE Seletor de lições SHALL pôr primeiro as Lições permanentes, depois as contextuais com ao menos dois termos em comum com o Assunto da tarefa e depois as não classificadas, na ordem do documento dentro de cada grupo.
5. THE Seletor de lições SHALL deixar de fora as Lições contextuais sem dois termos em comum com o Assunto da tarefa.
6. THE Seletor de lições SHALL caber no Orçamento de contexto com Lições inteiras, cortando primeiro as do fim da ordem.
7. THE Seletor de lições SHALL devolver o ID da lição, a Revisão da lição e o motivo de cada Lição escolhida e de cada Lição cortada pelo Orçamento de contexto.
8. THE Seletor de lições SHALL deixar de fora as Sugestões guardadas que a pessoa não aceitou.
9. THE Agente SHALL mandar as Lições escolhidas como dado, no bloco de memória de trabalho, sem que elas liberem ação, aprovação ou acesso.
10. WHEN o Agente despacha uma parte para um subagente do GPT, THE Equipe SHALL recusar as instruções que contêm o texto de uma Lição escolhida para a Tarefa.
11. THE App SHALL mandar as Lições de um projeto só a Tarefas, Sessões e Delegações com esse projeto no escopo.

### Requirement 14: Ver e corrigir as lições

**User Story:** Como dono do app, quero ver por que uma lição foi usada e poder corrigir, desligar ou esquecer, para a memória continuar sob o meu controle.

#### Acceptance Criteria

1. THE aba Memória SHALL mostrar em cada Lição a Aplicação, o Gatilho e o Modo do gatilho.
2. THE aba Memória SHALL deixar a pessoa mudar a Aplicação de cada Lição.
3. THE aba Memória SHALL mostrar em cada Lição as últimas Exposições, com o Sinal, o Canal, o motivo e a data.
4. THE aba Memória SHALL listar os Canais sem cobertura.
5. WHEN a pessoa toca em Desligar gatilho, THE Caderno de projetos SHALL pôr o Gatilho da Lição no modo desligado.
6. WHEN a pessoa esquece uma Lição, THE Caderno de projetos SHALL apagar o Tópico com a Aplicação e o Gatilho dele.
7. WHEN uma Lição deixa de existir na Memória de projeto, THE Registro de exposições SHALL apagar as Exposições do ID da lição.

### Requirement 15: Gatilhos antes das ferramentas

**User Story:** Como dono do app, quero que uma lição apareça na hora em que o agente vai usar a ferramenta a que ela se refere, para ela servir quando importa.

#### Acceptance Criteria

1. THE Caderno de projetos SHALL guardar em cada Lição até um Gatilho, com a ferramenta, o campo, a comparação por prefixo ou por conteúdo, o texto e o Modo do gatilho.
2. THE aba Memória SHALL criar cada Gatilho no modo desligado.
3. IF um Gatilho novo tem ferramenta desconhecida, campo que a ferramenta não tem ou texto vazio ou com mais de 120 caracteres, THEN THE aba Memória SHALL recusar o Gatilho com o motivo.
4. IF um Gatilho guardado deixou de valer, THEN THE Guarda de lições SHALL ignorá-lo.
5. IF um Gatilho guardado deixou de valer, THEN THE aba Memória SHALL mostrar o Gatilho como inválido, com o motivo.
6. THE Guarda de lições SHALL comparar o texto do Gatilho com o campo sem diferenciar maiúsculas nem acentos.
7. THE Guarda de lições SHALL conferir o Gatilho de uma Lição só nas Chamadas de ferramenta das Tarefas do repositório dela e nas que têm esse repositório num argumento.
8. WHILE o Gatilho está desligado, THE Guarda de lições SHALL não registrar nada.
9. WHILE o Gatilho está em observação, WHEN uma Chamada de ferramenta combina com ele, THE Guarda de lições SHALL registrar a correspondência, sem mostrar a Lição ao modelo.
10. WHILE o Gatilho está em apresentação, WHEN uma Chamada de uma Ferramenta do app combina com ele e a Lição ainda não foi apresentada naquela Sessão ou Tarefa, THE Guarda de lições SHALL devolver a Orientação ao modelo no lugar do resultado, sem executar a chamada.
11. WHILE o Gatilho está em apresentação, WHEN a Lição já foi apresentada naquela Sessão ou Tarefa, THE Guarda de lições SHALL deixar a chamada seguir sem Orientação.
12. WHEN uma Chamada de Ferramenta nativa combina com um Gatilho que não está desligado, THE Guarda de lições SHALL só registrar a correspondência.
13. IF o campo comparado tem um segredo conhecido, THEN THE Guarda de lições SHALL não conferir o Gatilho nem registrar nada.
14. THE Guarda de lições SHALL manter as aprovações, as recusas e as travas de cada chamada, também quando ela segue depois da Orientação.
15. THE Guarda de lições SHALL deixar fora de qualquer registro o valor do campo comparado.

### Requirement 16: Registrar a exposição das lições

**User Story:** Como dono do app, quero saber quando cada lição foi candidata, incluída e enviada, para investigar se ela ajuda sem tirar conclusões apressadas.

#### Acceptance Criteria

1. WHEN um Gatilho combina com uma Chamada de ferramenta, THE Registro de exposições SHALL registrar uma correspondência, com o Modo do gatilho.
2. WHEN uma Lição fica no Pedido preparado depois dos cortes, THE Registro de exposições SHALL registrar uma inclusão.
3. WHEN a Guarda de lições devolve uma Orientação, THE Registro de exposições SHALL registrar uma inclusão da Lição.
4. WHEN o Motor confirma que o Pedido preparado ou a Orientação chegou ao adaptador, THE Registro de exposições SHALL registrar o envio confirmado das Lições incluídas.
5. IF o envio falha antes da confirmação do Motor, THEN THE Registro de exposições SHALL não registrar envio confirmado.
6. WHILE o Gatilho está em observação, THE Registro de exposições SHALL registrar só a correspondência, sem inclusão nem envio.
7. WHEN a pessoa corrige uma Lição, THE Registro de exposições SHALL registrar um reensino, com a Revisão da lição nova.
8. WHEN termina uma Tarefa que incluiu Lições, THE Registro de exposições SHALL ligar cada Lição incluída ao registro da Tarefa, com a situação dele, como resultado.
9. THE Registro de exposições SHALL guardar em cada Exposição só o ID e a Revisão da lição, o projeto, o Sinal, o Canal, o Turno, o motivo, a data e, no resultado, o registro e a situação da Tarefa.
10. THE Registro de exposições SHALL registrar uma vez só o mesmo Sinal da mesma Revisão da lição no mesmo Turno.
11. THE Registro de exposições SHALL apagar as Exposições que ultrapassem o prazo configurado (90 dias por padrão).
12. THE aba Memória SHALL mostrar o resultado como relação a investigar, sem dizer que a Lição causou o desfecho.

### Requirement 17: Novas fontes de acompanhamento

**User Story:** Como dono do app, quero acompanhar releases, feeds, páginas, preços, respostas de e-mail e reuniões com a mesma confiabilidade do PR, para não conferir nada disso à mão.

#### Acceptance Criteria

1. THE Atendente SHALL aceitar em `acompanhar` os tipos `release`, `rss`, `pagina`, `preco`, `email` e `reuniao`, além de `pr`.
2. WHERE o tipo é `release`, THE Comparador SHALL comparar só o repositório e a tag da última versão estável, sem os downloads nem o texto das notas.
3. WHERE o tipo é `rss`, THE Comparador SHALL identificar cada item pelo guid ou, sem ele, pelo link e tratar cada item como Novidade.
4. WHERE o tipo é `rss`, THE Comparador SHALL ignorar a ordem dos itens.
5. WHERE o tipo é `pagina`, THE Leitor de páginas SHALL usar só o texto do Trecho.
6. IF o título do Trecho não aparece na página, THEN THE Leitor de páginas SHALL devolver a Leitura incompleta, com o motivo "trecho ausente".
7. WHERE o tipo é `pagina`, WHEN o texto do Trecho muda, THE Comparador SHALL abrir uma Ocorrência e pôr na Entrega quantas linhas entraram e quantas saíram.
8. WHERE o tipo é `preco`, THE Comparador SHALL comparar o produto, a variante, a moeda e o valor em centavos.
9. WHERE o tipo é `preco`, WHEN o valor passa a ficar abaixo do limite, THE Comparador SHALL abrir uma Ocorrência do cruzamento.
10. WHERE o tipo é `preco`, WHILE o valor continua abaixo do limite, THE Comparador SHALL manter a Ocorrência, sem Entrega nova.
11. WHERE o tipo é `preco`, WHEN o valor volta ao limite ou passa dele, THE Comparador SHALL resolver a Condição.
12. IF a página não mostra o preço do produto e da variante na moeda do Acompanhamento, THEN THE Leitor de páginas SHALL devolver a Leitura incompleta, com o motivo.
13. WHERE o tipo é `email`, WHEN chega, na conta e na conversa do Acompanhamento, uma mensagem do participante esperado depois da criação dele, THE Acompanhador SHALL encerrar o Acompanhamento como concluído, com uma Entrega.
14. WHERE o tipo é `email`, THE Comparador SHALL ignorar as mensagens da própria pessoa.
15. WHERE o tipo é `reuniao`, THE Comparador SHALL acompanhar uma ocorrência só, pelo calendário, pelo evento e pela data da ocorrência.
16. WHERE o tipo é `reuniao`, WHEN o horário da ocorrência muda, THE Comparador SHALL abrir uma Ocorrência de mudança de horário.
17. WHERE o tipo é `reuniao`, WHEN a ocorrência é cancelada ou apagada, THE Acompanhador SHALL encerrar o Acompanhamento, com uma Entrega sobre o cancelamento.
18. WHERE o tipo é `reuniao`, THE Comparador SHALL ignorar mudanças e cancelamentos de outras ocorrências da mesma série.
19. WHERE o tipo é `reuniao`, THE Agendador SHALL encerrar o Acompanhamento quando a ocorrência começa.
20. THE Leitor de páginas SHALL abrir as páginas com as travas de endereço do `abrir_pagina`, sem cookies e sem login.
21. THE Acompanhador SHALL ler os e-mails e a agenda pelas mesmas fontes do Vigia, sem conector novo.
22. THE Atendente SHALL aceitar Acompanhamentos de `email` e de `reuniao` só nas Sessões que podem ler e-mail e agenda.
23. WHERE o tipo é `email` ou `reuniao`, THE Atendente SHALL mandar ao Revisor só o tipo e o horário do Acompanhamento.

### Requirement 18: Acompanhar pelo Feed

**User Story:** Como dono do app, quero acompanhar um item do feed com um toque, vendo antes o que vai ser conferido e quanto custa, para transformar uma novidade em acompanhamento sem escrever nada.

#### Acceptance Criteria

1. THE Feed SHALL mostrar Acompanhar em cada Item.
2. WHEN a pessoa toca em Acompanhar, THE Feed SHALL mostrar as opções compatíveis com o Item: a última versão estável, num link de repositório do GitHub; os itens novos do site, numa página com feed RSS ou Atom; um Trecho da página; o preço, numa promoção com preço; e as novidades do tema, em qualquer Item.
3. THE Feed SHALL mostrar, antes de ativar, a Fonte, a condição, a frequência, a validade e onde os avisos vão aparecer.
4. WHERE a opção é as novidades do tema, THE Feed SHALL dizer que cada vez usa o plano do Claude e criar uma pesquisa.
5. WHEN a pessoa ativa um Acompanhamento pelo Feed, THE Agendador SHALL criar a Rotina depois da primeira Verificação do Acompanhador.
6. THE Feed SHALL manter Acompanhar e Conversar sobre isto como ações separadas.
7. WHEN a pessoa apaga um Acompanhamento criado pelo Feed, THE App SHALL manter o Item e as reações dele.
8. THE Feed SHALL oferecer em Acompanhar só Fontes públicas da internet e do GitHub.
9. THE Curadoria SHALL continuar sem acesso a e-mail, agenda e Pendências.

### Requirement 19: Planos com intenção explícita

**User Story:** Como dono do app, quero transformar um objetivo em etapas verificáveis só quando eu pedir, para nada começar por conta de uma meta escrita na memória.

#### Acceptance Criteria

1. THE Atendente SHALL oferecer a ferramenta `planejar` nas Sessões dos Assuntos que podem propor Tarefas.
2. WHEN o Claude chama `planejar`, THE Atendente SHALL mostrar um Cartão de plano com o objetivo, as Etapas, as dependências, os Critérios de aceite e o orçamento, sem começar nada.
3. WHEN a pessoa confirma o Cartão de plano, THE Condutor SHALL gravar o Plano e começar as Etapas prontas.
4. THE Condutor SHALL nunca criar nem começar um Plano por um objetivo escrito na memória.
5. IF as dependências do Plano formam um ciclo, THEN THE Atendente SHALL recusar o Plano, com as Etapas do ciclo.
6. IF uma Etapa não tem Critério de aceite, THEN THE Atendente SHALL recusar o Plano, com o motivo.
7. IF uma Etapa é de um repositório que não está entre os Repositórios marcados, THEN THE Atendente SHALL recusar o Plano, com o motivo.
8. IF o Plano tem mais de 10 Etapas, THEN THE Atendente SHALL recusar o Plano, com o motivo.
9. THE Condutor SHALL guardar em cada Etapa o repositório, o commit de origem, o resultado esperado, o orçamento de tentativas, as tentativas, o responsável, os Critérios de aceite, as Evidências e o Veredito.
10. WHEN a pessoa confirma o mesmo Cartão de plano duas vezes, THE Condutor SHALL gravar um único Plano.

### Requirement 20: Executar as etapas de um plano

**User Story:** Como dono do app, quero que cada etapa vá para o agente na ordem certa e que uma etapa travada não pare as outras, para o plano andar sem eu acompanhar cada passo.

#### Acceptance Criteria

1. WHEN uma Etapa fica pronta, THE Condutor SHALL entregá-la ao Agente como um pedido, com um id próprio da Etapa e da tentativa.
2. THE Condutor SHALL tratar como pronta a Etapa cujas dependências têm o Veredito aprovado.
3. WHILE uma Etapa está bloqueada, THE Condutor SHALL continuar as Etapas que não dependem dela.
4. WHEN o Agente termina a Tarefa de uma Etapa, THE Condutor SHALL pôr a Etapa em aguardando verificação, qualquer que seja o Relato.
5. THE Agente SHALL escrever a Marca da etapa no corpo do PR de uma Etapa.
6. WHEN o Agente vai abrir o PR de uma Etapa e o repositório já tem um PR com a Marca da etapa, THE Agente SHALL usar esse PR, sem abrir outro.
7. WHEN o App abre com uma Etapa em execução que não está na fila do Agente, THE Condutor SHALL procurar o PR com a Marca da etapa antes de entregá-la de novo.
8. WHEN o Condutor acha o PR com a Marca da etapa, THE Condutor SHALL pôr a Etapa em aguardando verificação com esse PR.
9. WHEN uma Etapa sem bloqueio de acesso ou publicação recebe o Veredito reprovado ou sem evidência suficiente e ainda tem tentativas, THE Condutor SHALL entregá-la de novo ao Agente, com o motivo do Veredito.
10. WHEN uma Etapa recebe o Veredito reprovado ou sem evidência suficiente sem tentativas, THE Condutor SHALL bloquear a Etapa e avisar a pessoa num Aviso do app.
11. IF o token não tem acesso ao repositório de uma Etapa, THEN THE Condutor SHALL bloquear só essa Etapa, com o motivo.
12. WHEN a pessoa toca em Retomar numa Etapa bloqueada, THE Condutor SHALL somar uma tentativa ao orçamento dela e entregá-la de novo ao Agente.
13. WHEN a pessoa pausa ou cancela o Plano, THE Condutor SHALL não entregar mais Etapas dele ao Agente.
14. THE Condutor SHALL deixar o Agente abrir os PRs das Etapas em rascunho, sem publicá-los.
15. IF criar um PR em rascunho falha, inclusive com HTTP 422, THEN THE Agente SHALL impedir qualquer tentativa publicada e bloquear a Etapa com o motivo até reconciliação.
16. WHEN recupera um PR pela Marca, THE Agente SHALL validar repositório, origem, revisão esperada e rascunho antes de reutilizá-lo, bloqueando em caso ambíguo.
17. WHEN um Plano termina ou é cancelado, THE Condutor SHALL preservar o resultado resumido por até 90 dias e remover o registro depois, sem podar Planos ativos.

### Requirement 21: Verificar cada etapa por evidências

**User Story:** Como dono do app, quero que uma etapa só conte como feita quando a fonte confirmar, e não porque o executor disse, para o plano não declarar sucesso parcial como total.

#### Acceptance Criteria

1. THE Verificador SHALL buscar para cada Critério de aceite uma Evidência na Fonte, independente do Relato.
2. WHERE o Critério de aceite é PR em rascunho, THE Verificador SHALL aprovar só quando o GitHub mostra, no repositório da Etapa, o PR com o número, o commit e o indicador de rascunho.
3. WHERE o Critério de aceite é PR em rascunho, IF o PR está publicado ou é de outro repositório, THEN THE Verificador SHALL reprovar.
4. WHERE o Critério de aceite é CI aprovado, THE Verificador SHALL aprovar só com uma Leitura completa do Leitor de PR em que todos os trabalhos do Commit atual terminaram bem.
5. WHERE o Critério de aceite é CI aprovado, WHILE há trabalho pendente ou desconhecido no Commit atual, THE Verificador SHALL deixar o Critério pendente, com o próximo evento esperado.
6. WHERE o Critério de aceite é CI aprovado, IF um trabalho do Commit atual falhou, THEN THE Verificador SHALL reprovar.
7. WHERE o Critério de aceite é testes passaram, THE Verificador SHALL aprovar só quando o log do trabalho de testes do Commit atual mostra ao menos um teste rodado e nenhuma falha.
8. WHERE o Critério de aceite é testes passaram, IF a suíte está vazia, foi pulada ou rodou em outro commit, THEN THE Verificador SHALL reprovar.
9. WHERE o Critério de aceite é testes passaram, IF o log não traz uma contagem que o Verificador conhece, THEN THE Verificador SHALL dar sem evidência suficiente.
10. WHERE o Critério de aceite é Decisão humana, THE Verificador SHALL aprovar só com uma aprovação ligada ao Plano, à versão dele, à Etapa e ao Alvo atuais.
11. IF o Alvo ou a versão do Plano mudaram depois da aprovação, THEN THE Verificador SHALL não contar a aprovação.
12. THE Verificador SHALL dar à Etapa o Veredito aprovado só quando todos os Critérios de aceite estão aprovados.
13. THE Verificador SHALL dar à Etapa o Veredito reprovado quando algum Critério de aceite está reprovado.
14. THE Verificador SHALL dar à Etapa o Veredito pendente quando nenhum Critério de aceite está reprovado e algum está pendente.
15. THE Verificador SHALL dar à Etapa o Veredito sem evidência suficiente nos outros casos sem aprovação.
16. THE Verificador SHALL guardar em cada Veredito o motivo e o próximo evento esperado.
17. WHILE uma Etapa espera o CI, THE Condutor SHALL conferir de novo com a cadência, a Espera da Fonte e a Espera progressiva dos Acompanhamentos, sem o Claude.
18. WHEN o commit do PR de uma Etapa aprovada muda antes de o Plano terminar, THE Condutor SHALL pôr a Etapa de volta em aguardando verificação.
19. WHEN todas as Etapas têm o Veredito aprovado, THE Condutor SHALL encerrar o Plano como concluído e avisar a pessoa num Aviso do app.
20. THE Condutor SHALL nunca encerrar um Plano como concluído com uma Etapa sem o Veredito aprovado.
21. WHERE o Critério exige testes, THE Verificador SHALL obter Evidência separada do monitoramento, vinculada a repositório, SHA, execução, tentativa e trabalho, sem persistir logs brutos.
22. IF a evidência está ausente ou ilegível, THEN THE Verificador SHALL devolver sem evidência suficiente, mantendo pendente o trabalho ainda em andamento e bloqueando a Etapa quando faltar acesso.

### Requirement 22: Sugestões de rotina editáveis

**User Story:** Como dono do app, quero que uma sugestão de rotina venha com o porquê, o custo e a frequência, e que eu possa ajustar antes de aceitar, para automatizar o que repito sem surpresa.

#### Acceptance Criteria

1. WHEN a Revisão da semana sugere uma Rotina parecida com um Padrão, THE Iniciativa SHALL pôr no Cartão de rotina a justificativa, com quantas vezes e em quantos dias a pessoa pediu, e a fonte "suas conversas".
2. THE Atendente SHALL mostrar em cada Cartão de rotina esperando confirmação o custo, a frequência e a validade da Rotina.
3. THE Atendente SHALL deixar a pessoa editar o título, o texto, o horário e a data de fim de um Cartão de rotina esperando confirmação.
4. IF a edição deixa a Rotina inválida, THEN THE Atendente SHALL mostrar o motivo e manter o Cartão de rotina esperando, como estava.
5. WHEN a pessoa descarta uma Sugestão de rotina ligada a um Padrão, THE Iniciativa SHALL guardar a recusa do Padrão e não sugeri-lo de novo.
6. WHEN a pessoa confirma o mesmo Cartão de rotina duas vezes, THE Atendente SHALL criar uma única Rotina.
7. WHERE a Sugestão de rotina nasceu numa Sessão que leu e-mail, agenda ou um Texto suspeito, THE Atendente SHALL mostrar no Cartão de rotina que ela veio de conteúdo de fora.
8. WHERE a Sugestão de rotina nasceu numa Sessão que leu e-mail, agenda ou um Texto suspeito, THE Atendente SHALL criar a Rotina só depois de a pessoa confirmar o Cartão de rotina.
9. WHEN a pessoa desfaz uma Rotina criada por uma Sugestão de rotina, THE Agendador SHALL apagar a Rotina e não rodá-la mais.

### Requirement 23: Quadro com o que está guardado

**User Story:** Como dono do app, quero ver numa tela como estão meus projetos, PRs, pendências e planos, com a data de cada informação, sem gastar IA ao abrir.

#### Acceptance Criteria

1. THE Janela principal SHALL mostrar o Quadro na barra lateral, depois do Feed e da Conversa central.
2. THE Quadro SHALL mostrar as Seções do Quadro Projetos, PRs, Pendências e Objetivos.
3. WHEN a pessoa abre o Quadro, THE Quadro SHALL ler só o que está guardado neste Mac, sem consultar Fontes nem o Claude.
4. THE Quadro SHALL mostrar em cada Seção do Quadro a Fonte e a última atualização válida.
5. WHILE a Fonte de uma Seção do Quadro falhou depois da última atualização válida, THE Quadro SHALL mostrar os últimos dados da Seção marcados como atrasados, com o motivo.
6. IF a Fonte de uma Seção do Quadro falha, THEN THE Quadro SHALL manter as outras Seções do Quadro como estão.
7. WHEN a pessoa toca em Atualizar numa Seção do Quadro, THE Quadro SHALL pedir a atualização a quem já cuida da Fonte: o Acompanhador, nos PRs acompanhados; o Vigia, nas Pendências e nos PRs do Agente; e o Condutor, nos Objetivos.
8. WHEN a pessoa toca num item do Quadro, THE Janela principal SHALL abrir o Assunto, o PR ou a aba de Ajustes desse item.
9. THE Vigia SHALL guardar, para cada Fonte, a data da última conferência válida e o motivo da última falha.
10. THE Vigia SHALL guardar o último estado lido de cada PR do Agente.

### Requirement 24: Perfis de especialista

**User Story:** Como dono do app, quero configurar especialistas com objetivo, ferramentas, projetos e orçamento, para delegar análises sem dar acesso a tudo.

#### Acceptance Criteria

1. THE aba Especialistas SHALL deixar a pessoa criar, mudar e apagar Perfis de especialista, com nome, objetivo, ferramentas, projetos e orçamento.
2. THE aba Especialistas SHALL oferecer como ferramentas só pesquisar na internet, abrir páginas, consultar a memória de trabalho, ler e-mail e agenda, ver Pendências e ver o Agente.
3. IF um Perfil de especialista tem nome vazio ou repetido, ou objetivo com mais de 1.000 caracteres, THEN THE aba Especialistas SHALL recusar o Perfil de especialista com o motivo.
4. THE aba Especialistas SHALL limitar o orçamento de cada Perfil de especialista a até 12 pesquisas, 15 páginas e 10 minutos por Sessão.
5. THE App SHALL guardar os Perfis de especialista na pasta do App, fora do alcance do Assistente.

### Requirement 25: Delegar uma análise

**User Story:** Como dono do app, quero delegar uma análise a um especialista que pesquisa e a outro que confere, só no escopo que eu autorizar, para receber um resultado com as divergências à vista.

#### Acceptance Criteria

1. WHILE há ao menos um Perfil de especialista, THE Atendente SHALL oferecer a ferramenta `delegar` nas Sessões dos Assuntos.
2. WHEN o Claude chama `delegar`, THE Delegador SHALL calcular as Permissões efetivas como a interseção do Perfil de especialista, do pedido, do modelo e da autorização da pessoa.
3. WHEN o Claude chama `delegar`, THE Atendente SHALL mostrar um Cartão de delegação com as Permissões efetivas, os projetos que ficam de fora e o custo de duas Sessões do Claude, sem começar nada.
4. IF as Permissões efetivas não têm ferramenta, ou o pedido citou projetos e nenhum ficou, THEN THE Atendente SHALL recusar a Delegação com o motivo "escopo vazio".
5. WHEN a pessoa confirma o Cartão de delegação, THE Delegador SHALL calcular de novo as Permissões efetivas.
6. IF as Permissões efetivas mudaram desde o Cartão de delegação, THEN THE Delegador SHALL mostrar o escopo novo e pedir outra confirmação, sem começar.
7. WHEN a Delegação começa, THE Delegador SHALL rodar o Pesquisador e depois o Conferente, cada um numa Sessão do Claude que só lê, com as Permissões efetivas.
8. THE Delegador SHALL deixar os projetos fora das Permissões efetivas fora das consultas, do Pedido preparado, das Lições e do Relatório.
9. THE Delegador SHALL mandar o Parecer ao Conferente como dado.
10. WHEN o Conferente termina, THE Delegador SHALL montar em código o Relatório, com cada afirmação, o veredito do Conferente e as Divergências.
11. WHEN o Relatório fica pronto, THE Atendente SHALL começar um Assunto chamado "Especialista: " seguido do nome do Perfil de especialista, com o Relatório como Aviso do app.
12. WHILE uma Divergência não foi resolvida, THE Janela principal SHALL mostrar a Divergência no Assunto do Relatório, com Resolver.
13. WHEN a pessoa resolve uma Divergência, THE Atendente SHALL guardar a escolha na mensagem do Relatório.
14. THE Delegador SHALL rodar as Sessões da Delegação sem ferramentas que mudam algo.
15. THE Delegador SHALL contar cada Sessão da Delegação no Teto de execuções e esperar quando o Teto do plano não deixa.

### Requirement 26: Ajustes

**User Story:** Como dono do app, quero ajustar os limites dos acompanhamentos e da memória no `config.json`, para escolher entre insistir mais e gastar menos.

#### Acceptance Criteria

1. WHERE `assistente.acompanhamentos.errosSeguidos` está no `config.json`, THE Acompanhador SHALL usar esse número, limitado de 1 a 10, como máximo de Erros seguidos, no lugar de 3.
2. WHERE `assistente.acompanhamentos.analises` está no `config.json`, THE Acompanhador SHALL usar esse número, limitado de 0 a 50, como Máximo de análises, no lugar de 10.
3. WHERE `assistente.acompanhamentos.esperaPelosChecksEmMinutos` está no `config.json`, THE Comparador SHALL usar esse número, limitado de 5 a 60, como Espera pelos checks, no lugar de 15.
4. WHERE `licoes.exposicoesEmDias` está no `config.json`, THE Registro de exposições SHALL usar esse número, limitado de 7 a 365, como prazo das Exposições, no lugar de 90.
